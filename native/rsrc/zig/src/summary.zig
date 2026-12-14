const std = @import("std");
const rows = @import("rows.zig");
const doc_file = @import("doc.zig");
const graph = @import("graph.zig");
const encoding = @import("encoding.zig");
const heap_catalog = @import("heap_catalogue.zig");
const parse = @import("parse.zig");
const rules = @import("rules.zig");
const declared = @import("declared.zig");
const Doc = doc_file.Doc;
const Span = rows.Span;
const Table = rows.Table;
const gpa = doc_file.gpa;
const none = rows.none;

const tags = struct {
    const conp = rows.fourcc("CONP");
    const vctp = rows.fourcc("VCTP");
    const title = rows.fourcc("TITL");
    const library = rows.fourcc("LVAR");
    const libraries = rows.fourcc("LIBN");
    const vers = rows.fourcc("vers");
};

const saving_version_id = 4;

fn firstSection(doc: *const Doc, tag: u32) ?rows.Section {
    for (doc.get(.section)) |s| {
        if (s.tag == tag) return s;
    }
    return null;
}

fn topType(doc: *const Doc, pool: rows.TypePool, position: u32) u32 {
    if (position >= pool.top_count) return none;
    const index = doc.get(.word)[pool.top_first + position].value;
    return if (index < pool.types_count) pool.types_first + index else none;
}

fn typeRef(doc: *const Doc, tag: u32) u32 {
    const s = firstSection(doc, tag) orelse return none;
    if (s.body_table != Table.type_ref.id()) return none;
    const t = doc.get(.type_ref)[s.body];
    switch (@as(declared.TypeRefForm, @fromBackingInt(t.form))) {
        .index => {
            const pools = firstSection(doc, tags.vctp) orelse return none;
            if (pools.body_table != Table.type_pool.id() or t.index == 0) return none;
            return topType(doc, doc.get(.type_pool)[pools.body], t.index - 1);
        },
        .pool => return if (t.pool == none) none else topType(doc, doc.get(.type_pool)[t.pool], 0),
        else => return none,
    }
}

pub fn connector(doc: *const Doc) u32 {
    if (doc.get(.file)[0].kind == tags.library) return none;
    return typeRef(doc, tags.conp);
}

fn textBlockOf(doc: *const Doc, tag: u32) ?rows.TextBlock {
    for (doc.get(.section)) |s| {
        if (s.tag != tag) continue;
        if (s.body_table != Table.text_block.id()) return null;
        return doc.get(.text_block)[s.body];
    }
    return null;
}

const heap_tags = [_]u32{ rows.fourcc("BDHb"), rows.fourcc("FPHb") };

fn mainRoot(doc: *const Doc, objects: []const rows.Object, kind: graph.HeapKind) u32 {
    const records = doc.get(.record);
    const heaps = doc.get(.heap);
    var best: u32 = none;
    var best_count: u32 = 0;
    var first: u32 = 0;
    for (heap_tags, 0..) |tag, k| {
        for (doc.get(.section)) |s| {
            if (s.tag != tag or s.body_table != Table.heap.id()) continue;
            const h = heaps[s.body];
            var end = first;
            for (records[h.records_first..][0..h.records_count]) |r| end += @intFromBool(r.shape == @backingInt(rows.Shape.object));
            end = @min(end, @as(u32, @intCast(objects.len)));
            if (k == @backingInt(kind) and first != end) {
                var count: u32 = 0;
                for (objects[first..end]) |o| count += o.has_bounds;
                if (count > best_count) {
                    best = first;
                    best_count = count;
                }
            }
            first = end;
        }
    }
    return best;
}

pub fn build(doc: *const Doc, objects: []const rows.Object, texts: *std.ArrayList(rows.Text)) error{OutOfMemory}!rows.Summary {
    var out: rows.Summary = .{ .name = .empty, .title = .empty, .version = none, .libraries_first = 0, .libraries_count = 0, .diagram = mainRoot(doc, objects, .diagram), .panel = mainRoot(doc, objects, .panel), .text_encoding = 0, .text_encoding_basis = 0, .connector = connector(doc) };
    const verdict = encoding.ofDocument(doc, objects);
    out.text_encoding = @backingInt(verdict.encoding);
    out.text_encoding_basis = @backingInt(verdict.basis);
    const sections = doc.get(.section);
    const library = doc.get(.file)[0].kind == tags.library;
    for (sections) |s| {
        if (s.name_order == 0 and !library) out.name = s.name;
        if (s.tag == tags.vers and s.id == saving_version_id and s.body_table == Table.version.id() and out.version == none) out.version = s.body;
    }
    const stored = doc.get(.text);
    if (if (library) null else textBlockOf(doc, tags.title)) |t| {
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

const Reach = [Table.count]bool;

fn reachesUndecoded() Reach {
    var reach: Reach = @splat(false);
    var changed = true;
    while (changed) {
        changed = false;
        for (0..Table.count) |t| {
            if (reach[t]) continue;
            const info = rows.lw_describe(@intCast(t)) orelse continue;
            for (info.fields[0..info.field_count]) |f| {
                const kind: rows.FieldType = @fromBackingInt(f.type);
                if (kind == .undecoded or (kind == .rows and f.refers < Table.count and reach[f.refers])) {
                    reach[t] = true;
                    changed = true;
                    break;
                }
            }
        }
    }
    return reach;
}

fn storedSum(doc: *const Doc, reach: *const Reach, table: u16, row: u32, depth: u32) u64 {
    if (table >= Table.count or !reach[table] or table == Table.type_pool.id()) return 0;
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
                if (f.refers >= Table.count or !reach[f.refers]) continue;
                for (0..count) |k| sum += storedSum(doc, reach, f.refers, first + @as(u32, @intCast(k)), depth + 1);
            },
            else => {},
        }
    }
    return sum;
}

const payload_id_limit = 0x400;

const read: [2][payload_id_limit]bool = blk: {
    var t: [2][payload_id_limit]bool = .{ @splat(false), @splat(false) };
    for (heap_catalog.attribute_entries) |e| {
        const space: heap_catalog.Space = @fromBackingInt(e.row.space);
        const at: usize = switch (space) {
            .attribute => 0,
            .opcode => 1,
            else => continue,
        };
        if (e.row.id >= payload_id_limit) @compileError("an attribute id passes the payload table");
        const value: heap_catalog.ValueKind = @fromBackingInt(e.row.value);
        t[at][e.row.id] = value != .unknown and value != .number;
    }
    break :blk t;
};

const default_data = 0x25a;

pub fn readDefaults(doc: *const Doc, constants: []const rows.Constant) error{OutOfMemory}![]u32 {
    const objects = doc.get(.object);
    var out: std.ArrayList(u32) = .empty;
    errdefer out.deinit(gpa);
    for (constants) |k| {
        if (k.object >= objects.len or objects[k.object].heap == @backingInt(graph.HeapKind.diagram)) continue;
        if (k.kind != 0 and k.raw.len != 0) try out.append(gpa, k.raw.at);
    }
    std.mem.sort(u32, out.items, {}, std.sort.asc(u32));
    return out.toOwnedSlice(gpa);
}

fn unreadPayloads(doc: *const Doc, heap: u32, read_defaults: []const u32) u64 {
    const heaps = doc.get(.heap);
    if (heap >= heaps.len) return 0;
    const h = heaps[heap];
    const records = doc.get(.record);
    const stop: usize = @intCast(@min(@as(u64, h.records_first) + h.records_count, records.len));
    var sum: u64 = 0;
    for (records[@min(h.records_first, stop)..stop]) |r| {
        if (r.shape != @backingInt(rows.Shape.bytes)) continue;
        const form: rows.Form = @bitCast(r.form);
        const default = !form.opcode and r.id == default_data and std.sort.binarySearch(u32, read_defaults, r.value, struct {
            fn order(v: u32, x: u32) std.math.Order {
                return std.math.order(v, x);
            }
        }.order) == null;
        if (r.id >= payload_id_limit or !read[@intFromBool(form.opcode)][r.id] or default) sum += r.extent;
    }
    return sum;
}

pub fn coverage(doc: *const Doc, lengths: []const u32, read_defaults: []const u32, comptime inner: fn (*const Doc, u32) doc_file.DeriveError!u64) doc_file.DeriveError![]rows.Coverage {
    const sections = doc.get(.section);
    const reach = reachesUndecoded();
    const out = try gpa.alloc(rows.Coverage, sections.len);
    errdefer gpa.free(out);
    const pooled = try gpa.alloc(u64, sections.len);
    defer gpa.free(pooled);
    @memset(pooled, 0);
    const types = doc.get(.type);
    for (doc.get(.type_pool)) |p| {
        if (p.section >= sections.len) continue;
        for (types[p.types_first..][0 .. p.types_count + p.nested_count]) |t| pooled[p.section] += t.rest.len;
    }
    for (sections, out, lengths, pooled, 0..) |s, *o, len, pool, r| {
        const stored = if (s.body_table == Table.file.id()) try inner(doc, @intCast(r)) else storedSum(doc, &reach, s.body_table, s.body, 0) + pool;
        const records = if (s.body_table == Table.heap.id()) unreadPayloads(doc, s.body, read_defaults) else 0;
        o.* = .{ .section = @intCast(r), .bytes = len, .undecoded = @intCast(@min(stored + records, len)) };
    }
    if (doc.stored_len.len == sections.len) try storedPlaces(doc, out);
    return out;
}

fn storedPlaces(doc: *const Doc, out: []rows.Coverage) error{OutOfMemory}!void {
    const sections = doc.get(.section);
    const gaps = try gpa.alloc(?u32, sections.len);
    defer gpa.free(gaps);
    @memset(gaps, null);
    const order = try gpa.alloc(u32, sections.len);
    defer gpa.free(order);
    var pos: u32 = parse.data_offset;
    for (doc.get(.deviation)) |d| switch (rules.Rule.of(d.rule) orelse continue) {
        .section_gap => gaps[d.row] = d.bytes.len,
        .data_lead => pos += d.bytes.len,
        else => {},
    };
    for (sections, 0..) |s, r| order[s.data_order] = @intCast(r);
    const image_at = doc.get(.file)[0].image_at;
    for (order) |r| {
        pos += parse.word;
        out[r].stored_at = image_at + pos;
        out[r].stored_len = doc.stored_len[r];
        pos += doc.stored_len[r];
        pos += gaps[r] orelse @intCast(parse.padLen(pos));
    }
}
