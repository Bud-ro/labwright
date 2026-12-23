const internal = @import("labwright_rsrc_internal");
const lw = internal.lw;
const std = @import("std");
const testing = std.testing;
const gpa = testing.allocator;
const rsrc = @import("../fixtures/rsrc.zig");
const Image = rsrc.Image;
const expectRoundTrip = rsrc.expectRoundTrip;

test "a class-instance refnum holds the qualified name of its class as texts, and is written back byte for byte" {
    const named = [_]u8{ 0, 20, 0, 0x70, 0, 0x1e, 0, 0, 0x0b, 9, 'A', '.', 'l', 'v', 'c', 'l', 'a', 's', 's', 0 };
    const root = [_]u8{ 0, 24, 0, 0x70, 0, 0x1e, 0, 0, 14 } ++ "LabVIEW Object".* ++ [_]u8{0};
    const vctp = [_]u8{ 0, 0, 0, 2 } ++ named ++ root ++ [_]u8{ 0, 2, 0, 0, 0, 1 };
    const image = try (Image{ .sections = &.{.{ .tag = "VCTP", .payload = &vctp }} }).build();
    defer gpa.free(image);
    const d = try expectRoundTrip(image);
    defer d.release();
    try testing.expectEqual(0, internal.storage.heldCount(d, .@"opaque"));
    const ts = internal.storage.held(d, lw.Type);
    const texts = internal.storage.held(d, lw.Text);
    try testing.expectEqual(1, ts[0].texts.count);
    try testing.expectEqualStrings("A.lvclass", d.bytes(ts[0].texts.first.at(texts).text));
    try testing.expectEqual(0, ts[0].rest.len);
    try testing.expectEqual(1, ts[1].texts.count);
    try testing.expectEqualStrings("LabVIEW Object", d.bytes(ts[1].texts.first.at(texts).text));
    try testing.expectEqual(0, ts[1].rest.len);
    try testing.expectEqual(1, ts[1].extra_words.count);
}
