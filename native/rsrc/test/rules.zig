const internal = @import("labwright_rsrc_internal");
const lw = internal.lw;
const std = @import("std");
const testing = std.testing;
const api = lw.api;
const rules = internal.rules;
const Table = lw.Table;

test "every rule applies to the table the declarations give it" {
    for (0..rules.rule_count) |i| {
        const r: rules.Rule = @fromBackingInt(@as(u16, @intCast(i)));
        try testing.expectEqual(rules.ruleTable(r), @as(?Table, switch (r) {
            inline else => |d| @field(api.Rule.tables, @tagName(d)),
        }));
    }
}
