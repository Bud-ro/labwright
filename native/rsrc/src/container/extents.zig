//! DRAFT: Where the rows of a document lie in the file it emits: each row's extent and its fields', and the
//! length of each section body.
const adopt = @import("../section/adopt.zig");
const emit = @import("emit.zig");
const fields = @import("../fields.zig");
const heap = @import("../section/heap.zig");
const lw = @import("../labwright_rsrc.zig");
const parse = @import("parse.zig");
const rules = @import("../rules.zig");
const schema = @import("../schema.zig");
const std = @import("std");
const types = @import("../section/types.zig");
const Doc = lw.Doc;
const Table = lw.Table;
const FieldType = schema.Description.Field.Type;
const Rule = lw.Stored.Deviation.Rule;
const Error = lw.Doc.EmitError;
const Marks = types.Marks;
const plan = emit.plan;
const word = parse.word;
const info_head = parse.info.entries;

fn fieldRank(field: fields.Optional(u16)) u32 {
    return if (field.unwrap()) |f| @as(u32, f) + 1 else 0;
}

const Depths = std.EnumArray(Table, u8);

fn deepen(depths: *Depths, owner: Table, f: FieldType, refers: ?Table) bool {
    const r = refers orelse return false;
    const holds = f == .rows or (f == .row and schema.describe(owner).stored and r != .section);
    if (!holds or r == owner) return false;
    if (depths.get(r) > depths.get(owner) or depths.get(owner) >= std.enums.values(Table).len) return false;
    depths.set(r, depths.get(owner) + 1);
    return true;
}

fn ownerDepths() Depths {
    var depths: Depths = .initFill(0);
    var changed = true;
    while (changed) {
        changed = false;
        for (std.enums.values(Table)) |t| {
            const info = schema.describe(t);
            for (info.fields) |f| {
                if (deepen(&depths, t, f.type, f.refers)) changed = true;
                for (f.cases) |k| if (deepen(&depths, t, k.type, k.refers)) {
                    changed = true;
                };
            }
        }
    }
    return depths;
}

fn before(depths: *const Depths, a: lw.Derived.Extent, b: lw.Derived.Extent) bool {
    if (a.at != b.at) return a.at < b.at;
    if (a.len != b.len) return a.len > b.len;
    if (a.field_index != b.field_index and (a.field_index == .none or b.field_index == .none)) return fieldRank(a.field_index) < fieldRank(b.field_index);
    if (depths.get(a.table) != depths.get(b.table)) return depths.get(a.table) < depths.get(b.table);
    if (a.table != b.table) return @backingInt(a.table) < @backingInt(b.table);
    if (a.row != b.row) return a.row.index() < b.row.index();
    return fieldRank(a.field_index) < fieldRank(b.field_index);
}

pub fn bodyLengths(doc: *const Doc) Error![]u32 {
    const gpa = doc.gpa;
    var p = try plan(doc, .inflated);
    defer p.deinit();
    const out = try gpa.alloc(u32, p.payloads.len);
    for (out, p.payloads) |*o, pl| o.* = @intCast(pl.len);
    return out;
}

pub fn extents(doc: *const Doc) Error![]lw.Derived.Extent {
    const gpa = doc.gpa;
    var p = try plan(doc, .inflated);
    defer p.deinit();
    var list: std.ArrayList(lw.Derived.Extent) = .empty;
    errdefer list.deinit(gpa);
    const m: Marks = .{ .gpa = gpa, .list = &list };
    const sections = doc.stored.sections;
    const devs = &p.devs;
    try m.row(.file, 0, 0, p.total);
    try m.field(.file, 0, .format, parse.header.format, @sizeOf(u16));
    try m.field(.file, 0, .kind, parse.header.kind, word);
    try m.field(.file, 0, .creator, parse.header.creator, word);
    if (devs.file[@backingInt(Rule.data_size)]) |row| try m.row(.deviation, row, parse.header.data_size, word);
    var pos: u64 = parse.data_offset;
    if (devs.file[@backingInt(Rule.data_lead)]) |row| {
        const lead = emit.deviationBytes(doc, row).?;
        try m.row(.deviation, row, pos, lead.len);
        pos += lead.len;
    }
    const tb = types.RowSource.ofDoc(doc, &devs.overrides);
    var scopes: std.ArrayList(u32) = .empty;
    defer scopes.deinit(gpa);
    for (p.data_order) |r| {
        const s = sections[r];
        const len = p.payloads[r].len;
        try m.row(.section, @intCast(r), pos, word + len);
        const body = pos + word;
        const row = s.body.index();
        switch (s.body_table) {
            .heap => try addHeap(doc, row, m.from(body), devs.heap_length[row], &scopes),
            .@"opaque" => {
                try m.row(.@"opaque", row, body, len);
                if (len != 0) try m.field(.@"opaque", row, .bytes, body, len);
            },
            .file => {},
            else => if (adopt.isAdopted(s.body_table)) {
                var out: types.BodyWriter = .{ .gpa = gpa, .marks = m.from(body) };
                defer out.deinit();
                adopt.encode(&tb, s.body_table, row, &out) catch |e| switch (e) {
                    error.OutOfMemory => return error.OutOfMemory,
                    error.Invalid => return error.Damaged,
                };
            },
        }
        pos = body + len;
        if (devs.gap[r]) |row_gap| {
            const gap = emit.deviationBytes(doc, row_gap).?;
            try m.row(.deviation, row_gap, pos, gap.len);
            pos += gap.len;
        } else pos += parse.padLen(@intCast(pos));
    }
    const info = m.from(pos);
    if (devs.file[@backingInt(Rule.header_copy)]) |row| try info.row(.deviation, row, 0, parse.header_len);
    if (devs.file[@backingInt(Rule.reserved_words)]) |row| try info.row(.deviation, row, parse.info.reserved, rules.reserved_len);
    const descriptors_at: u64 = info_head + @as(u64, p.blocks) * parse.block_entry.size;
    const names_at = descriptors_at + sections.len * parse.descriptor.size;
    var block: u64 = 0;
    for (sections, 0..) |s, i| {
        if (i != 0 and sections[i - 1].tag != s.tag) block += 1;
        const d = descriptors_at + i * parse.descriptor.size;
        try info.field(.section, @intCast(i), .tag, info_head + block * parse.block_entry.size + parse.block_entry.tag, word);
        try info.field(.section, @intCast(i), .id, d + parse.descriptor.id, word);
        if (s.name.len != 0) try info.field(.section, @intCast(i), .name, names_at + p.name_offsets[i] + 1, s.name.len);
        if (devs.word8[i]) |row| try info.row(.deviation, row, d + parse.descriptor.word8, word);
        if (devs.word16[i]) |row| try info.row(.deviation, row, d + parse.descriptor.word16, word);
    }
    if (devs.file[@backingInt(Rule.trailing_bytes)]) |row| try info.row(.deviation, row, p.info_size, emit.deviationBytes(doc, row).?.len);
    const depths = ownerDepths();
    std.mem.sort(lw.Derived.Extent, list.items, &depths, before);
    return list.toOwnedSlice(gpa);
}

fn addHeap(doc: *const Doc, row: u32, m: Marks, length_dev: ?u32, scopes: *std.ArrayList(u32)) error{OutOfMemory}!void {
    const h = doc.stored.heaps[row];
    const records = h.records.slice(doc.stored.records);
    const items = doc.stored.items;
    const len = heap.bodyLen(records, items, h.rest.len);
    try m.row(.heap, row, 0, len);
    if (h.rest.len != 0) try m.field(.heap, row, .rest, len - h.rest.len, h.rest.len);
    if (length_dev) |dev| try m.row(.deviation, dev, 0, heap.length_word);
    try heap.recordExtents(m.from(heap.length_word), records, h.records.first.index(), items, scopes);
}
