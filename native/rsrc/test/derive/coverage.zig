const internal = @import("labwright_rsrc_internal");
const lw = internal.lw;
const std = @import("std");
const testing = std.testing;
const gpa = testing.allocator;
const rsrc = @import("../fixtures/rsrc.zig");
const Image = rsrc.Image;
const parseBytes = rsrc.parseBytes;

test "coverage gives each section's inflated body length and the bytes its rows hold undecoded" {
    const titl = [_]u8{ 3, 'a', 'b', 'c', 9 };
    const strg = [_]u8{ 0, 0, 0, 2, 'h', 'i', 0, 0 };
    const muid = [_]u8{ 0, 0, 0, 7, 0, 0, 0, 9, 1 };
    const libn = [_]u8{ 0, 0, 0, 2, 1, 'x', 2, 'y', 'z' };
    const vers = [_]u8{ 0x08, 0x60, 0x80, 0x00, 0, 0, 3, '8', '.', '6', 0 };
    const icon = [_]u8{1} ++ @as([127]u8, @splat(0));
    const image = try (Image{ .sections = &.{
        .{ .tag = "TITL", .payload = &titl },
        .{ .tag = "STRG", .payload = &strg },
        .{ .tag = "MUID", .payload = &muid },
        .{ .tag = "LIBN", .payload = &libn },
        .{ .tag = "vers", .payload = &vers },
        .{ .tag = "ICON", .payload = &icon },
    } }).build();
    defer gpa.free(image);
    const d = try parseBytes(image);
    defer d.release();
    const coverage = try d.rows(lw.Coverage);
    const lens = [_]usize{ titl.len, strg.len, muid.len, libn.len, vers.len, icon.len };
    const undecoded = [_]u32{ 1, 0, 1, 0, 0, 0 };
    try testing.expectEqual(lens.len, coverage.len);
    for (coverage, lens, undecoded, 0..) |c, len, u, k| {
        try testing.expectEqual(k, c.section.index());
        try testing.expectEqual(len, c.inflated_len);
        try testing.expectEqual(u, c.undecoded);
    }
}
