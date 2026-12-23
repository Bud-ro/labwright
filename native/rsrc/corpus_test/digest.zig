const internal = @import("labwright_rsrc_internal");
const law = @import("law.zig");
const lw = internal.lw;
const pinned = @import("digests.zig");
const schema = @import("schema.zig");
const std = @import("std");
const rows = law.rows;
const Table = lw.Table;
const Doc = lw.Doc;

pub const TablePin = struct { table: []const u8, rows: u64 };

pub const FieldPin = struct { field: []const u8, hash: u64 };

const max_fields = 64;

const Sums = struct { rows: u64 = 0, fields: [max_fields]u64 = @splat(0) };

pub const Measured = [Table.count]Sums;

const Part = enum { plain, span, record_value };

const Piece = struct { offset: u16, size: u16, part: Part };

const Plan = struct { pieces: [max_fields]Piece = undefined, len: usize = 0, row_size: u16 = 0 };

var plans: [Table.count]Plan = @splat(.{});

const row_step: u64 = 0x9e3779b97f4a7c15;
const mix_factor: u64 = 0xbf58476d1ce4e5b9;
const word_bytes = 8;

pub fn plan() void {
    for (&plans, 0..) |*p, t| {
        const info = rows.describe(@intCast(t));
        if (info.fields.len > max_fields) std.debug.panic("{s} has more than {d} fields", .{ info.table, max_fields });
        p.row_size = info.row_size;
        p.len = info.fields.len;
        for (info.fields, p.pieces[0..p.len]) |f, *piece| piece.* = .{ .offset = f.offset, .size = f.size, .part = switch (f.type) {
            .span, .undecoded, .text, .classed => .span,
            else => if (t == Table.record.id() and std.mem.eql(u8, f.name, "value")) .record_value else .plain,
        } };
    }
}

inline fn mix(x: u64) u64 {
    const product = @as(u128, x) * mix_factor;
    return @truncate(product ^ product >> 64);
}

inline fn word(bytes: []const u8) u64 {
    return switch (bytes.len) {
        1 => bytes[0],
        2 => std.mem.readInt(u16, bytes[0..2], .little),
        4 => std.mem.readInt(u32, bytes[0..4], .little),
        8 => std.mem.readInt(u64, bytes[0..8], .little),
        else => {
            var v: u64 = 0;
            for (bytes, 0..) |b, k| v |= @as(u64, b) << @intCast(8 * k);
            return v;
        },
    };
}

fn referred(pool: []const u8, at: u32, len: u32) u64 {
    if (@as(u64, at) + len > pool.len) return mix(@as(u64, at) << 32 | len);
    return std.hash.Wyhash.hash(len, pool[at..][0..len]);
}

fn wide(bytes: []const u8) u64 {
    var v: u64 = 0;
    var at: usize = 0;
    while (at < bytes.len) : (at += word_bytes) v = mix(v ^ word(bytes[at..@min(bytes.len, at + word_bytes)]));
    return v;
}

fn column(comptime part: Part, comptime size: u16, piece: Piece, raw: []const u8, row_size: u16, pool: []const u8) u64 {
    var sum: u64 = 0;
    var seed: u64 = 0;
    var at: usize = 0;
    while (at < raw.len) : (at += row_size) {
        seed +%= row_step;
        const bytes = raw[at + piece.offset ..][0..piece.size];
        const v = switch (part) {
            .plain => if (size == 0) wide(bytes) else word(bytes[0..size]),
            .span => s: {
                const s = std.mem.bytesToValue(lw.fields.Span.Bytes, bytes[0..@sizeOf(lw.fields.Span.Bytes)]);
                break :s referred(pool, s.at, s.len);
            },
            .record_value => r: {
                const r = std.mem.bytesToValue(lw.heaps.Record, raw[at..][0..@sizeOf(lw.heaps.Record)]);
                break :r if (r.shape == .bytes) referred(pool, r.value, r.extent) else r.value;
            },
        };
        sum +%= mix(seed ^ v);
    }
    return sum;
}

fn fieldSum(piece: Piece, raw: []const u8, row_size: u16, pool: []const u8) u64 {
    return switch (piece.part) {
        .plain => switch (piece.size) {
            inline 1, 2, 4, 8 => |size| column(.plain, size, piece, raw, row_size, pool),
            else => column(.plain, 0, piece, raw, row_size, pool),
        },
        inline .span, .record_value => |part| column(part, 0, piece, raw, row_size, pool),
    };
}

fn add(into: *Measured, doc: ?*const Doc, t: usize) u64 {
    const table = Table.of(@intCast(t)).?;
    const raw = if (doc) |d| d.rowBytes(table) catch law.oom() else lw.catalog.rowBytes(table);
    if (raw.len == 0) return 0;
    const pool = if (doc) |d| d.pool() else lw.catalog.pool();
    const p = &plans[t];
    const n = raw.len / p.row_size;
    into[t].rows += n;
    var file = mix(@as(u64, t) << 32 ^ n);
    for (into[t].fields[0..p.len], p.pieces[0..p.len], 0..) |*field, piece, f| {
        const sum = fieldSum(piece, raw, p.row_size, pool);
        field.* +%= sum;
        file +%= mix(sum ^ (@as(u64, t) << 32 | f));
    }
    return file;
}

/// DRAFT: Adds the rows of the document's stored and derived tables to `into`, and returns the digest of those rows alone.
pub fn document(into: *Measured, doc: *const Doc) u64 {
    var file: u64 = 0;
    for (0..Table.count) |t| {
        if (law.layerOf(Table.of(@intCast(t)).?) != .catalog) file +%= add(into, doc, t);
    }
    return file;
}

pub fn catalog(into: *Measured) void {
    for (0..Table.count) |t| {
        if (law.layerOf(Table.of(@intCast(t)).?) == .catalog) _ = add(into, null, t);
    }
}

fn pinnedRows(table: []const u8) ?u64 {
    for (pinned.tables) |p| if (std.mem.eql(u8, p.table, table)) return p.rows;
    return null;
}

fn pinnedHash(table: []const u8, field: []const u8) ?u64 {
    for (pinned.fields) |p| {
        if (p.field.len == table.len + 1 + field.len and std.mem.startsWith(u8, p.field, table) and p.field[table.len] == '.' and std.mem.endsWith(u8, p.field, field)) return p.hash;
    }
    return null;
}

fn isField(name: []const u8) bool {
    const dot = std.mem.findScalar(u8, name, '.') orelse return false;
    const t = std.meta.stringToEnum(Table, name[0..dot]) orelse return false;
    for (rows.describe(t.id()).fields) |f| if (std.mem.eql(u8, f.name, name[dot + 1 ..])) return true;
    return false;
}

pub fn check(out: *std.Io.Writer, measured: *const Measured) !bool {
    var differing: usize = 0;
    var fields: usize = 0;
    for (measured, 0..) |m, t| {
        const table = @tagName(Table.of(@intCast(t)).?);
        const p = pinnedRows(table);
        if (p != m.rows) {
            try out.print("FAIL  digest {s}: pinned {?d} rows, measured {d}\n", .{ table, p, m.rows });
            differing += 1;
        }
        for (rows.describe(@intCast(t)).fields, m.fields[0..plans[t].len]) |f, hash| {
            fields += 1;
            const h = pinnedHash(table, f.name);
            if (h == hash) continue;
            try out.print("FAIL  digest {s}.{s}: pinned {?x}, measured 0x{x:0>16}\n", .{ table, f.name, h, hash });
            differing += 1;
        }
    }
    for (pinned.tables) |p| if (std.meta.stringToEnum(Table, p.table) == null) {
        try out.print("FAIL  digest {s}: pinned, but no table has this name\n", .{p.table});
        differing += 1;
    };
    for (pinned.fields) |p| if (!isField(p.field)) {
        try out.print("FAIL  digest {s}: pinned, but no field has this name\n", .{p.field});
        differing += 1;
    };
    if (differing == 0) try out.print("ok    digests of {d} tables and {d} fields as pinned\n", .{ Table.count, fields });
    return differing == 0;
}

/// DRAFT: Prints the row count of every stored and derived table that has rows, and the digest of each of its fields.
pub fn print(out: *std.Io.Writer, measured: *const Measured) !void {
    for (measured, 0..) |m, t| {
        if (m.rows == 0 or law.layerOf(Table.of(@intCast(t)).?) == .catalog) continue;
        const table = @tagName(Table.of(@intCast(t)).?);
        try out.print("digest {s} rows {d}\n", .{ table, m.rows });
        for (rows.describe(@intCast(t)).fields, m.fields[0..plans[t].len]) |f, hash| try out.print("digest {s}.{s} 0x{x:0>16}\n", .{ table, f.name, hash });
    }
}

pub fn write(io: std.Io, path: []const u8, measured: *const Measured, observed: *const law.Tallies) !void {
    var file = try std.Io.Dir.cwd().createFile(io, path, .{});
    defer file.close(io);
    var buffer: [1 << 12]u8 = undefined;
    var writer = file.writer(io, &buffer);
    const out = &writer.interface;
    try out.print("const digest = @import(\"digest.zig\");\n\npub const tables = [_]digest.TablePin{{\n", .{});
    for (measured, 0..) |m, t| try out.print("    .{{ .table = \"{s}\", .rows = {d} }},\n", .{ @tagName(Table.of(@intCast(t)).?), m.rows });
    try out.print("}};\n\npub const fields = [_]digest.FieldPin{{\n", .{});
    for (measured, 0..) |m, t| {
        for (rows.describe(@intCast(t)).fields, m.fields[0..plans[t].len]) |f, hash| try out.print("    .{{ .field = \"{s}.{s}\", .hash = 0x{x:0>16} }},\n", .{ @tagName(Table.of(@intCast(t)).?), f.name, hash });
    }
    try out.print("}};\n\npub const unobserved = [_][]const u8{{\n", .{});
    try schema.writeUnobserved(out, observed);
    try out.print("}};\n", .{});
    try out.flush();
}
