const std = @import("std");
const Allocator = std.mem.Allocator;
const lw = @import("labwright_rsrc");
const common = @import("vi.zig");
const Report = @import("report.zig").Report;
const Vi = common.Vi;
const t = lw.tables;
const types = lw.types;

pub const name = "type_pool";
pub const holds_instance_files = true;

pub const Key = enum {
    sections,
    pools,
    faulted,
    types,
    bases,
    labelled,
    top_level,
    untiled,
    length_word_differs,
    base_length_word_differs,
    top_level_out_of_range,
    index_out_of_range,
    label_unprintable,
    text_unprintable,
    refnum_clients,
    refnum_without_clients,
    refnum_clients_past_label,
    refnum_kind_unnamed,
    undecoded_unit,
    undecoded_tag,
    undecoded_refnum,
    undecoded_function,
    undecoded_unknown,
    undecoded_whole,
    reencoded,
    differs_empty,
    differs_numeric,
    differs_enumeration,
    differs_string,
    differs_array,
    differs_cluster,
    differs_function,
};

pub const Row = common.Counts(Key);

pub const empty: Row = .initFill(0);

const required = [_]Key{ .pools, .types, .bases, .labelled, .top_level, .reencoded, .refnum_clients, .undecoded_refnum, .undecoded_function };

const zero = [_]Key{
    .faulted,
    .untiled,
    .length_word_differs,
    .top_level_out_of_range,
    .index_out_of_range,
    .refnum_without_clients,
    .refnum_clients_past_label,
    .undecoded_whole,
    .differs_empty,
    .differs_numeric,
    .differs_enumeration,
    .differs_string,
    .differs_array,
    .differs_cluster,
    .differs_function,
};

const pinned = [_]Key{.refnum_kind_unnamed};

fn add(row: *Row, key: Key, by: usize) void {
    row.getPtr(key).* += @intCast(by);
}

pub fn labelStart(tables: *const t.Tables, at: usize) usize {
    const rows = tables.type;
    if (rows.items(.flags)[at] & types.flag.label == 0) return rows.items(.bytes_at)[at] + rows.items(.bytes_len)[at];
    return rows.items(.label_at)[at] - 1;
}

fn undecodedKey(shape: t.TypeShape) Key {
    return switch (shape) {
        .unit => .undecoded_unit,
        .tag => .undecoded_tag,
        .refnum => .undecoded_refnum,
        .function => .undecoded_function,
        .unknown => .undecoded_unknown,
        else => .undecoded_whole,
    };
}

fn differsKey(shape: t.TypeShape) ?Key {
    return switch (shape) {
        .empty => .differs_empty,
        .numeric => .differs_numeric,
        .enumeration => .differs_enumeration,
        .string => .differs_string,
        .array => .differs_array,
        .cluster => .differs_cluster,
        .function => .differs_function,
        else => null,
    };
}

pub fn reencode(arena: Allocator, out: *std.ArrayList(u8), tables: *const t.Tables, data: []const u8, at: usize) Allocator.Error!bool {
    const rows = tables.type;
    const words = tables.type_word.items(.value)[rows.items(.words_first)[at]..][0..rows.items(.words_count)[at]];
    const shape = rows.items(.shape)[at];
    const narrow = try arena.alloc(u16, if (shape == .array) 0 else words.len);
    for (narrow, words[0..narrow.len]) |*to, from| to.* = @intCast(from);
    const texts_first = rows.items(.texts_first)[at];
    const items = try arena.alloc([]const u8, rows.items(.texts_count)[at]);
    for (items, tables.type_text.items(.text_at)[texts_first..][0..items.len], tables.type_text.items(.text_len)[texts_first..][0..items.len]) |*item, text_at, text_len| {
        item.* = data[text_at..][0..text_len];
    }
    const flags = rows.items(.flags)[at];
    const value = rows.items(.value)[at];
    const body: types.Body = switch (shape) {
        .empty => .empty,
        .numeric => .{ .numeric = @intCast(value) },
        .enumeration => .{ .enumeration = .{ .items = items, .property = @intCast(value) } },
        .string => .{ .string = value },
        .array => .{ .array = .{ .dimensions = words, .element = @intCast(value) } },
        .cluster => .{ .cluster = narrow },
        .function => .{ .function = .{ .parameters = narrow, .trailer = data[rows.items(.body_end)[at]..labelStart(tables, at)] } },
        else => return false,
    };
    types.encode(arena, out, .{
        .code = @fromBackingInt(rows.items(.code)[at]),
        .flags = flags & ~@as(u8, types.flag.label),
        .label = if (flags & types.flag.label != 0) data[rows.items(.label_at)[at]..][0..rows.items(.label_len)[at]] else null,
        .body = body,
    }) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        error.TooLong => return false,
    };
    return true;
}

pub fn checkPool(arena: Allocator, doc: *const lw.Doc, pool: usize, row: *Row) Allocator.Error!void {
    const tables = &doc.tables;
    const pools = tables.type_pool;
    const rows = tables.type;
    const data = doc.body(pools.items(.section)[pool]);
    const frame = pools.items(.frame)[pool];
    const first = pools.items(.types_first)[pool];
    const count = pools.items(.types_count)[pool];
    const bases = pools.items(.bases_count)[pool];
    add(row, .types, count);
    add(row, .bases, bases);
    var at: usize = pools.items(.descriptors_at)[pool];
    if (at != types.pool.descriptors) add(row, .untiled, 1);
    var out: std.ArrayList(u8) = .empty;
    for (first..first + count + bases) |type_row| {
        const bytes_at = rows.items(.bytes_at)[type_row];
        const bytes_len = rows.items(.bytes_len)[type_row];
        const shape = rows.items(.shape)[type_row];
        const label_start = labelStart(tables, type_row);
        const indexable = type_row < first + count;
        const length_word = lw.bytes.be16(data, bytes_at + types.head.length);
        if (indexable) {
            if (bytes_at != at) add(row, .untiled, 1);
            at += bytes_len;
            if (length_word != bytes_len) add(row, .length_word_differs, 1);
        } else if (length_word != bytes_len) add(row, .base_length_word_differs, 1);
        if (rows.items(.flags)[type_row] & types.flag.label != 0) {
            add(row, .labelled, 1);
            if (!lw.bytes.allPrintable(data[rows.items(.label_at)[type_row]..][0..rows.items(.label_len)[type_row]])) add(row, .label_unprintable, 1);
        }
        add(row, undecodedKey(shape), types.undecodedTail(tables, type_row));
        const texts_first = rows.items(.texts_first)[type_row];
        const texts_count = rows.items(.texts_count)[type_row];
        for (tables.type_text.items(.text_at)[texts_first..][0..texts_count], tables.type_text.items(.text_len)[texts_first..][0..texts_count]) |text_at, text_len| {
            if (!lw.bytes.allPrintable(data[text_at..][0..text_len])) add(row, .text_unprintable, 1);
        }
        const words = tables.type_word.items(.value)[rows.items(.words_first)[type_row]..][0..rows.items(.words_count)[type_row]];
        const value = rows.items(.value)[type_row];
        switch (shape) {
            .cluster, .function, .refnum => for (words) |index| add(row, .index_out_of_range, @intFromBool(index >= count)),
            .array, .pointer_to => add(row, .index_out_of_range, @intFromBool(value >= count)),
            else => {},
        }
        if (shape == .refnum) {
            const kind: types.RefnumKind = @fromBackingInt(@intCast(value));
            const listed = kind.hasClients() orelse false;
            const clients_end = bytes_at + types.head.len + types.body.refnum_clients + types.body.index_len * words.len;
            if (rows.items(.present)[type_row].clients) {
                add(row, .refnum_clients, words.len);
                if (clients_end > label_start) add(row, .refnum_clients_past_label, 1);
            } else if (listed) add(row, .refnum_without_clients, 1);
            if (kind.hasClients() == null) add(row, .refnum_kind_unnamed, 1);
        }
        if (!indexable or frame != .pool) continue;
        const differs = differsKey(shape) orelse continue;
        out.clearRetainingCapacity();
        if (try reencode(arena, &out, tables, data, type_row) and std.mem.eql(u8, out.items, data[bytes_at..][0..bytes_len])) {
            add(row, .reencoded, 1);
        } else add(row, differs, 1);
    }
    if (at != pools.items(.descriptors_at)[pool] + pools.items(.descriptors_len)[pool]) add(row, .untiled, 1);
    const top_level = pools.items(.top_level_count)[pool];
    add(row, .top_level, top_level);
    if (frame != .inline_run and at + types.pool.top_level_count_len + types.pool.index_len * top_level != data.len) add(row, .untiled, 1);
    for (tables.type_word.items(.value)[pools.items(.top_level_first)[pool]..][0..top_level]) |index| {
        add(row, .top_level_out_of_range, @intFromBool(index >= count));
    }
}

pub fn run(vi: *const Vi, row: *Row) Allocator.Error!void {
    const doc = vi.doc orelse return;
    var arena_state: std.heap.ArenaAllocator = .init(vi.gpa);
    defer arena_state.deinit();
    for (doc.tables.section.items(.tag)) |tag| add(row, .sections, @intFromBool(tag == lw.catalogue.BlockTag.vctp.word()));
    const pools = doc.tables.type_pool;
    for (0..pools.len) |pool| {
        if (doc.tables.section.items(.tag)[@backingInt(pools.items(.section)[pool])] != lw.catalogue.BlockTag.vctp.word()) continue;
        add(row, .pools, 1);
        if (pools.items(.fault)[pool] != .none) {
            add(row, .faulted, 1);
            continue;
        }
        try checkPool(arena_state.allocator(), doc, pool, row);
        _ = arena_state.reset(.retain_capacity);
    }
}

pub fn finish(report: *Report, paths: []const []const u8, rows: []const Row) !void {
    const sums = common.sum(Key, rows);
    std.debug.print("{s}:", .{name});
    inline for (comptime std.enums.values(Key)) |key| std.debug.print(" {s}={d}", .{ @tagName(key), sums.get(key) });
    std.debug.print("\n", .{});
    for (required) |key| {
        if (sums.get(key) == 0) report.fail(name, null, "{s}: expected some, actual 0", .{@tagName(key)});
    }
    if (sums.get(.pools) != sums.get(.sections)) report.fail(name, null, "pools: expected {d}, actual {d}", .{ sums.get(.sections), sums.get(.pools) });
    for (paths, rows) |path, row| {
        for (zero) |key| {
            if (row.get(key) != 0) report.fail(name, path, "{s}: expected 0, actual {d}", .{ @tagName(key), row.get(key) });
        }
    }
    try common.pin(Key, report, name, paths, rows, &pinned);
}
