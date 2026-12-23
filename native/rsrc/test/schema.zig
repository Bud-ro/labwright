const internal = @import("labwright_rsrc_internal");
const lw = internal.lw;
const declarations = internal.declarations;
const std = @import("std");
const testing = std.testing;
const Table = lw.Table;

test "every row type has the size and fields its description states" {
    var layer: lw.Table.Layer = .stored;
    inline for (0..Table.count) |i| {
        const t: Table = @fromBackingInt(i);
        const info = lw.schema.describe(t);
        try testing.expectEqualStrings(@tagName(t), info.table);
        try testing.expectEqual(@sizeOf(declarations.of(t).row), info.row_size);
        try testing.expectEqual(declarations.of(t).layer, info.layer);
        try testing.expectEqual(t.isStored(), info.layer == .stored);
        try testing.expect(@backingInt(info.layer) >= @backingInt(layer));
        layer = info.layer;
        var last: u16 = 0;
        for (info.fields, 0..) |f, k| {
            if (k != 0) try testing.expect(f.offset > last);
            last = f.offset;
        }
    }
    try testing.expectEqual(0, internal.c.lw_row_size(@fromBackingInt(Table.count)));
}

test "the description gives each field's selector, cases, key part and flags" {
    const field = struct {
        fn of(t: lw.Table, name: []const u8) lw.schema.Description.Field {
            const info = lw.schema.describe(t);
            for (info.fields) |f| if (std.mem.eql(u8, f.name, name)) return f;
            unreachable;
        }
    }.of;
    const what = field(.node, "what");
    try testing.expectEqualStrings("kind", what.selector.?);
    try testing.expect(what.nullable);
    var primitive = false;
    var sub_vi = false;
    for (what.cases) |c| {
        primitive = primitive or (c.value == @backingInt(lw.Node.Kind.primitive) and c.type == .code and c.refers == Table.primitive.id());
        sub_vi = sub_vi or (c.value == @backingInt(lw.Node.Kind.sub_vi) and c.type == .row and c.refers == Table.link.id());
    }
    try testing.expect(primitive and sub_vi);
    const row = field(.deviation, "row");
    try testing.expect(row.type == .row and row.refers == lw.schema.no_table and row.cases.len == 0);
    try testing.expectEqualStrings("table", row.selector.?);
    const code = field(.object, "class_code");
    try testing.expect(code.type == .code and code.refers == Table.class.id());
    try testing.expectEqualStrings("heap", code.selector.?);
    try testing.expectEqual(1, field(.section, "id").is_key);
    try testing.expectEqual(2, field(.section, "tag").is_key);
    try testing.expectEqual(1, field(.class, "code").is_key);
    try testing.expectEqual(2, field(.class, "heap").is_key);
    try testing.expectEqual(0, field(.primitive_terminal, "id").is_key);
    try testing.expectEqual(Table.utf8_text.id(), field(.section, "name").refers);
    try testing.expectEqual(lw.schema.no_table, field(.utf8_text, "utf8").refers);
    try testing.expectEqual(lw.schema.none, internal.c.lw_find(null, .primitive_terminal, 0));
}
