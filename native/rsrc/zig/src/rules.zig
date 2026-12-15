const std = @import("std");
const rows = @import("rows.zig");
const Table = rows.Table;

pub const Rule = enum(u16) {
    header_copy,
    reserved_words,
    data_size,
    data_lead,
    trailing_bytes,
    section_gap,
    descriptor_word8,
    descriptor_word16,
    heap_length,
    type_length,
    link_count,
    link_terminator,
    row_range,
    span_range,
    table_code,
    boolean,
    file_row,
    block_order,
    data_order,
    name_order,
    section_body,
    deviation_target,
    heap_records,
    record_scope,
    record_form,
    item_form,
    typed_form,
    c_heap_values,

    pub fn id(r: Rule) u16 {
        return @backingInt(r);
    }

    pub fn of(raw: u16) ?Rule {
        return if (raw < count) @fromBackingInt(raw) else null;
    }

    pub const count = @typeInfo(Rule).@"enum".field_names.len;

    pub fn table(r: Rule) ?Table {
        return switch (r) {
            .header_copy, .reserved_words, .data_size, .data_lead, .trailing_bytes, .file_row => .file,
            .section_gap, .descriptor_word8, .descriptor_word16, .block_order, .data_order, .name_order, .section_body => .section,
            .heap_length, .heap_records => .heap,
            .type_length => .type,
            .link_count, .link_terminator => .link_list,
            .typed_form => .section,
            .record_scope, .record_form => .record,
            .item_form => .item,
            .c_heap_values => .c_heap,
            .deviation_target => .deviation,
            .row_range, .span_range, .table_code, .boolean => null,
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
};

pub const no_table = rows.no_table;
pub const header_len = 32;
pub const reserved_len = 12;
pub const word_len = 4;
pub const half_word_len = 2;

pub const FaultReason = enum(u32) {
    heap_too_short,
    heap_truncated,
    heap_unknown_lead,
    heap_marker,
    heap_list_lead,
    heap_item_tag,
    heap_wide_escape,
    heap_reference_form,
    heap_close_list,
    heap_close_unopened,
    heap_close_mismatch,
    nested_file_refused,
    types_undecoded,
    reencode_differs,
    type_map_undecoded,
    heap_type_list_undecoded,
    link_undecoded,
    link_stopped,
    data_space_no_context,
    data_space_undecoded,
    data_space_stopped,
    declared_undecoded,
    heap_length_width,
    older_form_not_derived,
};

comptime {
    const Declared = @import("api").Rule;
    const names = @typeInfo(Rule).@"enum".field_names;
    if (names.len != @typeInfo(Declared).@"enum".field_names.len) @compileError("Rule and the declared lw_rule differ");
    for (names) |name| {
        if (@backingInt(@field(Rule, name)) != @backingInt(@field(Declared, name))) @compileError("Rule." ++ name ++ " is not the declared value");
        const t = @field(Declared.tables, name);
        if ((@field(Rule, name).table() == null) != (t == null)) @compileError("Rule." ++ name ++ " applies to another table than declared");
        if (t != null and @field(Rule, name).table().? != t.?) @compileError("Rule." ++ name ++ " applies to another table than declared");
    }
}
