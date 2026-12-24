const internal = @import("labwright_rsrc_internal");
const lw = internal.lw;
const std = @import("std");
const testing = std.testing;
const diagram = @import("../fixtures/diagram.zig");
const add_id = diagram.add_id;

test "the primitives name Add" {
    const add = for (lw.catalog.primitives) |p| {
        if (p.id == add_id) break p;
    } else return error.TestExpectedEqual;
    try testing.expectEqualStrings("Add", add.name);
}

test "the primitive terminals ascend by id, by_class, terminal_index, width and height, and name a primitive or a class" {
    const ts = lw.catalog.primitive_terminals;
    var classes: u32 = 0;
    for (ts, 0..) |t, i| {
        if (i > 0) {
            const p = ts[i - 1];
            const a = [_]i64{ p.id, @intFromBool(p.by_class), p.terminal_index, p.size.width, p.size.height };
            const b = [_]i64{ t.id, @intFromBool(t.by_class), t.terminal_index, t.size.width, t.size.height };
            try testing.expect(std.mem.order(i64, &a, &b) != .gt);
        }
        if (t.by_class) {
            classes += 1;
        } else try testing.expect(for (lw.catalog.primitives) |p| {
            if (p.id == t.id) break true;
        } else false);
    }
    try testing.expect(classes > 0);
}
