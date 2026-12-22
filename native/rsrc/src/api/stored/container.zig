const api = @import("../../api.zig");
const lw = @import("../../labwright_rsrc.zig");
const schema = @import("../../schema.zig");
const Table = api.Table;
const Key = lw.Key;
const Optional = lw.Optional;
const Meta = schema.Meta;
const select = schema.select;
const TextSpan = lw.Span.Text;
const BytesSpan = lw.Span.Bytes;
const Undecoded = lw.Span.Undecoded;
const AnyRef = lw.AnyRef;
const Bool = schema.Bool;
const Fourcc = api.Fourcc;
const Rule = api.Rule;

/// DRAFT: What the RSRC image was found inside.
pub const Wrapper = enum(u16) {
    /// DRAFT: nothing: the bytes are the RSRC image
    none,
    /// DRAFT: a PNG image, in its niVI chunk
    png,
};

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
};

/// DRAFT: One section. The rows are in the order the file lists the sections, block by block. The key is the
/// tag and the id together: ((uint64_t)tag << 32) | (uint32_t)id.
pub const Section = extern struct {
    /// DRAFT: the section tag, which its block shares
    tag: Key(.tag, Fourcc),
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
};

/// DRAFT: lists of numbers owned by rows of stored tables
pub const word: Meta(Word) = .{
    .table = .word,
    .layer = .stored,
};

/// DRAFT: lists of numbers owned by rows of derived tables
pub const derived_word: Meta(Word) = .{
    .table = .derived_word,
    .layer = .{ .derived = .constants },
};

/// DRAFT: The row of LW_T_TEXT and of LW_T_DERIVED_TEXT, which share it.
pub const Text = extern struct {
    /// DRAFT: one text of a list that a row owns
    text: TextSpan,
};

/// DRAFT: lists of texts owned by rows of stored tables
pub const text: Meta(Text) = .{
    .table = .text,
    .layer = .stored,
};

/// DRAFT: lists of texts owned by rows of derived tables
pub const derived_text: Meta(Text) = .{
    .table = .derived_text,
    .layer = .{ .derived = .graph },
};
