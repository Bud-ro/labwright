const std = @import("std");
const lw = @import("labwright_rsrc");
const testing = std.testing;
const rsrc = @import("../fixtures/rsrc.zig");
const expectStored = rsrc.expectStored;

const fixtures = [_][]const u8{
    @embedFile("../fixtures/minimal.syntheticvi"),
    @embedFile("../fixtures/compressed.syntheticvi"),
    @embedFile("../fixtures/heap.syntheticvi"),
    @embedFile("../fixtures/nested.syntheticvi"),
};

test "every fixture is read with no fault or deviation and is stored again byte for byte" {
    for (fixtures) |bytes| {
        const d = try lw.parse(bytes);
        defer d.release();
        try testing.expectEqual(0, (try d.rows(.fault)).len);
        try testing.expectEqual(0, d.rows(.deviation).len);
        try expectStored(d, bytes);
    }
    const minimal = try lw.parse(fixtures[0]);
    defer minimal.release();
    try testing.expectEqualStrings("8.6", minimal.bytes(minimal.rows(.version)[0].version_text));
    try testing.expectEqualStrings("hi", minimal.bytes(minimal.rows(.text_block)[0].text));
    try testing.expectEqualStrings("a name", minimal.bytes(minimal.rows(.section)[1].name));
    const compressed = try lw.parse(fixtures[1]);
    defer compressed.release();
    try testing.expect(compressed.rows(.section)[0].compressed.set);
    try testing.expectEqualStrings("inflated text inflated text inflated text", compressed.bytes(compressed.rows(.text_block)[0].text));
    const heap = try lw.parse(fixtures[2]);
    defer heap.release();
    const records = heap.rows(.record);
    try testing.expectEqual(3, records.len);
    for (records, [_]lw.api.RecordShape{ .object, .number, .bytes }, [_]u16{ 0x53, 0x01, 0x2d }) |r, shape, id| {
        try testing.expectEqual(shape, r.shape);
        try testing.expectEqual(id, r.id);
    }
    try testing.expectEqual(0x123, records[0].extent);
    try testing.expectEqual(5, records[0].value);
    try testing.expectEqual(0x7f, records[1].value);
    try testing.expectEqualSlices(u8, &.{ 0xaa, 0xbb }, heap.pool()[records[2].value..][0..records[2].extent]);
    const nested = try lw.parse(fixtures[3]);
    defer nested.release();
    const inner = nested.open(.of(0)) orelse return error.TestUnexpectedResult;
    defer inner.release();
    try expectStored(inner, fixtures[0]);
}
