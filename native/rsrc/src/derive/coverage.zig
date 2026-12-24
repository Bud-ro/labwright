//! DRAFT: How much of each section the stored rows leave undecoded, and why a record's bytes are unread.
const classes = @import("../catalog/classes.zig");
const heap_codec = @import("../section/heap.zig");
const lw = @import("../labwright_rsrc.zig");
const parse = @import("../container/parse.zig");
const schema = @import("../schema.zig");
const std = @import("std");
const storage = @import("../storage.zig");
const Doc = lw.Doc;
const Table = lw.Table;
const UndecodedWhy = lw.UndecodedRange.Why;

const Reach = [Table.count]bool;

fn reachesUndecoded() Reach {
    var reach: Reach = @splat(false);
    var changed = true;
    while (changed) {
        changed = false;
        for (0..Table.count) |t| {
            if (reach[t]) continue;
            const info = schema.describe(@fromBackingInt(@as(u16, @intCast(t))));
            for (info.fields) |f| {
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
    if (row >= storage.heldCount(doc, table)) return 0;
    const rows = doc.tables[table.id()] orelse return 0;
    const at = rows[@as(usize, row) * info.row_size ..];
    var sum: u64 = 0;
    for (info.fields) |f| {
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

const payload_id_limit = heap_codec.max_id + 1;

const read: [2][payload_id_limit]bool = blk: {
    var t: [2][payload_id_limit]bool = .{ @splat(false), @splat(false) };
    for (classes.attribute_entries) |e| {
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

/// DRAFT: Why the value of record `r` is undecoded, or null when it is read or the record holds no bytes.
pub fn unreadWhy(r: lw.Record, read_defaults: []const u32) ?UndecodedWhy {
    if (r.shape != .bytes) return null;
    const form = r.flags;
    if (r.id >= payload_id_limit or !read[@intFromBool(form.opcode)][r.id]) return .attribute_not_read;
    const default = !form.opcode and classes.attributeId(r.id) == .defaultData and std.sort.binarySearch(u32, read_defaults, r.value, struct {
        fn order(v: u32, x: u32) std.math.Order {
            return std.math.order(v, x);
        }
    }.order) == null;
    return if (default) .default_not_read else null;
}

fn unreadPayloads(doc: *const Doc, heap: u32, read_defaults: []const u32) u64 {
    const heaps = storage.held(doc, lw.Heap);
    if (heap >= heaps.len) return 0;
    const h = heaps[heap];
    const records = storage.held(doc, lw.Record);
    const stop: usize = @intCast(@min(@as(u64, h.records.first.index()) + h.records.count, records.len));
    var sum: u64 = 0;
    for (records[@min(h.records.first.index(), stop)..stop]) |r| {
        if (unreadWhy(r, read_defaults) != null) sum += r.extent;
    }
    return sum;
}

pub fn build(doc: *const Doc, lengths: []const u32, read_defaults: []const u32) error{OutOfMemory}![]lw.Coverage {
    const gpa = doc.gpa;
    const sections = storage.held(doc, lw.Section);
    const reach = reachesUndecoded();
    const out = try gpa.alloc(lw.Coverage, sections.len);
    errdefer gpa.free(out);
    const pooled = try gpa.alloc(u64, sections.len);
    defer gpa.free(pooled);
    @memset(pooled, 0);
    const types = storage.held(doc, lw.Type);
    for (storage.held(doc, lw.TypePool)) |p| {
        const section = p.section.index();
        if (section >= sections.len) continue;
        for (types[p.types.first.index()..][0 .. p.types.count + p.nested_count]) |t| pooled[section] += t.rest.len;
    }
    for (sections, out, lengths, pooled, 0..) |s, *o, len, pool, r| {
        const stored = if (s.body_table == .file) innerUndecoded(doc, @intCast(r)) else storedSum(doc, &reach, s.body_table, s.body.index(), 0) + pool;
        const records = if (s.body_table == .heap) unreadPayloads(doc, s.body.index(), read_defaults) else 0;
        o.* = .{ .section = .of(r), .inflated_len = len, .undecoded = @intCast(@min(stored + records, len)), .stored_at = 0, .stored_len = 0 };
    }
    if (doc.stored_len.len == sections.len) try storedPlaces(doc, out);
    return out;
}

fn innerUndecoded(doc: *const Doc, section: u32) u64 {
    const inner = storage.innerOf(doc, section) orelse return 0;
    var sum: u64 = 0;
    for (storage.held(inner, lw.Coverage)) |c| sum += c.undecoded;
    return sum;
}

fn storedPlaces(doc: *const Doc, out: []lw.Coverage) error{OutOfMemory}!void {
    const gpa = doc.gpa;
    const sections = storage.held(doc, lw.Section);
    const gaps = try gpa.alloc(?u32, sections.len);
    defer gpa.free(gaps);
    @memset(gaps, null);
    const order = try gpa.alloc(u32, sections.len);
    defer gpa.free(order);
    var pos: u32 = parse.data_offset;
    for (storage.held(doc, lw.Deviation)) |d| switch (d.rule) {
        .section_gap => gaps[d.row.index()] = d.bytes.len,
        .data_lead => pos += d.bytes.len,
        else => {},
    };
    for (sections, 0..) |s, r| order[s.data_order] = @intCast(r);
    const image_at = storage.held(doc, lw.File)[0].image_at;
    for (order) |r| {
        pos += parse.word;
        out[r].stored_at = image_at + pos;
        out[r].stored_len = doc.stored_len[r];
        pos += doc.stored_len[r];
        pos += gaps[r] orelse @intCast(parse.padLen(pos));
    }
}
