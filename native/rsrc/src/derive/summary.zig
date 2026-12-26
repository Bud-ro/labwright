//! DRAFT: Builds the one row of `summary`, the file at a glance, from its sections and objects. Also finds the
//! type of the connector pane.

const adopt = @import("../section/adopt.zig");
const declarations = @import("../declarations.zig");
const lw = @import("../labwright_rsrc.zig");
const std = @import("std");
const Doc = lw.Doc;
const codes = @import("../catalog/codes.zig");
const Tag = codes.Tag;

fn firstSection(doc: *const Doc, tag: Tag) ?lw.Stored.Section {
    for (doc.stored.sections) |s| {
        if (s.tag == tag) return s;
    }
    return null;
}

fn topType(doc: *const Doc, pool: lw.Stored.TypePool, position: u32) lw.Ref(lw.Stored.Type).Optional {
    if (position >= pool.top_types.count) return .none;
    const index = doc.stored.words[pool.top_types.first.index() + position].value;
    return if (index < pool.types.count) .wrap(.of(pool.types.first.index() + index)) else .none;
}

fn typeRef(doc: *const Doc, tag: Tag) lw.Ref(lw.Stored.Type).Optional {
    const s = firstSection(doc, tag) orelse return .none;
    if (s.body_table != .type_ref) return .none;
    const t = s.body.at(doc.stored.type_refs);
    switch (t.form) {
        .index => {
            const index: u32 = @backingInt(t.index);
            const pools = firstSection(doc, codes.tagOf(.VCTP)) orelse return .none;
            if (pools.body_table != .type_pool or index == 0) return .none;
            return topType(doc, pools.body.at(doc.stored.type_pools), index - 1);
        },
        .pool => return if (t.pool.unwrap()) |p| topType(doc, p.at(doc.stored.type_pools), 0) else .none,
        .prefixed => return .none,
    }
}

pub fn connector(doc: *const Doc) lw.Ref(lw.Stored.Type).Optional {
    if (doc.stored.file[0].kind == adopt.library) return .none;
    return typeRef(doc, codes.tagOf(.CONP));
}

fn textBlockOf(doc: *const Doc, tag: Tag) ?lw.Stored.TextBlock {
    for (doc.stored.sections) |s| {
        if (s.tag != tag) continue;
        if (s.body_table != .text_block) return null;
        return s.body.at(doc.stored.text_blocks);
    }
    return null;
}

fn mainRoot(doc: *const Doc, objects: []const lw.Derived.Object, kind: lw.Stored.Heap.Kind) lw.Ref(lw.Derived.Object).Optional {
    const records = doc.stored.records;
    const heaps = doc.stored.heaps;
    var best: lw.Ref(lw.Derived.Object).Optional = .none;
    var best_count: u32 = 0;
    var first: u32 = 0;
    for (codes.heap_tags, 0..) |tag, k| {
        for (doc.stored.sections) |s| {
            if (s.tag != tag or s.body_table != .heap) continue;
            const h = s.body.at(heaps);
            var end = first;
            for (h.records.slice(records)) |r| end += @intFromBool(r.shape == .object);
            end = @min(end, @as(u32, @intCast(objects.len)));
            if (k == @backingInt(kind) and first != end) {
                var count: u32 = 0;
                for (objects[first..end]) |o| count += @intFromBool(o.has_bounds.set);
                if (count > best_count) {
                    best = .wrap(.of(first));
                    best_count = count;
                }
            }
            first = end;
        }
    }
    return best;
}

pub fn build(doc: *const Doc, objects: []const lw.Derived.Object, texts: *std.ArrayList(lw.Derived.Text)) error{OutOfMemory}!lw.Derived.Summary {
    const gpa = doc.gpa;
    var out = declarations.row(lw.Derived.Summary, .{ .diagram = mainRoot(doc, objects, .diagram), .panel = mainRoot(doc, objects, .panel), .text_encoding = .windows_1252, .text_encoding_basis = .ascii, .connector = connector(doc) });
    const sections = doc.stored.sections;
    const library = doc.stored.file[0].kind == adopt.library;
    for (sections) |s| {
        if (s.name_order.unwrap() == 0 and !library) out.name = s.name;
        if (s.tag == codes.tagOf(.vers) and s.id == adopt.saving_version_id and s.body_table == .version and out.version_row == .none) out.version_row = .wrap(.of(s.body.index()));
    }
    const stored = doc.stored.texts;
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
