const internal = @import("labwright_rsrc_internal");
const lw = internal.lw;
const std = @import("std");
const testing = std.testing;
const rsrc = @import("../fixtures/rsrc.zig");
const expectStored = rsrc.expectStored;

const fixtures = @import("fixtures").names;

fn fixture(comptime name: []const u8) []const u8 {
    return @embedFile("../fixtures/" ++ name ++ ".syntheticvi");
}

test "every fixture is read with no fault or deviation and is stored again byte for byte" {
    inline for (fixtures) |name| {
        const bytes = fixture(name);
        const d = try lw.Doc.parse(testing.allocator, bytes);
        defer d.deinit();
        try testing.expectEqual(0, (try d.rows(lw.Fault)).len);
        try testing.expectEqual(0, (try d.rows(lw.Deviation)).len);
        try expectStored(d, bytes);
    }
    const minimal = try lw.Doc.parse(testing.allocator, fixture("minimal"));
    defer minimal.deinit();
    try testing.expectEqualStrings("8.6", minimal.bytes((try minimal.rows(lw.Version))[0].version_text));
    try testing.expectEqualStrings("hi", minimal.bytes((try minimal.rows(lw.TextBlock))[0].text));
    try testing.expectEqualStrings("a name", minimal.bytes((try minimal.rows(lw.Section))[1].name));
    const compressed = try lw.Doc.parse(testing.allocator, fixture("compressed"));
    defer compressed.deinit();
    try testing.expect((try compressed.rows(lw.Section))[0].compressed.set);
    try testing.expectEqualStrings("inflated text inflated text inflated text", compressed.bytes((try compressed.rows(lw.TextBlock))[0].text));
    const heap = try lw.Doc.parse(testing.allocator, fixture("heap"));
    defer heap.deinit();
    const records = try heap.rows(lw.Record);
    try testing.expectEqual(3, records.len);
    for (records, [_]lw.Record.Shape{ .object, .number, .bytes }, [_]u16{ 0x53, 0x01, 0x2d }) |r, shape, id| {
        try testing.expectEqual(shape, r.shape);
        try testing.expectEqual(id, r.id);
    }
    try testing.expectEqual(0x123, records[0].extent);
    try testing.expectEqual(5, records[0].value);
    try testing.expectEqual(0x7f, records[1].value);
    try testing.expectEqualSlices(u8, &.{ 0xaa, 0xbb }, heap.pool()[records[2].value..][0..records[2].extent]);
    const nested = try lw.Doc.parse(testing.allocator, fixture("nested"));
    defer nested.deinit();
    const inner = nested.inner(.of(0)) orelse return error.TestUnexpectedResult;
    try expectStored(inner, fixture("minimal"));
}
