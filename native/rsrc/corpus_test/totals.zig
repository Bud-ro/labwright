const internal = @import("labwright_rsrc_internal");
const law = @import("law.zig");
const lw = internal.lw;
const std = @import("std");
const Table = lw.Table;
const Doc = lw.Doc;

pub const Bytes = struct { inflated: u64 = 0, undecoded: u64 = 0, classed: u64 = 0 };

var reach: [Table.count]bool = @splat(false);

pub fn plan() void {
    for (0..Table.count) |_| {
        for (0..Table.count) |t| {
            const info = law.rows.describe(@intCast(t));
            for (info.fields) |f| {
                const refers = (f.type == .row or f.type == .rows) and f.refers < Table.count and f.refers != Table.section.id() and reach[f.refers];
                if (f.type == .undecoded or f.type == .classed or refers) reach[t] = true;
            }
        }
    }
}

fn classed(doc: *const Doc, table: u16, row: u32) u64 {
    if (table >= Table.count or !reach[table] or table == Table.type_pool.id()) return 0;
    const info = law.rows.describe(table);
    const all = doc.rowBytes(Table.of(table).?) catch law.oom();
    if (row >= all.len / info.row_size) return 0;
    const at = all[@as(usize, row) * info.row_size ..][0..info.row_size];
    var sum: u64 = 0;
    for (info.fields) |f| {
        switch (f.type) {
            .classed => sum += wordAt(at, f.offset + 4),
            .rows => for (0..wordAt(at, f.offset + 4)) |k| {
                sum += classed(doc, f.refers, wordAt(at, f.offset) + @as(u32, @intCast(k)));
            },
            .row => if (f.refers != Table.section.id() and wordAt(at, f.offset) != lw.schema.none) {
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

pub fn document(t: *Bytes, doc: *const Doc) void {
    const sections = law.rowsUntracked(doc, lw.Section);
    const records = law.rowsUntracked(doc, lw.Record);
    const c_heaps = law.rowsUntracked(doc, lw.CHeap);
    for (law.rowsUntracked(doc, lw.Coverage), sections) |x, s| {
        if (s.body_table == .file) continue;
        t.inflated += x.inflated_len;
        t.undecoded += x.undecoded;
        t.classed += classed(doc, s.body_table.id(), law.num(s.body));
        if (s.body_table != .c_heap) continue;
        for (c_heaps[law.num(s.body)].records.slice(records)) |r| {
            if (r.shape == .bytes) t.classed += r.extent;
        }
    }
}
