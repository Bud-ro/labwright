//! DRAFT: An edit in progress: makes a new document from a base by replacing whole stored tables. `commit`
//! checks the new tables against every rule the stored tables must satisfy, and refuses the first one broken.
//! The edit API is not stable and is expected to change in later work.

const adopt = @import("section/adopt.zig");
const build_order = @import("derive/build_order.zig");
const declarations = @import("declarations.zig");
const fields = @import("fields.zig");
const heap = @import("section/heap.zig");
const lw = @import("labwright_rsrc.zig");
const rules = @import("rules.zig");
const schema = @import("schema.zig");
const std = @import("std");
const types = @import("section/types.zig");
const Doc = lw.Doc;
const Edit = @This();
const Table = lw.Table;
const BytesSpan = lw.Span(.bytes);
const Reserved = fields.Reserved;
const Rule = lw.Stored.Deviation.Rule;
const RecordFlags = lw.Stored.Record.Flags;

gpa: std.mem.Allocator,
base: *const Doc,
stored: lw.Stored = .{},
replaced: std.EnumSet(Field) = .empty,
pool: ?std.ArrayList(u8) = null,

/// DRAFT: A stored table, named as its field of `lw.Stored`.
pub const Field = std.meta.FieldEnum(lw.Stored);

/// DRAFT: Why `commit` fails: `error.OutOfMemory`; `error.Refused` when the new tables break a rule;
/// `error.TooLarge` when a derived table or the pool would pass 4 GiB; or `error.Damaged` when the new
/// tables keep every rule but building a derived table finds they do not describe a file.
pub const CommitError = error{ OutOfMemory, Refused, TooLarge, Damaged };

/// DRAFT: Why `commit` refused: the first rule it found broken, and where.
pub const Refusal = extern struct {
    table: Table,
    /// DRAFT: the field that breaks it: its index among the fields of the table's row, counted as
    /// `lw.Derived.Extent.field_index` counts
    field_index: u16,
    row: u32,
    rule: lw.Stored.Deviation.Rule,
    reserved: Reserved(u16),
};

/// DRAFT: Starts an edit that makes a new document from `base`, allocating with `gpa`. `base` must stay
/// valid until the edit ends with `deinit`.
pub fn begin(gpa: std.mem.Allocator, base: *const Doc) Edit {
    return .{ .gpa = gpa, .base = base };
}

test begin {
    const base = try Doc.parse(std.testing.allocator, @embedFile("minimal.syntheticvi"));
    defer base.deinit();
    var edit = begin(std.testing.allocator, base);
    defer edit.deinit();
    var copy = base.stored.sections[0..2].*;
    copy[0].id = 7;
    try edit.replace(.sections, &copy);
    const doc = try edit.commit(null);
    defer doc.deinit();
    try std.testing.expectEqual(7, doc.stored.sections[0].id);
}

/// DRAFT: Ends the edit and frees what it holds. It may follow `commit`, and a second call does nothing.
pub fn deinit(e: *Edit) void {
    const gpa = e.gpa;
    inline for (@typeInfo(lw.Stored).@"struct".field_names) |name| {
        gpa.free(@field(e.stored, name));
        @field(e.stored, name) = &.{};
    }
    if (e.pool) |*p| p.deinit(gpa);
    e.pool = null;
}

/// DRAFT: Adds `data` to the pool of the new document and gives the span where it lies. The new pool
/// begins with the stored pool of the base, so the spans of the base's stored rows stay valid.
/// `error.TooLarge` when the pool would pass 4 GiB. A failed call leaves the edit as it was.
pub fn bytes(e: *Edit, data: []const u8) error{ OutOfMemory, TooLarge }!BytesSpan {
    const gpa = e.gpa;
    if (e.pool == null) {
        var list: std.ArrayList(u8) = .empty;
        try list.appendSlice(gpa, e.base.storedPool());
        e.pool = list;
    }
    const pool = &e.pool.?;
    const at = pool.items.len;
    if (at + data.len > std.math.maxInt(u32)) return error.TooLarge;
    try pool.appendSlice(gpa, data);
    return .{ .at = @intCast(at), .len = @intCast(data.len) };
}

/// DRAFT: Replaces the stored table `field` with a copy of `rows`. A later call for the same table
/// replaces the rows again. `error.TooLarge` when the rows pass 4 GiB. A failed call leaves the edit as
/// it was.
pub fn replace(e: *Edit, comptime field: Field, rows: []align(1) const std.meta.Elem(@FieldType(lw.Stored, @tagName(field)))) error{ OutOfMemory, TooLarge }!void {
    if (std.mem.sliceAsBytes(rows).len > std.math.maxInt(u32)) return error.TooLarge;
    const copy = try e.gpa.alloc(@TypeOf(rows[0]), rows.len);
    @memcpy(copy, rows);
    e.gpa.free(@field(e.stored, @tagName(field)));
    @field(e.stored, @tagName(field)) = copy;
    e.replaced.insert(field);
}

/// DRAFT: Checks the new tables against every rule the stored tables must satisfy and, when they hold,
/// gives the new document, whose derived tables, and those of its inner documents, are built from its
/// stored tables. When a rule is broken it fails with `error.Refused` and writes the first one to
/// `refusal`, if given. The new document shares nothing with the base: it holds its own copy of every
/// stored table not replaced, of the stored pool and of the inner documents, and belongs to the
/// caller, who frees it with `Doc.deinit`. Whether it succeeds or not, the edit gives up the rows and
/// bytes it was given: after it, only `deinit` remains to call.
pub fn commit(e: *Edit, refusal: ?*Refusal) CommitError!*Doc {
    const doc = try e.make();
    errdefer doc.deinit();
    if (try validate(doc)) |r| {
        if (refusal) |dst| dst.* = r;
        return error.Refused;
    }
    try build_order.all(doc, {});
    return doc;
}

fn make(e: *Edit) error{OutOfMemory}!*Doc {
    const gpa = e.gpa;
    const base = e.base;
    const doc = try gpa.create(Doc);
    doc.* = .{ .gpa = gpa };
    errdefer doc.deinit();
    inline for (@typeInfo(lw.Stored).@"struct".field_names) |name| {
        if (e.replaced.contains(@field(Field, name))) {
            @field(doc.stored, name) = @field(e.stored, name);
            @field(e.stored, name) = &.{};
        } else {
            @field(doc.stored, name) = try gpa.dupe(std.meta.Elem(@FieldType(lw.Stored, name)), @field(base.stored, name));
        }
    }
    if (!e.replaced.contains(.sections)) doc.derived.faults = try gpa.dupe(lw.Derived.Fault, base.derived.faults);
    if (e.pool) |list| {
        doc.pool_bytes = list;
        e.pool = null;
    } else {
        doc.pool_bytes = .fromOwnedSlice(try gpa.dupe(u8, base.storedPool()));
    }
    doc.stored_pool_len = @intCast(doc.pool_bytes.items.len);
    doc.inners = try copyInners(gpa, base);
    return doc;
}

fn copyDoc(gpa: std.mem.Allocator, src: *const Doc) error{OutOfMemory}!*Doc {
    const doc = try gpa.create(Doc);
    doc.* = .{ .gpa = gpa };
    errdefer doc.deinit();
    inline for (@typeInfo(lw.Stored).@"struct".field_names) |name| {
        @field(doc.stored, name) = try gpa.dupe(std.meta.Elem(@FieldType(lw.Stored, name)), @field(src.stored, name));
    }
    doc.derived.faults = try gpa.dupe(lw.Derived.Fault, src.derived.faults);
    doc.pool_bytes = .fromOwnedSlice(try gpa.dupe(u8, src.storedPool()));
    doc.stored_pool_len = @intCast(doc.pool_bytes.items.len);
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

fn refuse(comptime t: Table, comptime field: std.meta.FieldEnum(declarations.of(t).row), row: usize, rule: Rule) Refusal {
    return .{ .table = t, .field_index = schema.field(declarations.of(t).row, field), .row = @intCast(row), .rule = rule, .reserved = .zero };
}

fn read(T: type, row: []const u8, at: usize) T {
    return std.mem.readInt(T, row[at..][0..@sizeOf(T)], @import("builtin").cpu.arch.endian());
}

fn count(doc: *const Doc, t: Table) usize {
    return doc.rowBytes(t).len / schema.describe(t).row_size;
}

fn generic(doc: *const Doc) ?Refusal {
    const pool_len: u64 = doc.storedPool().len;
    for (std.enums.values(Table)) |t| {
        const info = schema.describe(t);
        if (!info.stored) continue;
        const size = info.row_size;
        const all = doc.rowBytes(t);
        for (0..all.len / size) |r| {
            const row = all[r * size ..][0..size];
            for (info.fields, 0..) |f, fi| {
                const bad: ?Rule = switch (f.type) {
                    .row => blk: {
                        const v = read(u32, row, f.offset);
                        const refers = f.refers orelse break :blk null;
                        break :blk if (v != schema.none and v >= count(doc, refers)) .row_range else null;
                    },
                    .rows => blk: {
                        const first: u64 = read(u32, row, f.offset);
                        const n: u64 = read(u32, row, f.offset + 4);
                        break :blk if (first + n > count(doc, f.refers.?)) .row_range else null;
                    },
                    .span, .undecoded, .classed, .text => blk: {
                        const at: u64 = read(u32, row, f.offset);
                        const len: u64 = read(u32, row, f.offset + 4);
                        break :blk if (at + len > pool_len) .span_range else null;
                    },
                    .table, .table_id => if (std.enums.fromInt(Table, read(u16, row, f.offset)) == null) .table_code else null,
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
    inline for (@typeInfo(lw.Stored).@"struct".field_names) |table| {
        const rows = @field(doc.stored, table);
        const R = std.meta.Elem(@TypeOf(rows));
        const t: Table = R.meta.table;
        const all = std.mem.sliceAsBytes(rows);
        inline for (@typeInfo(R).@"struct".field_names) |name| {
            const E = @FieldType(R, name);
            if (comptime E != Table and @typeInfo(E) == .@"enum" and @typeInfo(E).@"enum".mode == .exhaustive) {
                const Int = @typeInfo(E).@"enum".tag_type;
                for (0..rows.len) |r| {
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
    if (doc.stored.file.len != 1) return .{ .table = .file, .field_index = 0, .row = 0, .rule = .file_row, .reserved = .zero };
    if (try deviations(doc)) |r| return r;
    if (try sections(doc)) |r| return r;
    if (try heaps(doc)) |r| return r;
    return null;
}

fn sections(doc: *const Doc) error{OutOfMemory}!?Refusal {
    const gpa = doc.gpa;
    const all = doc.stored.sections;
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
    const heap_owned = try gpa.alloc(bool, doc.stored.heaps.len);
    defer gpa.free(heap_owned);
    @memset(heap_owned, false);
    const opaque_owned = try gpa.alloc(bool, doc.stored.opaques.len);
    defer gpa.free(opaque_owned);
    @memset(opaque_owned, false);
    const heaps_rows = doc.stored.heaps;
    var typed_owned: TypedOwned = .{};
    try typed_owned.init(doc);
    defer typed_owned.deinit(gpa);
    for (all, 0..) |s, r| {
        if (r == 0 or all[r - 1].tag != s.tag) {
            if ((try seen_tags.getOrPut(gpa, s.tag)).found_existing) return refuse(.section, .tag, r, .block_order);
        }
        if (s.data_order >= all.len or data_seen[s.data_order]) return refuse(.section, .data_order, r, .data_order);
        data_seen[s.data_order] = true;
        if (s.name_order.unwrap()) |order| {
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
            .file => if (body >= doc.inners.len) return refuse(.section, .body, r, .section_body),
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
    for (doc.stored.deviations, 0..) |d, i| {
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
    for (doc.stored.type_maps, 0..) |m, r| {
        if (m.form != .indexed) continue;
        for (m.entries.slice(doc.stored.type_map_entries), 0..) |e, i| {
            if (@as(u64, e.type_index) != @as(u64, @backingInt(m.first_position)) + i) return refuse(.type_map, .first_position, r, .typed_form);
        }
    }
    for (doc.stored.types, 0..) |t, r| {
        if (t.shape != types.shapeOf(types.codeOf(t.code))) return refuse(.type, .shape, r, .typed_form);
        if (t.flags & types.label_flag != 0) return refuse(.type, .flags, r, .typed_form);
        if (!t.has_label and t.label.len != 0) return refuse(.type, .label, r, .typed_form);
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
            o.flags[i] = try gpa.alloc(bool, count(doc, t));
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
        if (@offsetOf(declarations.of(t).row, "section") != 0 or @sizeOf(@FieldType(declarations.of(t).row, "section")) != @sizeOf(u32)) @compileError(@tagName(t) ++ " does not hold its section in its first word, where headSection reads it");
    }
}

fn headSection(doc: *const Doc, t: Table, row: u32) u32 {
    return read(u32, doc.rowBytes(t)[row * schema.describe(t).row_size ..], 0);
}

fn deviations(doc: *const Doc) error{OutOfMemory}!?Refusal {
    const gpa = doc.gpa;
    var seen: std.AutoHashMapUnmanaged(u64, void) = .empty;
    defer seen.deinit(gpa);
    for (doc.stored.deviations, 0..) |d, r| {
        const rule = d.rule;
        if (!rules.isDeviation(rule)) return refuse(.deviation, .rule, r, .deviation_target);
        const target = rules.table(rule) orelse return refuse(.deviation, .rule, r, .deviation_target);
        if (d.table != target) return refuse(.deviation, .table, r, .deviation_target);
        if (d.row.index() >= count(doc, target)) return refuse(.deviation, .row, r, .deviation_target);
        if (rules.deviationLen(rule)) |len| if (d.bytes.len != len) return refuse(.deviation, .bytes, r, .deviation_target);
        if ((try seen.getOrPut(gpa, rules.overrideKey(rule, d.row.index()))).found_existing) return refuse(.deviation, .rule, r, .deviation_target);
    }
    return null;
}

fn heaps(doc: *const Doc) error{OutOfMemory}!?Refusal {
    const gpa = doc.gpa;
    const records = doc.stored.records;
    var running: u32 = 0;
    var stack: std.ArrayList(u32) = .empty;
    defer stack.deinit(gpa);
    for (doc.stored.heaps, 0..) |h, hr| {
        if (!h.records.first.is(running)) return refuse(.heap, .records, hr, .heap_records);
        running += h.records.count;
        if (try recordRun(doc, h.records, h.rest, .c4, &stack)) |r| return r;
    }
    for (doc.stored.c_heaps, 0..) |h, hr| {
        if (!h.records.first.is(running)) return refuse(.c_heap, .records, hr, .heap_records);
        running += h.records.count;
        if (try recordRun(doc, h.records, h.rest, .pre90_c, &stack)) |r| return r;
        if (h.values.count != heap.valuesCalledFor(h.records.slice(records))) return refuse(.c_heap, .values, hr, .c_heap_values);
    }
    if (running != records.len) return refuse(.heap, .records, doc.stored.heaps.len -| 1, .heap_records);
    return null;
}

fn recordRun(doc: *const Doc, run: lw.Run(lw.Stored.Record), tail_span: lw.Span(.undecoded), encoding: heap.Encoding, stack: *std.ArrayList(u32)) error{OutOfMemory}!?Refusal {
    const gpa = doc.gpa;
    const records = doc.stored.records;
    const items = doc.stored.items;
    const pool_len = doc.storedPool().len;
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
    const tail = doc.storedPool()[tail_span.at..][0..tail_span.len];
    if (tail.len > heap.list_tag_at - heap.pair_len) {
        if (pairMisread(pair, tail[heap.list_tag_at - heap.pair_len], encoding)) |row| return refuse(.record, .id, row, .record_form);
    }
    return null;
}

fn pairMisread(pair: ?u32, next_id_byte: u8, encoding: heap.Encoding) ?u32 {
    const row = pair orelse return null;
    return if (heap.isListTag(next_id_byte, encoding)) row else null;
}

fn longListReadsOtherwise(rec: lw.Stored.Record, items: []const lw.Stored.Item) bool {
    const flags = rec.flags;
    if (flags.short_list) return false;
    if (rec.extent == 0) return true;
    const run = items[rec.value..][0..rec.extent];
    if (run[0].kind == .number_fa) return true;
    if (run.len == heap.object_items and run[0].kind == .number and (run[1].kind == .oid or run[1].kind == .wide_oid)) return true;
    return false;
}

fn itemFits(item: lw.Stored.Item, short: bool, encoding: heap.Encoding) bool {
    return switch (item.kind) {
        .number => item.value <= std.math.maxInt(u16),
        .number_fa => !short and item.value <= std.math.maxInt(u16),
        .oid => !short and encoding != .pre90_c and item.value < heap.narrow_limit,
        .wide_oid => !short and encoding != .pre90_c,
    };
}

fn recordForm(rec: lw.Stored.Record, items: []const lw.Stored.Item, pool_len: usize, encoding: heap.Encoding) ?std.meta.FieldEnum(lw.Stored.Record) {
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
