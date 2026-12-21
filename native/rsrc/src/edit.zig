const std = @import("std");
const rows = @import("rows.zig");
const rules = @import("rules.zig");
const doc_file = @import("doc.zig");
const heap = @import("heap.zig");
const typed = @import("typed.zig");
const types = @import("types.zig");
const maps = @import("maps.zig");
const Doc = doc_file.Doc;
const Block = doc_file.Block;
const Pool = doc_file.Pool;
const Table = rows.Table;
const Span = rows.Span;
const Rule = rules.Rule;
const Refusal = rows.Refusal;
const Shape = rows.Shape;
const Form = rows.Form;
const ItemKind = rows.ItemKind;
const gpa = doc_file.gpa;

comptime {
    if (@as(Table, @fromBackingInt(Table.stored_count)) != .fault) @compileError("fault is not the table that follows the stored tables");
}

pub const Edit = struct {
    base: *const Doc,
    tables: [Table.count]?*Block = @splat(null),
    replaced: [Table.count]bool = @splat(false),
    pool: ?std.ArrayList(u8) = null,
    failed: ?rows.Status = null,

    pub fn begin(base: *const Doc) error{OutOfMemory}!*Edit {
        const e = try gpa.create(Edit);
        base.retain();
        e.* = .{ .base = base };
        return e;
    }

    pub fn abort(e: *Edit) void {
        for (e.tables) |t| if (t) |block| block.release();
        if (e.pool) |*p| p.deinit(gpa);
        e.base.release();
        gpa.destroy(e);
    }

    pub fn bytes(e: *Edit, data: []const u8) error{ OutOfMemory, TooLarge }!Span {
        if (e.pool == null) {
            var list: std.ArrayList(u8) = .empty;
            list.appendSlice(gpa, e.base.poolBytes()) catch |err| return e.fail(err);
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

    pub fn table(e: *Edit, raw: u16, data: ?*const anyopaque, count: u32) rows.Status {
        const t = Table.of(raw) orelse return .invalid_edit;
        if (!t.isStored()) return .invalid_edit;
        const size = @as(u64, count) * rows.rowSize(t);
        if (size > std.math.maxInt(u32)) return .too_large;
        if (size != 0 and data == null) return .bad_argument;
        const src: []const u8 = if (size == 0) &.{} else @as([*]const u8, @ptrCast(data.?))[0..@intCast(size)];
        const block = Block.copy(src, count) catch return .out_of_memory;
        if (e.tables[raw]) |old| old.release();
        e.tables[raw] = block;
        e.replaced[raw] = true;
        return .ok;
    }

    pub fn commit(e: *Edit, out: *?*Doc, refusal: ?*Refusal) rows.Status {
        defer e.abort();
        if (e.failed) |status| return status;
        const doc = gpa.create(Doc) catch return .out_of_memory;
        doc.* = .{ .refs = .init(1), .tables = @splat(null), .stored_pool = null, .inners = null };
        const base = e.base;
        for (0..Table.stored_count + 1) |i| {
            if (e.replaced[i]) {
                doc.tables[i] = e.tables[i];
                e.tables[i] = null;
            } else if (base.tables[i]) |block| {
                doc.tables[i] = block.retain();
            }
        }
        if (e.replaced[Table.section.id()]) {
            if (doc.tables[Table.fault.id()]) |faults| faults.release();
            doc.tables[Table.fault.id()] = null;
        }
        if (e.pool) |*list| {
            const owned = list.toOwnedSlice(gpa) catch {
                doc.release();
                return .out_of_memory;
            };
            e.pool = null;
            doc.stored_pool = Pool.create(owned) catch {
                doc.release();
                return .out_of_memory;
            };
        } else if (base.stored_pool) |pool| {
            doc.stored_pool = pool.retain();
        }
        if (base.inners) |inners| doc.inners = inners.retain();
        const found = validate(doc) catch {
            doc.release();
            return .out_of_memory;
        };
        if (found) |r| {
            if (refusal) |dst| dst.* = r;
            doc.release();
            return .invalid_edit;
        }
        out.* = doc;
        return .ok;
    }
};

fn refuse(t: Table, field: []const u8, row: usize, rule: Rule) Refusal {
    return .{ .table = t.id(), .field_index = rows.fieldIndex(t, field), .row = @intCast(row), .rule = @backingInt(rule) };
}

fn read(comptime T: type, row: []const u8, at: usize) T {
    return std.mem.readInt(T, row[at..][0..@sizeOf(T)], @import("builtin").cpu.arch.endian());
}

fn rowBytes(doc: *const Doc, t: Table) []const u8 {
    const block = doc.tables[t.id()] orelse return &.{};
    return block.bytes;
}

fn generic(doc: *const Doc) ?Refusal {
    const pool_len: u64 = doc.poolBytes().len;
    for (0..Table.stored_count) |ti| {
        const t: Table = @fromBackingInt(@as(u16, @intCast(ti)));
        const info = rows.lw_describe(t.id()).?;
        const size = info.row_size;
        const all = rowBytes(doc, t);
        const n = doc.count(t);
        for (0..n) |r| {
            const row = all[r * size ..][0..size];
            for (info.fields[0..info.field_count], 0..) |f, fi| {
                const bad: ?Rule = switch (@as(rows.FieldType, @fromBackingInt(f.type))) {
                    .row => blk: {
                        const v = read(u32, row, f.offset);
                        break :blk if (f.refers != rows.no_table and v != rows.none and v >= doc.count(@fromBackingInt(f.refers))) .row_range else null;
                    },
                    .rows => blk: {
                        const first: u64 = read(u32, row, f.offset);
                        const count: u64 = read(u32, row, f.offset + 4);
                        break :blk if (first + count > doc.count(@fromBackingInt(f.refers))) .row_range else null;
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
                if (bad) |rule| return .{ .table = t.id(), .field_index = @intCast(fi), .row = @intCast(r), .rule = @backingInt(rule) };
            }
        }
    }
    return null;
}

pub fn validate(doc: *const Doc) error{OutOfMemory}!?Refusal {
    if (generic(doc)) |r| return r;
    if (doc.count(.file) != 1) return .{ .table = Table.file.id(), .field_index = 0, .row = 0, .rule = @backingInt(Rule.file_row) };
    if (try deviations(doc)) |r| return r;
    if (try sections(doc)) |r| return r;
    if (try heaps(doc)) |r| return r;
    return null;
}

fn sections(doc: *const Doc) error{OutOfMemory}!?Refusal {
    const all = doc.get(.section);
    if (all.len == 0) return .{ .table = Table.section.id(), .field_index = 0, .row = 0, .rule = @backingInt(Rule.block_order) };
    var seen_tags: std.AutoHashMapUnmanaged(u32, void) = .empty;
    defer seen_tags.deinit(gpa);
    const data_seen = try gpa.alloc(bool, all.len);
    defer gpa.free(data_seen);
    @memset(data_seen, false);
    var named: usize = 0;
    for (all) |s| {
        if (s.name_order != rows.none) named += 1;
    }
    const name_seen = try gpa.alloc(bool, named);
    defer gpa.free(name_seen);
    @memset(name_seen, false);
    const heap_owned = try gpa.alloc(bool, doc.count(.heap));
    defer gpa.free(heap_owned);
    @memset(heap_owned, false);
    const opaque_owned = try gpa.alloc(bool, doc.count(.@"opaque"));
    defer gpa.free(opaque_owned);
    @memset(opaque_owned, false);
    const heaps_rows = doc.get(.heap);
    var typed_owned: TypedOwned = .{};
    try typed_owned.init(doc);
    defer typed_owned.deinit();
    for (all, 0..) |s, r| {
        if (r == 0 or all[r - 1].tag != s.tag) {
            if ((try seen_tags.getOrPut(gpa, s.tag)).found_existing) return refuse(.section, "tag", r, .block_order);
        }
        if (s.data_order >= all.len or data_seen[s.data_order]) return refuse(.section, "data_order", r, .data_order);
        data_seen[s.data_order] = true;
        if (s.name_order == rows.none) {
            if (s.name.len != 0) return refuse(.section, "name", r, .name_order);
        } else {
            if (s.name_order >= named or name_seen[s.name_order]) return refuse(.section, "name_order", r, .name_order);
            if (s.name.len > std.math.maxInt(u8)) return refuse(.section, "name", r, .name_order);
            name_seen[s.name_order] = true;
        }
        switch (Table.of(s.body_table) orelse return refuse(.section, "body_table", r, .section_body)) {
            .heap => {
                if (s.body >= heap_owned.len or heap_owned[s.body] or heaps_rows[s.body].section != r) return refuse(.section, "body", r, .section_body);
                heap_owned[s.body] = true;
            },
            .@"opaque" => {
                if (s.body >= opaque_owned.len or opaque_owned[s.body]) return refuse(.section, "body", r, .section_body);
                opaque_owned[s.body] = true;
            },
            .file => if (s.body >= doc.innerCount()) return refuse(.section, "body", r, .section_body),
            else => |t| {
                if (!typed.isTyped(s.body_table)) return refuse(.section, "body_table", r, .section_body);
                const flag = owner(&typed_owned, t, s.body) orelse return refuse(.section, "body", r, .section_body);
                if (flag.* or headSection(doc, t, s.body) != r) return refuse(.section, "body", r, .section_body);
                flag.* = true;
            },
        }
    }
    var out: typed.Out = .{};
    defer out.deinit(gpa);
    var overrides: doc_file.Overrides = .empty;
    defer overrides.deinit(gpa);
    for (doc.get(.deviation), 0..) |d, i| {
        const rule = rules.ruleOf(d.rule) orelse continue;
        try overrides.put(gpa, doc_file.overrideKey(rule, d.row), .{ .span = d.bytes, .row = @intCast(i) });
    }
    const tb = typed.Tables.ofDoc(doc, &overrides);
    for (all, 0..) |s, r| {
        if (!typed.isTyped(s.body_table)) continue;
        out.clearRetainingCapacity();
        typed.encode(&tb, s.body_table, s.body, &out) catch |e| switch (e) {
            error.OutOfMemory => return error.OutOfMemory,
            error.Invalid => return refuse(.section, "body", r, .typed_form),
        };
    }
    for (doc.get(.type_map), 0..) |m, r| {
        if (m.form != @backingInt(maps.MapForm.indexed)) continue;
        for (doc.get(.type_map_entry)[m.entries_first..][0..m.entries_count], 0..) |e, i| {
            if (@as(u64, e.type_index) != @as(u64, m.first_position) + i) return refuse(.type_map, "first_position", r, .typed_form);
        }
    }
    for (doc.get(.type), 0..) |t, r| {
        if (t.shape != @backingInt(types.shapeOf(t.code))) return refuse(.type, "shape", r, .typed_form);
        if (t.flags & types.label_flag != 0) return refuse(.type, "flags", r, .typed_form);
        if (!t.has_label and t.label.len != 0) return refuse(.type, "label", r, .typed_form);
    }
    for (heap_owned, 0..) |o, r| if (!o) return refuse(.heap, "section", r, .section_body);
    for (opaque_owned, 0..) |o, r| if (!o) return refuse(.@"opaque", "bytes", r, .section_body);
    return null;
}

const TypedOwned = struct {
    flags: [typed.heads.len][]bool = @splat(&.{}),

    fn init(o: *TypedOwned, doc: *const Doc) error{OutOfMemory}!void {
        inline for (typed.heads, 0..) |t, i| {
            o.flags[i] = try gpa.alloc(bool, doc.count(t));
            @memset(o.flags[i], false);
        }
    }

    fn deinit(o: *TypedOwned) void {
        for (o.flags) |f| gpa.free(f);
    }
};

fn owner(o: *TypedOwned, t: Table, row: u32) ?*bool {
    const i = std.mem.indexOfScalar(Table, &typed.heads, t).?;
    return if (row < o.flags[i].len) &o.flags[i][row] else null;
}

fn headSection(doc: *const Doc, t: Table, row: u32) u32 {
    const block = doc.tables[t.id()] orelse return rows.none;
    const size = rows.rowSize(t);
    return std.mem.readInt(u32, block.bytes[row * size ..][0..4], @import("builtin").cpu.arch.endian());
}

fn deviations(doc: *const Doc) error{OutOfMemory}!?Refusal {
    var seen: std.AutoHashMapUnmanaged(u64, void) = .empty;
    defer seen.deinit(gpa);
    for (doc.get(.deviation), 0..) |d, r| {
        const rule = rules.ruleOf(d.rule) orelse return refuse(.deviation, "rule", r, .deviation_target);
        if (!rules.isDeviation(rule)) return refuse(.deviation, "rule", r, .deviation_target);
        const target = rules.ruleTable(rule) orelse return refuse(.deviation, "rule", r, .deviation_target);
        if (d.table != target.id()) return refuse(.deviation, "table", r, .deviation_target);
        if (d.row >= doc.count(target)) return refuse(.deviation, "row", r, .deviation_target);
        if (rules.deviationLen(rule)) |len| if (d.bytes.len != len) return refuse(.deviation, "bytes", r, .deviation_target);
        if ((try seen.getOrPut(gpa, @as(u64, d.rule) << 32 | d.row)).found_existing) return refuse(.deviation, "rule", r, .deviation_target);
    }
    return null;
}

fn heaps(doc: *const Doc) error{OutOfMemory}!?Refusal {
    const records = doc.get(.record);
    var running: u32 = 0;
    var stack: std.ArrayList(u32) = .empty;
    defer stack.deinit(gpa);
    for (doc.get(.heap), 0..) |h, hr| {
        if (h.records_first != running) return refuse(.heap, "records", hr, .heap_records);
        running += h.records_count;
        if (try recordRun(doc, h.records_first, h.records_count, h.rest, .c4, &stack)) |r| return r;
    }
    for (doc.get(.c_heap), 0..) |h, hr| {
        if (h.records_first != running) return refuse(.c_heap, "records", hr, .heap_records);
        running += h.records_count;
        if (try recordRun(doc, h.records_first, h.records_count, h.rest, .pre90_c, &stack)) |r| return r;
        if (h.values_count != heap.valuesCalledFor(records[h.records_first..][0..h.records_count])) return refuse(.c_heap, "values", hr, .c_heap_values);
    }
    if (running != records.len) return refuse(.heap, "records", doc.count(.heap) -| 1, .heap_records);
    return null;
}

fn recordRun(doc: *const Doc, first: u32, count: u32, tail_span: rows.Span, encoding: heap.Encoding, stack: *std.ArrayList(u32)) error{OutOfMemory}!?Refusal {
    const records = doc.get(.record);
    const items = doc.get(.item);
    const pool_len = doc.poolBytes().len;
    const last = first + count;
    stack.clearRetainingCapacity();
    var pair: ?u32 = null;
    for (first..last) |i| {
        const rec = records[i];
        while (stack.getLastOrNull()) |top| {
            if (records[top].end > i) break;
            _ = stack.pop();
            if (@as(Form, @bitCast(records[top].flags)).unclosed) continue;
            if (pairMisread(pair, @truncate(records[top].id), encoding)) |row| return refuse(.record, "id", row, .record_form);
            pair = if (heap.pairReadsOn(heap.closeLead(records[top]))) top else null;
        }
        if (pairMisread(pair, @truncate(rec.id), encoding)) |row| return refuse(.record, "id", row, .record_form);
        pair = if (heap.pairLead(rec)) |l| (if (heap.pairReadsOn(l)) @as(u32, @intCast(i)) else null) else null;
        const limit = if (stack.getLastOrNull()) |top| records[top].end else last;
        const form: Form = @bitCast(rec.flags);
        if (heap.opens(rec.shape)) {
            if (rec.end <= i or rec.end > limit) return refuse(.record, "end", i, .record_scope);
            if (form.unclosed) {
                if (rec.end != last) return refuse(.record, "end", i, .record_scope);
                if (stack.getLastOrNull()) |top| if (!@as(Form, @bitCast(records[top].flags)).unclosed) return refuse(.record, "flags", i, .record_scope);
            }
            try stack.append(gpa, @intCast(i));
        } else if (rec.end != i + 1) return refuse(.record, "end", i, .record_scope);
        if (recordForm(rec, items, pool_len, encoding)) |field| return refuse(.record, field, i, .record_form);
        if (rec.shape == @backingInt(Shape.list)) {
            for (rec.value..rec.value + rec.extent) |it| {
                if (!itemFits(items[it], form.short_list, encoding)) return refuse(.item, "kind", it, .item_form);
            }
            if (longListReadsOtherwise(rec, items)) return refuse(.record, "extent", i, .record_form);
        }
    }
    while (stack.pop()) |top| {
        if (@as(Form, @bitCast(records[top].flags)).unclosed) continue;
        if (pairMisread(pair, @truncate(records[top].id), encoding)) |row| return refuse(.record, "id", row, .record_form);
        pair = if (heap.pairReadsOn(heap.closeLead(records[top]))) top else null;
    }
    const tail = doc.poolBytes()[tail_span.at..][0..tail_span.len];
    if (tail.len > heap.list_tag_at - heap.pair_len) {
        if (pairMisread(pair, tail[heap.list_tag_at - heap.pair_len], encoding)) |row| return refuse(.record, "id", row, .record_form);
    }
    return null;
}

fn pairMisread(pair: ?u32, next_id_byte: u8, encoding: heap.Encoding) ?u32 {
    const row = pair orelse return null;
    return if (heap.isListTag(next_id_byte, encoding)) row else null;
}

fn longListReadsOtherwise(rec: rows.Record, items: []const rows.Item) bool {
    const form: Form = @bitCast(rec.flags);
    if (form.short_list) return false;
    if (rec.extent == 0) return true;
    const run = items[rec.value..][0..rec.extent];
    if (run[0].kind == @backingInt(ItemKind.number_fa)) return true;
    if (run.len == heap.object_items and run[0].kind == @backingInt(ItemKind.number) and (run[1].kind == @backingInt(ItemKind.oid) or run[1].kind == @backingInt(ItemKind.wide_oid))) return true;
    return false;
}

fn itemFits(item: rows.Item, short: bool, encoding: heap.Encoding) bool {
    return switch (@as(ItemKind, @fromBackingInt(item.kind))) {
        .number => item.value <= std.math.maxInt(u16),
        .number_fa => !short and item.value <= std.math.maxInt(u16),
        .oid => !short and encoding != .pre90_c and item.value < heap.narrow_limit,
        .wide_oid => !short and encoding != .pre90_c,
        _ => false,
    };
}

fn recordForm(rec: rows.Record, items: []const rows.Item, pool_len: usize, encoding: heap.Encoding) ?[]const u8 {
    if (rec.id > heap.max_id) return "id";
    const form: Form = @bitCast(rec.flags);
    const page = heap.pageOf(rec.id);
    const allowed: Form = switch (@as(Shape, @fromBackingInt(rec.shape))) {
        .object => if (encoding == .pre90_c) .{ .bare_oid = true, .void_oid = true, .unclosed = true } else .{ .wide_oid = true, .unclosed = true },
        .list => .{ .short_list = true, .unclosed = true },
        .number => .{ .flag_set = true },
        .bytes => .{ .long_length = true, .opcode = true },
        .reference => if (encoding == .pre90_c) .{ .bare_oid = true, .void_oid = true } else .{ .wide_oid = true },
        .token => .{},
        _ => return "shape",
    };
    if (@as(u8, @bitCast(form)) & ~@as(u8, @bitCast(allowed)) != 0) return "flags";
    if (encoding == .pre90_c and (rec.shape == @backingInt(Shape.object) or rec.shape == @backingInt(Shape.reference))) {
        if (form.bare_oid == form.void_oid) return "flags";
        if (rec.value != 0) return "value";
    }
    switch (@as(Shape, @fromBackingInt(rec.shape))) {
        .object => {
            if (rec.extent > heap.max_class) return "extent";
            if (form.wide_oid and rec.value >= heap.narrow_limit) return "flags";
        },
        .list => {
            if (rec.extent > heap.max_list_items) return "extent";
            if (@as(u64, rec.value) + rec.extent > items.len) return "value";
        },
        .number => {
            if (page > heap.max_number_page) return "id";
            if (rec.extent > heap.max_number_width) return "extent";
            if (form.flag_set) {
                if (rec.extent != 0 or rec.value != heap.flag_set_value) return "flags";
            } else if (rec.extent < heap.max_number_width and rec.value >> @intCast(rec.extent * 8) != 0) return "value";
        },
        .bytes => {
            if (page > heap.max_number_page) return "id";
            if (form.opcode != (page == 0)) return "flags";
            if (@as(u64, rec.value) + rec.extent > pool_len) return "value";
            if (form.long_length and heap.LengthWidth.needed(rec.extent) == .word) return "flags";
        },
        .reference => {
            if (rec.extent != 0) return "extent";
            if (form.wide_oid and rec.value >= heap.narrow_limit) return "flags";
        },
        .token => {
            if (rec.extent != 0) return "extent";
            if (rec.value > std.math.maxInt(u8) or !heap.isTokenLead(@intCast(rec.value)) or rec.value & heap.lead.page_mask != page) return "value";
        },
        _ => return "shape",
    }
    return null;
}
