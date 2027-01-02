//! DRAFT: The icon resources, in the Mac OS layouts: ICON at one bit per pixel, icl4 at four and icl8 at
//! eight, the rows top first, each left to right, the leftmost pixel in the high bits of its byte.

const std = @import("std");

const Icon = @import("../model/pictures.zig").Icon;

pub const tags = [_]struct { [4]u8, Icon.Depth }{ .{ "ICON".*, .one }, .{ "icl4".*, .four }, .{ "icl8".*, .eight } };

const pixels_len = Icon.side * Icon.side;

/// DRAFT: The depth of the icons of `tag`, or null when it holds none.
pub fn depthOf(tag: [4]u8) ?Icon.Depth {
    for (tags) |t| {
        if (std.mem.eql(u8, &t[0], &tag)) return t[1];
    }
    return null;
}

pub fn tagOf(depth: Icon.Depth) [4]u8 {
    for (tags) |t| {
        if (t[1] == depth) return t[0];
    }
    unreachable;
}

fn bits(depth: Icon.Depth) u4 {
    return @intCast(@backingInt(depth));
}

/// DRAFT: The pixels of an icon of `depth` whose body is `body`, or null when the body is not of its length.
pub fn decode(depth: Icon.Depth, body: []const u8) ?[pixels_len]u8 {
    const per_byte = 8 / @as(usize, bits(depth));
    if (body.len * per_byte != pixels_len) return null;
    var out: [pixels_len]u8 = undefined;
    const mask: u8 = @intCast((@as(u16, 1) << bits(depth)) - 1);
    for (&out, 0..) |*p, k| {
        const shift: u3 = @intCast(8 - @as(usize, bits(depth)) * (k % per_byte + 1));
        p.* = body[k / per_byte] >> shift & mask;
    }
    return out;
}

/// DRAFT: The body of `icon`, allocated with `gpa`.
pub fn encode(gpa: std.mem.Allocator, icon: *const Icon) error{ OutOfMemory, TooLarge }![]u8 {
    const per_byte = 8 / @as(usize, bits(icon.depth));
    const out = try gpa.alloc(u8, pixels_len / per_byte);
    @memset(out, 0);
    for (icon.pixels, 0..) |p, k| {
        if (icon.depth != .eight and p >> @intCast(bits(icon.depth)) != 0) return error.TooLarge;
        const shift: u3 = @intCast(8 - @as(usize, bits(icon.depth)) * (k % per_byte + 1));
        out[k / per_byte] |= p << shift;
    }
    return out;
}

test decode {
    var body: [pixels_len / 2]u8 = @splat(0);
    body[0] = 0x3f;

    const pixels = decode(.four, &body).?;

    try std.testing.expectEqual(3, pixels[0]);
    try std.testing.expectEqual(15, pixels[1]);
    const icon: Icon = .{ .id = 0, .name = .empty, .depth = .four, .pixels = pixels };
    const again = try encode(std.testing.allocator, &icon);
    defer std.testing.allocator.free(again);
    try std.testing.expectEqualSlices(u8, &body, again);
}
