const std = @import("std");
const api = @import("../api.zig");
const rules = @import("../rules.zig");
const doc_file = @import("../doc.zig");
const types = @import("types.zig");
const maps = @import("maps.zig");
const links = @import("links.zig");
const dataspace = @import("data_space.zig");
const declared = @import("declared.zig");
const Builder = doc_file.Builder;
const Doc = doc_file.Doc;
const Table = api.Table;
const Tag = api.Key(.tag, api.Fourcc);
const Reason = rules.FaultReason;
const gpa = doc_file.gpa;
pub const Out = types.Out;

pub const tag = struct {
    pub const vctp: Tag = .of("VCTP");
    pub const tm80: Tag = .of("TM80");
    pub const dthp: Tag = .of("DTHP");
    pub const dfds: Tag = .of("DFDS");
    pub const vers: Tag = .of("vers");
    pub const ucrf: Tag = .of("UCRF");
    pub const library: api.Fourcc = .of("LVAR");
    pub const link_tags = [_]Tag{ .of("LIvi"), .of("LIbd"), .of("LIfp"), .of("LIds") };

    pub fn isLink(t: Tag) bool {
        return std.mem.indexOfScalar(Tag, &link_tags, t) != null;
    }
};

pub const version_len = 4;

pub const Tables = struct {
    t: types.View,
    builder: ?*const Builder = null,
    doc: ?*const Doc = null,

    pub fn ofBuilder(b: *const Builder) Tables {
        return .{ .t = .{ .types = b.tables.type.items, .words = b.tables.word.items, .texts = b.tables.text.items, .pool = b.pool.items, .overrides = &b.overrides }, .builder = b };
    }

    pub fn ofDoc(doc: *const Doc, overrides: *const doc_file.Overrides) Tables {
        return .{ .t = .{ .types = doc.get(.type), .words = doc.get(.word), .texts = doc.get(.text), .pool = doc.poolBytes(), .overrides = overrides }, .doc = doc };
    }

    pub fn get(tb: *const Tables, comptime t: Table) []const api.Row(t) {
        if (tb.builder) |b| return @field(b.tables, @tagName(t)).items;
        return tb.doc.?.get(t);
    }

    pub fn one(tb: *const Tables, comptime t: Table, row: u32) error{Invalid}!api.Row(t) {
        const all = tb.get(t);
        return if (row < all.len) all[row] else error.Invalid;
    }
};

pub const heads = [_]Table{ .type_pool, .type_map, .heap_type_list, .data_space, .link_list } ++ declared.heads;

pub fn isTyped(body_table: Table) bool {
    return std.mem.indexOfScalar(Table, &heads, body_table) != null;
}

pub fn encode(tb: *const Tables, t: Table, row: u32, out: *Out) error{ OutOfMemory, Invalid }!void {
    const at = out.at();
    try encodeBody(tb, t, row, out);
    switch (t) {
        inline .heap_type_list, .data_space, .link_list, .picture => |k| try out.markField(k, row, "rest", out.at() - (try tb.one(k, row)).rest.len),
        else => {},
    }
    try out.mark(t, row, at);
}

fn encodeBody(tb: *const Tables, body_table: Table, row: u32, out: *Out) error{ OutOfMemory, Invalid }!void {
    switch (body_table) {
        .type_pool => try types.encodePool(&tb.t, try tb.one(.type_pool, row), out),
        .type_map => try maps.encodeMap(&tb.t, tb.get(.type_pool), tb.get(.type_map_entry), try tb.one(.type_map, row), out),
        .heap_type_list => try maps.encodeHeapTypes(&tb.t, tb.get(.type_pool), try tb.one(.heap_type_list, row), out),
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

    fn body(c: *Converter, row: u32) api.table.Undecoded {
        return c.b.tables.section.items[row].body.at(c.b.tables.@"opaque".items).bytes;
    }

    fn isOpaque(c: *Converter, row: u32) bool {
        return c.b.tables.section.items[row].body_table == .@"opaque";
    }

    fn fault(c: *Converter, row: u32, at: usize, reason: Reason) error{OutOfMemory}!void {
        try c.b.tables.fault.append(gpa, .{ .section = .of(row), .at = @intCast(at), .reason = reason });
    }

    fn tried(c: *Converter, row: u32, m: Builder.Marks, result: anytype, reason: Reason) error{OutOfMemory}!?@typeInfo(@TypeOf(result)).error_union.payload {
        return result catch |e| switch (e) {
            error.OutOfMemory => return error.OutOfMemory,
            error.Fault => {
                c.b.restore(m);
                try c.fault(row, 0, reason);
                return null;
            },
        };
    }

    fn adopt(c: *Converter, row: u32, table: Table, head: u32, m: Builder.Marks) error{OutOfMemory}!bool {
        const span = c.body(row);
        const data = c.b.pool.items[span.at..][0..span.len];
        c.out.clearRetainingCapacity();
        try c.out.ensureTotalCapacity(gpa, data.len);
        const tb = Tables.ofBuilder(c.b);
        const ok = if (encode(&tb, table, head, &c.out)) |_| std.mem.eql(u8, c.out.list.items, data) else |e| switch (e) {
            error.OutOfMemory => return error.OutOfMemory,
            error.Invalid => false,
        };
        if (!ok) {
            c.b.restore(m);
            try c.fault(row, mismatchAt(c.out.list.items, data), .reencode_differs);
            return false;
        }
        c.dropped.items[c.b.tables.section.items[row].body.index()] = true;
        c.b.tables.section.items[row].body_table = table;
        c.b.tables.section.items[row].body = .of(head);
        return true;
    }
};

fn mismatchAt(a: []const u8, b: []const u8) usize {
    return std.mem.indexOfDiff(u8, a, b) orelse @min(a.len, b.len);
}

fn ordinal(b: *const Builder, row: u32) u32 {
    var k: u32 = 0;
    var r = row;
    while (r > 0 and b.tables.section.items[r - 1].tag == b.tables.section.items[row].tag) : (r -= 1) k += 1;
    return k;
}

fn firstVersion(sections: []const api.Section, opaques: []const api.Opaque, versions: []const api.Version, pool: []const u8) ?u32 {
    for (sections) |s| {
        if (s.tag != tag.vers) continue;
        if (s.body_table == .version) return @backingInt(s.body.at(versions).version);
        if (s.body_table != .@"opaque") return null;
        const span = s.body.at(opaques).bytes;
        if (span.len < version_len) return null;
        return std.mem.readInt(u32, pool[span.at..][0..version_len], .big);
    }
    return null;
}

fn governing(b: *const Builder, row: u32, own: ?u32) ?u32 {
    if (b.tables.file.items.len == 0 or b.tables.file.items[0].kind != tag.library) return own;
    const id = b.tables.section.items[row].id;
    for (b.tables.section.items) |s| {
        if (s.tag != tag.ucrf or s.id != id) continue;
        if (s.body_table != .file) return null;
        const inner = s.body.at(b.inners.items);
        return firstVersion(inner.get(.section), inner.get(.@"opaque"), inner.get(.version), inner.poolBytes());
    }
    return null;
}

pub fn convert(b: *Builder) error{OutOfMemory}!void {
    var c: Converter = .{ .b = b };
    defer c.deinit();
    try c.dropped.appendNTimes(gpa, false, b.tables.@"opaque".items.len);
    const n: u32 = @intCast(b.tables.section.items.len);
    var file_pool: ?u32 = null;
    for (0..n) |i| {
        const row: u32 = @intCast(i);
        if (b.tables.section.items[row].tag != tag.vctp or !c.isOpaque(row)) continue;
        const span = c.body(row);
        const m = b.mark();
        const head = try c.tried(row, m, types.decodePool(b, b.pool.items[span.at..][0..span.len], span.at, row), .types_undecoded) orelse continue;
        if (try c.adopt(row, .type_pool, head, m) and file_pool == null) file_pool = head;
    }
    var map_ordinals: std.ArrayList(u32) = .empty;
    defer map_ordinals.deinit(gpa);
    for (0..n) |i| {
        const row: u32 = @intCast(i);
        if (b.tables.section.items[row].tag != tag.tm80 or !c.isOpaque(row)) continue;
        const span = c.body(row);
        const m = b.mark();
        const head = try c.tried(row, m, maps.decodeMap(b, b.pool.items[span.at..][0..span.len], span.at, row, file_pool), .type_map_undecoded) orelse continue;
        if (try c.adopt(row, .type_map, head, m)) try map_ordinals.append(gpa, ordinal(b, row));
    }
    for (0..n) |i| {
        const row: u32 = @intCast(i);
        if (b.tables.section.items[row].tag != tag.dthp or !c.isOpaque(row)) continue;
        const span = c.body(row);
        const m = b.mark();
        const head = try c.tried(row, m, maps.decodeHeapTypes(b, b.pool.items[span.at..][0..span.len], span.at, row), .heap_type_list_undecoded) orelse continue;
        _ = try c.adopt(row, .heap_type_list, head, m);
    }
    const own = firstVersion(b.tables.section.items, b.tables.@"opaque".items, b.tables.version.items, b.pool.items);
    for (0..n) |i| {
        const row: u32 = @intCast(i);
        if (!tag.isLink(b.tables.section.items[row].tag) or !c.isOpaque(row)) continue;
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
        if (b.tables.section.items[row].tag != tag.dfds or !c.isOpaque(row)) continue;
        const k = ordinal(b, row);
        var found: ?u32 = null;
        for (map_ordinals.items, 0..) |o, mi| {
            if (o == k) found = @intCast(mi);
        }
        const version = own orelse {
            try c.fault(row, 0, .data_space_no_context);
            continue;
        };
        const map = found orelse {
            try c.fault(row, 0, .data_space_no_context);
            continue;
        };
        const pool = b.tables.type_map.items[map].pool.index() orelse {
            try c.fault(row, 0, .data_space_no_context);
            continue;
        };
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
        const head = try c.tried(row, m, declared.decode(b, b.tables.section.items[row].tag, b.pool.items[span.at..][0..span.len], span.at, row, .{ .version = governing(b, row, own), .steps = &c.steps }), .declared_undecoded) orelse continue;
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
            b.tables.@"opaque".items[kept] = b.tables.@"opaque".items[i];
            kept += 1;
        }
    }
    b.tables.@"opaque".shrinkRetainingCapacity(kept);
    for (b.tables.section.items) |*s| {
        if (s.body_table == .@"opaque") s.body = .of(renumber[s.body.index()]);
    }
}
