const internal = @import("labwright_rsrc_internal");
const lw = internal.lw;
const std = @import("std");
const testing = std.testing;
const gpa = testing.allocator;
const rsrc = @import("../fixtures/rsrc.zig");
const Image = rsrc.Image;
const expectRoundTrip = rsrc.expectRoundTrip;

test "a link's path is read into components, and the connector pane is the function CONP names" {
    const vctp = [_]u8{ 0, 0, 0, 3 } ++
        [_]u8{ 0, 5, 0, 0x0a, 0x00 } ++
        [_]u8{ 0, 4, 0, 0x00 } ++
        [_]u8{ 0, 12, 0, 0xf0, 0, 2, 0, 0, 0, 1, 0, 0 } ++
        [_]u8{ 0, 1, 0, 2 };
    const conp = [_]u8{ 0, 1 };
    const vers = [_]u8{ 0x21, 0, 0x80, 0, 0, 0, 4, '2', '1', '.', '0', 0 };
    const livi = [_]u8{ 0, 1, 'L', 'V', 'I', 'N', 0, 0, 0, 1, 0, 2, 'V', 'I', 'L', 'B', 0, 0, 0, 1, 5, 'a', '.', 'l', 'v', 'l', 'P', 'T', 'H', '0', 0, 0, 0, 20, 0, 1, 0, 2, 7, '<', 'v', 'i', 'l', 'i', 'b', '>', 7, 'x', '.', 'l', 'v', 'l', 'i', 'b', 0, 0, 0, 0, 0, 3 };
    const image = try (Image{ .sections = &.{
        .{ .tag = "vers", .payload = &vers },
        .{ .tag = "VCTP", .payload = &vctp },
        .{ .tag = "CONP", .payload = &conp },
        .{ .tag = "LIvi", .payload = &livi },
    } }).build();
    defer gpa.free(image);
    const d = try expectRoundTrip(image);
    defer d.deinit();
    try testing.expectEqual(0, d.stored.opaques.len);
    const paths = d.derived.link_paths;
    try testing.expectEqual(1, paths.len);
    try testing.expectEqual(lw.Derived.LinkPath.Base.relative, paths[0].path_base);
    try testing.expectEqual(2, paths[0].components.count);
    try testing.expect(paths[0].in_vi_lib.set);
    const texts = d.derived.derived_texts;
    try testing.expectEqualStrings("x.lvlib", d.bytes(paths[0].components.nth(1).at(texts).text));
    const summary = d.derived.summary[0];
    try testing.expect(summary.connector.unwrap().?.is(2));
    const pane = d.derived.type_views[summary.connector.unwrap().?.index()];
    const members = pane.members.slice(d.derived.type_members);
    try testing.expectEqual(2, members.len);
    try testing.expect(members[0].type.unwrap().?.is(0));
    try testing.expect(members[1].type.unwrap().?.is(1));
    try testing.expectEqual(lw.Derived.TypeMember.Flags{}, members[0].flags);
}
