const std = @import("std");
const rows = @import("rows.zig");
const rules = @import("rules.zig");
const doc_file = @import("doc.zig");
const types = @import("types.zig");
const maps = @import("maps.zig");
const links = @import("links.zig");
const dataspace = @import("dataspace.zig");
const declared = @import("declared.zig");
const Builder = doc_file.Builder;
const Doc = doc_file.Doc;
const Table = rows.Table;
const Reason = rules.FaultReason;
const gpa = doc_file.gpa;
const verify_decode = @import("build_options").verify_decode;
pub const Out = types.Out;

pub const tag = struct {
    pub const vctp = rows.fourcc("VCTP");
    pub const tm80 = rows.fourcc("TM80");
    pub const dthp = rows.fourcc("DTHP");
    pub const dfds = rows.fourcc("DFDS");
    pub const vers = rows.fourcc("vers");
    pub const ucrf = rows.fourcc("UCRF");
    pub const library = rows.fourcc("LVAR");
    pub const link_tags = [_]u32{ rows.fourcc("LIvi"), rows.fourcc("LIbd"), rows.fourcc("LIfp"), rows.fourcc("LIds") };

    pub fn isLink(t: u32) bool {
        return std.mem.indexOfScalar(u32, &link_tags, t) != null;
    }
};

pub const version_len = 4;

pub const Tables = struct {
    t: types.View,
    builder: ?*const Builder = null,
    doc: ?*const Doc = null,

    pub fn ofBuilder(b: *const Builder) Tables {
        return .{ .t = .{ .types = b.type.items, .words = b.word.items, .texts = b.text.items, .pool = b.pool.items, .overrides = &b.overrides }, .builder = b };
    }

    pub fn ofDoc(doc: *const Doc, overrides: *const doc_file.Overrides) Tables {
        return .{ .t = .{ .types = doc.get(.type), .words = doc.get(.word), .texts = doc.get(.text), .pool = doc.poolBytes(), .overrides = overrides }, .doc = doc };
    }

    pub fn get(tb: *const Tables, comptime t: Table) []const t.Row() {
        if (tb.builder) |b| return @field(b, @tagName(t)).items;
        return tb.doc.?.get(t);
    }

    pub fn one(tb: *const Tables, comptime t: Table, row: u32) error{Invalid}!t.Row() {
        const all = tb.get(t);
        return if (row < all.len) all[row] else error.Invalid;
    }
};

pub const heads = [_]Table{ .type_pool, .type_map, .heap_types, .data_space, .link_list } ++ declared.heads;

pub fn isTyped(body_table: u16) bool {
    const t = Table.of(body_table) orelse return false;
    return std.mem.indexOfScalar(Table, &heads, t) != null;
}

pub fn encode(tb: *const Tables, body_table: u16, row: u32, out: *Out) error{ OutOfMemory, Invalid }!void {
    const at = out.at();
    try encodeBody(tb, body_table, row, out);
    try out.mark(Table.of(body_table).?, row, at);
}

fn encodeBody(tb: *const Tables, body_table: u16, row: u32, out: *Out) error{ OutOfMemory, Invalid }!void {
    switch (Table.of(body_table) orelse return error.Invalid) {
        .type_pool => try types.encodePool(&tb.t, try tb.one(.type_pool, row), out),
        .type_map => try maps.encodeMap(&tb.t, tb.get(.type_pool), tb.get(.type_map_entry), try tb.one(.type_map, row), out),
        .heap_types => try maps.encodeHeapTypes(&tb.t, tb.get(.type_pool), try tb.one(.heap_types, row), out),
        .data_space => try dataspace.encode(&tb.t, try tb.one(.data_space, row), tb.get(.data_slot), out),
        .link_list => {
            if (row >= tb.get(.link_list).len) return error.Invalid;
            const v: links.View = .{ .t = &tb.t, .lists = tb.get(.link_list), .links = tb.get(.link), .parts = tb.get(.link_part) };
            try links.encode(&v, row, out);
        },
        else => |t| try declared.encode(tb, t, row, out),
    }
}

const Converter = struct {
    b: *Builder,
    out: Out = .{},
    steps: u64 = dataspace.max_steps,
    dropped: std.ArrayList(bool) = .empty,

    fn deinit(c: *Converter) void {
        c.out.deinit(gpa);
        c.dropped.deinit(gpa);
    }

    fn body(c: *Converter, row: u32) rows.Span {
        return c.b.@"opaque".items[c.b.section.items[row].body].bytes;
    }

    fn isOpaque(c: *Converter, row: u32) bool {
        return c.b.section.items[row].body_table == Table.@"opaque".id();
    }

    fn fault(c: *Converter, row: u32, at: usize, reason: Reason) error{OutOfMemory}!void {
        try c.b.fault.append(gpa, .{ .section = row, .at = @intCast(at), .reason = @backingInt(reason) });
    }

    fn adopt(c: *Converter, row: u32, table: Table, head: u32, m: Builder.Marks) error{OutOfMemory}!bool {
        if (verify_decode) return c.verified(row, table, head, m);
        c.take(row, table, head);
        return true;
    }

    fn take(c: *Converter, row: u32, table: Table, head: u32) void {
        c.dropped.items[c.b.section.items[row].body] = true;
        c.b.section.items[row].body_table = table.id();
        c.b.section.items[row].body = head;
    }

    fn verified(c: *Converter, row: u32, table: Table, head: u32, m: Builder.Marks) error{OutOfMemory}!bool {
        const span = c.body(row);
        const data = c.b.pool.items[span.at..][0..span.len];
        c.out.clearRetainingCapacity();
        try c.out.ensureTotalCapacity(gpa, data.len);
        const tb = Tables.ofBuilder(c.b);
        const ok = if (encode(&tb, table.id(), head, &c.out)) |_| std.mem.eql(u8, c.out.list.items, data) else |e| switch (e) {
            error.OutOfMemory => return error.OutOfMemory,
            error.Invalid => false,
        };
        if (!ok) {
            c.b.restore(m);
            try c.fault(row, mismatchAt(c.out.list.items, data), .reencode_differs);
            return false;
        }
        c.take(row, table, head);
        return true;
    }
};

fn mismatchAt(a: []const u8, b: []const u8) usize {
    return std.mem.indexOfDiff(u8, a, b) orelse @min(a.len, b.len);
}

fn ordinal(b: *const Builder, row: u32) u32 {
    var k: u32 = 0;
    var r = row;
    while (r > 0 and b.section.items[r - 1].tag == b.section.items[row].tag) : (r -= 1) k += 1;
    return k;
}

fn firstVersion(sections: []const rows.Section, opaques: []const rows.Opaque, versions: []const rows.Version, pool: []const u8) ?u32 {
    for (sections) |s| {
        if (s.tag != tag.vers) continue;
        if (s.body_table == Table.version.id()) return versions[s.body].version;
        if (s.body_table != Table.@"opaque".id()) return null;
        const span = opaques[s.body].bytes;
        if (span.len < version_len) return null;
        return std.mem.readInt(u32, pool[span.at..][0..version_len], .big);
    }
    return null;
}

fn governing(b: *const Builder, row: u32, own: ?u32) ?u32 {
    if (b.file.items.len == 0 or b.file.items[0].kind != tag.library) return own;
    const id = b.section.items[row].id;
    for (b.section.items) |s| {
        if (s.tag != tag.ucrf or s.id != id) continue;
        if (s.body_table != Table.file.id()) return null;
        const inner = b.inners.items[s.body];
        return firstVersion(inner.get(.section), inner.get(.@"opaque"), inner.get(.version), inner.poolBytes());
    }
    return null;
}

pub fn convert(b: *Builder) error{OutOfMemory}!void {
    var c: Converter = .{ .b = b };
    defer c.deinit();
    try c.dropped.appendNTimes(gpa, false, b.@"opaque".items.len);
    const n: u32 = @intCast(b.section.items.len);
    var file_pool: u32 = rows.none;
    for (0..n) |i| {
        const row: u32 = @intCast(i);
        if (b.section.items[row].tag != tag.vctp or !c.isOpaque(row)) continue;
        const span = c.body(row);
        const m = b.mark();
        const head = types.decodePool(b, b.pool.items[span.at..][0..span.len], span.at, row) catch |e| switch (e) {
            error.OutOfMemory => return error.OutOfMemory,
            error.Fault => {
                b.restore(m);
                try c.fault(row, 0, .types_undecoded);
                continue;
            },
        };
        if (try c.adopt(row, .type_pool, head, m) and file_pool == rows.none) file_pool = head;
    }
    var map_ordinals: std.ArrayList(u32) = .empty;
    defer map_ordinals.deinit(gpa);
    for (0..n) |i| {
        const row: u32 = @intCast(i);
        if (b.section.items[row].tag != tag.tm80 or !c.isOpaque(row)) continue;
        const span = c.body(row);
        const m = b.mark();
        const head = maps.decodeMap(b, b.pool.items[span.at..][0..span.len], span.at, row, file_pool) catch |e| switch (e) {
            error.OutOfMemory => return error.OutOfMemory,
            error.Fault => {
                b.restore(m);
                try c.fault(row, 0, .type_map_undecoded);
                continue;
            },
        };
        if (try c.adopt(row, .type_map, head, m)) try map_ordinals.append(gpa, ordinal(b, row));
    }
    for (0..n) |i| {
        const row: u32 = @intCast(i);
        if (b.section.items[row].tag != tag.dthp or !c.isOpaque(row)) continue;
        const span = c.body(row);
        const m = b.mark();
        const head = maps.decodeHeapTypes(b, b.pool.items[span.at..][0..span.len], span.at, row) catch |e| switch (e) {
            error.OutOfMemory => return error.OutOfMemory,
            error.Fault => {
                b.restore(m);
                try c.fault(row, 0, .heap_types_undecoded);
                continue;
            },
        };
        _ = try c.adopt(row, .heap_types, head, m);
    }
    const own = firstVersion(b.section.items, b.@"opaque".items, b.version.items, b.pool.items);
    for (0..n) |i| {
        const row: u32 = @intCast(i);
        if (!tag.isLink(b.section.items[row].tag) or !c.isOpaque(row)) continue;
        const span = c.body(row);
        const m = b.mark();
        const decoded = try links.decode(b, b.pool.items[span.at..][0..span.len], span.at, row, governing(b, row, own));
        const d = decoded orelse {
            b.restore(m);
            try c.fault(row, 0, .link_undecoded);
            continue;
        };
        if (try c.adopt(row, .link_list, d.row, m)) {
            if (d.stop) |at| try c.fault(row, at, .link_stopped);
        }
    }
    for (0..n) |i| {
        const row: u32 = @intCast(i);
        if (b.section.items[row].tag != tag.dfds or !c.isOpaque(row)) continue;
        const k = ordinal(b, row);
        var map: u32 = rows.none;
        for (map_ordinals.items, 0..) |o, mi| {
            if (o == k) map = @intCast(mi);
        }
        const version = own orelse {
            try c.fault(row, 0, .data_space_no_context);
            continue;
        };
        if (map == rows.none) {
            try c.fault(row, 0, .data_space_no_context);
            continue;
        }
        const pool = b.type_map.items[map].pool;
        if (pool == rows.none) {
            try c.fault(row, 0, .data_space_no_context);
            continue;
        }
        const span = c.body(row);
        const m = b.mark();
        const decoded = try dataspace.decode(b, b.pool.items[span.at..][0..span.len], span.at, row, .{ .map = map, .pool = pool, .version = version }, &c.steps);
        const d = decoded orelse {
            b.restore(m);
            try c.fault(row, 0, .data_space_undecoded);
            continue;
        };
        if (try c.adopt(row, .data_space, d.row, m)) {
            if (d.fault_at) |at| try c.fault(row, at, .data_space_stopped);
        }
    }
    for (0..n) |i| {
        const row: u32 = @intCast(i);
        if (!c.isOpaque(row)) continue;
        const span = c.body(row);
        const m = b.mark();
        const head = declared.decode(b, b.section.items[row].tag, b.pool.items[span.at..][0..span.len], span.at, row, .{ .version = governing(b, row, own), .steps = &c.steps }) catch |e| switch (e) {
            error.OutOfMemory => return error.OutOfMemory,
            error.Fault => {
                b.restore(m);
                try c.fault(row, 0, .declared_undecoded);
                continue;
            },
        };
        const h = head orelse continue;
        _ = try c.adopt(row, h.table, h.row, m);
    }
    try compact(b, c.dropped.items);
}

fn compact(b: *Builder, dropped: []const bool) error{OutOfMemory}!void {
    const renumber = try gpa.alloc(u32, dropped.len);
    defer gpa.free(renumber);
    var kept: u32 = 0;
    for (dropped, 0..) |d, i| {
        renumber[i] = kept;
        if (!d) {
            b.@"opaque".items[kept] = b.@"opaque".items[i];
            kept += 1;
        }
    }
    b.@"opaque".shrinkRetainingCapacity(kept);
    for (b.section.items) |*s| {
        if (s.body_table == Table.@"opaque".id()) s.body = renumber[s.body];
    }
}
