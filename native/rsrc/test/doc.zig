const internal = @import("labwright_rsrc_internal");
const lw = internal.lw;
const std = @import("std");
const testing = std.testing;
const gpa = testing.allocator;
const rsrc = @import("fixtures/rsrc.zig");
const Image = rsrc.Image;

test "the Zig API's inner gives a document that the outer one owns" {
    const inner = try (Image{ .sections = &.{.{ .tag = "XTXT", .payload = "inner" }} }).build();
    defer gpa.free(inner);
    const outer = try (Image{ .sections = &.{ .{ .tag = "VINS", .payload = "\x00\x00\x00\x01" }, .{ .tag = "VINS", .id = 1, .payload = inner } } }).build();
    defer gpa.free(outer);
    const d = try lw.Doc.parse(testing.allocator, outer);
    defer d.deinit();
    const nested = d.inner(.of(1)) orelse return error.TestUnexpectedResult;
    try testing.expectEqual(nested, d.inner(.of(1)).?);
    try testing.expectEqualStrings("inner", nested.bytes((try nested.rows(lw.Opaque))[0].bytes));
}
