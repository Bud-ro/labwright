//! DRAFT: Where the rows of a document lie in the file it emits: each row's extent and its fields', and the
//! length of each section body.
const adopt = @import("../section/adopt.zig");
const api = @import("../api.zig");
const doc_file = @import("../doc.zig");
const emit = @import("emit.zig");
const heap = @import("../section/heap.zig");
const lw = @import("../labwright_rsrc.zig");
const parse = @import("parse.zig");
const rules = @import("../rules.zig");
const schema = @import("../schema.zig");
const std = @import("std");
const types = @import("../section/types.zig");
const Doc = doc_file.Doc;
const Table = api.Table;
const FieldType = schema.Description.Field.Type;
const Rule = rules.Rule;
const Error = lw.EmitError;
const gpa = doc_file.gpa;
const plan = emit.plan;
const word = parse.word;
const info_head = parse.info.entries;

const Extents = std.ArrayList(lw.container.Extent);

fn extent(list: *Extents, table: Table, row: u32, at: u64, len: u64) error{OutOfMemory}!void {
    try list.append(gpa, .{ .table = table, .field_index = .none, .row = .of(row), .at = @intCast(at), .len = @intCast(len) });
}

fn fieldExtent(list: *Extents, comptime table: Table, row: u32, comptime field: std.meta.FieldEnum(lw.Row(table)), at: u64, len: u64) error{OutOfMemory}!void {
    try list.append(gpa, .{ .table = table, .field_index = .of(schema.field(table, field)), .row = .of(row), .at = @intCast(at), .len = @intCast(len) });
}

fn fieldRank(field: lw.Optional(u16)) u32 {
    return if (field.value()) |f| @as(u32, f) + 1 else 0;
}

const Depths = [Table.count]u8;

fn deepen(depths: *Depths, owner: usize, f: FieldType, refers: u16) bool {
    const holds = f == .rows or (f == .row and owner < Table.stored_count and refers != Table.section.id());
    if (!holds or refers >= Table.count or refers == owner) return false;
    if (depths[refers] > depths[owner] or depths[owner] >= Table.count) return false;
    depths[refers] = depths[owner] + 1;
    return true;
}

fn ownerDepths() Depths {
    var depths: Depths = @splat(0);
    var changed = true;
    while (changed) {
        changed = false;
        for (0..Table.count) |t| {
            const info = schema.describe(@fromBackingInt(@as(u16, @intCast(t))));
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

fn before(depths: *const Depths, a: lw.container.Extent, b: lw.container.Extent) bool {
    if (a.at != b.at) return a.at < b.at;
    if (a.len != b.len) return a.len > b.len;
    if (a.field_index != b.field_index and (a.field_index == .none or b.field_index == .none)) return fieldRank(a.field_index) < fieldRank(b.field_index);
    if (depths[a.table.id()] != depths[b.table.id()]) return depths[a.table.id()] < depths[b.table.id()];
    if (a.table != b.table) return a.table.id() < b.table.id();
    if (a.row != b.row) return a.row.index() < b.row.index();
    return fieldRank(a.field_index) < fieldRank(b.field_index);
}

pub fn bodyLengths(doc: *const Doc) Error![]u32 {
    var p = try plan(doc, .inflated);
    defer p.deinit();
    const out = try gpa.alloc(u32, p.payloads.len);
    for (out, p.payloads) |*o, pl| o.* = @intCast(pl.len);
    return out;
}

pub fn extents(doc: *const Doc) Error![]lw.container.Extent {
    var p = try plan(doc, .inflated);
    defer p.deinit();
    var list: Extents = .empty;
    errdefer list.deinit(gpa);
    const sections = doc.held(.section);
    var dev_rows: [rules.rule_count]?u32 = @splat(null);
    const gaps = try gpa.alloc(?u32, sections.len);
    defer gpa.free(gaps);
    @memset(gaps, null);
    const word8 = try gpa.alloc(?u32, sections.len);
    defer gpa.free(word8);
    @memset(word8, null);
    const word16 = try gpa.alloc(?u32, sections.len);
    defer gpa.free(word16);
    @memset(word16, null);
    const heap_length = try gpa.alloc(?u32, doc.heldCount(.heap));
    defer gpa.free(heap_length);
    @memset(heap_length, null);
    for (doc.held(.deviation), 0..) |dev, i| {
        const at: u32 = @intCast(i);
        const row = dev.row.index();
        switch (dev.rule) {
            .section_gap => gaps[row] = at,
            .descriptor_word8 => word8[row] = at,
            .descriptor_word16 => word16[row] = at,
            .heap_length => heap_length[row] = at,
            .header_copy, .reserved_words, .data_size, .data_lead, .trailing_bytes => dev_rows[@backingInt(dev.rule)] = at,
            else => {},
        }
    }
    try extent(&list, .file, 0, 0, p.total);
    try fieldExtent(&list, .file, 0, .format, parse.header.format, @sizeOf(u16));
    try fieldExtent(&list, .file, 0, .kind, parse.header.kind, word);
    try fieldExtent(&list, .file, 0, .creator, parse.header.creator, word);
    if (dev_rows[@backingInt(Rule.data_size)]) |row| try extent(&list, .deviation, row, parse.header.data_size, word);
    var pos: u64 = parse.data_offset;
    if (p.devs.file[@backingInt(Rule.data_lead)]) |lead| {
        try extent(&list, .deviation, dev_rows[@backingInt(Rule.data_lead)].?, pos, lead.len);
        pos += lead.len;
    }
    const sec_at = try gpa.alloc(u64, sections.len);
    defer gpa.free(sec_at);
    const tb = types.RowSource.ofDoc(doc, &p.devs.overrides);
    var scopes: std.ArrayList(u32) = .empty;
    defer scopes.deinit(gpa);
    for (p.data_order) |r| {
        const s = sections[r];
        const len = p.payloads[r].len;
        sec_at[r] = pos;
        try extent(&list, .section, @intCast(r), pos, word + len);
        const body = pos + word;
        const row = s.body.index();
        switch (s.body_table) {
            .heap => try heapExtents(doc, row, body, heap_length[row], &list, &scopes),
            .@"opaque" => {
                try extent(&list, .@"opaque", row, body, len);
                if (len != 0) try fieldExtent(&list, .@"opaque", row, .bytes, body, len);
            },
            .file => {},
            else => if (adopt.isAdopted(s.body_table)) {
                var out: adopt.BodyWriter = .{ .marks = &list, .base = @intCast(body) };
                defer out.deinit(gpa);
                adopt.encode(&tb, s.body_table, row, &out) catch |e| switch (e) {
                    error.OutOfMemory => return error.OutOfMemory,
                    error.Invalid => return error.Damaged,
                };
            },
        }
        pos = body + len;
        if (p.devs.gap[r]) |gap| {
            try extent(&list, .deviation, gaps[r].?, pos, gap.len);
            pos += gap.len;
        } else pos += parse.padLen(@intCast(pos));
    }
    const info = pos;
    if (dev_rows[@backingInt(Rule.header_copy)]) |row| try extent(&list, .deviation, row, info, parse.header_len);
    if (dev_rows[@backingInt(Rule.reserved_words)]) |row| try extent(&list, .deviation, row, info + parse.info.reserved, rules.reserved_len);
    const descriptors_at: u64 = info + info_head + @as(u64, p.blocks) * parse.block_entry.size;
    const names_at = descriptors_at + sections.len * parse.descriptor.size;
    var block: u64 = 0;
    for (sections, 0..) |s, i| {
        if (i != 0 and sections[i - 1].tag != s.tag) block += 1;
        const d = descriptors_at + i * parse.descriptor.size;
        try fieldExtent(&list, .section, @intCast(i), .tag, info + info_head + block * parse.block_entry.size + parse.block_entry.tag, word);
        try fieldExtent(&list, .section, @intCast(i), .id, d + parse.descriptor.id, word);
        if (s.name.len != 0) try fieldExtent(&list, .section, @intCast(i), .name, names_at + p.name_offsets[i] + 1, s.name.len);
        if (word8[i]) |row| try extent(&list, .deviation, row, d + parse.descriptor.word8, word);
        if (word16[i]) |row| try extent(&list, .deviation, row, d + parse.descriptor.word16, word);
    }
    if (p.devs.file[@backingInt(Rule.trailing_bytes)]) |t| try extent(&list, .deviation, dev_rows[@backingInt(Rule.trailing_bytes)].?, info + p.info_size, t.len);
    const depths = ownerDepths();
    std.mem.sort(lw.container.Extent, list.items, &depths, before);
    return list.toOwnedSlice(gpa);
}

fn heapExtents(doc: *const Doc, row: u32, body: u64, length_dev: ?u32, list: *Extents, scopes: *std.ArrayList(u32)) error{OutOfMemory}!void {
    const h = doc.held(.heap)[row];
    const records = h.records.of(doc.held(.record));
    const items = doc.held(.item);
    const len = heap.bodyLen(records, items, h.rest.len);
    try extent(list, .heap, row, body, len);
    if (h.rest.len != 0) try fieldExtent(list, .heap, row, .rest, body + len - h.rest.len, h.rest.len);
    if (length_dev) |dev| try extent(list, .deviation, dev, body, heap.length_word);
    try heap.recordExtents(list, records, h.records.first.index(), items, body + heap.length_word, scopes);
}
