const internal = @import("labwright_rsrc_internal");
const lw = internal.lw;
const std = @import("std");
const testing = std.testing;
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
    defer d.deinit();
    try testing.expectEqual(0, d.derived.faults.len);
    const want = [_]Table{ .version, .type_pool, .type_map, .data_space, .heap_type_list, .link_list };
    for (d.stored.sections, want) |s, t| try testing.expectEqual(t, s.body_table);
    try testing.expectEqual(0, d.stored.opaques.len);
    try testing.expectEqualStrings("21.0", d.bytes(d.stored.versions[0].version_text));
    const pool = d.stored.type_pools[0];
    try testing.expectEqual(4, pool.types.count);
    try testing.expectEqual(1, pool.nested_count);
    const ts = d.stored.types;
    try testing.expectEqualStrings("x", d.bytes(ts[0].label));
    try testing.expectEqual(4, ts[2].b);
    try testing.expectEqualStrings("Name", d.bytes(ts[2].texts.first.at(d.stored.texts).text));
    try testing.expectEqual(0xffffffff, ts[4].a);
    const dev = d.stored.deviations[0];
    try testing.expectEqual(lw.Stored.Deviation.Rule.type_length, dev.rule);
    try testing.expectEqual(4, dev.row.index());
    const entries = d.stored.type_map_entries;
    try testing.expectEqual(2, entries.len);
    try testing.expectEqual(1, entries[0].type_index);
    try testing.expectEqual(lw.Stored.TypeMapEntry.Flags{ .has_save_data = true }, entries[0].flags);
    const slot = d.stored.data_slots[0];
    try testing.expectEqualSlices(u8, &dfds, d.bytes(slot.value));
    var marked: u32 = 0;
    for (d.derived.extents) |x| marked += @intFromBool(x.table == .data_slot and x.row.index() == 0 and x.len == dfds.len and (x.field_index == .none or x.field_index == fieldOf(.data_slot, "value")));
    try testing.expectEqual(2, marked);
    const ht = d.stored.heap_type_lists[0];
    try testing.expectEqual(5, ht.a);
    try testing.expectEqual(1, ht.b);
    const link = d.stored.links[0];
    try testing.expectEqual(lw.Fourcc.of("VILB"), link.kind);
    const name = internal.section.links.firstName(d.stored.link_parts, link).?;
    try testing.expectEqualStrings("a.lvl", d.bytes(d.stored.texts[name.first].text));
    try testing.expectEqual(3, link.parts.count);
    try testing.expectEqual(lw.Stored.LinkPart.Kind.path, link.parts.nth(1).at(d.stored.link_parts).kind);

    var e = lw.Edit.begin(gpa, d);
    defer e.deinit();
    const types_copy = try gpa.dupe(lw.Stored.Type, ts);
    defer gpa.free(types_copy);
    types_copy[2].b = 99;
    try e.replace(.types, types_copy);
    var refusal: lw.Edit.Refusal = undefined;
    try testing.expectError(error.Refused, e.commit(&refusal));
    try testing.expectEqual(lw.Stored.Deviation.Rule.typed_form, refusal.rule);
}
