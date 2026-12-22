const std = @import("std");
const law = @import("law.zig");
const schema = @import("schema.zig");
const pinned = @import("digests.zig").pins;
const rows = law.rows;
const Table = law.Table;
const Doc = law.Doc;

pub const Digest = struct { rows: u64 = 0, hash: u64 = 0 };

pub const Pin = struct { table: []const u8, rows: u64, hash: u64 };

pub const Digests = [Table.count]Digest;

const Part = enum { plain, span, record_value };

const Piece = struct { offset: u16, size: u16, part: Part };

const max_pieces = 64;

const Plan = struct { pieces: [max_pieces]Piece = undefined, len: usize = 0, row_size: u16 = 0 };

var plans: [Table.count]Plan = @splat(.{});

pub fn plan() void {
    for (&plans, 0..) |*p, t| {
        const info = rows.describe(@intCast(t));
        p.row_size = info.row_size;
        for (info.fields) |f| {
            const part: Part = switch (f.type) {
                .span, .undecoded, .text, .classed => .span,
                else => if (t == Table.record.id() and std.mem.eql(u8, f.name, "value")) .record_value else .plain,
            };
            if (p.len > 0 and part == .plain and p.pieces[p.len - 1].part == .plain and p.pieces[p.len - 1].offset + p.pieces[p.len - 1].size == f.offset) {
                p.pieces[p.len - 1].size += f.size;
                continue;
            }
            if (p.len == max_pieces) std.debug.panic("{s} has more than {d} fields", .{ info.table, max_pieces });
            p.pieces[p.len] = .{ .offset = f.offset, .size = f.size, .part = part };
            p.len += 1;
        }
    }
}

const Sink = struct {
    hasher: std.hash.Wyhash = .init(0),
    buffer: [1 << 12]u8 = undefined,
    len: usize = 0,

    inline fn put(s: *Sink, bytes: []const u8) void {
        if (s.len + bytes.len > s.buffer.len) {
            s.flush();
            if (bytes.len > s.buffer.len) return s.hasher.update(bytes);
        }
        @memcpy(s.buffer[s.len..][0..bytes.len], bytes);
        s.len += bytes.len;
    }

    fn referred(s: *Sink, pool: []const u8, at: u32, len: u32) void {
        s.put(std.mem.asBytes(&len));
        if (@as(u64, at) + len > pool.len) return s.put(std.mem.asBytes(&at));
        s.put(pool[at..][0..len]);
    }

    fn flush(s: *Sink) void {
        s.hasher.update(s.buffer[0..s.len]);
        s.len = 0;
    }

    fn final(s: *Sink) u64 {
        s.flush();
        return s.hasher.final();
    }
};

fn tableHash(p: *const Plan, raw: []const u8, pool: []const u8) u64 {
    if (p.len == 1 and p.pieces[0].part == .plain and p.pieces[0].size == p.row_size) return std.hash.Wyhash.hash(0, raw);
    var sink: Sink = .{};
    var at: usize = 0;
    while (at < raw.len) : (at += p.row_size) {
        const row = raw[at..][0..p.row_size];
        for (p.pieces[0..p.len]) |piece| switch (piece.part) {
            .plain => sink.put(row[piece.offset..][0..piece.size]),
            .span => {
                const s = std.mem.bytesToValue(law.lw.BytesSpan, row[piece.offset..][0..@sizeOf(law.lw.BytesSpan)]);
                sink.referred(pool, s.at, s.len);
            },
            .record_value => {
                const r = std.mem.bytesToValue(law.types.Record, row[0..@sizeOf(law.types.Record)]);
                if (r.shape == .bytes) sink.referred(pool, r.value, r.extent) else sink.put(std.mem.asBytes(&r.value));
            },
        };
    }
    return sink.final();
}

fn add(into: *Digests, doc: ?*const Doc, t: usize) void {
    const table = Table.of(@intCast(t)).?;
    const raw = if (doc) |d| d.rowBytes(table) catch law.oom() else law.lw.catalogRowBytes(table);
    if (raw.len == 0) return;
    const pool = if (doc) |d| d.pool() else law.lw.catalogPool();
    const n = raw.len / plans[t].row_size;
    into[t].rows += n;
    into[t].hash +%= tableHash(&plans[t], raw, pool);
}

pub fn document(into: *Digests, doc: *const Doc) void {
    for (0..Table.count) |t| {
        if (law.layerOf(Table.of(@intCast(t)).?) != .catalog) add(into, doc, t);
    }
}

pub fn catalog(into: *Digests) void {
    for (0..Table.count) |t| {
        if (law.layerOf(Table.of(@intCast(t)).?) == .catalog) add(into, null, t);
    }
}

fn pinOf(name: []const u8) Digest {
    for (pinned) |p| {
        if (std.mem.eql(u8, p.table, name)) return .{ .rows = p.rows, .hash = p.hash };
    }
    return .{};
}

pub fn check(out: *std.Io.Writer, measured: *const Digests) !bool {
    var differing: usize = 0;
    for (measured, 0..) |m, t| {
        const name = @tagName(Table.of(@intCast(t)).?);
        const p = pinOf(name);
        if (p.rows == m.rows and p.hash == m.hash) continue;
        try out.print("FAIL  digest {s}: pinned {d} rows hash 0x{x:0>16}, measured {d} rows hash 0x{x:0>16}\n", .{ name, p.rows, p.hash, m.rows, m.hash });
        differing += 1;
    }
    for (pinned) |p| {
        if (std.meta.stringToEnum(Table, p.table) == null) {
            try out.print("FAIL  digest {s}: pinned, but no table has this name\n", .{p.table});
            differing += 1;
        }
    }
    if (differing == 0) try out.print("ok    digests of {d} tables as pinned\n", .{Table.count});
    return differing == 0;
}

pub fn write(io: std.Io, path: []const u8, measured: *const Digests, observed: *const law.Tallies) !void {
    var file = try std.Io.Dir.cwd().createFile(io, path, .{});
    defer file.close(io);
    var buffer: [1 << 12]u8 = undefined;
    var writer = file.writer(io, &buffer);
    const out = &writer.interface;
    try out.print("const Pin = @import(\"digest.zig\").Pin;\n\npub const pins = [_]Pin{{\n", .{});
    for (measured, 0..) |m, t| try out.print("    .{{ .table = \"{s}\", .rows = {d}, .hash = 0x{x:0>16} }},\n", .{ @tagName(Table.of(@intCast(t)).?), m.rows, m.hash });
    try out.print("}};\n\npub const unobserved = [_][]const u8{{\n", .{});
    try schema.writeUnobserved(out, observed);
    try out.print("}};\n", .{});
    try out.flush();
}
