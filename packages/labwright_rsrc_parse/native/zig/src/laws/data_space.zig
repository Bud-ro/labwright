const std = @import("std");
const Allocator = std.mem.Allocator;
const lw = @import("labwright_rsrc");
const common = @import("vi.zig");
const Report = @import("report.zig").Report;
const Vi = common.Vi;
const Flag = lw.catalogue.TypeMapFlag;

pub const name = "data_space";
pub const holds_instance_files = true;

pub const Key = enum {
    sections,
    spaces,
    faulted,
    without_context,
    inline_mapped,
    slots,
    empty_slots,
    slot_bytes,
    between_bytes,
    untiled,
    entry_out_of_order,
    entry_not_storing,
    top_level_differs,
    unstored3_with_stored,
    unstored10_with_stored,
    unstored11_with_stored,
    operation_before_10,
    operation_in_10,
    operation_after_10,
};

pub const Row = common.Counts(Key);

pub const empty: Row = .initFill(0);

const required = [_]Key{ .spaces, .inline_mapped, .slots, .slot_bytes, .between_bytes };

const zero = [_]Key{ .faulted, .untiled, .entry_out_of_order, .entry_not_storing, .top_level_differs };

const pinned = [_]Key{.without_context};

const storing = Flag.has_save_data.code() | Flag.stored_value0.code();
const unstored = Flag.unstored3.code() | Flag.unstored10.code() | Flag.unstored11.code();

fn add(row: *Row, key: Key, by: usize) void {
    row.getPtr(key).* += @intCast(by);
}

pub fn run(vi: *const Vi, row: *Row) Allocator.Error!void {
    const doc = vi.doc orelse return;
    const tables = &doc.tables;
    for (tables.section.items(.tag)) |tag| add(row, .sections, @intFromBool(tag == lw.catalogue.BlockTag.dfds.word()));
    const spaces = tables.data_space;
    const slots = tables.data_space_slot;
    for (0..spaces.len) |space| {
        add(row, .spaces, 1);
        switch (spaces.items(.fault)[space]) {
            .none => {},
            .no_version, .no_map, .no_pool, .context => {
                add(row, .without_context, 1);
                continue;
            },
            else => {
                add(row, .faulted, 1);
                continue;
            },
        }
        const map: usize = @intCast(@backingInt(spaces.items(.map)[space]));
        const entries_first = tables.type_map.items(.entries_first)[map];
        const entries = tables.type_map.items(.entries_count)[map];
        const inlined = tables.type_map.items(.form)[map] == .inlined;
        add(row, .inline_mapped, @intFromBool(inlined));
        const major = lw.data_space.Version.of(spaces.items(.version)[space]).major;
        const boundary = lw.data_space.Version.operation_member_1.major;
        for (tables.type_map_entry.items(.flags)[entries_first..][0..entries]) |flags| {
            const stored = flags & storing != 0;
            add(row, .unstored3_with_stored, @intFromBool(stored and flags & Flag.unstored3.code() != 0));
            add(row, .unstored10_with_stored, @intFromBool(stored and flags & Flag.unstored10.code() != 0));
            add(row, .unstored11_with_stored, @intFromBool(stored and flags & Flag.unstored11.code() != 0));
            if (stored or flags & unstored != 0 or flags & Flag.front_panel_operation.code() == 0) continue;
            add(row, if (major < boundary) .operation_before_10 else if (major == boundary) .operation_in_10 else .operation_after_10, 1);
        }
        const body_len = doc.body(spaces.items(.section)[space]).len;
        const first = spaces.items(.slots_first)[space];
        const count = spaces.items(.slots_count)[space];
        add(row, .slots, count);
        var at: usize = 0;
        var next_entry: usize = 0;
        for (slots.items(.entry)[first..][0..count], slots.items(.top_level)[first..][0..count], slots.items(.bytes_at)[first..][0..count], slots.items(.bytes_len)[first..][0..count]) |entry, top_level, bytes_at, bytes_len| {
            if (bytes_at < at or @as(u64, bytes_at) + bytes_len > body_len) {
                add(row, .untiled, 1);
                break;
            }
            add(row, .between_bytes, bytes_at - at);
            add(row, .slot_bytes, bytes_len);
            add(row, .empty_slots, @intFromBool(bytes_len == 0));
            at = bytes_at + bytes_len;
            if (entry < next_entry or entry >= entries) {
                add(row, .entry_out_of_order, 1);
                break;
            }
            next_entry = entry + 1;
            const flags = tables.type_map_entry.items(.flags)[entries_first + entry];
            if (flags & storing == 0 or flags & unstored != 0) add(row, .entry_not_storing, 1);
            const named: u64 = if (inlined) tables.type_map_entry.items(.type_index)[entries_first + entry] else @as(u64, tables.type_map.items(.index_shift)[map]) + entry -| 1;
            if (named != top_level) add(row, .top_level_differs, 1);
        }
        add(row, .between_bytes, body_len - @min(at, body_len));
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
    if (sums.get(.spaces) != sums.get(.sections)) report.fail(name, null, "spaces: expected {d}, actual {d}", .{ sums.get(.sections), sums.get(.spaces) });
    for (paths, rows) |path, row| {
        for (zero) |key| {
            if (row.get(key) != 0) report.fail(name, path, "{s}: expected 0, actual {d}", .{ @tagName(key), row.get(key) });
        }
    }
    try common.pin(Key, report, name, paths, rows, &pinned);
}
