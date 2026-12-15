const schema = @import("schema");

export fn lw_describe(table: u16) ?*const anyopaque {
    return schema.describe(table);
}

export fn lw_rule_name(rule: u16) ?[*:0]const u8 {
    return schema.ruleName(rule);
}
