//! DRAFT: The adopt rule: a section body that a decoder reads into rows is adopted, its section then naming
//! those rows, only when encoding the rows gives back the body's bytes exactly. Otherwise the rows are
//! dropped, the section stays opaque, and a fault says where the reading failed or the bytes differ.
const be32 = @import("bytes.zig").be32;
const Builder = @import("../Builder.zig");
const data_space = @import("data_space.zig");
const declared = @import("declared.zig");
const heap = @import("heap.zig");
const links = @import("links.zig");
const lw = @import("../labwright_rsrc.zig");
const maps = @import("maps.zig");
const std = @import("std");
const storage = @import("../storage.zig");
const types = @import("types.zig");
const Table = lw.Table;
const codes = @import("../catalog/codes.zig");
const Tag = codes.Tag;
const VersionWord = lw.fields.VersionWord;
const Reason = lw.Fault.Reason;
const BodyWriter = types.BodyWriter;

/// DRAFT: The kind of file that is a VI library.
pub const library: lw.fields.Fourcc = .of("LVAR");

/// DRAFT: The id of the `vers` section that holds the version that saved the file.
pub const saving_version_id = 4;

const version_len = 4;

/// DRAFT: The passes of `adoptAll`, each over the opaque sections it reads, in the order of what each needs
/// of those before it: the type pool that the type maps resolve in, the maps that the data spaces
/// walk, and last the declared sections, `vers` among them.
const Pass = enum {
    type_pool,
    type_map,
    heap_type_list,
    link_list,
    data_space,
    declared,

    fn table(comptime p: Pass) Table {
        return @field(Table, @tagName(p));
    }

    fn reads(comptime p: Pass, t: Tag) bool {
        if (p == .declared) return true;
        return std.mem.findScalar(Tag, comptime codes.tagsReadInto(p.table()), t) != null;
    }
};

pub const heads = blk: {
    var out: []const Table = &.{};
    for (std.meta.tags(Pass)) |p| {
        if (p != .declared) out = out ++ .{p.table()};
    }
    break :blk out[0..out.len].* ++ declared.heads;
};

/// DRAFT: Whether a section whose body table is `body_table` holds rows adopted from its bytes, which `encode` writes back.
pub fn isAdopted(body_table: Table) bool {
    return std.mem.findScalar(Table, &heads, body_table) != null;
}

pub fn encode(tb: *const types.RowSource, t: Table, row: u32, out: *BodyWriter) error{ OutOfMemory, Invalid }!void {
    const at = out.at();
    try encodeBody(tb, t, row, out);
    switch (t) {
        inline .heap_type_list, .data_space, .link_list, .picture => |k| try out.markField(k, row, .rest, out.at() - (try tb.one(k, row)).rest.len),
        // zlinter-disable-next-line require_exhaustive_enum_switch - only these tables hold a rest field
        else => {},
    }
    try out.mark(t, row, at);
}

fn encodeBody(tb: *const types.RowSource, body_table: Table, row: u32, out: *BodyWriter) error{ OutOfMemory, Invalid }!void {
    switch (body_table) {
        .type_pool => try types.encodePool(&tb.view, try tb.one(.type_pool, row), out),
        .type_map => try maps.encode(&tb.view, tb.get(.type_pool), tb.get(.type_map_entry), try tb.one(.type_map, row), out),
        .heap_type_list => try maps.encodeHeapTypes(&tb.view, tb.get(.type_pool), try tb.one(.heap_type_list, row), out),
        .data_space => try data_space.encode(&tb.view, try tb.one(.data_space, row), tb.get(.data_slot), out),
        .link_list => {
            if (row >= tb.get(.link_list).len) return error.Invalid;
            const v: links.View = .{ .view = &tb.view, .lists = tb.get(.link_list), .links = tb.get(.link), .parts = tb.get(.link_part) };
            try links.encode(&v, row, out);
        },
        // zlinter-disable-next-line require_exhaustive_enum_switch - every other body table is a declared section
        else => |t| try declared.encode(tb, t, row, out),
    }
}

const Adopter = struct {
    b: *Builder,
    out: BodyWriter,
    steps: u64 = data_space.max_steps,
    dropped: std.ArrayList(bool) = .empty,

    fn deinit(c: *Adopter) void {
        const gpa = c.b.gpa;
        c.out.deinit();
        c.dropped.deinit(gpa);
    }

    fn body(c: *Adopter, row: u32) lw.fields.Span.Undecoded {
        return c.b.tables.section.items[row].body.at(c.b.tables.@"opaque".items).bytes;
    }

    fn isOpaque(c: *Adopter, row: u32) bool {
        return c.b.tables.section.items[row].body_table == .@"opaque";
    }

    fn fault(c: *Adopter, row: u32, at: usize, reason: Reason) error{OutOfMemory}!void {
        const gpa = c.b.gpa;
        try c.b.tables.fault.append(gpa, .{ .section = .of(row), .at = @intCast(at), .reason = reason });
    }

    fn tried(c: *Adopter, row: u32, m: Builder.Marks, result: anytype, reason: Reason) error{OutOfMemory}!?@typeInfo(@TypeOf(result)).error_union.payload {
        return result catch |e| switch (e) {
            error.OutOfMemory => return error.OutOfMemory,
            error.Fault => {
                c.b.restore(m);
                try c.fault(row, 0, reason);
                return null;
            },
        };
    }

    fn adopt(c: *Adopter, row: u32, table: Table, head: u32, m: Builder.Marks) error{OutOfMemory}!bool {
        const span = c.body(row);
        const data = c.b.pool.items[span.at..][0..span.len];
        c.out.clearRetainingCapacity();
        try c.out.ensureTotalCapacity(data.len);
        const tb = types.RowSource.ofBuilder(c.b);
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

fn readPass(c: *Adopter, comptime pass: Pass, row: u32, found: *Found) error{OutOfMemory}!void {
    const gpa = c.b.gpa;
    const b = c.b;
    const span = c.body(row);
    const bytes = b.pool.items[span.at..][0..span.len];
    switch (pass) {
        .type_pool => {
            const m = b.mark();
            const head = try c.tried(row, m, types.decodePool(b, bytes, span.at, row), .types_undecoded) orelse return;
            if (try c.adopt(row, .type_pool, head, m) and found.file_pool == null) found.file_pool = head;
        },
        .type_map => {
            const m = b.mark();
            const head = try c.tried(row, m, maps.decode(b, bytes, span.at, row, found.file_pool), .type_map_undecoded) orelse return;
            if (try c.adopt(row, .type_map, head, m)) try found.map_ordinals.append(gpa, ordinal(b, row));
        },
        .heap_type_list => {
            const m = b.mark();
            const head = try c.tried(row, m, maps.decodeHeapTypes(b, bytes, span.at, row), .heap_type_list_undecoded) orelse return;
            _ = try c.adopt(row, .heap_type_list, head, m);
        },
        .link_list => {
            const m = b.mark();
            const d = (try links.decode(b, bytes, span.at, row, governing(b, row, found.own))) orelse {
                b.restore(m);
                return c.fault(row, 0, .link_undecoded);
            };
            if (try c.adopt(row, .link_list, d.row, m)) {
                if (d.stop) |at| try c.fault(row, at, .link_stopped);
            }
        },
        .data_space => {
            const k = ordinal(b, row);
            var map: ?u32 = null;
            for (found.map_ordinals.items, 0..) |o, mi| {
                if (o == k) map = @intCast(mi);
            }
            const version = found.own orelse return c.fault(row, 0, .data_space_no_context);
            const map_row = map orelse return c.fault(row, 0, .data_space_no_context);
            const pool = b.tables.type_map.items[map_row].pool.index() orelse return c.fault(row, 0, .data_space_no_context);
            const m = b.mark();
            const d = (try data_space.decode(b, bytes, span.at, row, .{ .map = map_row, .pool = pool, .version = version }, &c.steps)) orelse {
                b.restore(m);
                return c.fault(row, 0, .data_space_undecoded);
            };
            if (try c.adopt(row, .data_space, d.row, m)) {
                if (d.fault_at) |at| try c.fault(row, at, .data_space_stopped);
            }
        },
        .declared => {
            const m = b.mark();
            const head = try c.tried(row, m, declared.decode(b, b.tables.section.items[row].tag, bytes, span.at, row, .{ .version = governing(b, row, found.own), .steps = &c.steps }), .declared_undecoded) orelse return;
            const h = head orelse return;
            _ = try c.adopt(row, h.table, h.row, m);
        },
    }
}

fn mismatchAt(a: []const u8, b: []const u8) usize {
    return std.mem.findDiff(u8, a, b) orelse @min(a.len, b.len);
}

fn ordinal(b: *const Builder, row: u32) u32 {
    var k: u32 = 0;
    var r = row;
    while (r > 0 and b.tables.section.items[r - 1].tag == b.tables.section.items[row].tag) : (r -= 1) k += 1;
    return k;
}

/// DRAFT: The opaque bodies of a parse not yet adopted, from which `firstVersion` reads a `vers` section that is still opaque.
pub const OpaqueBodies = struct { opaques: []const lw.Opaque, pool: []const u8 };

/// DRAFT: The version word of the first `vers` section of `sections`: its `version` row, or the first word of
/// its body while it is opaque and `bodies` holds that body; null when it has neither.
pub fn firstVersion(sections: []const lw.Section, versions: []const lw.Version, bodies: ?OpaqueBodies) ?VersionWord {
    for (sections) |s| {
        if (s.tag != codes.tagOf(.vers)) continue;
        if (s.body_table == .version) return s.body.at(versions).version;
        const o = bodies orelse return null;
        if (s.body_table != .@"opaque") return null;
        const span = s.body.at(o.opaques).bytes;
        if (span.len < version_len) return null;
        return @fromBackingInt(@intCast(be32(o.pool, span.at)));
    }
    return null;
}

/// DRAFT: The version word that governs the reading of section `row`: the file's own, or in a library the
/// version of the file the library holds under the same id.
fn governing(b: *const Builder, row: u32, own: ?VersionWord) ?VersionWord {
    if (b.tables.file.items.len == 0 or b.tables.file.items[0].kind != library) return own;
    const id = b.tables.section.items[row].id;
    for (b.tables.section.items) |s| {
        if (s.tag != codes.tagOf(.UCRF) or s.id != id) continue;
        if (s.body_table != .file) return null;
        const inner = s.body.at(b.inners.items);
        return firstVersion(storage.held(inner, lw.Section), storage.held(inner, lw.Version), .{ .opaques = storage.held(inner, lw.Opaque), .pool = storage.storedPool(inner) });
    }
    return null;
}

/// DRAFT: What the passes of `adoptAll` hand to the passes after them.
const Found = struct {
    /// DRAFT: the first type pool adopted
    file_pool: ?u32 = null,
    /// DRAFT: the ordinal among the type-map sections of each type map adopted, by row
    map_ordinals: std.ArrayList(u32) = .empty,
    own: ?VersionWord,
};

const pre80_p_heaps = [_]Tag{ codes.tagOf(.BDHP), codes.tagOf(.FPHP) };

/// DRAFT: Decodes the sections a parse has read as spans: adopts each opaque body whose rows encode to its
/// bytes, frames the records of each pre-9.0 c-heap, and marks the older forms not derived.
pub fn decodeSections(b: *Builder, scopes: *std.ArrayList(u32)) error{ OutOfMemory, TooLarge }!void {
    const gpa = b.gpa;
    try all(b);
    try heap.framePre90C(b, scopes);
    for (b.tables.c_heap.items) |h| try b.tables.fault.append(gpa, .{ .section = h.section, .at = 0, .reason = .older_form_not_derived });
    for (b.tables.section.items, 0..) |s, i| {
        if (std.mem.findScalar(Tag, &pre80_p_heaps, s.tag) != null) try b.tables.fault.append(gpa, .{ .section = .of(i), .at = 0, .reason = .older_form_not_derived });
    }
}

/// DRAFT: Tries every opaque section of the parse against the decoder for its tag, and adopts each whose rows encode to its bytes.
fn all(b: *Builder) error{OutOfMemory}!void {
    const gpa = b.gpa;
    var c: Adopter = .{ .b = b, .out = .{ .gpa = b.gpa } };
    defer c.deinit();
    try c.dropped.appendNTimes(gpa, false, b.tables.@"opaque".items.len);
    var found: Found = .{ .own = firstVersion(b.tables.section.items, b.tables.version.items, .{ .opaques = b.tables.@"opaque".items, .pool = b.pool.items }) };
    defer found.map_ordinals.deinit(gpa);
    const n: u32 = @intCast(b.tables.section.items.len);
    inline for (comptime std.meta.tags(Pass)) |pass| {
        for (0..n) |i| {
            const row: u32 = @intCast(i);
            if (!c.isOpaque(row) or !pass.reads(b.tables.section.items[row].tag)) continue;
            try readPass(&c, pass, row, &found);
        }
    }
    try compact(b, c.dropped.items);
}

fn compact(b: *Builder, dropped: []const bool) error{OutOfMemory}!void {
    const gpa = b.gpa;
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
