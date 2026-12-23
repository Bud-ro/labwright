const internal = @import("labwright_rsrc_internal");
const lw = internal.lw;
const std = @import("std");
const testing = std.testing;
const heap = internal.section.heap;
const Doc = lw.Doc;
const Table = lw.Table;
const gpa = testing.allocator;
const rsrc = @import("../fixtures/rsrc.zig");
const Image = rsrc.Image;
const be = rsrc.be;
const expectRoundTrip = rsrc.expectRoundTrip;
const all_forms = rsrc.all_forms;

test "every record form frames into one row and is written back byte for byte" {
    const body = try rsrc.heapBody(&all_forms);
    defer gpa.free(body);
    const image = try (Image{ .sections = &.{
        .{ .tag = "BDHb", .payload = body },
        .{ .tag = "XTXT", .id = 3, .name = "a name", .payload = "text" },
    } }).build();
    defer gpa.free(image);
    const d = try expectRoundTrip(image);
    defer d.release();
    try testing.expectEqual(0, internal.storage.heldCount(d, .fault));
    try testing.expectEqual(0, internal.storage.heldCount(d, .deviation));
    const h = internal.storage.held(d, lw.Heap)[0];
    try testing.expectEqual(0, h.rest.len);
    const recs = internal.storage.held(d, lw.Record);
    try testing.expectEqual(h.records.count, recs.len);
    try testing.expectEqual(recs.len, recs[0].end);
    try testing.expectEqual(5, recs[0].value);
    try testing.expectEqual(0x123, recs[0].extent);
    const shapes = [_]lw.Record.Shape{ .object, .number, .number, .number, .number, .number, .number, .number, .bytes, .bytes, .bytes, .bytes, .reference, .reference, .reference, .list, .list, .list, .token, .token, .token, .object, .list };
    try testing.expectEqual(shapes.len, recs.len);
    for (shapes, 0..) |s, i| try testing.expectEqual(s, recs[i].shape);
    try testing.expect(recs[6].flags.one);
    try testing.expectEqual(1, recs[6].value);
    try testing.expect(recs[8].flags.opcode);
    try testing.expect(recs[9].flags.long_length);
    try testing.expect(!recs[10].flags.long_length);
    try testing.expectEqual(255, recs[10].extent);
    try testing.expect(recs[11].flags.long_length);
    try testing.expectEqual(256, recs[11].extent);
    try testing.expect(recs[13].flags.wide_oid);
    try testing.expect(!recs[14].flags.wide_oid);
    try testing.expectEqual(0x10000, recs[14].value);
    try testing.expect(recs[15].flags.short_list);
    try testing.expectEqual(0x00, recs[18].value);
    try testing.expectEqual(0x1d, recs[20].value);
    try testing.expect(recs[21].flags.wide_oid);
    const items = internal.storage.held(d, lw.Item);
    try testing.expectEqual(7, items.len);
    try testing.expectEqual(lw.Item.Kind.wide_oid, items[4].kind);
    try testing.expectEqual(lw.Item.Kind.number_fa, items[6].kind);
    try testing.expectEqual(3, items[6].value);
    try testing.expectEqual(0x20000, items[4].value);
    const s = internal.storage.held(d, lw.Section)[1];
    try testing.expectEqualStrings("a name", d.bytes(s.name));
    try testing.expectEqual(1, internal.c.lw_find(d, .section, @as(u64, @backingInt(lw.fields.Fourcc.of("XTXT"))) << 32 | 3));
    try testing.expectEqual(lw.schema.none, internal.c.lw_find(d, .section, 0));
}

const c_stream = [_]u8{
    0x10, 0x01, 0x02, 0xfe, 0x00, 0x05, 0xfd,
    0x04, 0x22, 0x14, 0x07, 0x01, 0xfd, 0x14,
    0x08, 0x01, 0xf8, 0x10, 0x03, 0x02, 0xfe,
    0x00, 0x06, 0xf8, 0x08, 0x03, 0x08, 0x01,
};

const c_values = 6;

fn cHeapBody() ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(gpa);
    try be(&out, c_stream.len + 2 * c_values + heap.length_word);
    try out.appendSlice(gpa, &c_stream);
    for (0..c_values) |i| try out.appendSlice(gpa, &.{ 0, @intCast(i + 1) });
    try be(&out, 2 * c_values);
    return out.toOwnedSlice(gpa);
}

test "a c heap's stream frames into records whose objects and references hold no oid, and is written back" {
    const body = try cHeapBody();
    defer gpa.free(body);
    const image = try (Image{ .sections = &.{.{ .tag = "BDHc", .payload = body }} }).build();
    defer gpa.free(image);
    const d = try expectRoundTrip(image);
    defer d.release();
    try testing.expectEqual(1, internal.storage.heldCount(d, .fault));
    try testing.expectEqual(lw.Fault.Reason.older_form_not_derived, internal.storage.held(d, lw.Fault)[0].reason);
    const h = internal.storage.held(d, lw.CHeap)[0];
    try testing.expectEqual(0, h.rest.len);
    try testing.expectEqual(c_values, h.values.count);
    const recs = h.records.slice(internal.storage.held(d, lw.Record));
    const shapes = [_]lw.Record.Shape{ .object, .number, .reference, .reference, .object };
    try testing.expectEqual(shapes.len, recs.len);
    for (shapes, recs) |s, r| try testing.expectEqual(s, r.shape);
    const bare: lw.Record.Flags = .{ .bare_oid = true };
    const empty: lw.Record.Flags = .{ .void_oid = true };
    try testing.expectEqual(bare, recs[0].flags);
    try testing.expectEqual(5, recs[0].extent);
    try testing.expectEqual(bare, recs[2].flags);
    try testing.expectEqual(empty, recs[3].flags);
    try testing.expectEqual(empty, recs[4].flags);
    try testing.expectEqual(5, recs[0].end);
    var e: ?*internal.lw.Edit = null;
    try testing.expectEqual(lw.Edit.Status.ok, internal.c.lw_edit_begin(d, &e));
    var fewer = h;
    fewer.values.count -= 1;
    try testing.expectEqual(lw.Edit.Status.ok, internal.c.lw_edit_table(e, .c_heap, &fewer, 1));
    var edited: ?*Doc = null;
    var refusal: lw.Edit.Refusal = undefined;
    try testing.expectEqual(lw.Edit.Status.invalid_edit, internal.c.lw_edit_commit(e, &edited, &refusal));
    try testing.expectEqual(lw.Deviation.Rule.c_heap_values, refusal.rule);
    try testing.expectEqual(Table.c_heap, refusal.table);
}

test "framing stops where no record form fits, leaving open scopes unclosed and the rest a tail" {
    const records = [_]u8{ 0x10, 0x19, 0x02, 0xfe, 0x01, 0xf4, 0xfd, 0x00, 0x01, 0x10, 0x19, 0x02, 0xfe, 0x01, 0xf4, 0xf9, 0x00, 0x03, 0x08, 0x19 };
    const body = try rsrc.heapBody(&records);
    defer gpa.free(body);
    const image = try (Image{ .sections = &.{.{ .tag = "FPHb", .payload = body }} }).build();
    defer gpa.free(image);
    const d = try expectRoundTrip(image);
    defer d.release();
    const recs = internal.storage.held(d, lw.Record);
    try testing.expectEqual(1, recs.len);
    try testing.expect(recs[0].flags.unclosed);
    try testing.expectEqual(1, recs[0].end);
    try testing.expectEqual(11, internal.storage.held(d, lw.Heap)[0].rest.len);
    const f = internal.storage.held(d, lw.Fault)[0];
    try testing.expectEqual(lw.Fault.Reason.heap_item_tag, f.reason);
    try testing.expectEqual(heap.length_word + 9, f.at);

    const mismatch = try rsrc.heapBody(&.{ 0x10, 0x53, 0x01, 0xfd, 0x00, 0x01, 0x0a, 0x43 });
    defer gpa.free(mismatch);
    const image2 = try (Image{ .sections = &.{.{ .tag = "FPHb", .payload = mismatch }} }).build();
    defer gpa.free(image2);
    const d2 = try expectRoundTrip(image2);
    defer d2.release();
    try testing.expectEqual(lw.Fault.Reason.heap_close_mismatch, internal.storage.held(d2, lw.Fault)[0].reason);
}
