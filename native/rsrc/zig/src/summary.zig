const std = @import("std");
const rows = @import("rows.zig");
const doc_file = @import("doc.zig");
const graph = @import("graph.zig");
const Doc = doc_file.Doc;
const Ctx = graph.Ctx;
const Span = rows.Span;
const Table = rows.Table;
const gpa = doc_file.gpa;
const none = rows.none;

const tags = struct {
    const title = rows.fourcc("TITL");
    const libraries = rows.fourcc("LIBN");
    const vers = rows.fourcc("vers");
};

const saving_version_id = 4;

pub const version = struct {
    pub const major_shift = 24;
    pub const minor_shift = 20;
    pub const patch_shift = 16;
    pub const byte_mask = 0xff;
    pub const nibble_mask = 0xf;
    pub const bcd_base = 16;
    pub const decimal_base = 10;
};

fn textBlockOf(doc: *const Doc, tag: u32) ?rows.TextBlock {
    for (doc.get(.section)) |s| {
        if (s.tag != tag) continue;
        if (s.body_table != Table.text_block.id()) return null;
        return doc.get(.text_block)[s.body];
    }
    return null;
}

fn mainRoot(c: *const Ctx, kind: graph.HeapKind) u32 {
    var best: u32 = none;
    var best_count: u32 = 0;
    for (c.ranges) |r| {
        if (r.kind != @backingInt(kind) or r.first == r.end) continue;
        var count: u32 = 0;
        for (c.objects[r.first..r.end]) |o| count += o.has_bounds;
        if (count > best_count) {
            best = r.first;
            best_count = count;
        }
    }
    return best;
}

pub fn build(c: *const Ctx, texts: *std.ArrayList(rows.Text)) error{OutOfMemory}!rows.Summary {
    const doc = c.doc;
    var out: rows.Summary = .{ .name = .empty, .title = .empty, .version = none, .major = 0, .minor = 0, .patch = 0, .libraries_first = 0, .libraries_count = 0, .diagram = mainRoot(c, .diagram), .panel = mainRoot(c, .panel) };
    const sections = doc.get(.section);
    for (sections) |s| {
        if (s.name_order == 0) out.name = s.name;
        if (s.tag == tags.vers and s.id == saving_version_id and s.body_table == Table.version.id() and out.version == none) out.version = s.body;
    }
    if (out.version != none) {
        const word = doc.get(.version)[out.version].version;
        const bcd = word >> version.major_shift & version.byte_mask;
        out.major = @intCast(bcd / version.bcd_base * version.decimal_base + bcd % version.bcd_base);
        out.minor = @intCast(word >> version.minor_shift & version.nibble_mask);
        out.patch = @intCast(word >> version.patch_shift & version.nibble_mask);
    }
    const stored = doc.get(.text);
    if (textBlockOf(doc, tags.title)) |t| {
        out.title = if (t.text.len != 0) t.text else if (t.texts_count != 0) stored[t.texts_first].text else Span.empty;
    }
    out.libraries_first = @intCast(texts.items.len);
    if (textBlockOf(doc, tags.libraries)) |t| {
        if (t.text.len != 0) try texts.append(gpa, .{ .text = t.text });
        try texts.appendSlice(gpa, stored[t.texts_first..][0..t.texts_count]);
    }
    out.libraries_count = @as(u32, @intCast(texts.items.len)) - out.libraries_first;
    return out;
}

fn undecoded(doc: *const Doc, table: u16, row: u32, depth: u32) u64 {
    const info = rows.lw_describe(table) orelse return 0;
    if (table == Table.file.id() or depth > Table.count) return 0;
    if (row >= doc.count(Table.of(table) orelse return 0)) return 0;
    const block = doc.tables[table] orelse return 0;
    const at = block.bytes[@as(usize, row) * info.row_size ..];
    var sum: u64 = 0;
    for (info.fields[0..info.field_count]) |f| {
        const word = at[f.offset..];
        const endian = @import("builtin").cpu.arch.endian();
        switch (@as(rows.FieldType, @fromBackingInt(f.type))) {
            .undecoded => sum += std.mem.readInt(u32, word[4..8], endian),
            .rows => {
                const first = std.mem.readInt(u32, word[0..4], endian);
                const count = std.mem.readInt(u32, word[4..8], endian);
                for (0..count) |k| sum += undecoded(doc, f.refers, first + @as(u32, @intCast(k)), depth + 1);
            },
            else => {},
        }
    }
    return sum;
}

pub fn coverage(doc: *const Doc, extents: []const rows.Extent, comptime innerUndecoded: fn (*const Doc, u32) u64) error{OutOfMemory}![]rows.Coverage {
    const sections = doc.get(.section);
    const out = try gpa.alloc(rows.Coverage, sections.len);
    for (out, 0..) |*o, r| o.* = .{ .section = @intCast(r), .bytes = 0, .undecoded = 0 };
    for (extents) |e| {
        if (e.table != Table.section.id() or e.field != rows.no_field or e.row >= sections.len) continue;
        out[e.row].bytes = e.len - @min(e.len, @sizeOf(u32));
    }
    for (sections, out, 0..) |s, *o, r| {
        if (s.body_table == Table.file.id()) {
            o.undecoded = @intCast(@min(innerUndecoded(doc, @intCast(r)), o.bytes));
            continue;
        }
        o.undecoded = @intCast(@min(undecoded(doc, s.body_table, s.body, 0), o.bytes));
    }
    return out;
}
