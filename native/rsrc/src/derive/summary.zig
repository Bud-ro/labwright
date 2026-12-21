//! Builds the one row of `summary`, the file at a glance, from its sections and objects. Also finds the
//! type of the connector pane.

const std = @import("std");
const api = @import("../api.zig");
const doc_file = @import("../doc.zig");
const adopt = @import("../section/adopt.zig");
const Doc = doc_file.Doc;
const Tag = api.Key(.tag, api.Fourcc);
const TypeRow = api.Optional(api.Ref(.type));
const gpa = doc_file.gpa;

const tags = struct {
    const conp: Tag = .of("CONP");
    const title: Tag = .of("TITL");
    const libraries: Tag = .of("LIBN");
};

const saving_version_id = 4;

fn firstSection(doc: *const Doc, tag: Tag) ?api.Section {
    for (doc.get(.section)) |s| {
        if (s.tag == tag) return s;
    }
    return null;
}

fn topType(doc: *const Doc, pool: api.TypePool, position: u32) TypeRow {
    if (position >= pool.top_types.count) return .none;
    const index = doc.get(.word)[pool.top_types.first.index() + position].value;
    return if (index < pool.types.count) .of(pool.types.first.index() + index) else .none;
}

fn typeRef(doc: *const Doc, tag: Tag) TypeRow {
    const s = firstSection(doc, tag) orelse return .none;
    if (s.body_table != .type_ref) return .none;
    const t = s.body.at(doc.get(.type_ref));
    switch (t.form) {
        .index => {
            const index: u32 = @backingInt(t.index);
            const pools = firstSection(doc, adopt.tag.vctp) orelse return .none;
            if (pools.body_table != .type_pool or index == 0) return .none;
            return topType(doc, pools.body.at(doc.get(.type_pool)), index - 1);
        },
        .pool => return if (t.pool.value()) |p| topType(doc, p.at(doc.get(.type_pool)), 0) else .none,
        .prefixed => return .none,
    }
}

pub fn connector(doc: *const Doc) TypeRow {
    if (doc.get(.file)[0].kind == adopt.tag.library) return .none;
    return typeRef(doc, tags.conp);
}

fn textBlockOf(doc: *const Doc, tag: Tag) ?api.TextBlock {
    for (doc.get(.section)) |s| {
        if (s.tag != tag) continue;
        if (s.body_table != .text_block) return null;
        return s.body.at(doc.get(.text_block));
    }
    return null;
}

const heap_tags = [_]Tag{ .of("BDHb"), .of("FPHb") };

fn mainRoot(doc: *const Doc, objects: []const api.Object, kind: api.HeapKind) api.Optional(api.Ref(.object)) {
    const records = doc.get(.record);
    const heaps = doc.get(.heap);
    var best: api.Optional(api.Ref(.object)) = .none;
    var best_count: u32 = 0;
    var first: u32 = 0;
    for (heap_tags, 0..) |tag, k| {
        for (doc.get(.section)) |s| {
            if (s.tag != tag or s.body_table != .heap) continue;
            const h = s.body.at(heaps);
            var end = first;
            for (h.records.of(records)) |r| end += @intFromBool(r.shape == .object);
            end = @min(end, @as(u32, @intCast(objects.len)));
            if (k == @backingInt(kind) and first != end) {
                var count: u32 = 0;
                for (objects[first..end]) |o| count += @intFromBool(o.has_bounds.set);
                if (count > best_count) {
                    best = .of(first);
                    best_count = count;
                }
            }
            first = end;
        }
    }
    return best;
}

pub fn build(doc: *const Doc, objects: []const api.Object, texts: *std.ArrayList(api.Text)) error{OutOfMemory}!api.Summary {
    var out: api.Summary = .{ .name = .empty, .title = .empty, .version_row = .none, .libraries = .empty, .diagram = mainRoot(doc, objects, .diagram), .panel = mainRoot(doc, objects, .panel), .text_encoding = .windows_1252, .text_encoding_basis = .ascii, .connector = connector(doc) };
    const sections = doc.get(.section);
    const library = doc.get(.file)[0].kind == adopt.tag.library;
    for (sections) |s| {
        if (s.name_order.is(0) and !library) out.name = s.name;
        if (s.tag == adopt.tag.vers and s.id == saving_version_id and s.body_table == .version and out.version_row == .none) out.version_row = .of(s.body.index());
    }
    const stored = doc.get(.text);
    if (if (library) null else textBlockOf(doc, tags.title)) |t| {
        out.title = if (t.text.len != 0) t.text else if (t.texts.count != 0) t.texts.first.at(stored).text else .empty;
    }
    const first: u32 = @intCast(texts.items.len);
    if (textBlockOf(doc, tags.libraries)) |t| {
        if (t.text.len != 0) try texts.append(gpa, .{ .text = t.text });
        try texts.appendSlice(gpa, t.texts.of(stored));
    }
    out.libraries = .{ .first = .of(first), .count = @as(u32, @intCast(texts.items.len)) - first };
    return out;
}
