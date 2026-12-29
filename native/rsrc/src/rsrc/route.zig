//! DRAFT: The compressed wire table: a wire's route as LabVIEW stores it. A count of points, then, for a path
//! whose route stores no marks, the direction it starts in; otherwise a count of marks, the marks and the
//! directions it starts in. Then one byte per turn and one length per run: a byte, or 0xff and a big-endian
//! half-word for a length of 255 or more.

const std = @import("std");

const geometry = @import("../model/geometry.zig");
const Headings = geometry.Headings;
const Route = geometry.Route;
const Turn = geometry.Route.Turn;

const wide = 0xff;
/// DRAFT: The most bytes a route takes: 255 points, 255 marks, and every length wide.
pub const max_len = 2 + 255 + 1 + 253 + 3 * 254;

/// DRAFT: The route `bytes` store, its marks and runs allocated with `into`, an allocator or anything that allocates
/// as its `alloc` does, or null where they store none `encode` writes back to the same bytes.
pub fn decode(into: anytype, bytes: []const u8) error{OutOfMemory}!?Route {
    if (bytes.len == 0) return null;
    const n = bytes[0];
    if (n == 1 and bytes.len == 1) return .{ .shape = .point };
    if (n < 2 or bytes.len < 2) return null;
    if (@popCount(bytes[1]) == 1 and bytes[1] < 0x10) {
        if (try body(into, bytes[1..], n, &.{})) |r| {
            if (r.shape == .path) return r;
        }
    }
    const k = bytes[1];
    if (bytes.len < 2 + @as(usize, k)) return null;
    return body(into, bytes[2 + @as(usize, k) ..], n, bytes[2..][0..k]);
}

fn body(into: anytype, b: []const u8, n: u8, marks: []const u8) error{OutOfMemory}!?Route {
    if (b.len < n - 1) return null;
    const start: Headings = @bitCast(b[0]);
    if (start.unknown_4 != 0 or b[0] == 0) return null;
    const turns = try into.alloc(Turn, n - 2);
    for (turns, b[1 .. n - 1]) |*t, x| t.* = std.enums.fromInt(Turn, x) orelse return null;
    var count: usize = 0;
    var at: usize = n - 1;
    while (at < b.len) : (count += 1) at += if (b[at] == wide) 3 else 1;
    if (at != b.len or (count != n - 2 and count != n - 1)) return null;
    const lengths = try into.alloc(u16, count);
    at = n - 1;
    for (lengths) |*l| {
        if (b[at] == wide) {
            l.* = std.mem.readInt(u16, b[at + 1 ..][0..2], .big);
            at += 3;
        } else {
            l.* = b[at];
            at += 1;
        }
    }
    const own_marks = try into.alloc(u8, marks.len);
    @memcpy(own_marks, marks);
    return .{ .shape = if (count == n - 2) .path else .tree, .start = start, .marks = .of(own_marks), .turns = .of(turns), .lengths = .of(lengths) };
}

/// DRAFT: The bytes of `r`, written to `buf`; empty for a route of shape none.
pub fn encode(r: Route, buf: *[max_len]u8) []const u8 {
    var at: usize = 0;
    switch (r.shape) {
        .none => return buf[0..0],
        .point => {
            buf[0] = 1;
            return buf[0..1];
        },
        .path, .tree => {},
    }
    buf[0] = @intCast(r.turns.len + 2);
    at = 1;
    if (r.shape == .tree or r.marks.len != 0) {
        buf[1] = @intCast(r.marks.len);
        @memcpy(buf[2..][0..r.marks.len], r.marks.items());
        at = 2 + r.marks.len;
    }
    buf[at] = @bitCast(r.start);
    at += 1;
    for (r.turns.items()) |t| {
        buf[at] = @backingInt(t);
        at += 1;
    }
    for (r.lengths.items()) |l| {
        if (l < wide) {
            buf[at] = @intCast(l);
            at += 1;
        } else {
            buf[at] = wide;
            std.mem.writeInt(u16, buf[at + 1 ..][0..2], l, .big);
            at += 3;
        }
    }
    return buf[0..at];
}

/// DRAFT: Whether `r` is a route `encode` writes, so that `decode` reads it back: a path of one length per
/// turn, a tree of one more, each of at most 255 points and marks.
pub fn fits(r: Route) bool {
    return switch (r.shape) {
        .none, .point => r.turns.len == 0 and r.lengths.len == 0 and r.marks.len == 0,
        .path => r.lengths.len == r.turns.len and r.turns.len <= 253 and r.marks.len <= 255,
        .tree => r.lengths.len == r.turns.len + 1 and r.turns.len <= 253 and r.marks.len <= 255,
    };
}

fn expectRoundTrip(bytes: []const u8, shape: Route.Shape) !void {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    var buf: [max_len]u8 = undefined;

    const r = (try decode(arena.allocator(), bytes)).?;

    try std.testing.expectEqual(shape, r.shape);
    try std.testing.expect(fits(r));
    try std.testing.expectEqualSlices(u8, bytes, encode(r, &buf));
}

test decode {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();

    const path = (try decode(arena.allocator(), "\x04\x08\x00\x01\x0c\xff\x01\x2c")).?;
    const tree = (try decode(arena.allocator(), "\x04\x00\x08\x05\x03\x1c\x1e\x4c")).?;

    try std.testing.expect(path.start.right);
    try std.testing.expectEqualSlices(Turn, &.{ .positive, .negative }, path.turns.items());
    try std.testing.expectEqualSlices(u16, &.{ 12, 300 }, path.lengths.items());
    try std.testing.expectEqualSlices(Turn, &.{ .down_right, .back }, tree.turns.items());
    try std.testing.expectEqual(3, tree.lengths.len);
    try std.testing.expectEqual(null, try decode(arena.allocator(), "\x03\x08\x09\x01"));
    try expectRoundTrip("\x01", .point);
    try expectRoundTrip("\x03\x01\x01\x08\x00\xff\x02\xae", .path);
    try expectRoundTrip("\x05\x01\x01\x08\x00\x02\x00\x89\x94\x16\xbb", .tree);
}
