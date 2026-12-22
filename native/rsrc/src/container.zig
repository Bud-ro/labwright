//! DRAFT: The file around the sections: the container, its sections and their shared lists, the summary, and what the reader could not read.

const lw = @import("labwright_rsrc.zig");
const schema = @import("schema.zig");
const std = @import("std");
const Table = lw.Table;
const Ref = lw.Ref;
const Optional = lw.Optional;
const Run = lw.Run;
const Meta = schema.Meta;
const select = schema.select;
const TextSpan = lw.Span.Text;
const Utf8Span = lw.Span.Utf8;
const BytesSpan = lw.Span.Bytes;
const AnyRef = lw.AnyRef;
const Undecoded = lw.Span.Undecoded;
const Bool = schema.Bool;
const Fourcc = lw.Fourcc;

/// DRAFT: The file as a whole; one row. Offsets, sizes, the second copy of the header and all padding are
/// not stored: lw_emit works them out.
///
/// File layout: the RSRC image starts at image_at of the bytes given to lw_parse. Its first 32 bytes are
/// the header. The first section starts at offset 32 of the image, plus the length of the bytes of the
/// deviation of rule LW_RULE_DATA_LEAD when there is one. The sections follow in data_order. Each is a
/// big-endian u32 length and that many stored bytes, then the bytes of the section's deviation of rule
/// LW_RULE_SECTION_GAP when it has one, else zero bytes up to the next offset of the image that is a
/// multiple of 4. The info area starts where the last section's padding ends; it holds a copy of the
/// header, the block list, the section descriptors and the name table.
/// When lw_section.compressed is 0, a section's stored bytes are its body. When it is 1, they are a
/// big-endian u32, the length of the body inflated, then a zlib stream (RFC 1950) that inflates to the
/// body; that word, the stream and the padding after them are not in the LW_EMIT_FORM_INFLATED form.
/// lw_section.compressed says which a section is: the stored bytes are not to be sniffed. Byte k of a
/// section's body is byte at + 4 + k of the LW_EMIT_FORM_INFLATED emission, where `at` is that of the
/// section's row extent (LW_T_EXTENT); a byte of a compressed section has no stored position of its own.
/// A document from lw_open was parsed from its section's inflated body.
pub const File = extern struct {
    /// DRAFT: what the file is: LVIN a VI, LVCC a control, LVAR a library, LMNU a menu
    kind: Fourcc,
    /// DRAFT: the program that wrote the file, as the header names it
    creator: Fourcc,
    /// DRAFT: the format version word of the header
    format: u16,
    /// DRAFT: what the RSRC image was found inside; lw_emit writes the image alone
    wrapper: Wrapper,
    /// DRAFT: where the RSRC image starts in the bytes lw_parse was given: 0 when unwrapped; in a PNG, the
    /// start of the niVI chunk's data, whose type is the four bytes at image_at - 4 and whose
    /// length is the big-endian u32 at image_at - 8; 0 for a document from lw_open
    image_at: u32,

    pub const meta: Meta(File) = .{
        .table = .file,
        .layer = .stored,
        .placed_fields = true,
    };

    /// DRAFT: What the RSRC image was found inside.
    pub const Wrapper = enum(u16) {
        /// DRAFT: nothing: the bytes are the RSRC image
        none,
        /// DRAFT: a PNG image, in its niVI chunk
        png,
    };
};

/// DRAFT: One section. The rows are in the order the file lists the sections, block by block. The key is the
/// tag and the id together: ((uint64_t)tag << 32) | (uint32_t)id.
pub const Section = extern struct {
    /// DRAFT: the section tag, which its block shares
    tag: lw.Key(.tag, Fourcc),
    /// DRAFT: the section's id within its block
    id: i32,
    /// DRAFT: its name; empty when the section has none. A section of a VI that holds a file is observed
    /// to have none
    name: TextSpan,
    /// DRAFT: its place among the sections in the data area, counted from 0
    data_order: u32,
    /// DRAFT: its place among the named sections in the name table, counted from 0; LW_NONE when it has no
    /// name
    name_order: Optional(u32),
    /// DRAFT: 1 when its stored bytes are compressed (see lw_file)
    compressed: Bool(u16),
    /// DRAFT: the table that holds its head row; LW_T_FILE for a section that holds a file
    body_table: Table,
    /// DRAFT: its head row in that table. For LW_T_FILE, the section's place among the sections of this
    /// document that hold a file, in section order; lw_open gives that file
    body: AnyRef,

    pub const meta: Meta(Section) = .{
        .table = .section,
        .layer = .stored,
        .key = &.{ .id, .tag },
        .placed_fields = true,
        .select = &.{
            select(Section, .body, .body_table, &.{.{ .when = .file, .is = .int }}, .selected_table_row),
        },
    };
};

/// DRAFT: The body of a section the reader does not read.
pub const Opaque = extern struct {
    /// DRAFT: the section's body
    bytes: Undecoded,

    pub const meta: Meta(Opaque) = .{
        .table = .@"opaque",
        .layer = .stored,
        .placed_fields = true,
    };
};

/// DRAFT: A place where the file does not hold what a rule of the format implies. lw_emit applies every rule
/// except where a row here says otherwise, so a file that follows the rules has no rows.
pub const Deviation = extern struct {
    rule: Rule,
    /// DRAFT: the table of the row the rule applies to
    table: Table,
    row: AnyRef,
    /// DRAFT: what the file holds in place of what the rule implies
    bytes: BytesSpan,

    pub const meta: Meta(Deviation) = .{
        .table = .deviation,
        .layer = .stored,
        .select = &.{
            select(Deviation, .row, .table, &.{}, .selected_table_row),
        },
    };
};

/// DRAFT: The row of LW_T_WORD and of LW_T_DERIVED_WORD, which share it.
pub const Word = extern struct {
    /// DRAFT: one number of a list that a row owns
    value: u32,

    /// DRAFT: lists of numbers owned by rows of stored tables
    pub const stored: Meta(Word) = .{
        .table = .word,
        .layer = .stored,
    };

    /// DRAFT: lists of numbers owned by rows of derived tables
    pub const derived: Meta(Word) = .{
        .table = .derived_word,
        .layer = .{ .derived = .constants },
    };
};

/// DRAFT: The row of LW_T_TEXT and of LW_T_DERIVED_TEXT, which share it.
pub const Text = extern struct {
    /// DRAFT: one text of a list that a row owns
    text: TextSpan,

    /// DRAFT: lists of texts owned by rows of stored tables
    pub const stored: Meta(Text) = .{
        .table = .text,
        .layer = .stored,
    };

    /// DRAFT: lists of texts owned by rows of derived tables
    pub const derived: Meta(Text) = .{
        .table = .derived_text,
        .layer = .{ .derived = .graph },
    };
};

/// DRAFT: The file at a glance; one row.
pub const Summary = extern struct {
    /// DRAFT: the file's name, as the file records it; empty for a library (LVAR)
    name: TextSpan,
    /// DRAFT: its window title; empty when it has none, and for a library
    title: TextSpan,
    /// DRAFT: the version of LabVIEW that saved the file, or LW_NONE
    version_row: Optional(Ref(.version)),
    /// DRAFT: the LabVIEW libraries that own the file, outermost first. For a document nested in a VI: the
    /// VI's libraries, then the VI's name, then the text "Instance"
    libraries: Run(.derived_text),
    /// DRAFT: the root of its main block diagram, or LW_NONE
    diagram: Optional(Ref(.object)),
    /// DRAFT: the root of its main front panel, or LW_NONE
    panel: Optional(Ref(.object)),
    /// DRAFT: the code page its texts are taken to be in
    text_encoding: TextEncoding,
    /// DRAFT: why the reader takes that code page
    text_encoding_basis: TextEncodingBasis,
    /// DRAFT: the type its CONP section names. For a file whose save record's kind is not
    /// LW_VI_KIND_CONTROL, LW_VI_KIND_GLOBAL or LW_VI_KIND_POLYMORPHIC, it is a function type: the
    /// members of its view (LW_T_TYPE_VIEW) are the slots of the connector pane, in order. For
    /// those three kinds it is not a function type and resolves to none: it is observed to be a
    /// cluster for LW_VI_KIND_GLOBAL and a polymorphic VI type (code 0xf2) for
    /// LW_VI_KIND_POLYMORPHIC. LW_NONE when the file has no CONP section that names a type, and for
    /// a library
    connector: Optional(Ref(.type)),

    pub const meta: Meta(Summary) = .{
        .table = .summary,
        .layer = .{ .derived = .summary },
    };

    /// DRAFT: The code page of a document's texts. A file holds its texts as bytes in the code page of the
    /// machine that saved it, and names that code page nowhere. These are the code pages the reader can
    /// take a document's texts to be in.
    pub const TextEncoding = enum(u32) {
        windows_1252,
        /// DRAFT: code page 932
        shift_jis,
        /// DRAFT: code page 936
        gbk,
        /// DRAFT: code page 950
        big5,
        /// DRAFT: code page 949
        euc_kr,
        utf_8,
    };

    /// DRAFT: Why the reader takes a document's texts to be in the code page it names.
    pub const TextEncodingBasis = enum(u32) {
        /// DRAFT: no text holds a byte of 0x80 or more; the code page is Windows-1252
        ascii,
        /// DRAFT: lw_save_record.region names a locale
        region,
        /// DRAFT: the platform of the font table is one whose texts are UTF-8
        platform,
        /// DRAFT: a font of the font table has a name that belongs to one locale
        font,
        /// DRAFT: a guess from the bytes of the texts
        detected,
    };
};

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

/// DRAFT: Where decoding stopped, and why. A heap of a BDHc or FPHc section is framed into records (LW_T_C_HEAP),
/// and a BDHP or FPHP heap is opaque, but no object, node, wire or control is derived from either: each
/// such section has a fault of reason LW_FAULT_REASON_OLDER_FORM_NOT_DERIVED.
pub const Fault = extern struct {
    section: Ref(.section),
    /// DRAFT: an offset in the section's inflated body, as lw_fault_reason says; otherwise 0
    at: u32,
    reason: Reason,

    pub const meta: Meta(Fault) = .{
        .table = .fault,
        .layer = .{ .derived = .parse },
    };

    /// DRAFT: Why a section was not decoded, or was decoded only in part. Where a reason does not mention lw_fault.at,
    /// the fault concerns the whole section, and `at` is 0.
    pub const Reason = enum(u32) {
        /// DRAFT: the heap is too short to hold its length word
        heap_too_short,
        /// DRAFT: framing of the heap stopped at lw_fault.at
        heap_truncated,
        /// DRAFT: framing of the heap stopped at lw_fault.at
        heap_unknown_lead,
        /// DRAFT: framing of the heap stopped at lw_fault.at
        heap_marker,
        /// DRAFT: framing of the heap stopped at lw_fault.at
        heap_list_lead,
        /// DRAFT: framing of the heap stopped at lw_fault.at
        heap_item_tag,
        /// DRAFT: framing of the heap stopped at lw_fault.at
        heap_wide_escape,
        /// DRAFT: framing of the heap stopped at lw_fault.at
        heap_reference_form,
        /// DRAFT: framing of the heap stopped at lw_fault.at
        heap_close_list,
        /// DRAFT: framing of the heap stopped at lw_fault.at
        heap_close_unopened,
        /// DRAFT: framing of the heap stopped at lw_fault.at
        heap_close_mismatch,
        /// DRAFT: the body begins with the RSRC magic but does not parse as a file, or is nested too deep
        nested_file_refused,
        /// DRAFT: the body does not read as a type pool
        types_undecoded,
        /// DRAFT: the rows read from the body do not encode back to it; lw_fault.at is the first byte where
        /// they differ
        reencode_differs,
        /// DRAFT: the body does not read as a type map
        type_map_undecoded,
        /// DRAFT: the body does not read as a heap type list
        heap_type_list_undecoded,
        /// DRAFT: the body does not read as a link list
        link_undecoded,
        /// DRAFT: the walk of the links stopped at lw_fault.at
        link_stopped,
        /// DRAFT: no saving version, type map or type pool to read the data space by
        data_space_no_context,
        /// DRAFT: the body does not read as a data space
        data_space_undecoded,
        /// DRAFT: the walk of the default values stopped at lw_fault.at
        data_space_stopped,
        /// DRAFT: the body does not read in the form its section tag declares
        declared_undecoded,
        /// DRAFT: framing of the heap stopped at lw_fault.at
        heap_length_width,
        /// DRAFT: a heap in the BDHc/FPHc or BDHP/FPHP form: no object is derived from it
        older_form_not_derived,
    };
};

/// DRAFT: How much of one section the reader decodes. One row per section, in section order.
pub const Coverage = extern struct {
    section: Ref(.section),
    /// DRAFT: the length of its body, inflated; for a section that holds a file, the length of that file's
    /// LW_EMIT_FORM_INFLATED emission
    inflated_len: u32,
    /// DRAFT: how many of those bytes are undecoded: the bytes of the section's rows of
    /// LW_T_UNDECODED_RANGE, each counted for the reason lw_undecoded_why gives. A data slot's value
    /// is framed by its entry's type and does not count. For a section that holds a file, the sum of
    /// the inner document's counts, at most `inflated_len`
    undecoded: u32,
    /// DRAFT: where its stored bytes start in the bytes lw_parse was given, after the section's length
    /// word, counting lw_file.image_at. For a document from lw_open, the offset in its section's
    /// inflated body. 0 for a document an edit made
    stored_at: u32,
    /// DRAFT: how many stored bytes it has: its body, or for a compressed section the inflated length word
    /// and the zlib stream (see lw_file); 0 for a document an edit made
    stored_len: u32,

    pub const meta: Meta(Coverage) = .{
        .table = .coverage,
        .layer = .{ .derived = .coverage },
        .sorted = &.{.section},
    };
};

/// DRAFT: One run of undecoded bytes, the bytes LW_T_COVERAGE counts, in the file lw_emit writes in the
/// LW_EMIT_FORM_INFLATED form. The rows are in file order and do not overlap. The undecoded count of a
/// section that holds no file is the sum of the lengths of its rows; a section that holds a file has
/// none here, and the inner document's own LW_T_UNDECODED_RANGE places its bytes.
pub const UndecodedRange = extern struct {
    /// DRAFT: where it starts in the LW_EMIT_FORM_INFLATED emission
    at: u32,
    len: u32,
    /// DRAFT: the section whose body holds it
    section: Ref(.section),
    /// DRAFT: the table of the stored row that holds the bytes
    table: Table,
    why: Why,
    row: AnyRef,

    pub const meta: Meta(UndecodedRange) = .{
        .table = .undecoded_range,
        .layer = .{ .derived = .undecoded },
        .sorted = &.{.at},
        .select = &.{
            select(UndecodedRange, .row, .table, &.{}, .selected_table_row),
        },
    };

    /// DRAFT: Why bytes are undecoded.
    pub const Why = enum(u16) {
        /// DRAFT: they are an undecoded field of the row, whose field extent (LW_T_EXTENT) has the same at and
        /// len
        field,
        /// DRAFT: they are the value of an LW_RECORD_SHAPE_BYTES record whose id has no row of LW_T_ATTRIBUTE,
        /// or one of value kind LW_VALUE_KIND_UNKNOWN or LW_VALUE_KIND_NUMBER: the reader reads nothing
        /// of them
        attribute_not_read,
        /// DRAFT: they are the value of a defaultData record (attribute 0x25a) from which no control's default
        /// value of a kind other than LW_CONSTANT_KIND_UNDECODED was read. A value is read only when the
        /// walk of its type takes all of its bytes, the one 0x00 after an all-zero value included. A value
        /// read only in part, such as a cluster with a member the reader cannot read, is
        /// LW_CONSTANT_KIND_UNDECODED, and all its bytes count
        default_not_read,
    };
};

/// DRAFT: Where one stored row lies in the file lw_emit writes in the LW_EMIT_FORM_INFLATED form, and where
/// single fields of it lie. lw_file describes the container's layout and how its offsets map to the
/// bytes given to lw_parse.
///
/// Every stored row of the document has at least one extent of its own, whose field is LW_NO_FIELD. It
/// covers all that is written for the row, the length words and padding of its parts included. A row
/// that writes nothing, such as a code region or a number block of no bytes, has an extent of length 0.
/// The rows of a document nested in a section are not here: the inner document's own LW_T_EXTENT places
/// them in its own emission, which is the section's body inflated.
///
/// A field extent covers the field's own bytes and nothing else: a text without its length, or the bytes
/// of an LW_RECORD_SHAPE_BYTES record (its `value`) without the record's head. A field extent lies inside
/// its row's extent, except for the fields of LW_T_SECTION, which lie in the info area: its tag in the
/// entry of its block, which the block's sections share, its id in its descriptor and its name in the
/// name table. Only the tables whose description gives placed_fields have field extents, and not for
/// every field. These fields have no extent:
///   1. a field that has no bytes of its own;
///   2. lw_font.name, whose bytes follow the font entries of its table, outside the font's row extent;
///   3. the value of an LW_RECORD_SHAPE_NUMBER record, which is the last `extent` bytes of the record's
///      row extent, big-endian.
///
/// The container's own framing has no extent of its own. The extent of an LW_T_SECTION row covers its
/// length word and its body. The padding after a section, the info area, the block list, the descriptors
/// and the name table lie only in the extent of the LW_T_FILE row. Where a row of LW_T_DEVIATION, such
/// as one of rule LW_RULE_SECTION_GAP, holds some of those bytes, that row has its own extent.
///
/// The rows are in file order, a row before its fields. Where several extents cover the same bytes, the
/// extent of a row comes before those of the rows it holds through runs or through row fields other than
/// a section's; remaining ties are in table order, then row order.
pub const Extent = extern struct {
    /// DRAFT: the table of the stored row
    table: Table,
    /// DRAFT: the field's index among the fields of the row, as the description numbers them, or LW_NO_FIELD
    /// for the row as a whole
    field_index: Optional(u16),
    row: AnyRef,
    /// DRAFT: where it starts in the LW_EMIT_FORM_INFLATED emission
    at: u32,
    /// DRAFT: how many bytes it takes
    len: u32,

    pub const meta: Meta(Extent) = .{
        .table = .extent,
        .layer = .{ .derived = .extents },
        .select = &.{
            select(Extent, .row, .table, &.{}, .selected_table_row),
        },
    };
};

/// DRAFT: One text of the document that holds a byte of 0x80 or more, read in the document's code page; a text
/// that is not valid in that code page is read as Windows-1252. One row per distinct span, ascending by
/// `source.at`, then `source.len`. The key is `source`. A text with no row is ASCII, and is its own
/// UTF-8.
pub const Utf8Text = extern struct {
    /// DRAFT: the text as the file holds it
    source: BytesSpan,
    /// DRAFT: the same text in UTF-8
    utf8: Utf8Span,

    pub const meta: Meta(Utf8Text) = .{
        .table = .utf8_text,
        .layer = .{ .derived = .utf8 },
        .key = &.{.source},
        .sorted = &.{.source},
    };
};
