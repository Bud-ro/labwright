const internal = @import("labwright_rsrc_internal");
const lw = internal.lw;
const std = @import("std");
const testing = std.testing;
const rsrc = @import("../fixtures/rsrc.zig");
const catalogText = rsrc.catalogText;

test "the tag and type code catalogs are read with no document" {
    try testing.expect(internal.c.lw_find(null, .tag, @backingInt(lw.fields.Fourcc.of("VCTP"))) != lw.schema.none);
    try testing.expect(internal.c.lw_find(null, .type_code, 0xf1) != lw.schema.none);
    const classes = lw.catalog.rows(lw.catalog.Class);
    try testing.expectEqual(1, internal.c.lw_find(null, .class, @as(u64, @backingInt(classes[1].heap)) << 16 | @backingInt(classes[1].code)));
    const attributes = lw.catalog.rows(lw.catalog.Attribute);
    try testing.expectEqual(1, internal.c.lw_find(null, .attribute, @as(u64, @backingInt(attributes[1].id_space)) << 16 | attributes[1].id));
}

test "the refnum kind and measure flavor catalogs, and the codes only signals record, are read with no document" {
    const kinds = lw.catalog.rows(lw.catalog.RefnumKind);
    try testing.expectEqualStrings("class_instance", catalogText(kinds[internal.c.lw_find(null, .refnum_kind, 30)].name));
    const flavors = lw.catalog.rows(lw.catalog.MeasureFlavor);
    try testing.expectEqualStrings("time_stamp", catalogText(flavors[internal.c.lw_find(null, .measure_flavor, 6)].name));
    for ([_]u64{ 0x51, 0x71, 0xff }) |code| try testing.expect(internal.c.lw_find(null, .type_code, code) != lw.schema.none);
}
