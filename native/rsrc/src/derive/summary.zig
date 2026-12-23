//! DRAFT: Builds the one row of `summary`, the file at a glance, from its sections and objects. Also finds the
//! type of the connector pane.

const adopt = @import("../section/adopt.zig");
const declarations = @import("../declarations.zig");
const lw = @import("../labwright_rsrc.zig");
const std = @import("std");
const Doc = lw.Doc;
const codes = @import("../catalog/codes.zig");
const storage = @import("../storage.zig");
const Tag = codes.Tag;
const TypeRow = lw.fields.Optional(lw.fields.Ref(lw.Type));

fn firstSection(doc: *const Doc, tag: Tag) ?lw.Section {
    for (storage.held(doc, lw.Section)) |s| {
        if (s.tag == tag) return s;
    }
    return null;
}

fn topType(doc: *const Doc, pool: lw.TypePool, position: u32) TypeRow {
    if (position >= pool.top_types.count) return .none;
    const index = storage.held(doc, lw.Word)[pool.top_types.first.index() + position].value;
    return if (index < pool.types.count) .of(pool.types.first.index() + index) else .none;
}

fn typeRef(doc: *const Doc, tag: Tag) TypeRow {
    const s = firstSection(doc, tag) orelse return .none;
    if (s.body_table != .type_ref) return .none;
    const t = s.body.at(storage.held(doc, lw.TypeRef));
    switch (t.form) {
        .index => {
            const index: u32 = @backingInt(t.index);
            const pools = firstSection(doc, codes.tagOf(.VCTP)) orelse return .none;
            if (pools.body_table != .type_pool or index == 0) return .none;
            return topType(doc, pools.body.at(storage.held(doc, lw.TypePool)), index - 1);
        },
        .pool => return if (t.pool.value()) |p| topType(doc, p.at(storage.held(doc, lw.TypePool)), 0) else .none,
        .prefixed => return .none,
    }
}

pub fn connector(doc: *const Doc) TypeRow {
    if (storage.held(doc, lw.File)[0].kind == adopt.library) return .none;
    return typeRef(doc, codes.tagOf(.CONP));
}

fn textBlockOf(doc: *const Doc, tag: Tag) ?lw.TextBlock {
    for (storage.held(doc, lw.Section)) |s| {
        if (s.tag != tag) continue;
        if (s.body_table != .text_block) return null;
        return s.body.at(storage.held(doc, lw.TextBlock));
    }
    return null;
}

fn mainRoot(doc: *const Doc, objects: []const lw.Object, kind: lw.Heap.Kind) lw.fields.Optional(lw.fields.Ref(lw.Object)) {
    const records = storage.held(doc, lw.Record);
    const heaps = storage.held(doc, lw.Heap);
    var best: lw.fields.Optional(lw.fields.Ref(lw.Object)) = .none;
    var best_count: u32 = 0;
    var first: u32 = 0;
    for (codes.heap_tags, 0..) |tag, k| {
        for (storage.held(doc, lw.Section)) |s| {
            if (s.tag != tag or s.body_table != .heap) continue;
            const h = s.body.at(heaps);
            var end = first;
            for (h.records.slice(records)) |r| end += @intFromBool(r.shape == .object);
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

pub fn build(doc: *const Doc, objects: []const lw.Object, texts: *std.ArrayList(lw.DerivedText)) error{OutOfMemory}!lw.Summary {
    const gpa = doc.gpa;
    var out = declarations.row(lw.Summary, .{ .diagram = mainRoot(doc, objects, .diagram), .panel = mainRoot(doc, objects, .panel), .text_encoding = .windows_1252, .text_encoding_basis = .ascii, .connector = connector(doc) });
    const sections = storage.held(doc, lw.Section);
    const library = storage.held(doc, lw.File)[0].kind == adopt.library;
    for (sections) |s| {
        if (s.name_order.is(0) and !library) out.name = s.name;
        if (s.tag == codes.tagOf(.vers) and s.id == adopt.saving_version_id and s.body_table == .version and out.version_row == .none) out.version_row = .of(s.body.index());
    }
    const stored = storage.held(doc, lw.Text);
    if (if (library) null else textBlockOf(doc, codes.tagOf(.TITL))) |t| {
        out.title = if (t.text.len != 0) t.text else if (t.texts.count != 0) t.texts.first.at(stored).text else .empty;
    }
    const first: u32 = @intCast(texts.items.len);
    if (textBlockOf(doc, codes.tagOf(.LIBN))) |t| {
        if (t.text.len != 0) try texts.append(gpa, .{ .text = t.text });
        for (t.texts.slice(stored)) |x| try texts.append(gpa, .{ .text = x.text });
    }
    out.libraries = .{ .first = .of(first), .count = @as(u32, @intCast(texts.items.len)) - first };
    return out;
}
