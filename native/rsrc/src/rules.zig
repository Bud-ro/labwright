const std = @import("std");
const rows = @import("rows.zig");
const api = @import("api");
const Table = rows.Table;

pub const Rule = api.Rule;

pub fn ruleOf(raw: u16) ?Rule {
    return if (raw < rule_count) @fromBackingInt(raw) else null;
}

pub const rule_count = @typeInfo(Rule).@"enum".field_names.len;

pub fn ruleTable(r: Rule) ?Table {
    return switch (r) {
        inline else => |x| @field(Rule.tables, @tagName(x)),
    };
}

pub fn deviationLen(r: Rule) ?u32 {
    return switch (r) {
        .header_copy => header_len,
        .reserved_words => reserved_len,
        .data_size, .descriptor_word8, .descriptor_word16, .heap_length, .link_count => word_len,
        .type_length, .link_terminator => half_word_len,
        .data_lead, .trailing_bytes, .section_gap => null,
        else => 0,
    };
}

pub fn isDeviation(r: Rule) bool {
    return @backingInt(r) <= @backingInt(Rule.link_terminator);
}

pub const no_table = rows.no_table;
pub const header_len = 32;
pub const reserved_len = 12;
pub const word_len = 4;
pub const half_word_len = 2;

pub const FaultReason = api.FaultReason;
