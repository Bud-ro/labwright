const internal = @import("labwright_rsrc_internal");
const lw = internal.lw;
const std = @import("std");
const testing = std.testing;
const rules = internal.rules;
const Table = lw.Table;

test "every rule applies to the table the declarations give it" {
    for (0..rules.count) |i| {
        const r: lw.Deviation.Rule = @fromBackingInt(@as(u16, @intCast(i)));
        try testing.expectEqual(rules.table(r), @as(?Table, switch (r) {
            inline else => |d| @field(lw.Deviation.Rule.tables, @tagName(d)),
        }));
    }
}
