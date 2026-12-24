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
const build_order = internal.derive.build_order;
const Step = build_order.Step;

test "parse builds objects, references and extents" {
    const body = try heapBody(&all_forms);
    defer gpa.free(body);
    const image = try (Image{ .sections = &.{ .{ .tag = "BDHb", .payload = body }, .{ .tag = "XTXT", .payload = "text" } } }).build();
    defer gpa.free(image);
    const d = try parseBytes(image);
    defer d.deinit();
    const objects = d.rows(lw.Object);
    try testing.expectEqual(2, objects.len);
    try testing.expectEqual(5, objects[0].oid);
    try testing.expectEqual(0x123, @backingInt(objects[0].class_code));
    try testing.expectEqual(2, objects[0].end);
    try testing.expect(objects[1].parent.is(0));
    try testing.expectEqual(1, objects[1].depth);
    try testing.expectEqual(1, internal.c.lw_find(d, .object, 0xb));
    const refs = d.rows(lw.Reference);
    try testing.expectEqual(3, refs.len);
    try testing.expect(refs[0].owner.is(0));
    try testing.expect(refs[0].target == .none);
    const extents = d.rows(lw.Extent);
    try testing.expectEqual(Table.file, extents[0].table);
    try testing.expectEqual(image.len, extents[0].len);
    var records: u32 = 0;
    for (extents) |e| records += @intFromBool(e.table == .record and e.field_index == .none);
    try testing.expectEqual(internal.storage.heldCount(d, .record), records);
}

const Steps = struct {
    seen: [2 * std.enums.values(Step).len]Step = undefined,
    len: usize = 0,
    open: ?Step = null,

    pub fn begin(s: *Steps, step: Step) void {
        std.debug.assert(s.open == null);
        s.open = step;
    }

    pub fn end(s: *Steps, step: Step) void {
        std.debug.assert(s.open == step);
        s.open = null;
        s.seen[s.len] = step;
        s.len += 1;
    }
};

test "the steps run in declared order, an inner document's before its outer document's" {
    const inner = try (Image{ .sections = &.{.{ .tag = "XTXT", .payload = "inner" }} }).build();
    defer gpa.free(inner);
    const outer = try (Image{ .sections = &.{ .{ .tag = "VINS", .payload = "\x00\x00\x00\x01" }, .{ .tag = "VINS", .id = 1, .payload = inner } } }).build();
    defer gpa.free(outer);
    const d = try internal.container.parse.readImage(gpa, outer, .none, 0);
    defer d.deinit();
    var steps: Steps = .{};
    try build_order.all(d, &steps);
    const once = std.enums.values(Step);
    try testing.expectEqualSlices(Step, once ++ once, steps.seen[0..steps.len]);
    const nested = d.inner(.of(1)) orelse return error.TestUnexpectedResult;
    var inner_undecoded: u64 = 0;
    for (nested.rows(lw.Coverage)) |c| inner_undecoded += c.undecoded;
    try testing.expect(inner_undecoded != 0);
    try testing.expectEqual(inner_undecoded, d.rows(lw.Coverage)[1].undecoded);
}
