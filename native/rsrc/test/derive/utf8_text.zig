const internal = @import("labwright_rsrc_internal");
const lw = internal.lw;
const std = @import("std");
const testing = std.testing;
const api = lw.api;
const gpa = testing.allocator;
const rsrc = @import("../fixtures/rsrc.zig");
const Image = rsrc.Image;
const parseBytes = rsrc.parseBytes;

test "a text holding a high byte is read into UTF-8 bytes the pool gains past its stored bytes" {
    const titl = [_]u8{ 4, 'C', 'a', 'f', 0xe9 };
    const strg = [_]u8{ 0, 0, 0, 2, 'h', 'i' };
    const image = try (Image{ .sections = &.{ .{ .tag = "TITL", .payload = &titl }, .{ .tag = "STRG", .payload = &strg } } }).build();
    defer gpa.free(image);
    const d = try parseBytes(image);
    defer d.release();
    var before: usize = 0;
    _ = internal.c.lw_pool(d, &before);
    const texts = try d.rows(.utf8_text);
    var after: usize = 0;
    const pool = internal.c.lw_pool(d, &after).?;
    try testing.expectEqual(1, texts.len);
    try testing.expectEqualSlices(u8, titl[1..], pool[texts[0].source.at..][0..texts[0].source.len]);
    try testing.expectEqual(before, texts[0].utf8.at);
    try testing.expectEqual(before + "Café".len, after);
    try testing.expectEqualStrings("Café", pool[texts[0].utf8.at..][0..texts[0].utf8.len]);
    const summary = try d.rows(.summary);
    try testing.expectEqual(api.TextEncodingBasis.detected, summary[0].text_encoding_basis);
    try testing.expectEqual(0, internal.c.lw_find(d, .utf8_text, @as(u64, summary[0].title.at) << 32 | summary[0].title.len));
    try testing.expectEqual(lw.schema.none, internal.c.lw_find(d, .utf8_text, @as(u64, summary[0].name.at) << 32 | summary[0].name.len));
}
