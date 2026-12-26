const internal = @import("labwright_rsrc_internal");
const law = @import("law.zig");
const lw = internal.lw;
const std = @import("std");
const Table = lw.Table;
const Doc = lw.Doc;

pub const Bytes = struct { inflated: u64 = 0, undecoded: u64 = 0, classed: u64 = 0 };

var reach: std.EnumSet(Table) = .empty;

pub fn plan() void {
    const tables = std.enums.values(Table);
    for (tables) |_| {
        for (tables) |t| {
            for (lw.schema.describe(t).fields) |f| {
                const refers = (f.type == .row or f.type == .rows) and f.refers != null and f.refers != .section and reach.contains(f.refers.?);
                if (f.type == .undecoded or f.type == .classed or refers) reach.insert(t);
            }
        }
    }
}

fn classed(doc: *Doc, table: ?Table, row: u32) u64 {
    const t = table orelse return 0;
    if (!reach.contains(t) or t == .type_pool) return 0;
    const info = lw.schema.describe(t);
    const all = doc.rowBytes(t);
    if (row >= all.len / info.row_size) return 0;
    const at = all[@as(usize, row) * info.row_size ..][0..info.row_size];
    var sum: u64 = 0;
    for (info.fields) |f| {
        switch (f.type) {
            .classed => sum += wordAt(at, f.offset + 4),
            .rows => for (0..wordAt(at, f.offset + 4)) |k| {
                sum += classed(doc, f.refers, wordAt(at, f.offset) + @as(u32, @intCast(k)));
            },
            .row => if (f.refers != .section and wordAt(at, f.offset) != lw.schema.none) {
                sum += classed(doc, f.refers, wordAt(at, f.offset));
            },
            else => {},
        }
    }
    return sum;
}

fn wordAt(row: []const u8, at: usize) u32 {
    return std.mem.readInt(u32, row[at..][0..4], .native);
}

pub fn document(t: *Bytes, doc: *Doc) void {
    const sections = doc.stored.sections;
    const records = doc.stored.records;
    const c_heaps = doc.stored.c_heaps;
    for (doc.derived.coverages, sections) |x, s| {
        if (s.body_table == .file) continue;
        t.inflated += x.inflated_len;
        t.undecoded += x.undecoded;
        t.classed += classed(doc, s.body_table, law.num(s.body));
        if (s.body_table != .c_heap) continue;
        for (c_heaps[law.num(s.body)].records.slice(records)) |r| {
            if (r.shape == .bytes) t.classed += r.extent;
        }
    }
}
