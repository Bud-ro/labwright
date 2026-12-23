const internal = @import("labwright_rsrc_internal");
const lw = internal.lw;
const std = @import("std");
const testing = std.testing;
const gpa = testing.allocator;
const rsrc = @import("../fixtures/rsrc.zig");
const Image = rsrc.Image;
const expectStored = rsrc.expectStored;

test "the declared sections read into text blocks, words, a version, an icon and a summary, and are stored again byte for byte" {
    const icon = [_]u8{1} ++ @as([127]u8, @splat(0));
    const image = try (Image{ .sections = &.{
        .{ .tag = "TITL", .payload = &.{ 3, 'a', 'b', 'c', 9 } },
        .{ .tag = "STRG", .payload = &.{ 0, 0, 0, 2, 'h', 'i', 0, 0 } },
        .{ .tag = "MUID", .payload = &.{ 0, 0, 0, 7, 0, 0, 0, 9, 1 } },
        .{ .tag = "LIBN", .payload = &.{ 0, 0, 0, 2, 1, 'x', 2, 'y', 'z' } },
        .{ .tag = "vers", .payload = &.{ 0x08, 0x60, 0x80, 0x00, 0, 0, 3, '8', '.', '6', 0 } },
        .{ .tag = "ICON", .payload = &icon },
    } }).build();
    defer gpa.free(image);
    const d = try lw.Doc.parse(testing.allocator, image);
    defer d.deinit();
    try expectStored(d, image);
    const s = try d.rows(lw.Section);
    for (s, [_]lw.Table{ .text_block, .text_block, .number_block, .text_block, .version, .icon }) |x, t| try testing.expectEqual(t, x.body_table);
    const tb = try d.rows(lw.TextBlock);
    try testing.expectEqual(3, tb.len);
    try testing.expectEqual(.pascal, tb[0].form);
    try testing.expectEqualStrings("abc", d.bytes(tb[0].text));
    try testing.expectEqual(1, tb[0].rest.len);
    try testing.expectEqual(.counted, tb[1].form);
    try testing.expectEqualStrings("hi", d.bytes(tb[1].text));
    try testing.expectEqual(2, tb[1].slack);
    try testing.expectEqual(.list, tb[2].form);
    try testing.expectEqual(2, tb[2].texts.count);
    try testing.expectEqual(2, (try d.rows(lw.Text)).len);
    const words = try d.rows(lw.Word);
    try testing.expectEqual(2, words.len);
    try testing.expectEqual(7, words[0].value);
    try testing.expectEqual(9, words[1].value);
    const v = (try d.rows(lw.Version))[0];
    try testing.expectEqual(0x08608000, @as(u32, @bitCast(v.version)));
    try testing.expectEqualStrings("8.6", d.bytes(v.version_text));
    const ic = (try d.rows(lw.Icon))[0];
    try testing.expectEqual(1, ic.depth);
    try testing.expectEqual(icon.len, ic.pixels.len);
    try testing.expectEqual(0, (try d.rows(lw.Object)).len);
    try testing.expectEqual(0, (try d.rows(lw.Label)).len);
    const sum = (try d.rows(lw.Summary))[0];
    try testing.expectEqual(.none, sum.diagram);
    try testing.expectEqual(.none, sum.panel);
    try testing.expectEqual(.none, sum.version_row);
    try testing.expectEqualStrings("abc", d.bytes(sum.title));
    try testing.expectEqual(2, sum.libraries.count);
    try testing.expectEqualStrings("yz", d.bytes(sum.libraries.slice(try d.rows(lw.DerivedText))[1].text));
    try testing.expectEqual(.windows_1252, sum.text_encoding);
    try testing.expectEqual(.ascii, sum.text_encoding_basis);
}
