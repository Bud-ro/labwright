const std = @import("std");
const api = @import("../api.zig");
const doc_file = @import("../doc.zig");
const graph = @import("graph.zig");
const heap_catalog = @import("../catalog/classes.zig");
const parse = @import("../container/parse.zig");
const schema = @import("../schema.zig");
const typed = @import("../section/adopt.zig");
const Doc = doc_file.Doc;
const Table = api.Table;
const Tag = api.Key(.tag, api.Fourcc);
const TypeRow = api.Optional(api.Ref(.type));
const gpa = doc_file.gpa;
pub const UndecodedWhy = api.UndecodedWhy;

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
            const pools = firstSection(doc, typed.tag.vctp) orelse return .none;
            if (pools.body_table != .type_pool or index == 0) return .none;
            return topType(doc, pools.body.at(doc.get(.type_pool)), index - 1);
        },
        .pool => return if (t.pool.value()) |p| topType(doc, p.at(doc.get(.type_pool)), 0) else .none,
        .prefixed => return .none,
    }
}

pub fn connector(doc: *const Doc) TypeRow {
    if (doc.get(.file)[0].kind == typed.tag.library) return .none;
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
    const library = doc.get(.file)[0].kind == typed.tag.library;
    for (sections) |s| {
        if (s.name_order.is(0) and !library) out.name = s.name;
        if (s.tag == typed.tag.vers and s.id == saving_version_id and s.body_table == .version and out.version_row == .none) out.version_row = .of(s.body.index());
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

const Reach = [Table.count]bool;

fn reachesUndecoded() Reach {
    var reach: Reach = @splat(false);
    var changed = true;
    while (changed) {
        changed = false;
        for (0..Table.count) |t| {
            if (reach[t]) continue;
            const info = schema.describe(@fromBackingInt(@as(u16, @intCast(t))));
            for (info.fields[0..info.field_count]) |f| {
                if (f.type == .undecoded or (f.type == .rows and f.refers < Table.count and reach[f.refers])) {
                    reach[t] = true;
                    changed = true;
                    break;
                }
            }
        }
    }
    return reach;
}

fn storedSum(doc: *const Doc, reach: *const Reach, table: Table, row: u32, depth: u32) u64 {
    if (!reach[table.id()] or table == .type_pool) return 0;
    const info = schema.describe(table);
    if (table == .file or depth > Table.count) return 0;
    if (row >= doc.count(table)) return 0;
    const block = doc.tables[table.id()] orelse return 0;
    const at = block.bytes[@as(usize, row) * info.row_size ..];
    var sum: u64 = 0;
    for (info.fields[0..info.field_count]) |f| {
        const word = at[f.offset..];
        const endian = @import("builtin").cpu.arch.endian();
        switch (f.type) {
            .undecoded => sum += std.mem.readInt(u32, word[4..8], endian),
            .rows => {
                const first = std.mem.readInt(u32, word[0..4], endian);
                const count = std.mem.readInt(u32, word[4..8], endian);
                if (f.refers >= Table.count or !reach[f.refers]) continue;
                for (0..count) |k| sum += storedSum(doc, reach, @fromBackingInt(f.refers), first + @as(u32, @intCast(k)), depth + 1);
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
        const at: usize = switch (e.row.id_space) {
            .attribute => 0,
            .opcode => 1,
            else => continue,
        };
        if (e.row.id >= payload_id_limit) @compileError("an attribute id passes the payload table");
        t[at][e.row.id] = e.row.value_kind != .unknown and e.row.value_kind != .number;
    }
    break :blk t;
};

const default_data = 0x25a;

/// Why the value of record `r` is undecoded, or null when it is read or the record holds no bytes.
pub fn unreadWhy(r: api.Record, read_defaults: []const u32) ?UndecodedWhy {
    if (r.shape != .bytes) return null;
    const form = r.flags;
    if (r.id >= payload_id_limit or !read[@intFromBool(form.opcode)][r.id]) return .attribute_not_read;
    const default = !form.opcode and r.id == default_data and std.sort.binarySearch(u32, read_defaults, r.value, struct {
        fn order(v: u32, x: u32) std.math.Order {
            return std.math.order(v, x);
        }
    }.order) == null;
    return if (default) .default_not_read else null;
}

fn unreadPayloads(doc: *const Doc, heap: u32, read_defaults: []const u32) u64 {
    const heaps = doc.get(.heap);
    if (heap >= heaps.len) return 0;
    const h = heaps[heap];
    const records = doc.get(.record);
    const stop: usize = @intCast(@min(@as(u64, h.records.first.index()) + h.records.count, records.len));
    var sum: u64 = 0;
    for (records[@min(h.records.first.index(), stop)..stop]) |r| {
        if (unreadWhy(r, read_defaults) != null) sum += r.extent;
    }
    return sum;
}

pub fn coverage(doc: *const Doc, lengths: []const u32, read_defaults: []const u32, comptime inner: fn (*const Doc, u32) doc_file.DeriveError!u64) doc_file.DeriveError![]api.Coverage {
    const sections = doc.get(.section);
    const reach = reachesUndecoded();
    const out = try gpa.alloc(api.Coverage, sections.len);
    errdefer gpa.free(out);
    const pooled = try gpa.alloc(u64, sections.len);
    defer gpa.free(pooled);
    @memset(pooled, 0);
    const types = doc.get(.type);
    for (doc.get(.type_pool)) |p| {
        const section = p.section.index();
        if (section >= sections.len) continue;
        for (types[p.types.first.index()..][0 .. p.types.count + p.nested_count]) |t| pooled[section] += t.rest.len;
    }
    for (sections, out, lengths, pooled, 0..) |s, *o, len, pool, r| {
        const stored = if (s.body_table == .file) try inner(doc, @intCast(r)) else storedSum(doc, &reach, s.body_table, s.body.index(), 0) + pool;
        const records = if (s.body_table == .heap) unreadPayloads(doc, s.body.index(), read_defaults) else 0;
        o.* = .{ .section = .of(r), .inflated_len = len, .undecoded = @intCast(@min(stored + records, len)), .stored_at = 0, .stored_len = 0 };
    }
    if (doc.stored_len.len == sections.len) try storedPlaces(doc, out);
    return out;
}

fn storedPlaces(doc: *const Doc, out: []api.Coverage) error{OutOfMemory}!void {
    const sections = doc.get(.section);
    const gaps = try gpa.alloc(?u32, sections.len);
    defer gpa.free(gaps);
    @memset(gaps, null);
    const order = try gpa.alloc(u32, sections.len);
    defer gpa.free(order);
    var pos: u32 = parse.data_offset;
    for (doc.get(.deviation)) |d| switch (d.rule) {
        .section_gap => gaps[d.row.index()] = d.bytes.len,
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
