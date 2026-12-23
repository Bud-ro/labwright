const internal = @import("labwright_rsrc_internal");
const lw = internal.lw;
const std = @import("std");
const testing = std.testing;
const gpa = testing.allocator;
const rsrc = @import("fixtures/rsrc.zig");
const Image = rsrc.Image;

test "the public module reads tables of every layer, texts in UTF-8 and the header's enumerations" {
    const titl = [_]u8{ 4, 'C', 'a', 'f', 0xe9 };
    const img = try (Image{ .sections = &.{.{ .tag = "TITL", .payload = &titl }} }).build();
    defer gpa.free(img);
    const d = try lw.Doc.parse(testing.allocator, img);
    defer d.deinit();
    try testing.expectEqual(1, (try d.rows(lw.File)).len);
    const summary = (try d.rows(lw.Summary))[0];
    try testing.expectEqualStrings("Caf\xc3\xa9", try d.text(summary.title));
    try testing.expectEqualStrings("Caf\xe9", d.bytes(summary.title));
    try testing.expectEqual(0, (try d.rows(lw.Node)).len);
    try testing.expectEqual(1, @backingInt(lw.Node.Kind.primitive));
    try testing.expectEqual(lw.Fault.Reason.older_form_not_derived, lw.Fault.Reason.older_form_not_derived);
    try testing.expectEqual(0x80000000, @as(u32, @bitCast(lw.SaveRecord.StatusFlags{ .broken_polymorphic_vi = true })));
    const primitives = lw.catalog.rows(lw.catalog.Primitive);
    try testing.expectEqual(primitives[5].id, (lw.catalog.find(lw.catalog.Primitive, .{ .id = primitives[5].id })).?.id);
    const objects = try d.rows(lw.Object);
    for (objects) |o| try testing.expect((lw.catalog.find(lw.catalog.Class, .{ .code = o.class_code, .heap = o.heap })) != null or o.role == .unknown);
    try testing.expectEqual(null, d.inner(.of(0)));
    try testing.expectEqual(internal.c.Status.truncated, internal.c.status(error.Truncated));
}

test {
    _ = @import("catalog/codes.zig");
    _ = @import("catalog/primitives.zig");
    _ = @import("container/emit.zig");
    _ = @import("container/extents.zig");
    _ = @import("container/parse.zig");
    _ = @import("container/png.zig");
    _ = @import("container/zlib.zig");
    _ = @import("derive/constants.zig");
    _ = @import("derive/controls.zig");
    _ = @import("derive/coverage.zig");
    _ = @import("derive/draw.zig");
    _ = @import("derive/heap_walk.zig");
    _ = @import("derive/lazy.zig");
    _ = @import("derive/nodes.zig");
    _ = @import("derive/object_graph.zig");
    _ = @import("derive/paths.zig");
    _ = @import("derive/structures.zig");
    _ = @import("derive/texts.zig");
    _ = @import("derive/utf8_text.zig");
    _ = @import("derive/wires.zig");
    _ = @import("derive/wire/carrier.zig");
    _ = @import("derive/wire/nets.zig");
    _ = @import("derive/wire/place.zig");
    _ = @import("derive/wire/route.zig");
    _ = @import("doc.zig");
    _ = @import("edit.zig");
    _ = @import("rules.zig");
    _ = @import("schema.zig");
    _ = @import("section/adopt.zig");
    _ = @import("section/bytes.zig");
    _ = @import("section/data_space.zig");
    _ = @import("section/declared.zig");
    _ = @import("section/heap.zig");
    _ = @import("section/types.zig");
    _ = @import("section/variant.zig");
    _ = @import("text/encoding.zig");
    _ = @import("text/utf8.zig");
}
