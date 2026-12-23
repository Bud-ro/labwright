//! DRAFT: An edit in progress: makes a new document from a base by replacing whole stored tables. `commit`
//! checks the new tables against every rule the stored tables must satisfy, and refuses the first one broken.

const adopt = @import("section/adopt.zig");
const Builder = @import("Builder.zig");
const erased = @import("erased.zig");
const heap = @import("section/heap.zig");
const lw = @import("labwright_rsrc.zig");
const rules = @import("rules.zig");
const schema = @import("schema.zig");
const std = @import("std");
const storage = @import("storage.zig");
const types = @import("section/types.zig");
const Doc = lw.Doc;
const Block = storage.Block;
const Pool = storage.Pool;
const Edit = @This();
const Table = lw.Table;
const Span = lw.fields.Span;
const Reserved = lw.fields.Reserved;
const Rule = lw.Deviation.Rule;
const RecordFlags = lw.Record.Flags;

gpa: std.mem.Allocator,
base: *const Doc,
tables: [Table.count]?Block = @splat(null),
replaced: [Table.count]bool = @splat(false),
pool: ?std.ArrayList(u8) = null,
failed: ?Status = null,

/// DRAFT: The outcome of a function that can fail. The functions take and return it as an int32_t.
pub const Status = enum(i32) {
    /// DRAFT: the call succeeded
    ok = 0,
    /// DRAFT: the bytes are not an RSRC file, or, for `Doc.parsePng`, do not begin as a PNG image
    not_rsrc = 1,
    /// DRAFT: a size passes what the reader will allocate: see the function
    too_large = 2,
    /// DRAFT: memory ran out
    out_of_memory = 3,
    /// DRAFT: `Doc.emit`: the buffer is smaller than the file, whose size *len holds
    buffer_too_small = 4,
    /// DRAFT: `commit`: the new tables do not describe a file, as the `Refusal` says;
    /// `table`: a table that is not stored
    invalid_edit = 5,
    /// DRAFT: the bytes are a PNG image that carries no RSRC file
    no_file_inside = 6,
    /// DRAFT: the bytes begin as an RSRC file or a PNG image but end before the end they give themselves;
    /// bytes that are a non-empty proper prefix of the six-byte RSRC magic are truncated too
    truncated = 7,
    /// DRAFT: the bytes begin as an RSRC file, or a PNG image that carries one, but what follows does not
    /// hold together: an offset or count points where nothing can be, or a checksum does not match.
    /// `Doc.emit`: stored tables that do not describe a file, which no document from `Doc.parse` or
    /// `commit` has
    damaged = 8,
    /// DRAFT: a null pointer where one is needed, or a value the function does not take: see the function
    bad_argument = 9,
    _,
};

/// DRAFT: Why `commit` refused: the first rule it found broken, and where.
pub const Refusal = extern struct {
    table: Table,
    /// DRAFT: the field that breaks it: its index among the fields of the table's row, as the description
    /// numbers them
    field_index: u16,
    row: u32,
    rule: lw.Deviation.Rule,
    reserved: Reserved(u16),
};

/// DRAFT: Starts an edit that makes a new document from `base`, allocating with `gpa`. `base` must stay
/// valid until the edit ends. `commit` or `abort` ends it, and nothing may use it after that.
pub fn begin(gpa: std.mem.Allocator, base: *const Doc) error{OutOfMemory}!*Edit {
    const e = try gpa.create(Edit);
    e.* = .{ .gpa = gpa, .base = base };
    return e;
}

test begin {
    const base = try Doc.parse(std.testing.allocator, @embedFile("minimal.syntheticvi"));
    defer base.deinit();
    const edit = try begin(std.testing.allocator, base);
    var copy = (try base.rows(lw.Section))[0..2].*;
    copy[0].id = 7;
    try std.testing.expectEqual(.ok, edit.table(Table.section.id(), &copy, copy.len));
    var doc: ?*Doc = null;
    try std.testing.expectEqual(.ok, edit.commit(&doc, null));
    defer doc.?.deinit();
    try std.testing.expectEqual(7, (try doc.?.rows(lw.Section))[0].id);
}

/// DRAFT: Ends the edit without making a document.
pub fn abort(e: *Edit) void {
    const gpa = e.gpa;
    for (e.tables) |t| if (t) |rows| gpa.free(rows);
    if (e.pool) |*p| p.deinit(gpa);
    gpa.destroy(e);
}

/// DRAFT: Adds `data` to the pool of the new document and gives the span where it lies. The new pool
/// begins with the stored pool of the base, so the spans of the base's stored rows stay valid. After a
/// failure, `commit` fails too.
pub fn bytes(e: *Edit, data: []const u8) error{ OutOfMemory, TooLarge }!Span {
    const gpa = e.gpa;
    if (e.pool == null) {
        var list: std.ArrayList(u8) = .empty;
        list.appendSlice(gpa, storage.storedPool(e.base)) catch |err| return e.fail(err);
        e.pool = list;
    }
    const pool = &e.pool.?;
    const at = pool.items.len;
    if (at + data.len > std.math.maxInt(u32)) return e.fail(error.TooLarge);
    pool.appendSlice(gpa, data) catch |err| return e.fail(err);
    return .{ .at = @intCast(at), .len = @intCast(data.len) };
}

fn fail(e: *Edit, err: error{ OutOfMemory, TooLarge }) error{ OutOfMemory, TooLarge } {
    e.failed = switch (err) {
        error.OutOfMemory => .out_of_memory,
        error.TooLarge => .too_large,
    };
    return err;
}

/// DRAFT: Replaces the stored table numbered `raw` with `count` rows copied from `data`, rows of that
/// table's row type. A later call for the same table replaces the rows again; a failed call leaves the
/// edit as it was.
pub fn table(e: *Edit, raw: u16, data: ?*const anyopaque, count: u32) Status {
    const t = Table.of(raw) orelse return .invalid_edit;
    if (!t.isStored()) return .invalid_edit;
    const size = @as(u64, count) * erased.rowSize(t);
    if (size > std.math.maxInt(u32)) return .too_large;
    if (size != 0 and data == null) return .bad_argument;
    const src: []const u8 = if (size == 0) &.{} else @as([*]const u8, @ptrCast(data.?))[0..@intCast(size)];
    const rows = storage.copyBlock(e.gpa, src) catch return .out_of_memory;
    if (e.tables[raw]) |old| e.gpa.free(old);
    e.tables[raw] = rows;
    e.replaced[raw] = true;
    return .ok;
}

/// DRAFT: Checks the new tables against every rule the stored tables must satisfy and, when they hold,
/// makes the new document in `out`; then ends the edit, whether it succeeds or not. When a rule is
/// broken, `refusal`, if given, holds the first one. The new document shares nothing with the base:
/// it holds its own copy of every table not replaced, of the pool and of the inner documents, and
/// belongs to the caller, who frees it with `Doc.deinit`.
pub fn commit(e: *Edit, out: *?*Doc, refusal: ?*Refusal) Status {
    defer e.abort();
    if (e.failed) |status| return status;
    const doc = e.make() catch return .out_of_memory;
    const found = validate(doc) catch {
        doc.deinit();
        return .out_of_memory;
    };
    if (found) |r| {
        if (refusal) |dst| dst.* = r;
        doc.deinit();
        return .invalid_edit;
    }
    out.* = doc;
    return .ok;
}

fn make(e: *Edit) error{OutOfMemory}!*Doc {
    const gpa = e.gpa;
    const base = e.base;
    const doc = try gpa.create(Doc);
    doc.* = .{ .gpa = gpa };
    errdefer doc.deinit();
    for (Builder.parsed) |t| {
        const i = t.id();
        if (t == .fault and e.replaced[Table.section.id()]) continue;
        if (e.replaced[i]) {
            doc.tables[i] = e.tables[i];
            e.tables[i] = null;
        } else if (base.tables[i]) |rows| {
            doc.tables[i] = try storage.copyBlock(gpa, rows);
        }
    }
    if (e.pool) |*list| {
        const owned = try list.toOwnedSlice(gpa);
        e.pool = null;
        doc.stored_pool = try Pool.create(gpa, owned);
    } else if (base.stored_pool) |pool| {
        doc.stored_pool = try Pool.create(gpa, try gpa.dupe(u8, pool.bytes));
    }
    doc.inners = try copyInners(gpa, base);
    return doc;
}

fn copyDoc(gpa: std.mem.Allocator, src: *const Doc) error{OutOfMemory}!*Doc {
    const doc = try gpa.create(Doc);
    doc.* = .{ .gpa = gpa };
    errdefer doc.deinit();
    for (Builder.parsed) |t| {
        if (src.tables[t.id()]) |rows| doc.tables[t.id()] = try storage.copyBlock(gpa, rows);
    }
    if (src.stored_pool) |pool| doc.stored_pool = try Pool.create(gpa, try gpa.dupe(u8, pool.bytes));
    doc.stored_len = try gpa.dupe(u32, src.stored_len);
    doc.inners = try copyInners(gpa, src);
    return doc;
}

fn copyInners(gpa: std.mem.Allocator, src: *const Doc) error{OutOfMemory}![]*Doc {
    const out = try gpa.alloc(*Doc, src.inners.len);
    var n: usize = 0;
    errdefer {
        for (out[0..n]) |d| d.deinit();
        gpa.free(out);
    }
    for (src.inners) |inner| {
        out[n] = try copyDoc(gpa, inner);
        n += 1;
    }
    return out;
}

fn refuse(comptime t: Table, comptime field: std.meta.FieldEnum(schema.of(t).row), row: usize, rule: Rule) Refusal {
    return .{ .table = t, .field_index = schema.field(schema.of(t).row, field), .row = @intCast(row), .rule = rule, .reserved = .zero };
}

fn read(T: type, row: []const u8, at: usize) T {
    return std.mem.readInt(T, row[at..][0..@sizeOf(T)], @import("builtin").cpu.arch.endian());
}

fn rowBytes(doc: *const Doc, t: Table) []const u8 {
    return doc.tables[t.id()] orelse &.{};
}

fn generic(doc: *const Doc) ?Refusal {
    const pool_len: u64 = storage.storedPool(doc).len;
    for (0..Table.stored_count) |ti| {
        const t: Table = @fromBackingInt(@as(u16, @intCast(ti)));
        const info = schema.describe(t);
        const size = info.row_size;
        const all = rowBytes(doc, t);
        const n = storage.heldCount(doc, t);
        for (0..n) |r| {
            const row = all[r * size ..][0..size];
            for (info.fields, 0..) |f, fi| {
                const bad: ?Rule = switch (f.type) {
                    .row => blk: {
                        const v = read(u32, row, f.offset);
                        break :blk if (f.refers != schema.no_table and v != schema.none and v >= storage.heldCount(doc, @fromBackingInt(f.refers))) .row_range else null;
                    },
                    .rows => blk: {
                        const first: u64 = read(u32, row, f.offset);
                        const count: u64 = read(u32, row, f.offset + 4);
                        break :blk if (first + count > storage.heldCount(doc, @fromBackingInt(f.refers))) .row_range else null;
                    },
                    .span, .undecoded, .classed, .text => blk: {
                        const at: u64 = read(u32, row, f.offset);
                        const len: u64 = read(u32, row, f.offset + 4);
                        break :blk if (at + len > pool_len) .span_range else null;
                    },
                    .table, .table_id => if (read(u16, row, f.offset) >= Table.count) .table_code else null,
                    .boolean => if (switch (f.size) {
                        1 => row[f.offset],
                        2 => read(u16, row, f.offset),
                        else => read(u32, row, f.offset),
                    } > 1) .boolean else null,
                    else => null,
                };
                if (bad) |rule| return .{ .table = t, .field_index = @intCast(fi), .row = @intCast(r), .rule = rule, .reserved = .zero };
            }
        }
    }
    return unnamed(doc);
}

fn unnamedRule(t: Table) Rule {
    return switch (t) {
        .file => .file_row,
        .section => .section_body,
        .deviation => .deviation_target,
        .record => .record_form,
        .item => .item_form,
        // zlinter-disable-next-line require_exhaustive_enum_switch - every other table is a typed row form
        else => .typed_form,
    };
}

fn unnamed(doc: *const Doc) ?Refusal {
    inline for (0..Table.stored_count) |ti| {
        const t: Table = comptime @fromBackingInt(ti);
        const R: type = schema.of(t).row;
        const all = rowBytes(doc, t);
        inline for (@typeInfo(R).@"struct".field_names) |name| {
            const E = @FieldType(R, name);
            if (comptime E != Table and @typeInfo(E) == .@"enum" and @typeInfo(E).@"enum".mode == .exhaustive) {
                const Int = @typeInfo(E).@"enum".tag_type;
                for (0..storage.heldCount(doc, t)) |r| {
                    const v = read(Int, all[r * @sizeOf(R) ..], @offsetOf(R, name));
                    if (std.enums.fromInt(E, v) == null) return refuse(t, @field(std.meta.FieldEnum(R), name), r, unnamedRule(t));
                }
            }
        }
    }
    return null;
}

fn validate(doc: *const Doc) error{OutOfMemory}!?Refusal {
    if (generic(doc)) |r| return r;
    if (storage.heldCount(doc, .file) != 1) return .{ .table = .file, .field_index = 0, .row = 0, .rule = .file_row, .reserved = .zero };
    if (try deviations(doc)) |r| return r;
    if (try sections(doc)) |r| return r;
    if (try heaps(doc)) |r| return r;
    return null;
}

fn sections(doc: *const Doc) error{OutOfMemory}!?Refusal {
    const gpa = doc.gpa;
    const all = storage.held(doc, lw.Section);
    if (all.len == 0) return .{ .table = .section, .field_index = 0, .row = 0, .rule = .block_order, .reserved = .zero };
    var seen_tags: std.AutoHashMapUnmanaged(@import("catalog/codes.zig").Tag, void) = .empty;
    defer seen_tags.deinit(gpa);
    const data_seen = try gpa.alloc(bool, all.len);
    defer gpa.free(data_seen);
    @memset(data_seen, false);
    var named: usize = 0;
    for (all) |s| {
        if (s.name_order != .none) named += 1;
    }
    const name_seen = try gpa.alloc(bool, named);
    defer gpa.free(name_seen);
    @memset(name_seen, false);
    const heap_owned = try gpa.alloc(bool, storage.heldCount(doc, .heap));
    defer gpa.free(heap_owned);
    @memset(heap_owned, false);
    const opaque_owned = try gpa.alloc(bool, storage.heldCount(doc, .@"opaque"));
    defer gpa.free(opaque_owned);
    @memset(opaque_owned, false);
    const heaps_rows = storage.held(doc, lw.Heap);
    var typed_owned: TypedOwned = .{};
    try typed_owned.init(doc);
    defer typed_owned.deinit(gpa);
    for (all, 0..) |s, r| {
        if (r == 0 or all[r - 1].tag != s.tag) {
            if ((try seen_tags.getOrPut(gpa, s.tag)).found_existing) return refuse(.section, .tag, r, .block_order);
        }
        if (s.data_order >= all.len or data_seen[s.data_order]) return refuse(.section, .data_order, r, .data_order);
        data_seen[s.data_order] = true;
        if (s.name_order.value()) |order| {
            if (order >= named or name_seen[order]) return refuse(.section, .name_order, r, .name_order);
            if (s.name.len > std.math.maxInt(u8)) return refuse(.section, .name, r, .name_order);
            name_seen[order] = true;
        } else {
            if (s.name.len != 0) return refuse(.section, .name, r, .name_order);
        }
        const body = s.body.index();
        switch (s.body_table) {
            .heap => {
                if (body >= heap_owned.len or heap_owned[body] or !heaps_rows[body].section.is(r)) return refuse(.section, .body, r, .section_body);
                heap_owned[body] = true;
            },
            .@"opaque" => {
                if (body >= opaque_owned.len or opaque_owned[body]) return refuse(.section, .body, r, .section_body);
                opaque_owned[body] = true;
            },
            .file => if (body >= storage.innerCount(doc)) return refuse(.section, .body, r, .section_body),
            else => |t| {
                if (!adopt.isAdopted(t)) return refuse(.section, .body_table, r, .section_body);
                const flag = owner(&typed_owned, t, body) orelse return refuse(.section, .body, r, .section_body);
                if (flag.* or headSection(doc, t, body) != r) return refuse(.section, .body, r, .section_body);
                flag.* = true;
            },
        }
    }
    var out: types.BodyWriter = .{ .gpa = gpa };
    defer out.deinit();
    var overrides: rules.Overrides = .empty;
    defer overrides.deinit(gpa);
    for (storage.held(doc, lw.Deviation), 0..) |d, i| {
        try overrides.put(gpa, rules.overrideKey(d.rule, d.row.index()), .{ .span = .of(d.bytes), .row = @intCast(i) });
    }
    const tb = types.RowSource.ofDoc(doc, &overrides);
    for (all, 0..) |s, r| {
        if (!adopt.isAdopted(s.body_table)) continue;
        out.clearRetainingCapacity();
        adopt.encode(&tb, s.body_table, s.body.index(), &out) catch |e| switch (e) {
            error.OutOfMemory => return error.OutOfMemory,
            error.Invalid => return refuse(.section, .body, r, .typed_form),
        };
    }
    for (storage.held(doc, lw.TypeMap), 0..) |m, r| {
        if (m.form != .indexed) continue;
        for (m.entries.slice(storage.held(doc, lw.TypeMapEntry)), 0..) |e, i| {
            if (@as(u64, e.type_index) != @as(u64, @backingInt(m.first_position)) + i) return refuse(.type_map, .first_position, r, .typed_form);
        }
    }
    for (storage.held(doc, lw.Type), 0..) |t, r| {
        if (t.shape != types.shapeOf(types.codeOf(t.code))) return refuse(.type, .shape, r, .typed_form);
        if (t.flags & types.label_flag != 0) return refuse(.type, .flags, r, .typed_form);
        if (!t.has_label.set and t.label.len != 0) return refuse(.type, .label, r, .typed_form);
    }
    for (heap_owned, 0..) |o, r| if (!o) return refuse(.heap, .section, r, .section_body);
    for (opaque_owned, 0..) |o, r| if (!o) return refuse(.@"opaque", .bytes, r, .section_body);
    return null;
}

const TypedOwned = struct {
    flags: [adopt.heads.len][]bool = @splat(&.{}),

    fn init(o: *TypedOwned, doc: *const Doc) error{OutOfMemory}!void {
        const gpa = doc.gpa;
        inline for (adopt.heads, 0..) |t, i| {
            o.flags[i] = try gpa.alloc(bool, storage.heldCount(doc, t));
            @memset(o.flags[i], false);
        }
    }

    fn deinit(o: *TypedOwned, gpa: std.mem.Allocator) void {
        for (o.flags) |f| gpa.free(f);
    }
};

fn owner(o: *TypedOwned, t: Table, row: u32) ?*bool {
    const i = std.mem.findScalar(Table, &adopt.heads, t).?;
    return if (row < o.flags[i].len) &o.flags[i][row] else null;
}

comptime {
    for (adopt.heads) |t| {
        if (@offsetOf(schema.of(t).row, "section") != 0 or @sizeOf(@FieldType(schema.of(t).row, "section")) != @sizeOf(u32)) @compileError(@tagName(t) ++ " does not hold its section in its first word, where headSection reads it");
    }
}

fn headSection(doc: *const Doc, t: Table, row: u32) u32 {
    const rows = doc.tables[t.id()] orelse return schema.none;
    const size = erased.rowSize(t);
    return std.mem.readInt(u32, rows[row * size ..][0..4], @import("builtin").cpu.arch.endian());
}

fn deviations(doc: *const Doc) error{OutOfMemory}!?Refusal {
    const gpa = doc.gpa;
    var seen: std.AutoHashMapUnmanaged(u64, void) = .empty;
    defer seen.deinit(gpa);
    for (storage.held(doc, lw.Deviation), 0..) |d, r| {
        const rule = d.rule;
        if (!rules.isDeviation(rule)) return refuse(.deviation, .rule, r, .deviation_target);
        const target = rules.table(rule) orelse return refuse(.deviation, .rule, r, .deviation_target);
        if (d.table != target) return refuse(.deviation, .table, r, .deviation_target);
        if (d.row.index() >= storage.heldCount(doc, target)) return refuse(.deviation, .row, r, .deviation_target);
        if (rules.deviationLen(rule)) |len| if (d.bytes.len != len) return refuse(.deviation, .bytes, r, .deviation_target);
        if ((try seen.getOrPut(gpa, rules.overrideKey(rule, d.row.index()))).found_existing) return refuse(.deviation, .rule, r, .deviation_target);
    }
    return null;
}

fn heaps(doc: *const Doc) error{OutOfMemory}!?Refusal {
    const gpa = doc.gpa;
    const records = storage.held(doc, lw.Record);
    var running: u32 = 0;
    var stack: std.ArrayList(u32) = .empty;
    defer stack.deinit(gpa);
    for (storage.held(doc, lw.Heap), 0..) |h, hr| {
        if (!h.records.first.is(running)) return refuse(.heap, .records, hr, .heap_records);
        running += h.records.count;
        if (try recordRun(doc, h.records, h.rest, .c4, &stack)) |r| return r;
    }
    for (storage.held(doc, lw.CHeap), 0..) |h, hr| {
        if (!h.records.first.is(running)) return refuse(.c_heap, .records, hr, .heap_records);
        running += h.records.count;
        if (try recordRun(doc, h.records, h.rest, .pre90_c, &stack)) |r| return r;
        if (h.values.count != heap.valuesCalledFor(h.records.slice(records))) return refuse(.c_heap, .values, hr, .c_heap_values);
    }
    if (running != records.len) return refuse(.heap, .records, storage.heldCount(doc, .heap) -| 1, .heap_records);
    return null;
}

fn recordRun(doc: *const Doc, run: lw.fields.Run(lw.Record), tail_span: lw.fields.Span.Undecoded, encoding: heap.Encoding, stack: *std.ArrayList(u32)) error{OutOfMemory}!?Refusal {
    const gpa = doc.gpa;
    const records = storage.held(doc, lw.Record);
    const items = storage.held(doc, lw.Item);
    const pool_len = storage.storedPool(doc).len;
    const first = run.first.index();
    const last = first + run.count;
    stack.clearRetainingCapacity();
    var pair: ?u32 = null;
    for (first..last) |i| {
        const rec = records[i];
        while (stack.getLastOrNull()) |top| {
            if (records[top].end > i) break;
            _ = stack.pop();
            if (records[top].flags.unclosed) continue;
            if (pairMisread(pair, @truncate(records[top].id), encoding)) |row| return refuse(.record, .id, row, .record_form);
            pair = if (heap.pairReadsOn(heap.closeLead(records[top]))) top else null;
        }
        if (pairMisread(pair, @truncate(rec.id), encoding)) |row| return refuse(.record, .id, row, .record_form);
        pair = if (heap.pairLead(rec)) |l| (if (heap.pairReadsOn(l)) @as(u32, @intCast(i)) else null) else null;
        const limit = if (stack.getLastOrNull()) |top| records[top].end else last;
        const flags = rec.flags;
        if (heap.opens(rec.shape)) {
            if (rec.end <= i or rec.end > limit) return refuse(.record, .end, i, .record_scope);
            if (flags.unclosed) {
                if (rec.end != last) return refuse(.record, .end, i, .record_scope);
                if (stack.getLastOrNull()) |top| if (!records[top].flags.unclosed) return refuse(.record, .flags, i, .record_scope);
            }
            try stack.append(gpa, @intCast(i));
        } else if (rec.end != i + 1) return refuse(.record, .end, i, .record_scope);
        if (recordForm(rec, items, pool_len, encoding)) |field| return switch (field) {
            inline else => |f| refuse(.record, f, i, .record_form),
        };
        if (rec.shape == .list) {
            for (rec.value..rec.value + rec.extent) |it| {
                if (!itemFits(items[it], flags.short_list, encoding)) return refuse(.item, .kind, it, .item_form);
            }
            if (longListReadsOtherwise(rec, items)) return refuse(.record, .extent, i, .record_form);
        }
    }
    while (stack.pop()) |top| {
        if (records[top].flags.unclosed) continue;
        if (pairMisread(pair, @truncate(records[top].id), encoding)) |row| return refuse(.record, .id, row, .record_form);
        pair = if (heap.pairReadsOn(heap.closeLead(records[top]))) top else null;
    }
    const tail = storage.storedPool(doc)[tail_span.at..][0..tail_span.len];
    if (tail.len > heap.list_tag_at - heap.pair_len) {
        if (pairMisread(pair, tail[heap.list_tag_at - heap.pair_len], encoding)) |row| return refuse(.record, .id, row, .record_form);
    }
    return null;
}

fn pairMisread(pair: ?u32, next_id_byte: u8, encoding: heap.Encoding) ?u32 {
    const row = pair orelse return null;
    return if (heap.isListTag(next_id_byte, encoding)) row else null;
}

fn longListReadsOtherwise(rec: lw.Record, items: []const lw.Item) bool {
    const flags = rec.flags;
    if (flags.short_list) return false;
    if (rec.extent == 0) return true;
    const run = items[rec.value..][0..rec.extent];
    if (run[0].kind == .number_fa) return true;
    if (run.len == heap.object_items and run[0].kind == .number and (run[1].kind == .oid or run[1].kind == .wide_oid)) return true;
    return false;
}

fn itemFits(item: lw.Item, short: bool, encoding: heap.Encoding) bool {
    return switch (item.kind) {
        .number => item.value <= std.math.maxInt(u16),
        .number_fa => !short and item.value <= std.math.maxInt(u16),
        .oid => !short and encoding != .pre90_c and item.value < heap.narrow_limit,
        .wide_oid => !short and encoding != .pre90_c,
    };
}

fn recordForm(rec: lw.Record, items: []const lw.Item, pool_len: usize, encoding: heap.Encoding) ?std.meta.FieldEnum(lw.Record) {
    if (rec.id > heap.max_id) return .id;
    const flags = rec.flags;
    const page = heap.pageOf(rec.id);
    const allowed: RecordFlags = switch (rec.shape) {
        .object => if (encoding == .pre90_c) .{ .bare_oid = true, .void_oid = true, .unclosed = true } else .{ .wide_oid = true, .unclosed = true },
        .list => .{ .short_list = true, .unclosed = true },
        .number => .{ .one = true },
        .bytes => .{ .long_length = true, .opcode = true },
        .reference => if (encoding == .pre90_c) .{ .bare_oid = true, .void_oid = true } else .{ .wide_oid = true },
        .token => .{},
    };
    if (@as(u8, @bitCast(flags)) & ~@as(u8, @bitCast(allowed)) != 0) return .flags;
    if (encoding == .pre90_c and (rec.shape == .object or rec.shape == .reference)) {
        if (flags.bare_oid == flags.void_oid) return .flags;
        if (rec.value != 0) return .value;
    }
    switch (rec.shape) {
        .object => {
            if (rec.extent > heap.max_class) return .extent;
            if (flags.wide_oid and rec.value >= heap.narrow_limit) return .flags;
        },
        .list => {
            if (rec.extent > heap.max_list_items) return .extent;
            if (@as(u64, rec.value) + rec.extent > items.len) return .value;
        },
        .number => {
            if (page > heap.max_number_page) return .id;
            if (rec.extent > heap.max_number_width) return .extent;
            if (flags.one) {
                if (rec.extent != 0 or rec.value != heap.one_value) return .flags;
            } else if (rec.extent < heap.max_number_width and rec.value >> @intCast(rec.extent * 8) != 0) return .value;
        },
        .bytes => {
            if (page > heap.max_number_page) return .id;
            if (flags.opcode != (page == 0)) return .flags;
            if (@as(u64, rec.value) + rec.extent > pool_len) return .value;
            if (flags.long_length and heap.LengthWidth.needed(rec.extent) == .word) return .flags;
        },
        .reference => {
            if (rec.extent != 0) return .extent;
            if (flags.wide_oid and rec.value >= heap.narrow_limit) return .flags;
        },
        .token => {
            if (rec.extent != 0) return .extent;
            if (rec.value > std.math.maxInt(u8) or !heap.isTokenLead(@intCast(rec.value)) or rec.value & heap.lead.page_mask != page) return .value;
        },
    }
    return null;
}
