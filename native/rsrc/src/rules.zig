//! What the library knows of each `Rule` besides its declaration: the table its rows lie in, whether it
//! names bytes that a deviation holds, and how many.

const std = @import("std");
const api = @import("api.zig");
const Table = api.Table;

pub const Rule = api.Rule;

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

comptime {
    for (std.enums.values(Rule)) |r| if (isDeviation(r) != ((deviationLen(r) orelse 1) != 0)) @compileError(@tagName(r) ++ ": the rules that name bytes are not link_terminator and the rules before it");
}

const no_table = api.no_table;
pub const header_len = 32;
pub const reserved_len = 12;
const word_len = 4;
const half_word_len = 2;

pub const FaultReason = api.FaultReason;
