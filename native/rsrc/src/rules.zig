//! DRAFT: What the library knows of each `Rule` besides its declaration: the table its rows lie in, whether it
//! names bytes that a deviation holds, and how many; and the bytes of each deviation by rule and row
//! (`Overrides`), for the encoders of section bodies.

const lw = @import("labwright_rsrc.zig");
const parse = @import("container/parse.zig");
const std = @import("std");
const Table = lw.Table;

const Rule = lw.Stored.Deviation.Rule;

pub const count = @typeInfo(Rule).@"enum".field_names.len;

pub fn table(r: Rule) ?Table {
    return switch (r) {
        inline else => |x| @field(Rule.tables, @tagName(x)),
    };
}

pub fn deviationLen(r: Rule) ?u32 {
    return switch (r) {
        .header_copy => parse.header_len,
        .reserved_words => reserved_len,
        .data_size, .descriptor_word8, .descriptor_word16, .heap_length, .link_count => word_len,
        .type_length, .link_terminator => half_word_len,
        .data_lead, .trailing_bytes, .section_gap => null,
        .row_range, .span_range, .table_code, .boolean, .file_row, .block_order, .data_order, .name_order, .section_body, .deviation_target, .heap_records, .record_scope, .record_form, .item_form, .typed_form, .c_heap_values => 0,
    };
}

pub fn isDeviation(r: Rule) bool {
    return deviationLen(r) != 0;
}

pub const reserved_len = 12;
const word_len = 4;
const half_word_len = 2;

const Override = struct { span: lw.Span(.bytes), row: u32 };

/// DRAFT: The bytes of each deviation, by `overrideKey`, for the encoders of section bodies.
pub const Overrides = std.AutoHashMapUnmanaged(u64, Override);

/// DRAFT: The key of the deviation of `rule` at row `row`.
pub fn overrideKey(rule: Rule, row: u32) u64 {
    return @as(u64, @backingInt(rule)) << 32 | row;
}
