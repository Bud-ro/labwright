//! DRAFT: Editing

const api = @import("../api.zig");
const std = @import("std");
const table = api.table;
const Table = api.Table;
const Reserved = table.Reserved;

/// DRAFT: A rule of the format that a deviation or a refusal names. A rule whose rows lie in one table names
/// it in parentheses. A rule that names bytes says what the bytes of its deviation
/// hold.
pub const Rule = enum(u16) {
    /// DRAFT: the info area begins with a copy of the 32-byte file header; bytes: the copy the file holds
    header_copy,
    /// DRAFT: the three words after the header copy are 0, 0 and 32; bytes: the 12 bytes the file holds
    reserved_words,
    /// DRAFT: the header's data size is the info offset less the data offset; bytes: the word the file
    /// holds
    data_size,
    /// DRAFT: the first section of the data area starts at the data offset; bytes: what lies before it
    data_lead,
    /// DRAFT: the file ends where the info area ends; bytes: what follows it
    trailing_bytes,
    /// DRAFT: a section's stored bytes are followed by zero bytes up to the next multiple of 4; bytes:
    /// what follows them up to the next section or the info area
    section_gap,
    /// DRAFT: the word at offset 8 of a section descriptor is zero; bytes: the word the file holds
    descriptor_word8,
    /// DRAFT: the word at offset 16 of a section descriptor is zero; bytes: the word the file holds
    descriptor_word16,
    /// DRAFT: a heap begins with its body length less 4; bytes: the word the file holds
    heap_length,
    /// DRAFT: a type descriptor begins with its own length; bytes: the word the file holds, which for a
    /// base nested in a typedef exceeds its extent
    type_length,
    /// DRAFT: a link list's entry count is the number of links it holds; bytes: the count the file holds
    /// where the walk stopped early
    link_count,
    /// DRAFT: a link list ends with the word 3; bytes: the word the file holds
    link_terminator,
    /// DRAFT: every row a field names lies inside its table
    row_range,
    /// DRAFT: every span lies inside the pool
    span_range,
    /// DRAFT: a table field names a table that can hold the row
    table_code,
    /// DRAFT: every boolean field holds 0 or 1
    boolean,
    /// DRAFT: LW_T_FILE has exactly one row
    file_row,
    /// DRAFT: the sections of one tag are contiguous
    block_order,
    /// DRAFT: data_order numbers the sections 0 to n-1
    data_order,
    /// DRAFT: name_order numbers the named sections 0 to n-1, and an unnamed section has an empty name
    name_order,
    /// DRAFT: each head row belongs to exactly one section and names it back
    section_body,
    /// DRAFT: a deviation names a row of its rule's table, with bytes of the rule's size
    deviation_target,
    /// DRAFT: the heaps, then the c heaps, own consecutive runs of records in section order
    heap_records,
    /// DRAFT: scopes nest, and only an unclosed scope's record lies open at the end of its heap
    record_scope,
    /// DRAFT: a record's fields can be written as one record form
    record_form,
    /// DRAFT: an item's kind and value fit the list that holds it
    item_form,
    /// DRAFT: the rows of a typed section can be written as its body
    typed_form,
    /// DRAFT: a c heap holds one value per object or reference whose oid tag 0xfd stands bare, and four
    /// per number of no bytes whose id is 0x1f, 0x22, 0x23, 0x2d, 0x4a, 0x4c, 0x5f, 0x7a, 0x87,
    /// 0x8b, 0xd6, 0x10d, 0x129, 0x163 or 0x164
    c_heap_values,

    /// DRAFT: The table whose rows each rule applies to; null for a rule that the rows of every table obey.
    pub const tables: std.enums.EnumFieldStruct(Rule, ?Table, null) = .{
        .header_copy = .file,
        .reserved_words = .file,
        .data_size = .file,
        .data_lead = .file,
        .trailing_bytes = .file,
        .section_gap = .section,
        .descriptor_word8 = .section,
        .descriptor_word16 = .section,
        .heap_length = .heap,
        .type_length = .type,
        .link_count = .link_list,
        .link_terminator = .link_list,
        .row_range = null,
        .span_range = null,
        .table_code = null,
        .boolean = null,
        .file_row = .file,
        .block_order = .section,
        .data_order = .section,
        .name_order = .section,
        .section_body = .section,
        .deviation_target = .deviation,
        .heap_records = .heap,
        .record_scope = .record,
        .record_form = .record,
        .item_form = .item,
        .typed_form = .section,
        .c_heap_values = .c_heap,
    };
};

/// DRAFT: Why lw_edit_commit refused: the first rule it found broken, and where.
pub const Refusal = extern struct {
    table: Table,
    /// DRAFT: the field that breaks it: its index among the fields of the table's row, as the description
    /// numbers them
    field_index: u16,
    row: u32,
    rule: Rule,
    reserved: Reserved(u16),
};
