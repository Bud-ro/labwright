const std = @import("std");
const lw = @import("labwright_rsrc");
const testing = std.testing;
const api = lw.api;
const rules = lw.internal.rules;
const Table = lw.Table;

test "every rule is named, and applies to the table the declarations give it" {
    for (0..rules.rule_count) |i| {
        const r: rules.Rule = @fromBackingInt(@as(u16, @intCast(i)));
        try testing.expectEqualStrings(@tagName(r), std.mem.span(lw.internal.schema.ruleName(@backingInt(r)).?));
        try testing.expectEqual(rules.ruleTable(r), @as(?Table, switch (r) {
            inline else => |d| @field(api.Rule.tables, @tagName(d)),
        }));
    }
}
