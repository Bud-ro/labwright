const internal = @import("labwright_rsrc_internal");
const lw = internal.lw;
const std = @import("std");
const testing = std.testing;
const Doc = lw.Doc;
const Table = lw.Table;
const gpa = testing.allocator;
const rsrc = @import("../fixtures/rsrc.zig");
const Image = rsrc.Image;
const fieldOf = rsrc.fieldOf;
const expectRoundTrip = rsrc.expectRoundTrip;

test "type, map, data space and link sections become typed rows and are written back byte for byte" {
    const vctp = [_]u8{ 0, 0, 0, 4 } ++
        [_]u8{ 0, 7, 0x40, 0x03, 0x00, 1, 'x' } ++
        [_]u8{ 0, 8, 0, 0x50, 0, 1, 0, 0 } ++
        [_]u8{ 0, 25, 0, 0xf1, 0, 0, 0, 0, 0, 0, 0, 1, 4, 'N', 'a', 'm', 'e', 0, 12, 0, 0x30, 0xff, 0xff, 0xff, 0xff } ++
        [_]u8{ 0, 12, 0, 0x40, 0, 1, 0xff, 0xff, 0xff, 0xff, 0, 0 } ++
        [_]u8{ 0, 2, 0, 0, 0, 1 };
    const tm80 = [_]u8{ 0, 2, 0, 1, 0x20, 0, 0, 8 };
    const dfds = [_]u8{ 0, 0, 0, 0x2a };
    const dthp = [_]u8{ 0, 5, 0, 1 };
    const vers = [_]u8{ 0x21, 0, 0x80, 0, 0, 0, 4, '2', '1', '.', '0', 0 };
    const livi = [_]u8{ 0, 1, 'L', 'V', 'I', 'N', 0, 0, 0, 1, 0, 2, 'V', 'I', 'L', 'B', 0, 0, 0, 1, 5, 'a', '.', 'l', 'v', 'l', 'P', 'T', 'H', '0', 0, 0, 0, 4, 0, 0, 0, 0, 0, 0, 0, 0, 0, 3 };
    const image = try (Image{ .sections = &.{
        .{ .tag = "vers", .payload = &vers },
        .{ .tag = "VCTP", .payload = &vctp },
        .{ .tag = "TM80", .payload = &tm80 },
        .{ .tag = "DFDS", .payload = &dfds },
        .{ .tag = "DTHP", .payload = &dthp },
        .{ .tag = "LIvi", .payload = &livi },
    } }).build();
    defer gpa.free(image);
    const d = try expectRoundTrip(image);
    defer d.release();
    try testing.expectEqual(0, internal.storage.heldCount(d, .fault));
    const want = [_]Table{ .version, .type_pool, .type_map, .data_space, .heap_type_list, .link_list };
    for (internal.storage.held(d, lw.Section), want) |s, t| try testing.expectEqual(t, s.body_table);
    try testing.expectEqual(0, internal.storage.heldCount(d, .@"opaque"));
    try testing.expectEqualStrings("21.0", d.bytes(internal.storage.held(d, lw.Version)[0].version_text));
    const pool = internal.storage.held(d, lw.TypePool)[0];
    try testing.expectEqual(4, pool.types.count);
    try testing.expectEqual(1, pool.nested_count);
    const ts = internal.storage.held(d, lw.Type);
    try testing.expectEqualStrings("x", d.bytes(ts[0].label));
    try testing.expectEqual(4, ts[2].b);
    try testing.expectEqualStrings("Name", d.bytes(ts[2].texts.first.at(internal.storage.held(d, lw.Text)).text));
    try testing.expectEqual(0xffffffff, ts[4].a);
    const dev = internal.storage.held(d, lw.Deviation)[0];
    try testing.expectEqual(lw.Deviation.Rule.type_length, dev.rule);
    try testing.expectEqual(4, dev.row.index());
    const entries = internal.storage.held(d, lw.TypeMapEntry);
    try testing.expectEqual(2, entries.len);
    try testing.expectEqual(1, entries[0].type_index);
    try testing.expectEqual(lw.TypeMapEntry.Flags{ .has_save_data = true }, entries[0].flags);
    const slot = internal.storage.held(d, lw.DataSlot)[0];
    try testing.expectEqualSlices(u8, &dfds, d.bytes(slot.value));
    var marked: u32 = 0;
    for (try d.rows(lw.Extent)) |x| marked += @intFromBool(x.table == .data_slot and x.row.index() == 0 and x.len == dfds.len and (x.field_index == .none or x.field_index == fieldOf(.data_slot, "value")));
    try testing.expectEqual(2, marked);
    const ht = internal.storage.held(d, lw.HeapTypeList)[0];
    try testing.expectEqual(5, ht.a);
    try testing.expectEqual(1, ht.b);
    const link = internal.storage.held(d, lw.Link)[0];
    try testing.expectEqual(lw.fields.Fourcc.of("VILB"), link.kind);
    const name = internal.section.links.firstName(internal.storage.held(d, lw.LinkPart), link).?;
    try testing.expectEqualStrings("a.lvl", d.bytes(internal.storage.held(d, lw.Text)[name.first].text));
    try testing.expectEqual(3, link.parts.count);
    try testing.expectEqual(lw.LinkPart.Kind.path, link.parts.nth(1).at(internal.storage.held(d, lw.LinkPart)).kind);

    var e: ?*internal.lw.Edit = null;
    try testing.expectEqual(lw.Edit.Status.ok, internal.c.lw_edit_begin(d, &e));
    const types_copy = try gpa.dupe(lw.Type, ts);
    defer gpa.free(types_copy);
    types_copy[2].b = 99;
    try testing.expectEqual(lw.Edit.Status.ok, internal.c.lw_edit_table(e, .type, types_copy.ptr, @intCast(types_copy.len)));
    var edited: ?*Doc = null;
    var refusal: lw.Edit.Refusal = undefined;
    try testing.expectEqual(lw.Edit.Status.invalid_edit, internal.c.lw_edit_commit(e, &edited, &refusal));
    try testing.expectEqual(lw.Deviation.Rule.typed_form, refusal.rule);
}
