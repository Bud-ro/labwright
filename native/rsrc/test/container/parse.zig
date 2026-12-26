const internal = @import("labwright_rsrc_internal");
const lw = internal.lw;
const std = @import("std");
const testing = std.testing;
const rules = internal.rules;
const parse = internal.container.parse;
const png = internal.container.png;
const Doc = lw.Doc;
const gpa = testing.allocator;
const rsrc = @import("../fixtures/rsrc.zig");
const Image = rsrc.Image;
const heapBody = rsrc.heapBody;
const expectRoundTrip = rsrc.expectRoundTrip;

test "the container's departures from its rules are deviations and are written back" {
    var copy: [parse.header_len]u8 = @splat(0x5a);
    @memcpy(copy[0..parse.magic.len], parse.magic);
    const body = try heapBody(&.{ 0x04, 0x01 });
    defer gpa.free(body);
    std.mem.writeInt(u32, body[0..4], 0xdeadbeef, .big);
    const image = try (Image{
        .sections = &.{ .{ .tag = "BDHb", .payload = body }, .{ .tag = "XTXT", .payload = "x" } },
        .copy = copy,
        .reserved = .{ 1, 2, 3 },
        .gap = &.{ 0, 0, 0, 0, 7 },
        .trailing = &.{ 0, 0, 0, 0 },
        .word16 = 9,
    }).build();
    defer gpa.free(image);
    const d = try expectRoundTrip(image);
    defer d.deinit();
    var seen: [rules.count]u32 = @splat(0);
    for (d.stored.deviations) |dev| seen[@backingInt(dev.rule)] += 1;
    try testing.expectEqual(1, seen[@backingInt(lw.Stored.Deviation.Rule.header_copy)]);
    try testing.expectEqual(1, seen[@backingInt(lw.Stored.Deviation.Rule.reserved_words)]);
    try testing.expectEqual(1, seen[@backingInt(lw.Stored.Deviation.Rule.section_gap)]);
    try testing.expectEqual(1, seen[@backingInt(lw.Stored.Deviation.Rule.trailing_bytes)]);
    try testing.expectEqual(2, seen[@backingInt(lw.Stored.Deviation.Rule.descriptor_word16)]);
    try testing.expectEqual(1, seen[@backingInt(lw.Stored.Deviation.Rule.heap_length)]);
}

test "a section that holds a whole image is a nested document" {
    const inner = try (Image{ .sections = &.{.{ .tag = "XTXT", .payload = "inner" }} }).build();
    defer gpa.free(inner);
    const outer = try (Image{ .sections = &.{ .{ .tag = "VINS", .payload = "\x00\x00\x00\x01" }, .{ .tag = "VINS", .id = 1, .payload = inner } } }).build();
    defer gpa.free(outer);
    const d = try expectRoundTrip(outer);
    defer d.deinit();
    var nested: ?*Doc = null;
    try testing.expectEqual(internal.c.Status.bad_argument, internal.c.lw_inner(d, 0, &nested));
    try testing.expectEqual(internal.c.Status.ok, internal.c.lw_inner(d, 1, &nested));
    try testing.expectEqualStrings("inner", nested.?.bytes(nested.?.stored.opaques[0].bytes));
}

test "bytes that are not an image are refused" {
    var d: ?*Doc = null;
    for ([_][]const u8{ "", "RSRC\n", "not a file at all, not at all, no" }) |bytes| {
        try testing.expectEqual(internal.c.Status.not_rsrc, internal.c.lw_parse(bytes.ptr, bytes.len, &d));
    }
    try testing.expectEqual(internal.c.Status.not_rsrc, internal.c.lw_parse(null, 0, &d));
    for (1..parse.magic.len + 1) |n| try testing.expectEqual(internal.c.Status.truncated, internal.c.lw_parse(parse.magic.ptr, n, &d));
    try testing.expectEqual(internal.c.Status.no_file_inside, internal.c.lw_parse_png(png.signature.ptr, png.signature.len, &d));
    const image = try (Image{ .sections = &.{.{ .tag = "XTXT", .payload = "cut" }} }).build();
    defer gpa.free(image);
    try testing.expectEqual(internal.c.Status.truncated, internal.c.lw_parse(image.ptr, image.len - 1, &d));
    try testing.expectEqual(internal.c.Status.truncated, internal.c.lw_parse(image.ptr, image.len / 2, &d));
    std.mem.writeInt(u32, image[parse.header.data_offset..][0..4], parse.data_offset + 1, .big);
    try testing.expectEqual(internal.c.Status.damaged, internal.c.lw_parse(image.ptr, image.len, &d));
}
