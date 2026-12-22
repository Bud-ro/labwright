const internal = @import("labwright_rsrc_internal");
const lw = internal.lw;
const std = @import("std");
const testing = std.testing;
const rules = internal.rules;
const Table = lw.Table;

test "every rule applies to the table the declarations give it" {
    for (0..rules.rule_count) |i| {
        const r: lw.container.Rule = @fromBackingInt(@as(u16, @intCast(i)));
        try testing.expectEqual(rules.ruleTable(r), @as(?Table, switch (r) {
            inline else => |d| @field(lw.container.Rule.tables, @tagName(d)),
        }));
    }
}
