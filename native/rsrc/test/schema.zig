const std = @import("std");
const lw = @import("labwright_rsrc");
const testing = std.testing;
const api = lw.api;
const Table = lw.Table;

test "every row type has the size and fields its description states" {
    var layer: lw.Layer = .stored;
    inline for (0..Table.count) |i| {
        const t: Table = @fromBackingInt(i);
        const info = lw.describe(t);
        try testing.expectEqualStrings(@tagName(t), std.mem.span(info.table));
        try testing.expectEqual(@sizeOf(api.Row(t)), info.row_size);
        try testing.expectEqual(api.metaOf(t).layer, info.layer);
        try testing.expectEqual(t.isStored(), info.layer == .stored);
        try testing.expect(@intFromEnum(info.layer) >= @intFromEnum(layer));
        layer = info.layer;
        var last: u16 = 0;
        for (info.fields[0..info.field_count], 0..) |f, k| {
            if (k != 0) try testing.expect(f.offset > last);
            last = f.offset;
        }
    }
    try testing.expectEqual(0, lw.lw_row_size(@fromBackingInt(Table.count)));
}

test "the description gives each field's selector, cases, key part and flags" {
    const field = struct {
        fn of(t: lw.Table, name: []const u8) lw.Field {
            const info = lw.describe(t);
            for (info.fields[0..info.field_count]) |f| if (std.mem.eql(u8, std.mem.span(f.name), name)) return f;
            unreachable;
        }
    }.of;
    const what = field(.node, "what");
    try testing.expectEqualStrings("kind", std.mem.span(what.selector.?));
    try testing.expect(what.flags.nullable);
    var primitive = false;
    var sub_vi = false;
    for (what.cases.?[0..what.case_count]) |c| {
        primitive = primitive or (c.value == @backingInt(api.NodeKind.primitive) and c.type == .code and c.refers == Table.primitive.id());
        sub_vi = sub_vi or (c.value == @backingInt(api.NodeKind.sub_vi) and c.type == .row and c.refers == Table.link.id());
    }
    try testing.expect(primitive and sub_vi);
    const row = field(.deviation, "row");
    try testing.expect(row.type == .row and row.refers == lw.no_table and row.case_count == 0);
    try testing.expectEqualStrings("table", std.mem.span(row.selector.?));
    const code = field(.object, "class_code");
    try testing.expect(code.type == .code and code.refers == Table.class.id());
    try testing.expectEqualStrings("heap", std.mem.span(code.selector.?));
    try testing.expectEqual(1, field(.section, "id").is_key);
    try testing.expectEqual(2, field(.section, "tag").is_key);
    try testing.expectEqual(1, field(.class, "code").is_key);
    try testing.expectEqual(2, field(.class, "heap").is_key);
    try testing.expectEqual(0, field(.primitive_terminal, "id").is_key);
    try testing.expectEqual(Table.utf8_text.id(), field(.section, "name").refers);
    try testing.expectEqual(lw.no_table, field(.utf8_text, "utf8").refers);
    try testing.expect(field(.save_record, "execution_system").flags.open);
    try testing.expectEqual(lw.none, lw.lw_find(null, .primitive_terminal, 0));
}
