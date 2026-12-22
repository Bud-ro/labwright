const internal = @import("labwright_rsrc_internal");
const lw = internal.lw;
const std = @import("std");
const testing = std.testing;
const api = lw.api;
const png = internal.container.png;
const Doc = lw.Doc;
const gpa = testing.allocator;
const rsrc = @import("../fixtures/rsrc.zig");
const Image = rsrc.Image;
const be = rsrc.be;
const parseBytes = rsrc.parseBytes;
const emitted = rsrc.emitted;

test "a PNG carries the image in its niVI chunk" {
    const image = try (Image{ .sections = &.{.{ .tag = "XTXT", .payload = "png" }} }).build();
    defer gpa.free(image);
    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(gpa);
    try out.appendSlice(gpa, png.signature);
    const Chunk = struct { kind: *const [4]u8, data: []const u8 };
    for ([_]Chunk{ .{ .kind = "IHDR", .data = &@as([13]u8, @splat(0)) }, .{ .kind = "niVI", .data = image }, .{ .kind = "IEND", .data = "" } }) |c| {
        try be(&out, @intCast(c.data.len));
        const at = out.items.len;
        try out.appendSlice(gpa, c.kind);
        try out.appendSlice(gpa, c.data);
        try be(&out, std.hash.Crc32.hash(out.items[at..]));
    }
    const d = try parseBytes(out.items);
    defer d.release();
    try testing.expectEqual(lw.container.File.Wrapper.png, d.held(.file)[0].wrapper);
    const back = try emitted(d, .inflated);
    defer gpa.free(back);
    try testing.expectEqualSlices(u8, image, back);
    var none: ?*Doc = null;
    try testing.expectEqual(api.Status.truncated, internal.c.lw_parse(out.items.ptr, out.items.len - 13, &none));
    out.items[out.items.len - 20] ^= 1;
    try testing.expectEqual(api.Status.damaged, internal.c.lw_parse(out.items.ptr, out.items.len, &none));
}
