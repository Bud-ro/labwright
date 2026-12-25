const internal = @import("labwright_rsrc_internal");
const std = @import("std");
const testing = std.testing;
const HeapWalk = internal.derive.HeapWalk;
const Record = internal.lw.Stored.Record;

fn record(shape: Record.Shape, end: u32) Record {
    return .{ .end = end, .id = 7, .shape = shape, .flags = .{}, .value = 0, .extent = 0 };
}

test "a heap walk numbers objects across heaps, names each record's owner and list, and closes scopes at their end" {
    const records = [_]Record{ record(.object, 4), record(.list, 3), record(.number, 0), record(.object, 4), record(.object, 5) };
    var w: HeapWalk = .{ .gpa = testing.allocator, .records = &records };
    defer w.deinit();
    w.heap(0, 4);
    const object = (try w.next()).?.record;
    try testing.expectEqual(0, object.object);
    try testing.expectEqual(null, object.owner);
    try testing.expectEqual(0, (try w.next()).?.record.owner);
    const number = (try w.next()).?.record;
    try testing.expectEqual(0, number.owner);
    try testing.expectEqual(7, number.list);
    try testing.expectEqual(null, (try w.next()).?.close.object);
    try testing.expectEqual(1, (try w.next()).?.record.object);
    try testing.expectEqual(1, (try w.next()).?.close.object);
    try testing.expectEqual(0, (try w.next()).?.close.object);
    try testing.expectEqual(null, try w.next());
    w.heap(4, 1);
    const next_heap = (try w.next()).?.record;
    try testing.expectEqual(2, next_heap.object);
    try testing.expectEqual(null, next_heap.owner);
}
