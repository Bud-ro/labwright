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

const pool = @import("catalogue_pool.zig");

const docs = @import("docs");

fn info(comptime r: Rule) pool.Entry(rows.RuleInfo) {
    @setEvalBranchQuota(100_000);
    const name = @tagName(r);
    var upper: [name.len]u8 = undefined;
    _ = std.ascii.upperString(&upper, name);
    return .{ .row = .{ .rule = r.id(), .table = if (r.table()) |t| t.id() else no_table, .reserved = 0, .name = .empty, .doc = .empty }, .texts = .{ name, @field(docs, "LW_DOC_LW_RULE_" ++ upper) } };
}

pub const catalog = pool.rule_infos;

pub const entries = [_]pool.Entry(rows.RuleInfo){
    info(.header_copy),
    info(.reserved_words),
    info(.data_size),
    info(.data_lead),
    info(.trailing_bytes),
    info(.section_gap),
    info(.descriptor_word8),
    info(.descriptor_word16),
    info(.heap_length),
    info(.type_length),
    info(.link_count),
    info(.link_terminator),
    info(.row_range),
    info(.span_range),
    info(.table_code),
    info(.boolean),
    info(.file_row),
    info(.block_order),
    info(.data_order),
    info(.name_order),
    info(.section_body),
    info(.deviation_target),
    info(.heap_records),
    info(.record_scope),
    info(.record_form),
    info(.item_form),
    info(.typed_form),
    info(.c_heap_values),
};

comptime {
    for (entries, 0..) |e, i| {
        if (e.row.rule != i) @compileError("the rule catalog is out of order");
    }
    if (entries.len != Rule.count) @compileError("the rule catalog misses a rule");
}
