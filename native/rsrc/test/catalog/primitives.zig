const internal = @import("labwright_rsrc_internal");
const lw = internal.lw;
const std = @import("std");
const testing = std.testing;
const none = lw.schema.none;
const diagram = @import("../fixtures/diagram.zig");
const rsrc = @import("../fixtures/rsrc.zig");
const add_id = diagram.add_id;

test "the primitive catalogs are read with no document" {
    const ps = lw.catalog.rows(lw.catalog.Primitive);
    var found = false;
    for (ps) |p| {
        if (p.id == add_id) found = std.mem.eql(u8, rsrc.catalogText(p.name), "Add");
    }
    try testing.expect(found);
    try testing.expectEqual(add_id, ps[internal.c.lw_find(null, .primitive, add_id)].id);
    const ts = lw.catalog.rows(lw.catalog.PrimitiveTerminal);
    try testing.expect(ts.len > 0);
    var classes: u32 = 0;
    for (ts) |t| {
        if (t.by_class.set) classes += 1 else try testing.expect(internal.c.lw_find(null, .primitive, t.id) != none);
    }
    try testing.expect(classes > 0);
}
