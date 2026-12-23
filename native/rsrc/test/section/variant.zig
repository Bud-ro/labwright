const internal = @import("labwright_rsrc_internal");
const lw = internal.lw;
const std = @import("std");
const testing = std.testing;
const gpa = testing.allocator;
const rsrc = @import("../fixtures/rsrc.zig");
const Image = rsrc.Image;
const expectStored = rsrc.expectStored;

test "a bare tag store holds its entry's flattened variant, and one whose variant does not read is opaque and faulted" {
    const vers = [_]u8{ 0x08, 0x60, 0x80, 0, 0, 0, 3, '8', '.', '6', 0 };
    const vits = [_]u8{ 0, 0, 0, 1, 0, 0, 0, 2, 'a', 'b', 0x08, 0x60, 0x80, 0, 0, 0, 0, 1, 0, 5, 0, 0x03, 0, 0, 1, 0, 0, 0, 0, 0, 9, 0, 0, 0, 0, 0xee };
    const image = try (Image{ .sections = &.{ .{ .tag = "VITS", .payload = &vits }, .{ .tag = "vers", .payload = &vers } } }).build();
    defer gpa.free(image);
    const d = try lw.Doc.parse(testing.allocator, image);
    defer d.deinit();
    try expectStored(d, image);
    try testing.expectEqual(.tag_store, (try d.rows(lw.Section))[0].body_table);
    try testing.expectEqual(0, (try d.rows(lw.Fault)).len);
    const ts = (try d.rows(lw.TagStore))[0];
    try testing.expectEqual(.bare, ts.value_framing);
    try testing.expectEqual(1, ts.entries.count);
    try testing.expectEqual(1, ts.rest.len);
    const te = try d.rows(lw.TagEntry);
    try testing.expectEqual(1, te.len);
    try testing.expectEqual(2, te[0].name.len);
    try testing.expectEqual(0, te[0].value.len);
    const v = try d.rows(lw.Variant);
    try testing.expectEqual(1, v.len);
    try testing.expect(te[0].variant.is(0));
    try testing.expectEqual(0x08608000, @as(u32, @bitCast(v[0].version)));
    try testing.expectEqual(4, v[0].data.len);
    try testing.expectEqual(0, v[0].attributes.count);
    const pool = v[0].pool.at(try d.rows(lw.TypePool));
    try testing.expectEqual(.variant, pool.grammar);
    try testing.expectEqual(1, pool.types.count);
    try testing.expectEqual(1, pool.top_types.count);

    const bad = [_]u8{ 0, 0, 0, 1, 0, 0, 0, 1, 'a', 0x07, 0x00, 0x80, 0, 0, 0, 0, 0 };
    const refused = try (Image{ .sections = &.{ .{ .tag = "VITS", .payload = &bad }, .{ .tag = "vers", .payload = &vers } } }).build();
    defer gpa.free(refused);
    const r = try lw.Doc.parse(testing.allocator, refused);
    defer r.deinit();
    try testing.expectEqual(.@"opaque", (try r.rows(lw.Section))[0].body_table);
    const faults = try r.rows(lw.Fault);
    try testing.expectEqual(1, faults.len);
    try testing.expect(faults[0].section.is(0));
}
