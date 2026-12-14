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
    heap_types_undecoded,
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

fn info(comptime r: Rule, comptime name: []const u8, comptime doc: []const u8) pool.Entry(rows.RuleInfo) {
    return .{ .row = .{ .rule = r.id(), .table = if (r.table()) |t| t.id() else no_table, .reserved = 0, .name = .empty, .doc = .empty }, .texts = .{ name, doc } };
}

pub const catalogue = pool.rule_infos;

pub const entries = [_]pool.Entry(rows.RuleInfo){
    info(.header_copy, "header_copy", "the info area begins with a copy of the 32-byte file header; bytes: the copy the file holds"),
    info(.reserved_words, "reserved_words", "the three words after the header copy are 0, 0 and 32; bytes: the 12 bytes the file holds"),
    info(.data_size, "data_size", "the header's data size is the info offset less the data offset; bytes: the word the file holds"),
    info(.data_lead, "data_lead", "the first section of the data area starts at the data offset; bytes: what lies before it"),
    info(.trailing_bytes, "trailing_bytes", "the file ends where the info area ends; bytes: what follows it"),
    info(.section_gap, "section_gap", "a section's stored bytes are followed by zero bytes up to the next multiple of 4; bytes: what follows them up to the next section or the info area"),
    info(.descriptor_word8, "descriptor_word8", "the word at offset 8 of a section descriptor is zero; bytes: the word the file holds"),
    info(.descriptor_word16, "descriptor_word16", "the word at offset 16 of a section descriptor is zero; bytes: the word the file holds"),
    info(.heap_length, "heap_length", "a heap begins with its body length less 4; bytes: the word the file holds"),
    info(.type_length, "type_length", "a type descriptor begins with its own length; bytes: the word the file holds, which for a base nested in a typedef exceeds its extent"),
    info(.link_count, "link_count", "a link list's entry count is the number of links it holds; bytes: the count the file holds where the walk stopped early"),
    info(.link_terminator, "link_terminator", "a link list ends with the word 3; bytes: the word the file holds"),
    info(.row_range, "row_range", "every row a field names lies inside its table"),
    info(.span_range, "span_range", "every span lies inside the pool"),
    info(.table_code, "table_code", "a table field names a table that can hold the row"),
    info(.boolean, "boolean", "every boolean field holds 0 or 1"),
    info(.file_row, "file_row", "LW_T_FILE has exactly one row"),
    info(.block_order, "block_order", "the sections of one tag are contiguous"),
    info(.data_order, "data_order", "data_order numbers the sections 0 to n-1"),
    info(.name_order, "name_order", "name_order numbers the named sections 0 to n-1, and an unnamed section has an empty name"),
    info(.section_body, "section_body", "each head row belongs to exactly one section and names it back"),
    info(.deviation_target, "deviation_target", "a deviation names a row of its rule's table, with bytes of the rule's size"),
    info(.heap_records, "heap_records", "the heaps, then the c heaps, own consecutive runs of records in section order"),
    info(.record_scope, "record_scope", "scopes nest, and only an unclosed scope's record lies open at the end of its heap"),
    info(.record_form, "record_form", "a record's fields can be written as one record form"),
    info(.item_form, "item_form", "an item's kind and value fit the list that holds it"),
    info(.typed_form, "typed_form", "the rows of a typed section can be written as its body"),
    info(.c_heap_values, "c_heap_values", "a c heap holds one value per object or reference whose oid tag 0xfd stands bare, and four per number of no bytes whose id is 0x1f, 0x22, 0x23, 0x2d, 0x4a, 0x4c, 0x5f, 0x7a, 0x87, 0x8b, 0xd6, 0x10d, 0x129, 0x163 or 0x164"),
};

comptime {
    for (entries, 0..) |e, i| {
        if (e.row.rule != i) @compileError("the rule catalogue is out of order");
    }
    if (entries.len != Rule.count) @compileError("the rule catalogue misses a rule");
}
