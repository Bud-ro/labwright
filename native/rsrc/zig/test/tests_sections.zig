const std = @import("std");
const api = @import("labwright_rsrc").api;
const testing = std.testing;
const gpa = testing.allocator;
const Image = @import("tests.zig").Image;

fn expectStored(d: *const api.Doc, bytes: []const u8) !void {
    const back = try d.emit(gpa, .stored);
    defer gpa.free(back);
    try testing.expectEqualSlices(u8, bytes, back);
}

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
    const d = try api.parse(image);
    defer d.release();
    try expectStored(d, image);
    const s = d.rows(.section);
    for (s, [_]api.Table{ .text_block, .text_block, .number_block, .text_block, .version, .icon }) |x, t| try testing.expectEqual(t, x.body_table);
    const tb = d.rows(.text_block);
    try testing.expectEqual(3, tb.len);
    try testing.expectEqual(.pascal, tb[0].form);
    try testing.expectEqualStrings("abc", d.bytes(tb[0].text));
    try testing.expectEqual(1, tb[0].rest.len);
    try testing.expectEqual(.counted, tb[1].form);
    try testing.expectEqualStrings("hi", d.bytes(tb[1].text));
    try testing.expectEqual(2, tb[1].slack);
    try testing.expectEqual(.list, tb[2].form);
    try testing.expectEqual(2, tb[2].texts.count);
    try testing.expectEqual(2, d.rows(.text).len);
    const words = d.rows(.word);
    try testing.expectEqual(2, words.len);
    try testing.expectEqual(7, words[0].value);
    try testing.expectEqual(9, words[1].value);
    const v = d.rows(.version)[0];
    try testing.expectEqual(0x08608000, @as(u32, @bitCast(v.version)));
    try testing.expectEqualStrings("8.6", d.bytes(v.version_text));
    const ic = d.rows(.icon)[0];
    try testing.expectEqual(1, ic.depth);
    try testing.expectEqual(icon.len, ic.pixels.len);
    try testing.expectEqual(0, (try d.rows(.object)).len);
    try testing.expectEqual(0, (try d.rows(.label)).len);
    const sum = (try d.rows(.summary))[0];
    try testing.expectEqual(.none, sum.diagram);
    try testing.expectEqual(.none, sum.panel);
    try testing.expectEqual(.none, sum.version_row);
    try testing.expectEqualStrings("abc", d.bytes(sum.title));
    try testing.expectEqual(2, sum.libraries.count);
    try testing.expectEqualStrings("yz", d.bytes(sum.libraries.of(try d.rows(.derived_text))[1].text));
    try testing.expectEqual(.windows_1252, sum.text_encoding);
    try testing.expectEqual(.ascii, sum.text_encoding_basis);
}

test "a bare tag store holds its entry's flattened variant, and one whose variant does not read is opaque and faulted" {
    const vers = [_]u8{ 0x08, 0x60, 0x80, 0, 0, 0, 3, '8', '.', '6', 0 };
    const vits = [_]u8{ 0, 0, 0, 1, 0, 0, 0, 2, 'a', 'b', 0x08, 0x60, 0x80, 0, 0, 0, 0, 1, 0, 5, 0, 0x03, 0, 0, 1, 0, 0, 0, 0, 0, 9, 0, 0, 0, 0, 0xee };
    const image = try (Image{ .sections = &.{ .{ .tag = "VITS", .payload = &vits }, .{ .tag = "vers", .payload = &vers } } }).build();
    defer gpa.free(image);
    const d = try api.parse(image);
    defer d.release();
    try expectStored(d, image);
    try testing.expectEqual(.tag_store, d.rows(.section)[0].body_table);
    try testing.expectEqual(0, (try d.rows(.fault)).len);
    const ts = d.rows(.tag_store)[0];
    try testing.expectEqual(.bare, ts.value_framing);
    try testing.expectEqual(1, ts.entries.count);
    try testing.expectEqual(1, ts.rest.len);
    const te = d.rows(.tag_entry);
    try testing.expectEqual(1, te.len);
    try testing.expectEqual(2, te[0].name.len);
    try testing.expectEqual(0, te[0].value.len);
    const v = d.rows(.variant);
    try testing.expectEqual(1, v.len);
    try testing.expect(te[0].variant.is(0));
    try testing.expectEqual(0x08608000, @as(u32, @bitCast(v[0].version)));
    try testing.expectEqual(4, v[0].data.len);
    try testing.expectEqual(0, v[0].attributes.count);
    const pool = v[0].pool.at(d.rows(.type_pool));
    try testing.expectEqual(.variant, pool.grammar);
    try testing.expectEqual(1, pool.types.count);
    try testing.expectEqual(1, pool.top_types.count);

    const bad = [_]u8{ 0, 0, 0, 1, 0, 0, 0, 1, 'a', 0x07, 0x00, 0x80, 0, 0, 0, 0, 0 };
    const refused = try (Image{ .sections = &.{ .{ .tag = "VITS", .payload = &bad }, .{ .tag = "vers", .payload = &vers } } }).build();
    defer gpa.free(refused);
    const r = try api.parse(refused);
    defer r.release();
    try testing.expectEqual(.@"opaque", r.rows(.section)[0].body_table);
    const faults = try r.rows(.fault);
    try testing.expectEqual(1, faults.len);
    try testing.expect(faults[0].section.is(0));
}
