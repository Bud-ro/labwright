const internal = @import("labwright_rsrc_internal");
const lw = internal.lw;
const std = @import("std");
const testing = std.testing;
const Table = lw.Table;
const gpa = testing.allocator;
const rsrc = @import("../fixtures/rsrc.zig");
const Image = rsrc.Image;
const heapBody = rsrc.heapBody;
const parseBytes = rsrc.parseBytes;
const all_forms = rsrc.all_forms;

test "objects, references and extents are derived on first request" {
    const body = try heapBody(&all_forms);
    defer gpa.free(body);
    const image = try (Image{ .sections = &.{ .{ .tag = "BDHb", .payload = body }, .{ .tag = "XTXT", .payload = "text" } } }).build();
    defer gpa.free(image);
    const d = try parseBytes(image);
    defer d.release();
    const objects = try d.rows(lw.Object);
    try testing.expectEqual(2, objects.len);
    try testing.expectEqual(5, objects[0].oid);
    try testing.expectEqual(0x123, @backingInt(objects[0].class_code));
    try testing.expectEqual(2, objects[0].end);
    try testing.expect(objects[1].parent.is(0));
    try testing.expectEqual(1, objects[1].depth);
    try testing.expectEqual(1, internal.c.lw_find(d, .object, 0xb));
    const refs = try d.rows(lw.Reference);
    try testing.expectEqual(3, refs.len);
    try testing.expect(refs[0].owner.is(0));
    try testing.expect(refs[0].target == .none);
    const extents = try d.rows(lw.Extent);
    try testing.expectEqual(Table.file, extents[0].table);
    try testing.expectEqual(image.len, extents[0].len);
    var records: u32 = 0;
    for (extents) |e| records += @intFromBool(e.table == .record and e.field_index == .none);
    try testing.expectEqual(internal.storage.heldCount(d, .record), records);
}
