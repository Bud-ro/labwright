//! labwright_rsrc reads and writes the RSRC files of LabVIEW VIs, controls and libraries, and derives
//! from them what a program needs to show or convert such a file.
//!
//! The header needs C23 or C++11, because its enumerations state their underlying type. A field of a
//! row is declared with the enumeration it holds and keeps that enumeration's width.
//!
//! Comments. tool/gen_api.zig generates this header from the declarations of api/labwright_rsrc.zig,
//! whose doc comments are the reader's documentation. It writes the same declarations and comments
//! to description/labwright_rsrc.json, from which the bindings for other languages are generated. In
//! this header:
//!   - The comment of a row struct documents its table. Where several tables share one row struct,
//!     each table's comment is on its value of lw_table: the row type's name, a colon, then the text.
//!     Every other value of lw_table carries only the name of its row type.
//!   - A run of rows, x_first and x_count, is one field named x. Its comment is on x_first.
//!   - An array member's comment begins with the names of its elements, separated by commas and ended
//!     by a colon. The rest is the comment of each element. The description counts each element as a
//!     field of its own where it numbers fields (lw_refusal.field_index, lw_extent.field_index).
//!   - An enumeration whose comment begins "Bits of" is a set of flags, and its name ends in _flags.
//!   - The values of an enumeration lw_x are named LW_X_ and a name. The values of a set of flags
//!     lw_x_flags are named LW_X_FLAG_ and a name. A binding names a value by the name alone. The
//!     values of lw_table (LW_T_), of the row enumerations (LW_NO_) and LW_NONE, LW_NO_TABLE and
//!     LW_NO_FIELD are named otherwise.
//!   - A field's comment may begin with a kind that its declaration does not show: "text:" for a span
//!     of text, "undecoded:" for a span of undecoded bytes and "classed:" for a span of classed bytes.
//!     The description gives the kind as the field's type.
//!   - A value's comment ends "; not observed" when no examined file holds it, which the description
//!     gives as the value's "observed".
//!   - The first sentence of a comment is a complete summary. The bindings show it alone first.
//!
//! Degrees of knowledge. Comments use these terms, each with one meaning:
//!   - "undecoded": bytes the reader carries and writes back without decoding their structure.
//!   - "classed": bytes whose kind is known, such as machine code, a digest or pixels, but which the
//!     reader does not interpret.
//!   - "role not known": a field the reader isolates and writes back but whose meaning is not known.
//!   - "not established": a reading that the evidence does not settle.
//!   - "observed": a statement about the files examined. It is not a rule, and the reader does not
//!     rely on it.
//!   - "not observed": a value that the reading of the format defines but that no examined file
//!     holds. A corpus law fails when a file holds such a value, so the mark stays true.
//! These terms are the TODO markers of the format work: a search for them lists the open questions.
//!
//! Table conventions. A comment states only where a field departs from these.
//!   - Rows. Rows are numbered from 0. A field that holds a row has its table's row type
//!     (lw_frame_row). It is named for that table (frame), for the table after a qualifier
//!     (default_frame, net_type), or for the part the row plays (parent, owner). Where that name would
//!     also name a value of a related table, it ends in _row (lw_control.label_row beside
//!     lw_object.label). A number that is not a row is never named for a table alone
//!     (lw_primitive_terminal.terminal_index).
//!   - None. A row field that can name no row holds LW_NONE and the description marks it optional, and
//!     its comment says when. A row field without the mark always names a row. A narrower field that
//!     can hold no value holds all ones (LW_NO_TABLE, LW_NO_FIELD) and is marked the same way. A field
//!     that holds one row or none is a row field, never a run.
//!   - Runs. A run of rows is two members, x_first and x_count, where x names what the rows are. An
//!     empty run has x_count 0. A member named x_count with no x_first beside it is a count, not a run.
//!   - Counting. A place, index or position is counted from 0 or from 1, as its comment says. An
//!     offset (a field named offset or at, or ending in _offset or _at) counts bytes from 0, from the
//!     start that its comment names.
//!   - Rectangles. Coordinates are pixels, x to the right and y downward. A rectangle's right and
//!     bottom are one past its last column and row. A derived row holds a rectangle as left, top,
//!     right, bottom. A stored row keeps the file's order, which the member names show (rect_top,
//!     rect_left, rect_bottom, rect_right).
//!   - Byte order. Integers in rows are in the machine's byte order. Integers in the file are
//!     big-endian unless the comment of the struct, of its form or of the field says otherwise.
//!   - Bytes not understood. A stored field named for an offset n holds the bytes at offset n of the
//!     record its table reads, or of the part its name begins with: trailer_unknown_4 lies at offset 4
//!     of the trailer. An unknown_n field has a role not known. A zero_n field holds zero in every
//!     file, which a corpus law checks. A digest_n, flags_n or length_n field has a known kind and a
//!     role not known. A rectangle whose role is not known is unknown_rect_top and so on.
//!     The description marks role_unknown exactly the fields whose role is not known: the unknown_ and
//!     zero_ fields, and the runs and spans whose comment says "role not known". A comment on such a
//!     field says only what else is known. A field named reserved, or reserved_1, reserved_2 and so
//!     on, is padding that the file does not hold, and is zero. An undecoded field that follows or
//!     lies between what a row reads is named rest, except where a row holds two (lw_image.head,
//!     lw_metafile.header_rest).
//!   - File layout. Where a stored row's comment also says how the file encodes the row, that part
//!     follows a line "File layout:", after what the row holds. A program that only reads rows can
//!     skip it.
//!
//! Overview.
//!
//! Files. An RSRC file is a container of sections. Each section has a four-character section tag (an
//!   lw_fourcc) and an integer id. The sections of one tag form a block. A section may have a name,
//!   and may be stored compressed with zlib. lw_file describes the container and says how it is laid
//!   out; lw_section describes each section; LW_T_TAG documents every section tag the reader knows.
//!   A file may also be carried in a PNG image, which lw_parse unwraps.
//! Head rows and runs. Each section has exactly one head row: row lw_section.body of the table
//!   lw_section.body_table. A section that the reader does not read has its head row in LW_T_OPAQUE.
//!   A section that holds a whole RSRC file, such as an Express VI instance or a library member, has
//!   body_table LW_T_FILE, and lw_open gives the document inside it. A head row owns runs of rows in
//!   other tables: a heap owns its records, a type pool its types. The rows of one owner are
//!   contiguous and in file order.
//! Heaps and objects. The block diagram and the front panel are each a heap: a stream of records
//!   (LW_T_RECORD) that nest into a tree. An object record opens an object. Each object has an object
//!   id, its oid, unique within the file, and an object class; LW_T_CLASS documents the class codes of
//!   each heap. The other records inside an object are its attributes, lists and references, and
//!   LW_T_ATTRIBUTE documents their ids. LW_T_OBJECT is the tree of the objects of both heaps.
//! Types. Types are kept in type pools (LW_T_TYPE_POOL), and each type is a row of LW_T_TYPE. A type
//!   index counts the types of one pool from 0: type index i of a pool is row types_first + i. Some
//!   places hold a top-level position instead: a position counted from 1 in the pool's top-level
//!   list, whose entries are type indices. LW_T_TYPE_VIEW resolves typedefs and lists the members of
//!   clusters and the parameters of functions.
//! Flattened values. A flattened value is a value written as bytes by its type, the way the file
//!   stores default values, constants and variants. A span of flattened bytes (lw_constant.raw,
//!   lw_data_slot.value, lw_variant.data) holds exactly the bytes the file holds. The reader decodes
//!   values of the kinds lw_constant_kind names; it leaves other values undecoded.
//!   File layout: a value is flattened by its type, big-endian. A packed word is a u16, or 4 bytes
//!   with the high bit set to carry the value in the low 31 bits.
//!   - a number, a number with units, an enum or a boolean: the value, in the bytes
//!     lw_type_code.width gives;
//!   - a string, picture or tag: a u32 length and the bytes;
//!   - a path: the characters PTH0, PTH1 or PTH2, a u32 length and the bytes;
//!   - a C string, an array data pointer and a pointer to a type: a u32;
//!   - an array: a u32 size per dimension, then the elements;
//!   - a cluster: the members in order;
//!   - a typedef: the base's value;
//!   - a variant: a u32 version word. Then, from LabVIEW 8.6, a packed word, the top-level
//!     position of its type (0 for an empty variant), and the value of that type; before 8.6, and
//!     inside a variant that is flattened with its own types, a u32 count, that many types, a packed
//!     word that is 0 when no value follows, and otherwise a packed type index and the value. Then a
//!     u32 count of attributes, and for each a u32-counted name and a variant;
//!   - measure data, by its flavor: a waveform is a 16-byte timestamp t0, an f64 dt, a u32 count,
//!     the samples, an error cluster and a variant, an error cluster being a u8 status, an i32 code
//!     and a u32-counted source; a timestamp is 16 bytes; a digital table is a u32 count, that many
//!     u32 transitions, a u32 row count, a u32 column count and a byte per cell; a digital waveform
//!     puts a digital table where a waveform has its count and samples; dynamic data is a u32 count
//!     and that many waveforms of f64 samples;
//!   - a refnum: a u32, except a refnum of kind imaq, visa, ivi or user_defined_tag, which is a
//!     u32 length and the bytes; of kind user_defined_tag_flattened, three u32-counted texts, a u32
//!     and a fourth u32-counted text; of kind class_instance, a u32 count of levels and, when it is
//!     not 0, a Pascal library name padded to four bytes, four u16 version words per level and,
//!     unless the one level's version is zero, one u32-counted run of bytes per level;
//!   - a fixed-point number: 8 bytes;
//!   - a pointer (code 0x80): nothing from LabVIEW 8.6, a u32 before;
//!   - a block or an aligned block: as many bytes as its descriptor gives; a repeated block: the
//!     value of the type it holds, as many times as its descriptor gives;
//!   - void, a void block and an alignment marker: nothing.
//!   The reader measures no value of another type.
//! Links. The links (LW_T_LINK) are the file's dependencies, such as the VIs it calls, the shared
//!   libraries it calls into and the LabVIEW classes it uses. Each has names and paths.
//! Where to start. A program that shows or converts a file needs only the derived tables, and enters
//!   them at LW_T_SUMMARY, which has one row. lw_summary.diagram and lw_summary.panel are the roots of
//!   the two object trees, lw_summary.connector is the connector pane's type, and
//!   lw_summary.version_row is the version that saved the file. The other tables to read are
//!   LW_T_CONTROL (the front panel's controls), LW_T_NODE, LW_T_TERMINAL, LW_T_WIRE and LW_T_WIRE_END
//!   (the block diagram), LW_T_CONSTANT (diagram constants and default values), LW_T_TYPE_VIEW,
//!   LW_T_LINK_NAME, LW_T_LINK_PATH, LW_T_LABEL, and LW_T_DRAW (what to paint, in order). Each of
//!   their rows names its object, a row of LW_T_OBJECT.
//! Text. A text span of a document's rows holds the bytes the file holds,
//!   in the code page lw_summary.text_encoding names. To read it as UTF-8, call
//!   lw_find(doc, LW_T_UTF8_TEXT, ((uint64_t)span.at << 32) | span.len). The row found holds the
//!   text in UTF-8. When no row is found, the text is ASCII. lw_utf8_text.utf8 and every text of a
//!   catalog row are UTF-8.
//! Pools and offsets. A span's `at` is an offset in the document's byte pool (lw_pool), not in the
//!   file. LW_T_EXTENT places stored rows in the file lw_emit writes in the LW_EMIT_FORM_INFLATED
//!   form. lw_coverage.stored_at places a section in the bytes given to lw_parse.
//! Not understood. From the largest to the smallest grain: a section with its head row in
//!   LW_T_OPAQUE (LW_T_FAULT says why when a reading failed); an undecoded span; a classed span; a
//!   field whose role is not known. LW_T_COVERAGE counts the undecoded bytes of each section, as
//!   lw_coverage.undecoded defines them. It does not count classed bytes, nor fields whose role is
//!   not known.
//! Versions. A LabVIEW version is written major.minor, as 8.6 or 10.0. lw_version.version says how a
//!   version word holds it. These versions change the layout of the file:
//!   - 8.6: one type pool per file (the VCTP section) replaces the types each section carried;
//!     a label's text is in the heap, not in a TRec section; a diagram structure's bounds are added
//!     to its children's.
//!   - 10.0: a control or diagram constant no longer names its default value in the data space by a
//!     tdOffset attribute, and most entries of the data space are blocks of the compiled data space.
//!   Link grammars change at further versions, as lw_link_slot says.

const std = @import("std");
/// The vocabulary the declarations of this file are written in.
pub const declare = @import("declare.zig");

const Heading = declare.Heading;
const TextSpan = declare.TextSpan;
const Utf8Span = declare.Utf8Span;
const BytesSpan = declare.BytesSpan;
const Undecoded = declare.Undecoded;
const Classed = declare.Classed;
const CatalogText = declare.CatalogText;
const AnyRow = declare.AnyRow;
const Bool = declare.Bool;
const Reserved = declare.Reserved;
const Rect = declare.Rect;
const Point = declare.Point;
const Size = declare.Size;
const Colors = declare.Colors;

/// A key of catalog table `t`, held in `Backing`: an unsigned integer, or `Fourcc`.
pub fn Key(comptime t: Table, comptime Backing: type) type {
    return declare.Key(t, Backing);
}

/// A row of table `t` that is always present.
pub fn Ref(comptime t: Table) type {
    return declare.Ref(t);
}

/// A `T` or none: `?T` as an extern field can hold it.
pub fn Optional(comptime T: type) type {
    return declare.Optional(T);
}

/// Rows of table `t` that one row owns.
pub fn Run(comptime t: Table) type {
    return declare.Run(t);
}

/// The row struct of table `t`.
pub fn Row(comptime t: Table) type {
    return declare.tableMeta(@This(), t).row;
}

/// What the declarations say of table `t`.
pub fn metaOf(comptime t: Table) declare.TableMeta(Table) {
    return declare.tableMeta(@This(), t);
}

fn Meta(comptime R: type) type {
    return declare.Meta(R, Table);
}

fn select(comptime R: type, comptime field: std.meta.FieldEnum(R), comptime by: std.meta.FieldEnum(R), comptime cases: []const declare.When(R, by, Table), comptime otherwise: declare.Otherwise) declare.Selection(Table) {
    return declare.select(R, Table, field, by, cases, otherwise);
}

const BuildGroups = declare.BuildGroups(Table);

fn Function(comptime Signature: type) type {
    return declare.Function(Status, Signature);
}

/// a row, or a uint32_t that has no value
pub const none: u32 = std.math.maxInt(u32);

/// a table, or a uint16_t that has no value
pub const no_table: u16 = std.math.maxInt(u16);

/// a field index that has no value
pub const no_field: u16 = std.math.maxInt(u16);

/// A parsed file, read through lw_rows, lw_pool and lw_find.
pub const Doc = opaque {};

/// An edit in progress, from lw_edit_begin to lw_edit_commit or lw_edit_abort.
pub const Edit = opaque {};

/// The outcome of a function that can fail. The functions take and return it as an int32_t.
pub const Status = enum(i32) {
    /// the call succeeded
    ok = 0,
    /// the bytes are not an RSRC file, nor a PNG image that carries one
    not_rsrc = 1,
    /// a size passes what the reader will allocate: see the function
    too_large = 2,
    /// memory ran out
    out_of_memory = 3,
    /// lw_emit: the buffer is smaller than the file, whose size *len holds
    buffer_too_small = 4,
    /// lw_edit_commit: the new tables do not describe a file, as the lw_refusal says;
    /// lw_edit_table: a table that is not stored
    invalid_edit = 5,
    /// the bytes are a PNG image that carries no RSRC file
    no_file_inside = 6,
    /// the bytes begin as an RSRC file or a PNG image but end before the end they give themselves;
    /// bytes that are a non-empty proper prefix of the six-byte RSRC magic are truncated too
    truncated = 7,
    /// the bytes begin as an RSRC file, or a PNG image that carries one, but what follows does not
    /// hold together: an offset or count points where nothing can be, or a checksum does not match.
    /// lw_emit: stored tables that do not describe a file, which no document from lw_parse or
    /// lw_edit_commit has
    damaged = 8,
    /// a null pointer where one is needed, or a value the function does not take: see the function
    bad_argument = 9,
    _,
};

/// A run of bytes in a pool: `len` bytes from offset `at`.
pub const Span = extern struct {
    /// the offset of the first byte in the pool
    at: u32,
    /// the number of bytes
    len: u32,
};

/// Four characters held in a word, the first in the high byte: LVIN is 0x4C56494E.
pub const Fourcc = declare.Fourcc;

/// The bits of an IEEE single-precision float. Read it in C by copying the bits into a float.
pub const FloatBits = declare.FloatBits;

/// A type code: the key of a row of LW_T_TYPE_CODE.
pub const TypeCodeKey = Key(.type_code, u8);

/// A class code. With its heap, it is the key of a row of LW_T_CLASS.
pub const ClassCodeKey = Key(.class, u16);

/// Contracts
///
/// These rules hold for every function below; a function's comment adds only what is its own.
///
/// Out-parameters. On success a function writes every out-parameter it was given. On failure it sets
/// an out-parameter that receives a document or an edit to null, and leaves the others unchanged
/// unless its comment says otherwise.
///
/// Null pointers. A null pointer where a function needs one is LW_STATUS_BAD_ARGUMENT. A function that
/// returns no status says what it returns instead. lw_retain, lw_release and lw_edit_abort do nothing
/// with a null pointer.
///
/// Ownership. lw_parse and lw_edit_commit give a new document that holds one reference, which belongs
/// to the caller. lw_retain adds a reference and lw_release drops one. The last lw_release frees the
/// document. Every pointer obtained from a document (its rows, its pool, an inner document from
/// lw_open) stays valid until the document is freed. Catalog rows and the catalog pool are static: they
/// stay valid for the life of the process.
///
/// Threading. Every function may be called from any thread. lw_retain and lw_release are atomic. Any
/// number of threads may read one document at the same time, including first calls that build a
/// derived table: one thread builds it and the others wait for it. A thread must not drop the last
/// reference to a document while another thread still uses the document. An lw_edit must be used by
/// one thread at a time.
///
/// Memory. lw_parse, lw_emit and the edit functions return LW_STATUS_OUT_OF_MEMORY when memory runs
/// out. lw_rows, lw_find and lw_pool return no status. When building a derived table fails for them,
/// because memory runs out, a table or pool would pass 4 GiB, or the stored tables do not describe a file, they end the process with a message on standard error.
/// They never return a partial or empty table in place of a table they could not build.
///
/// Cost. lw_parse reads every stored table. A derived table is built by the first call that needs it
/// and kept for the life of the document; lw_rows says which tables are built together. lw_find scans
/// the table row by row.
pub const contracts: Heading = .{};

/// Reading
pub const reading: Heading = .{};

/// Parses a file: an RSRC image, or a PNG image that carries one. On success *doc is a new document,
/// and the caller holds its one reference. The document keeps no reference to `bytes`. A null `bytes`
/// with `len` 0 is LW_STATUS_NOT_RSRC.
///
/// Returns LW_STATUS_NOT_RSRC, LW_STATUS_NO_FILE_INSIDE, LW_STATUS_TRUNCATED or LW_STATUS_DAMAGED for
/// bytes that are not a whole RSRC file; LW_STATUS_TOO_LARGE when the RSRC image passes 4 GiB, its
/// sections inflate to more than 256 MiB in all, or its pool would pass 4 GiB;
/// LW_STATUS_OUT_OF_MEMORY; and LW_STATUS_BAD_ARGUMENT for a null `doc`, or a null `bytes` with `len`
/// above 0. On failure *doc is null.
///
/// Bytes after the end of the RSRC image are kept as a deviation (LW_RULE_TRAILING_BYTES). A section
/// the reader cannot read does not fail the parse: its head row is in LW_T_OPAQUE. LW_T_FAULT holds a
/// row for that section when a reading was tried and failed. It holds none when the reader has no
/// reading for the section tag, or when a section of a tag that holds files holds no RSRC image.
pub const lw_parse: Function(fn (bytes: ?[*]const u8, len: usize, doc: ?*?*Doc) callconv(.c) Status) = .{ .roles = .{ .in, .{ .length_of = 0 }, .out }, .statuses = &.{ .not_rsrc, .no_file_inside, .truncated, .damaged, .too_large, .out_of_memory, .bad_argument } };

/// The rows of one table, and their number in *count (`count` may be null). Cast the pointer to the
/// table's row type; it is aligned for that type. A table with no rows gives null and a count of 0, as
/// do a value that is not a table and a document table asked of a null document. A catalog table
/// gives the same rows whatever `doc` is, null included.
///
/// The first call for a derived table builds it together with the other tables of its group
/// (lw_build_groups), and first builds the groups it reads. Building one group may build others along
/// the way. Out of memory: see Contracts.
pub const lw_rows: Function(fn (doc: ?*const Doc, table: Table, count: ?*u32) callconv(.c) ?*const anyopaque) = .{ .roles = .{ .in, .in, .optional_out } };

/// The groups of derived tables that one call builds together.
pub const build_groups: BuildGroups = &.{
    &.{ .object, .reference },
    &.{.summary},
    &.{ .object_text, .label, .text_run },
    &.{ .structure, .frame, .case_range },
    &.{ .constant, .derived_word },
    &.{ .node, .terminal, .wire, .wire_end, .wire_segment, .control, .draw, .derived_text },
    &.{ .link_name, .link_path },
    &.{ .type_view, .type_member },
    &.{.utf8_text},
    &.{.coverage},
    &.{.extent},
};

/// The byte pool that the spans of the document's rows point into, and its length in *len (`len` may
/// be null). With a null document, the catalog pool, which the spans of catalog rows point into. An
/// empty pool is a null pointer and a length of 0.
///
/// Building a derived table may lengthen a document's pool, and the pool may then move to a new
/// address. A pointer returned earlier stays valid until the document is freed, and still holds the
/// bytes it held, but a span of a row built later may lie past its end. To read such a span, call
/// lw_pool again after lw_rows.
pub const lw_pool: Function(fn (doc: ?*const Doc, len: ?*usize) callconv(.c) ?[*]const u8) = .{ .roles = .{ .in, .optional_out } };

/// The first row of `table` whose key equals `key`, or LW_NONE. The key is made of the fields the
/// description lists as the table's key: part 1 in the lowest bits and each later part directly above
/// the one before, each as wide as its field; a span part is ((uint64_t)at << 32) | len. The tables
/// with a key are LW_T_SECTION (((uint64_t)tag << 32) | (uint32_t)id), LW_T_OBJECT (the oid),
/// LW_T_UTF8_TEXT (the source span) and the catalog tables except LW_T_PRIMITIVE_TERMINAL. A value that is not a table,
/// a table without a key and a document table asked of a null document also give LW_NONE. A catalog
/// table is searched whatever `doc` is. Out of memory: see Contracts.
pub const lw_find: Function(fn (doc: ?*const Doc, table: Table, key: u64) callconv(.c) u32) = .{ .roles = .{ .in, .in, .in } };

/// The document held in a section whose lw_section.body_table is LW_T_FILE, such as an Express VI
/// instance or a library member. `section` is a row of LW_T_SECTION. Returns LW_STATUS_BAD_ARGUMENT
/// for a null `doc` or `inner` and for any other section; *inner is then null.
///
/// The inner document belongs to the outer one and needs no release. It stays valid as long as the
/// outer document, or a document an edit made from it, is alive. Each call for one section gives the
/// same pointer. A caller that keeps the inner document longer calls lw_retain on it, and later
/// lw_release.
pub const lw_open: Function(fn (doc: ?*const Doc, section: u32, inner: ?*?*Doc) callconv(.c) Status) = .{ .roles = .{ .in, .in, .out }, .statuses = &.{.bad_argument} };

/// Adds a reference to the document.
pub const lw_retain: Function(fn (doc: ?*const Doc) callconv(.c) void) = .{ .roles = .{.in} };

/// Drops a reference to the document. The last reference dropped frees the document and every
/// pointer obtained from it.
pub const lw_release: Function(fn (doc: ?*const Doc) callconv(.c) void) = .{ .roles = .{.in} };

/// The number of tables: one more than the last value of lw_table. A binding compares it, and
/// lw_row_size, with the tables it was generated for, to refuse a library built from other
/// declarations.
pub const lw_table_count: Function(fn () callconv(.c) u16) = .{};

/// The size in bytes of a row of `table`, or 0 for a value that is not a table.
pub const lw_row_size: Function(fn (table: Table) callconv(.c) u16) = .{ .roles = .{.in} };

/// Writing
pub const writing: Heading = .{};

/// How lw_emit writes compressed sections.
pub const EmitForm = enum(i32) {
    /// compressed sections are compressed again; the bytes may differ from those parsed
    stored,
    /// compressed sections, at every depth of nesting, are written inflated; the round trip and
    /// LW_T_EXTENT are stated in this form
    inflated,
    _,
};

/// Writes the file that the document's stored tables describe into `out`, and its size into *len
/// (`len` may be null). For a document from lw_open, writes the inner file. A PNG wrapper is not
/// written: lw_emit writes the RSRC image alone.
///
/// When `cap` is less than the size, writes nothing to `out`, sets *len and returns
/// LW_STATUS_BUFFER_TOO_SMALL, so a first call with `cap` 0 gives the size. Returns
/// LW_STATUS_BAD_ARGUMENT for a null `doc`, for a `form` that is not a value of lw_emit_form, and for a
/// null `out` when `cap` suffices (*len is then set); LW_STATUS_TOO_LARGE when the file would pass
/// 4 GiB; LW_STATUS_DAMAGED as that status says; and LW_STATUS_OUT_OF_MEMORY.
///
/// Round trip. Take any RSRC image x that lw_parse accepts. Its LW_EMIT_FORM_INFLATED emission is x
/// with each compressed section's stored bytes replaced by the body they inflate to. A section that
/// holds a file holds that file's own LW_EMIT_FORM_INFLATED emission, at every depth. So when no
/// section at any depth is compressed, the emission is x itself. The LW_EMIT_FORM_STORED emission need
/// not equal x, but it parses to a document whose LW_EMIT_FORM_INFLATED emission is the same.
pub const lw_emit: Function(fn (doc: ?*const Doc, form: EmitForm, out: ?[*]u8, cap: usize, len: ?*usize) callconv(.c) Status) = .{ .roles = .{ .in, .in, .out, .{ .capacity_of = 2 }, .optional_out }, .statuses = &.{ .buffer_too_small, .bad_argument, .too_large, .damaged, .out_of_memory } };

/// Editing
pub const editing: Heading = .{};

/// A rule of the format that a deviation or a refusal names. A rule whose rows lie in one table names
/// it in parentheses. A rule that names bytes says what the bytes of its deviation
/// hold.
pub const Rule = enum(u16) {
    /// the info area begins with a copy of the 32-byte file header; bytes: the copy the file holds
    header_copy,
    /// the three words after the header copy are 0, 0 and 32; bytes: the 12 bytes the file holds
    reserved_words,
    /// the header's data size is the info offset less the data offset; bytes: the word the file
    /// holds
    data_size,
    /// the first section of the data area starts at the data offset; bytes: what lies before it
    data_lead,
    /// the file ends where the info area ends; bytes: what follows it
    trailing_bytes,
    /// a section's stored bytes are followed by zero bytes up to the next multiple of 4; bytes:
    /// what follows them up to the next section or the info area
    section_gap,
    /// the word at offset 8 of a section descriptor is zero; bytes: the word the file holds
    descriptor_word8,
    /// the word at offset 16 of a section descriptor is zero; bytes: the word the file holds
    descriptor_word16,
    /// a heap begins with its body length less 4; bytes: the word the file holds
    heap_length,
    /// a type descriptor begins with its own length; bytes: the word the file holds, which for a
    /// base nested in a typedef exceeds its extent
    type_length,
    /// a link list's entry count is the number of links it holds; bytes: the count the file holds
    /// where the walk stopped early
    link_count,
    /// a link list ends with the word 3; bytes: the word the file holds
    link_terminator,
    /// every row a field names lies inside its table
    row_range,
    /// every span lies inside the pool
    span_range,
    /// a table field names a table that can hold the row
    table_code,
    /// every boolean field holds 0 or 1
    boolean,
    /// LW_T_FILE has exactly one row
    file_row,
    /// the sections of one tag are contiguous
    block_order,
    /// data_order numbers the sections 0 to n-1
    data_order,
    /// name_order numbers the named sections 0 to n-1, and an unnamed section has an empty name
    name_order,
    /// each head row belongs to exactly one section and names it back
    section_body,
    /// a deviation names a row of its rule's table, with bytes of the rule's size
    deviation_target,
    /// the heaps, then the c heaps, own consecutive runs of records in section order
    heap_records,
    /// scopes nest, and only an unclosed scope's record lies open at the end of its heap
    record_scope,
    /// a record's fields can be written as one record form
    record_form,
    /// an item's kind and value fit the list that holds it
    item_form,
    /// the rows of a typed section can be written as its body
    typed_form,
    /// a c heap holds one value per object or reference whose oid tag 0xfd stands bare, and four
    /// per number of no bytes whose id is 0x1f, 0x22, 0x23, 0x2d, 0x4a, 0x4c, 0x5f, 0x7a, 0x87,
    /// 0x8b, 0xd6, 0x10d, 0x129, 0x163 or 0x164
    c_heap_values,

    /// The table whose rows each rule applies to; null for a rule that the rows of every table obey.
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

/// Why lw_edit_commit refused: the first rule it found broken, and where.
pub const Refusal = extern struct {
    /// the table of the row that breaks the rule
    table: Table,
    /// the field that breaks it: its index among the fields of the table's row, as the description
    /// numbers them
    field_index: u16,
    /// the row that breaks it
    row: u32,
    /// the rule
    rule: Rule,
    /// zero
    reserved: Reserved(u16),
};

/// Starts an edit that makes a new document from `base`. On success *edit is the edit, and it holds a
/// reference to `base`, so the caller may release `base` before the edit ends. Returns
/// LW_STATUS_BAD_ARGUMENT for a null `base` or `edit` and LW_STATUS_OUT_OF_MEMORY; *edit is then null.
///
/// An edit replaces whole stored tables. lw_edit_commit or lw_edit_abort ends it, and nothing may use
/// it after that. Every table that is not replaced is shared between `base` and the new document.
/// Replacing a table renumbers its rows: the caller replaces every other table whose rows refer into it
/// with rows that use the new numbers. A document from lw_open may be the base, but the new document
/// is a file of its own: the edit does not change the outer document.
pub const lw_edit_begin: Function(fn (base: ?*const Doc, edit: ?*?*Edit) callconv(.c) Status) = .{ .roles = .{ .in, .out }, .statuses = &.{ .bad_argument, .out_of_memory } };

/// Adds `len` bytes to the pool of the new document, and sets *at to where they lie. The new pool
/// begins with the stored bytes of the base's pool, so spans of the base's stored rows stay valid in
/// the new document. Returns LW_STATUS_BAD_ARGUMENT for a null `edit` or `at`, or a null `bytes` with
/// `len` above 0; LW_STATUS_TOO_LARGE when the pool would pass 4 GiB; and LW_STATUS_OUT_OF_MEMORY.
/// After a failure, lw_edit_commit returns the same status.
pub const lw_edit_bytes: Function(fn (edit: ?*Edit, bytes: ?[*]const u8, len: usize, at: ?*Span) callconv(.c) Status) = .{ .roles = .{ .in, .in, .{ .length_of = 1 }, .out }, .statuses = &.{ .bad_argument, .too_large, .out_of_memory } };

/// Replaces one stored table with `count` rows copied from `rows`. A later call for the same table
/// replaces the rows again. Returns LW_STATUS_INVALID_EDIT for a `table` that is not a stored table;
/// LW_STATUS_BAD_ARGUMENT for a null `edit`, or a null `rows` with `count` above 0;
/// LW_STATUS_TOO_LARGE when the rows would pass 4 GiB; and LW_STATUS_OUT_OF_MEMORY. A failed call
/// leaves the edit as it was. Write zero in every reserved field.
pub const lw_edit_table: Function(fn (edit: ?*Edit, table: Table, rows: ?*const anyopaque, count: u32) callconv(.c) Status) = .{ .roles = .{ .in, .in, .in, .{ .length_of = 2 } }, .statuses = &.{ .invalid_edit, .bad_argument, .too_large, .out_of_memory } };

/// Checks the new tables and makes the new document, then ends the edit whether it succeeds or not.
/// The check covers every row and span in range, every count consistent and every rule of the format
/// that the stored tables must satisfy. On success *doc is the new document, and the caller holds its
/// one reference; `base` is unchanged either way. Replacing LW_T_SECTION drops the base's rows of
/// LW_T_FAULT, which describe the base's sections.
///
/// Returns LW_STATUS_INVALID_EDIT when a rule is broken, and then writes the first broken rule to
/// *refusal (`refusal` may be null; it is written for no other status); LW_STATUS_BAD_ARGUMENT for a
/// null `edit` or `doc` (the edit, if given, is ended); the status of a failed lw_edit_bytes; and
/// LW_STATUS_OUT_OF_MEMORY. On failure *doc is null.
pub const lw_edit_commit: Function(fn (edit: ?*Edit, doc: ?*?*Doc, refusal: ?*Refusal) callconv(.c) Status) = .{ .roles = .{ .consumed, .out, .optional_out }, .statuses = &.{ .invalid_edit, .bad_argument, .too_large, .out_of_memory } };

/// Ends the edit without making a document, and releases its reference to the base. Must not be called
/// after lw_edit_commit, which has already ended the edit.
pub const lw_edit_abort: Function(fn (edit: ?*Edit) callconv(.c) void) = .{ .roles = .{.consumed} };

/// Tables
pub const tables: Heading = .{};

/// Every table, by number. Each value's comment names its row type. Every row type is a struct without
/// padding, laid out the same on every platform, whatever the table's layer.
pub const Table = enum(u16) {
    file,
    section,
    @"opaque",
    deviation,
    word,
    text,
    heap,
    record,
    item,
    type_pool,
    type,
    type_map,
    type_map_entry,
    heap_type_list,
    data_space,
    data_slot,
    link_list,
    link,
    link_part,
    text_block,
    number_block,
    number_record,
    digest,
    version,
    save_record,
    history,
    font_table,
    font,
    type_ref,
    icon,
    image,
    picture,
    picture_chunk,
    code,
    code_region,
    code_import,
    code_fixup,
    tag_store,
    tag_entry,
    variant,
    icon_edit,
    icon_layer,
    print,
    metafile,
    metafile_record,
    text_record,
    c_heap,
    directory,
    directory_entry,
    fault,
    object,
    reference,
    extent,
    node,
    terminal,
    wire,
    wire_end,
    wire_segment,
    structure,
    frame,
    case_range,
    constant,
    control,
    draw,
    derived_word,
    derived_text,
    link_name,
    link_path,
    type_view,
    type_member,
    summary,
    utf8_text,
    coverage,
    object_text,
    label,
    text_run,
    tag,
    class,
    attribute,
    type_code,
    refnum_kind,
    measure_flavor,
    primitive,
    primitive_terminal,

    /// The number of tables.
    pub const count = @typeInfo(Table).@"enum".field_names.len;

    /// The table numbered `raw`, or null.
    pub fn of(raw: u16) ?Table {
        return if (raw < count) @fromBackingInt(raw) else null;
    }

    /// The table's number.
    pub fn id(t: Table) u16 {
        return @backingInt(t);
    }

    /// The number of stored tables, which are numbered before every other table.
    pub const stored_count = declare.storedCount(@This(), declare.tableMetas(@import("labwright_rsrc.zig")));

    /// Whether the table is stored.
    pub fn isStored(t: Table) bool {
        return @backingInt(t) < stored_count;
    }
};

/// DERIVED: where to start
pub const derived_where_to_start: Heading = .{};

/// The code page of a document's texts. A file holds its texts as bytes in the code page of the
/// machine that saved it, and names that code page nowhere. These are the code pages the reader can
/// take a document's texts to be in.
pub const TextEncoding = enum(u32) {
    /// code page 1252
    windows_1252,
    /// code page 932
    shift_jis,
    /// code page 936
    gbk,
    /// code page 950
    big5,
    /// code page 949
    euc_kr,
    /// UTF-8
    utf_8,
};

/// Why the reader takes a document's texts to be in the code page it names.
pub const TextEncodingBasis = enum(u32) {
    /// no text holds a byte of 0x80 or more; the code page is Windows-1252
    ascii,
    /// lw_save_record.region names a locale
    region,
    /// the platform of the font table is one whose texts are UTF-8
    platform,
    /// a font of the font table has a name that belongs to one locale
    font,
    /// a guess from the bytes of the texts
    detected,
};

/// The file at a glance; one row.
pub const Summary = extern struct {
    /// the file's name, as the file records it; empty for a library (LVAR)
    name: TextSpan,
    /// its window title; empty when it has none, and for a library
    title: TextSpan,
    /// the version of LabVIEW that saved the file, or LW_NONE
    version_row: Optional(Ref(.version)),
    /// the LabVIEW libraries that own the file, outermost first. For a document nested in a VI: the
    /// VI's libraries, then the VI's name, then the text "Instance"
    libraries: Run(.derived_text),
    /// the root of its main block diagram, or LW_NONE
    diagram: Optional(Ref(.object)),
    /// the root of its main front panel, or LW_NONE
    panel: Optional(Ref(.object)),
    /// the code page its texts are taken to be in
    text_encoding: TextEncoding,
    /// why the reader takes that code page
    text_encoding_basis: TextEncodingBasis,
    /// the type its CONP section names. For a file whose save record's kind is not
    /// LW_VI_KIND_CONTROL, LW_VI_KIND_GLOBAL or LW_VI_KIND_POLYMORPHIC, it is a function type: the
    /// members of its view (LW_T_TYPE_VIEW) are the slots of the connector pane, in order. For
    /// those three kinds it is not a function type and resolves to none: it is observed to be a
    /// cluster for LW_VI_KIND_GLOBAL and a polymorphic VI type (code 0xf2) for
    /// LW_VI_KIND_POLYMORPHIC. LW_NONE when the file has no CONP section that names a type, and for
    /// a library
    connector: Optional(Ref(.type)),

    pub const meta: Meta(Summary) = .{
        .table = .summary,
        .layer = .derived,
    };
};

/// How lw_object.carries is known.
pub const CarriesBasis = enum(u8) {
    /// nothing says; `carries` is 0
    unknown,
    /// from the object's type
    type,
    /// the object has no type; from the records it holds: a format string, a path, items, a symbol
    evidence,
    /// nothing in the file says; from what the reader knows of the built-in function that produces
    /// it
    catalog,
};

/// What part an object class plays in the tree.
pub const ClassRole = enum(u8) {
    /// not known
    unknown,
    /// the root of a diagram or panel
    root,
    /// a structure: a loop, a case structure, a sequence
    structure,
    /// a frame of a structure, or the top frame of a diagram
    frame,
    /// a node of a diagram
    node,
    /// a terminal
    terminal,
    /// a group of terminals
    terminal_cluster,
    /// a wire or a part of one
    wire,
    /// a decoration
    decoration,
    /// a pane
    pane,
    /// a container of other objects
    container,
    /// a control or indicator
    control,
    /// a part of another object
    part,
};

/// Which heap an object belongs to.
pub const HeapKind = enum(u8) {
    /// the block diagram: the heap of a BDHb section, or of a BDHc section
    diagram,
    /// the front panel: the heap of an FPHb section, or of an FPHc section
    panel,
};

/// Bits of lw_object.flags and lw_terminal.part_flags whose meaning is known. A bit means what its name
/// says only on the kind of object its comment names.
pub const ObjectFlags = packed struct(u32) {
    /// a control that shows a value and takes none. On the part that draws a terminal
    /// (lw_terminal.part_flags), it is observed set where the terminal gives its wire's value, as
    /// on terminals named "error out", and clear where the terminal takes it
    indicator: bool = false,
    _1: u2 = 0,
    /// the object's label is hidden
    label_hidden: bool = false,
    _4: u7 = 0,
    /// the object's label is drawn without its backing box
    label_no_backing: bool = false,
    _12: u2 = 0,
    /// a terminal that takes its wire's value. A terminal with this bit whose drawing part has
    /// LW_OBJECT_FLAG_INDICATOR gives its value instead, and is never wired
    input: bool = false,
    /// a terminal that takes its wire's value
    sink: bool = false,
    /// on Build Array: the inputs are joined; on a loop condition: stop if true. On a Bundle or
    /// Unbundle By Name node (class 0x63), it is observed set on Unbundle By Name and clear on
    /// Bundle By Name, with exceptions
    concatenate: bool = false,
    _17: u3 = 0,
    /// on a tunnel, together with LW_OBJECT_FLAG_BIT21: the tunnel is drawn with a center dot
    /// (LW_DRAW_FLAG_CENTER_DOT); alone, not established
    bit20: bool = false,
    /// on a tunnel, together with LW_OBJECT_FLAG_BIT20: the tunnel is drawn with a center dot;
    /// alone, not established
    bit21: bool = false,
    /// convert legacy
    convert_legacy: bool = false,
    /// a terminal drawn without its glyph
    glyph_hidden: bool = false,
    /// on a tunnel: the tunnel is drawn hollow (LW_DRAW_FLAG_HOLLOW)
    tunnel_hollow: bool = false,
    _25: u1 = 0,
    /// read lines
    read_lines: bool = false,
    _27: u5 = 0,

    /// the same bit on a case structure: Case Insensitive Match of string selector values. It is
    /// also observed set on case structures whose selector values are all numbers, and on some with
    /// none
    pub const case_insensitive: std.meta.FieldEnum(ObjectFlags) = .tunnel_hollow;
};

/// One object of a diagram or a panel: a node, a wire, a terminal, a control, a label. The key is the
/// oid, which is unique across both heaps of a file.
///
/// Rows are in the order the heaps hold the objects. So an object's descendants are the rows after it
/// up to `end`, and its children are found by starting at the row after it and stepping to each
/// child's `end`. The rows of one heap ascend by `record`, so the object a record opens is found by
/// bisection.
pub const Object = extern struct {
    /// the object id
    oid: u32,
    /// the record that opens it
    record: Ref(.record),
    /// its parent, or LW_NONE at the root
    parent: Optional(Ref(.object)),
    /// one past its last descendant
    end: u32,
    /// its class code, which with `heap` is the key of its row of LW_T_CLASS
    class_code: ClassCodeKey,
    /// the heap it belongs to
    heap: HeapKind,
    /// the role of its class, after the rules that give a role to a class of unknown role
    role: ClassRole,
    /// its objFlags attribute, 0 when it has none
    flags: ObjectFlags,
    /// in the coordinates of its diagram or panel. These are the bounds the file records for the
    /// object, added to those of its bounded ancestors. A label's bounds are added to its owner's,
    /// and a flat sequence frame holder's to the sequence's. On a panel:
    /// 1. The outermost panes lie at 0, 0, and the position they record is not applied, so panel
    /// coordinates are those of the window's content. An outermost pane's parent is the panel root
    /// frame (class 0x4c), the child of lw_summary.panel that holds them.
    /// 2. An object of a pane's member list (list 0x14e) lies at the pane's top left, plus the
    /// bounds it records, plus the pane's origin (attribute 0xd0: top, then left; 0, 0 when
    /// absent). In the pane of a cluster, it also adds the tops and lefts that the pane and its
    /// ancestors record, up to the first ancestor that records none.
    /// 3. A free label (class 0xa) of a member list keeps that place. The decorations (class 0x9)
    /// and free labels of an outermost pane's member list also add that pane's recorded top left.
    /// Most members so placed are observed inside their pane; the placement of the others is
    /// undecoded. On a diagram:
    /// 1. The bounded objects of a pane's member list (list 0x14e), except its decorations (class
    /// 0x9), are moved together with what they hold, so that the least of their tops and the least
    /// of their lefts are the pane's. Decorations are not moved.
    /// 2. Members of panes of 32 by 32 or 16 by 10, observed to be panes of clusters shown as
    /// icons, often lie outside them; the flag that says so is undecoded. Nothing under a member
    /// that lies outside its diagram pane has an lw_draw row.
    /// 3. In files saved before LabVIEW 8.6, a structure's bounds are not added to its children's:
    /// they share its space.
    /// 4. An attachment arrow (class 0x177) records bounds relative to the top left of the label
    /// whose attachment reference (0x28a) names it, and these bounds do not apply that. The arrow
    /// has no lw_draw row of its own: the label's LW_DRAW_PART_ARROW row draws it. Document bounds
    /// (opcode 0x5f) are not applied
    bounds: Rect(i32),
    /// 1 when the file records bounds for it; they may be empty, as a wire's are
    has_bounds: Bool(u16),
    /// the kind of data it holds or shows when carries_basis is not LW_CARRIES_BASIS_UNKNOWN;
    /// otherwise 0
    carries: TypeCodeKey,
    /// how `carries` is known
    carries_basis: CarriesBasis,
    /// how many objects enclose it
    depth: u32,
    /// its label's text; empty when it has none. The text comes from, in order:
    /// 1. its own text record (opcode 0x22), as a label object holds;
    /// 2. for a label that names a TRec section by its attribute 0x12d (LabVIEW 8.5 and earlier),
    /// that section's one run; empty when the section holds no run or more than one;
    /// 3. for a node, its label child's text. A control's label is lw_control.label_row. A label
    /// the file packs in a number (attribute 0x22: up to four characters, the first in the highest
    /// byte) is the span of those characters, which the reader adds to the pool after the stored
    /// bytes
    label: TextSpan,
    /// its type: its own, else that of the object it stands for; LW_NONE when it has none
    type: Optional(Ref(.type)),
    /// 0x00RRGGBB; LW_NONE when absent or transparent. Foreground is the fgColor attribute (0x6f),
    /// not the color of a label's text, which is lw_text_run.color
    colors: Colors,

    pub const meta: Meta(Object) = .{
        .table = .object,
        .layer = .derived,
        .key = &.{.oid},
        .select = &.{
            select(Object, .class_code, .heap, &.{}, .next_key_part),
            select(Object, .carries, .carries_basis, &.{ .{ .when = .type, .is = .{ .code = .type_code } }, .{ .when = .evidence, .is = .{ .code = .type_code } }, .{ .when = .catalog, .is = .{ .code = .type_code } } }, .nothing),
        },
    };
};

/// Bits of lw_control.flags.
pub const ControlFlags = packed struct(u8) {
    /// `minimum` holds the control's minimum
    has_minimum: bool = false,
    /// `maximum` holds the control's maximum
    has_maximum: bool = false,
    _2: u6 = 0,
};

/// One control or indicator of a panel; one row per data container. The members of a cluster and the
/// elements of an array have no row: read their lw_object.type and lw_object.carries, the lw_label rows
/// they own and their rows of LW_T_OBJECT_TEXT. A control file (LVCC) has at most one control. Where its
/// save record has LW_VI_STATUS_FLAG_TYPEDEF, its connector (lw_summary.connector) is observed to be a
/// typedef whose base is a type row apart from the control's type, of the same code and shape. Where the
/// save record has neither LW_VI_STATUS_FLAG_TYPEDEF nor LW_VI_STATUS_FLAG_STRICT_TYPEDEF, the connector
/// is observed to be the control's own type row.
pub const Control = extern struct {
    /// its data container
    object: Ref(.object),
    /// the object that draws it, or LW_NONE. Its description and tip strip
    /// (LW_OBJECT_TEXT_KIND_HELP, LW_OBJECT_TEXT_KIND_TIP) are rows of this object, never of
    /// `object`
    display: Optional(Ref(.object)),
    /// its type, or LW_NONE
    type: Optional(Ref(.type)),
    /// its slot on the connector pane, counted from 0: the index of a member of the view of
    /// lw_summary.connector, taken from the control's conNum attribute (0x044). 0 when it has no
    /// conNum and is the only such control of the panel. LW_NONE when:
    /// 1. its conNum is 255, matches no member, or is shared with another control;
    /// 2. it has no typeDesc attribute (0x13a);
    /// 3. the connector is not a function type
    pane_index: Optional(u32),
    /// 1 for an indicator, 0 for a control
    indicator: Bool(u8),
    /// which of minimum and maximum it has
    flags: ControlFlags,
    /// zero
    reserved: Reserved(u16),
    /// the items of an enum or ring; of a boolean, the texts of its button (1, 2 or 4 of them). The
    /// values of a ring's items are its list 0x1ea (ring_values), one record per item in item
    /// order: a number, or for a ring of type DBL (code 0x0a) eight bytes holding the double. A
    /// ring without that list has its item indices as values, and an enum never has one
    items: Run(.derived_text),
    /// the node that stands for it on the diagram, or LW_NONE
    terminal_node: Optional(Ref(.node)),
    /// its minimum, when flags has LW_CONTROL_FLAG_HAS_MINIMUM
    minimum: f64,
    /// its maximum, when flags has LW_CONTROL_FLAG_HAS_MAXIMUM
    maximum: f64,
    /// its label: the label of `display` whose partRole attribute is 16, else that of a child of
    /// `object`; LW_NONE when it has none. The text is the label object's lw_object.label
    label_row: Optional(Ref(.label)),
    /// its default value, a row of LW_T_CONSTANT whose object is `object`, read by `type`; LW_NONE
    /// when the file stores none, and the value is then the default value of its type. It comes
    /// from the defaultData attribute (0x25a) of `object`; in a file saved before LabVIEW 10.0
    /// without one, from the data slot that its tdOffset attribute (0x127) names (see
    /// lw_data_slot). An array within it has no element rows: its elements are in its raw
    default_value: Optional(Ref(.constant)),

    pub const meta: Meta(Control) = .{
        .table = .control,
        .layer = .derived,
        .sorted = &.{.object},
    };
};

/// What a node is. The comment of each kind says what lw_node.what holds for it.
pub const NodeKind = enum(u32) {
    /// its object's class, a row of LW_T_CLASS, says what it is
    other,
    /// a built-in function. what: its key of LW_T_PRIMITIVE. variant: the word that selects which
    /// of its forms is drawn, 0 when it has one form
    primitive,
    /// a call of another file. what: the row of LW_T_LINK of the called file, or LW_NONE. The link
    /// is the one a LIbd section lists the call under: its offsets words (parts of slot
    /// LW_LINK_SLOT_OFFSETS, LW_LINK_SLOT_LEGACY_OFFSETS or LW_LINK_SLOT_HEAP_API_OFFSETS) list the
    /// oid of the call, or else of the call's first descendant that a link of a kind it calls
    /// lists. Of those links, it is the one of kind PUPV for a polymorphic VI call, SVVI for a
    /// strictly typed static VI reference, DyOM for a class method call, and IUVI otherwise. A
    /// strictly typed static VI reference labeled with the file's own name, bare or qualified by
    /// its libraries, names no link
    sub_vi,
    /// a structure. what: its row of LW_T_STRUCTURE
    structure,
    /// a constant. what: its row of LW_T_CONSTANT
    constant,
    /// a call into a shared library: see `text` and `path`
    foreign_call,
    /// stands for a control of the panel. what: that row of LW_T_CONTROL, or LW_NONE. Its object
    /// holds no label text: its caption is the control's label
    panel_terminal,
    /// a border node of an in-place element structure, which stands for one of its terminals. what:
    /// that row of LW_T_TERMINAL; LW_NONE when it stands for none. Only an array element or cluster
    /// member border node is given one. border: which data it works on
    border,
    /// an XNode, drawn as an image the file holds for it. what: the row of LW_T_IMAGE of that
    /// image, or LW_NONE
    xnode,
    /// a local or global variable (class 0x32): one terminal that reads or writes the value of a
    /// control. what: the row of LW_T_LINK, of kind IUVI, of the global VI whose control it is,
    /// chosen as for LW_NODE_KIND_SUB_VI; LW_NONE when it has no link. A variable with no link is
    /// labeled with a VI's name, observed most often the file's own. Which control it names is
    /// undecoded
    variable,
};

/// Which data an in-place element border node works on.
pub const BorderKind = enum(u32) {
    /// another kind of border node, or a node that is not a border node
    other,
    /// an element of an array
    array_element,
    /// a member of a cluster
    cluster_member,
};

/// How a path is rooted.
pub const PathBase = enum(u32) {
    /// from the root of a volume
    absolute,
    /// from a folder: see lw_link_path
    relative,
    /// the path type that holds no path
    not_a_path,
    /// a network path
    unc,
    /// a form the reader does not read: see the link part's bytes
    other,
    /// no path: the row has none, or its part is a PTH0 path of no bytes
    none,
};

/// One node of a diagram: a thing that data flows through.
pub const Node = extern struct {
    /// its object
    object: Ref(.object),
    /// what it is
    kind: NodeKind,
    /// by kind: a primResID, or a row of LW_T_LINK, LW_T_STRUCTURE, LW_T_CONSTANT, LW_T_CONTROL,
    /// LW_T_TERMINAL or LW_T_IMAGE; LW_NONE when it has none
    what: Optional(u32),
    /// LW_NODE_KIND_PRIMITIVE: the word that selects which of its forms is drawn, 0 when it has one
    /// form; 0 for other kinds
    variant: u32,
    /// LW_NODE_KIND_BORDER: which data it works on; LW_BORDER_KIND_OTHER for other kinds
    border: BorderKind,
    /// the frame that most closely encloses it; for a node with `inside`, it may be a frame of that
    /// node's inner diagram
    frame: Ref(.frame),
    /// the node whose own inner diagram it is part of; LW_NONE for a node of the main diagram.
    /// Being inside such a node does not hide a node
    inside: Optional(Ref(.node)),
    /// its terminals, in the order it holds them
    terminals: Run(.terminal),
    /// LW_NODE_KIND_FOREIGN_CALL: the symbol it calls
    text: TextSpan,
    /// LW_NODE_KIND_FOREIGN_CALL: the shared library, as a path body
    path: BytesSpan,
    /// how `path` is rooted
    path_base: PathBase,
    /// the components of `path`, outermost first
    path_components: Run(.derived_text),
    /// the root of the heap it is in
    diagram: Ref(.object),

    pub const meta: Meta(Node) = .{
        .table = .node,
        .layer = .derived,
        .sorted = &.{.object},
        .select = &.{
            select(Node, .what, .kind, &.{ .{ .when = .primitive, .is = .{ .code = .primitive } }, .{ .when = .sub_vi, .is = .{ .row = .link } }, .{ .when = .structure, .is = .{ .row = .structure } }, .{ .when = .constant, .is = .{ .row = .constant } }, .{ .when = .panel_terminal, .is = .{ .row = .control } }, .{ .when = .border, .is = .{ .row = .terminal } }, .{ .when = .xnode, .is = .{ .row = .image } }, .{ .when = .variable, .is = .{ .row = .link } } }, .nothing),
        },
    };
};

/// Whether a terminal gives or takes its wire's value.
pub const Direction = enum(u8) {
    /// not known
    unknown,
    /// the terminal gives the wire's value
    source,
    /// the terminal takes the wire's value
    sink,
};

/// What part a terminal plays on its node or structure.
pub const TerminalRole = enum(u8) {
    /// a terminal of a node
    plain,
    /// a tunnel through a structure's border
    tunnel,
    /// the side of a shift register that gives the previous iteration's value
    shift_left,
    /// the side of a shift register that takes this iteration's value
    shift_right,
    /// a loop's iteration terminal
    iteration,
    /// a loop's count terminal
    count,
    /// stops or continues a loop
    loop_condition,
    /// decides whether a conditional tunnel takes this iteration's value
    tunnel_condition,
    /// a case structure's selector
    selector,
    /// a tunnel on the border of a stacked sequence
    sequence_tunnel,
    /// a tunnel on the border between frames of a flat sequence
    frame_tunnel,
    /// an array border node of an in-place element structure
    in_place_array,
    /// an index border node of an in-place element structure
    in_place_index,
    /// an element border node of an in-place element structure
    in_place_element,
};

/// Bits of lw_terminal.flags.
pub const TerminalFlags = packed struct(u8) {
    /// a tunnel that indexes an array per iteration
    auto_index: bool = false,
    /// `attach` holds where a wire attaches
    has_attach: bool = false,
    /// `rect` holds the terminal's rectangle
    has_rect: bool = false,
    /// a condition that acts when false
    inverted: bool = false,
    _4: u4 = 0,
};

/// One place where a wire can attach to a node.
pub const Terminal = extern struct {
    /// the terminal's object, the one wire ends name
    object: Ref(.object),
    /// the node that owns it
    node: Ref(.node),
    /// its place among the node's terminals, counted from 0. On a sub-VI call, the slot of the
    /// callee's connector pane it stands for. A terminal for a slot the callee leaves unused is
    /// observed to have an empty name and the void type
    index: u32,
    /// the wire attached to it, or LW_NONE
    wire: Optional(Ref(.wire)),
    /// the object its dcoRef attribute names, or LW_NONE
    stands_for: Optional(Ref(.object)),
    /// its object's type, else the type of the part that draws it (its first child); LW_NONE when
    /// neither has one. On a call's terminal of a LabVIEW class type: the class on the caller's
    /// wire, which may differ from the class the callee's slot declares
    type: Optional(Ref(.type)),
    /// whether it gives or takes the wire's value. The first rule that applies decides:
    /// 1. it stands for an indicator, or its objFlags has LW_OBJECT_FLAG_SINK: a sink;
    /// 2. it stands for a control, or part_flags has LW_OBJECT_FLAG_INDICATOR: a source;
    /// 3. its objFlags has LW_OBJECT_FLAG_INPUT: a sink;
    /// 4. it is a constant's terminal: a source;
    /// 5. part_flags is not 0: a sink;
    /// 6. it is the only end of its wire that is not a sink: a source;
    /// 7. otherwise LW_DIRECTION_UNKNOWN. Rules 2 and 5 rest on an observed reading of part_flags
    direction: Direction,
    /// what part it plays
    role: TerminalRole,
    /// which of `attach` and `rect` hold values, and how a tunnel or condition acts
    flags: TerminalFlags,
    /// zero
    reserved: Reserved(u8),
    /// the terminal it works with: the other side of a shift register or in-place pair, or the
    /// tunnel a condition decides; LW_NONE when it has none
    pair: Optional(Ref(.terminal)),
    /// the frame it faces: for a terminal on a structure's border, the frame its inner side is in;
    /// otherwise its node's frame
    frame: Ref(.frame),
    /// the tunnel, shift register or other border object of a structure that this terminal is one
    /// side of; LW_NONE when it is not on a border
    border: Optional(Ref(.object)),
    /// the objFlags of the part that draws it, 0 when it has none
    part_flags: ObjectFlags,
    /// the code of the picture drawn for it: its termBMPs attribute, else that of the part that
    /// draws it, else that of its `border` object; LW_NONE when it has none
    glyph: Optional(u32),
    /// the name of the cluster member or parameter it carries; empty when none
    name: TextSpan,
    /// in diagram coordinates, when flags has LW_TERMINAL_FLAG_HAS_ATTACH. The center of `rect`,
    /// moved 4 toward the inside of its loop for a shift register; for a terminal of a built-in
    /// function with no rect, the point LW_T_PRIMITIVE_TERMINAL gives on its icon. A wire need not
    /// be drawn to it: the drawn end is in the wire's lw_wire_end
    attach: Point(i32),
    /// the terminal itself, when flags has LW_TERMINAL_FLAG_HAS_RECT
    rect: Rect(i32),

    pub const meta: Meta(Terminal) = .{
        .table = .terminal,
        .layer = .derived,
        .sorted = &.{.node},
    };
};

/// Bits of lw_wire.net_flags.
pub const NetFlags = packed struct(u32) {
    /// some end of the net is an error cluster
    @"error": bool = false,
    _1: u31 = 0,
};

/// Bits of lw_wire.flags.
pub const WireFlags = packed struct(u8) {
    /// the wire records type_code
    has_type_code: bool = false,
    /// the wire records `dimensions`
    has_dimensions: bool = false,
    /// its ends have types that name different classes or different shapes, so `type` is one
    /// reading among several
    ends_disagree: bool = false,
    _3: u5 = 0,
};

/// How the route the file holds for a wire was placed. A placed route that lies wholly under drawn
/// nodes keeps its fidelity; its segments are then only the stub legs that show beside those nodes, or
/// none.
pub const RouteFidelity = enum(u8) {
    /// no segments: only the ends are known, because the file holds no route or the reader did not
    /// place it. The terminal geometry of files saved by LabVIEW 8.0 to 8.5 is undecoded
    none,
    /// placed from one end; the far end was not checked
    walked,
    /// placed, and it arrives at the far end
    closed,
    /// the file gives no usable route; the segments are short legs drawn at the ends
    stub,
};

/// One wire: the wire of one signal object. Four fields describe what it carries: `type` and `net_type`
/// are rows of LW_T_TYPE, type_code with `dimensions` is what the wire records, and net_carries is the
/// kind of data alone. When `type` and `net_type` are both LW_NONE, type_code with `dimensions` is all
/// that is known of the wire's type.
pub const Wire = extern struct {
    /// its signal object, which stands for the whole wire; the wire objects (class 0x1d) under it
    /// hold its parts
    object: Ref(.object),
    /// the type code the wire records. For a scalar code, type_code and `dimensions` describe the
    /// whole type
    type_code: TypeCodeKey,
    /// how many array dimensions surround that type
    dimensions: u8,
    /// how its route was placed
    route_fidelity: RouteFidelity,
    /// which of type_code and dimensions the wire records, and whether its ends disagree
    flags: WireFlags,
    /// the depth the wire records beside its type code, from which `dimensions` follows
    type_depth: u8,
    /// zero
    reserved_1: Reserved(u8),
    /// zero
    reserved_2: Reserved(u16),
    /// its type, taken from its ends, the source first, each end's object typed as lw_terminal.type
    /// is; LW_NONE when no end has a type that fits the wire
    type: Optional(Ref(.type)),
    /// the frame that most closely encloses it
    frame: Ref(.frame),
    /// the node whose own inner diagram it is part of, or LW_NONE
    inside: Optional(Ref(.node)),
    /// a number shared by the wires that carry one value. Wires joined through tunnels, or that
    /// meet at a point or on a terminal, share a net, but not through a terminal with
    /// LW_TERMINAL_FLAG_AUTO_INDEX, nor at a point on such a terminal
    net: u32,
    /// the net's type: from any wire of it that has a `type`, else from the end that drives one of
    /// its wires, else from any end; LW_NONE when nothing says
    net_type: Optional(Ref(.type)),
    /// the kind of data in the net, as lw_object.carries of the terminal that drives it; 0 when not
    /// known, which is also the key of the void type code
    net_carries: TypeCodeKey,
    /// zero
    reserved_3: Reserved(u8),
    /// zero
    reserved_4: Reserved(u16),
    /// what holds of the whole net
    net_flags: NetFlags,
    /// the end that gives the wire's value: its only end that is not a sink; else its only end that
    /// is a source; LW_NONE when it has neither
    source: Optional(Ref(.wire_end)),
    /// its ends, in record order
    ends: Run(.wire_end),
    /// its straight runs
    segments: Run(.wire_segment),

    pub const meta: Meta(Wire) = .{
        .table = .wire,
        .layer = .derived,
        .sorted = &.{.object},
        .select = &.{
            select(Wire, .type_code, .flags, &.{.{ .when = .{ .has_type_code = true }, .is = .{ .code = .type_code } }}, .nothing),
            select(Wire, .dimensions, .flags, &.{.{ .when = .{ .has_dimensions = true }, .is = .int }}, .nothing),
        },
    };
};

/// How the drawn end of a wire at one of its ends was placed. A viewer that draws its own picture
/// inside `anchor` uses it to carry the end on to that picture's edge.
pub const EndPlacement = enum(u32) {
    /// the wire has no segment at this end
    none,
    /// where the route in the file puts it
    route,
    /// on a face of `anchor`, or of a part inside it, that the wire meets; put there, not where the
    /// route in the file ends
    face,
    /// at the middle of `anchor`: the head of a wire that leaves an icon
    center,
    /// one step past the route's own end, in the direction that closes it onto `anchor`
    closing,
    /// the end of a straight stub
    stub_straight,
    /// the end of a stub with a bend
    stub_bent,
};

/// Bits of lw_wire_end.flags.
pub const WireEndFlags = packed struct(u32) {
    /// `anchor` holds a rectangle
    has_anchor: bool = false,
    /// `meets` holds a rectangle
    has_meets: bool = false,
    /// the face of `anchor` the wire heads for lies behind its last turn: a viewer whose picture of
    /// the thing is smaller than `anchor` drops the last run if its picture's face is behind too
    behind: bool = false,
    _3: u29 = 0,
};

/// One end of a wire.
pub const WireEnd = extern struct {
    /// the wire it is an end of
    wire: Ref(.wire),
    /// the terminal it names, or LW_NONE when it names none
    terminal: Optional(Ref(.terminal)),
    /// the object it names, or LW_NONE when no object has that oid
    object: Optional(Ref(.object)),
    /// the oid it names
    object_oid: u32,
    /// the type this end says flows, read as lw_wire.type is; LW_NONE when it says nothing that
    /// fits the wire
    type: Optional(Ref(.type)),
    /// which of `anchor` and `meets` hold rectangles, and whether the face the wire heads for lies
    /// behind its last turn
    flags: WireEndFlags,
    /// the thing the end is on: the node's icon, the structure's border piece, the constant
    anchor: Rect(i32),
    /// the small box on it where the wire arrives
    meets: Rect(i32),
    /// the wire segment whose point is this end's drawn end, or LW_NONE
    segment: Optional(Ref(.wire_segment)),
    /// 0 when that point is the segment's `from`, 1 when it is its `to`
    segment_point: u32,
    /// how the drawn end was placed
    placement: EndPlacement,
    /// steps of -1, 0 or 1, the direction the wire travels as it arrives here
    heading: Point(i32),

    pub const meta: Meta(WireEnd) = .{
        .table = .wire_end,
        .layer = .derived,
    };
};

/// How a wire forks at a point: the junction code of the route the file holds, which names the directions
/// its branches leave in. A branch that would go back the way the route came goes left instead.
pub const Junction = enum(u16) {
    /// no fork: the wire only turns or ends here
    none,
    /// code 0x04: branches leave up, down and right
    cross,
    /// code 0x05: branches leave down and right
    down_right,
    /// code 0x06: branches leave up and right
    up_right,
    /// code 0x07: branches leave up and down
    up_down,
    /// several runs leave the wire's first point
    origin,
};

/// One straight run of a wire, in diagram coordinates, as a viewer draws it: the route the file holds,
/// moved and trimmed to meet what its ends are on. A route that is a single point is one segment whose
/// ends are equal.
pub const WireSegment = extern struct {
    /// in diagram coordinates
    from: Point(i32),
    /// in diagram coordinates
    to: Point(i32),
    /// how the wire forks at `from`
    from_junction: Junction,
    /// how the wire forks at `to`
    to_junction: Junction,

    pub const meta: Meta(WireSegment) = .{
        .table = .wire_segment,
        .layer = .derived,
    };
};

/// How a constant's value is held. The comment of each kind names the fields that hold it.
pub const ConstantKind = enum(u8) {
    /// undecoded: only `raw` holds the value, which the reader does not read by its type. `raw` is
    /// empty where the file holds the value as a number, and where the reader finds no value for
    /// the constant
    undecoded,
    /// integer
    integer,
    /// number
    float,
    /// integer: 0 or 1
    boolean,
    /// text
    text,
    /// text: a path body. path_components: its components. path_base: how it is rooted
    path,
    /// integer: its element count. dimensions: its dimensions. elements: one row of LW_T_CONSTANT
    /// per element. An array has no element rows when it has more than LW_CONSTANT_ELEMENT_ROWS_MAX
    /// elements of a fixed-size type (a number or a boolean), or lies within a control's default
    /// value (lw_control.default_value); `raw` then holds the elements after the dimensions, read
    /// by the element type
    array,
    /// elements: one row of LW_T_CONSTANT per member, in member order
    cluster,
    /// integer: the refnum the file holds
    refnum,
    /// integer: whole seconds since 1904-01-01 00:00 UTC. fraction: the part of a second
    timestamp,
    /// the default value of its type, and `raw` is empty: a constant of a file saved before LabVIEW
    /// 10.0 with no constValue attribute (0x26c), whose type-map entry has LW_TYPE_MAP_FLAG_BIT11
    /// and no data slot
    type_default,
    /// elements: two rows of LW_T_CONSTANT of kind LW_CONSTANT_KIND_FLOAT and type LW_NONE, the
    /// real part and then the imaginary part
    complex,
};

/// The most elements of a fixed-size type for which an array constant is given rows of LW_T_CONSTANT.
pub const constant_element_rows_max: u32 = 4096;

/// One constant value. The rows are the constants of the diagrams, read by their types, then the default
/// values of the controls (lw_control.default_value), then the elements and members of both.
pub const Constant = extern struct {
    /// the object it belongs to, or LW_NONE:
    /// 1. a diagram constant: the constant node's object, which has no bounds; exactly one of its
    /// children has bounds;
    /// 2. a control's default value: the control's data container, lw_control.object;
    /// 3. the k-th member of a cluster that has an object: the object named by the k-th reference
    /// of the member list (0x55) of the cluster's first cluster display (class 0x53);
    /// 4. an element of an array, or a member of a cluster that has no object: LW_NONE
    object: Optional(Ref(.object)),
    /// its type, or LW_NONE when it has none
    type: Optional(Ref(.type)),
    /// how its value is held
    kind: ConstantKind,
    /// zero
    reserved_1: Reserved(u8),
    /// zero
    reserved_2: Reserved(u16),
    /// for an array: the index, counted from 0, of the element its display starts at, from the
    /// arrayElementValue attribute of the array index group of its array object; 0 when it has none
    first_shown: u32,
    /// an integer or boolean value
    integer: i64,
    /// a floating-point value; for an extended-precision value (type code 0x0b), the nearest
    /// double, while `raw` is exact
    number: f64,
    /// a text, or a path body
    text: TextSpan,
    /// the flattened value as the file holds it; empty when the file holds it as a number. After a
    /// value whose every byte is zero, the file holds one more byte 0x00, for a reason not
    /// established; `raw` leaves that byte out of a value read by its type. A constant with no
    /// constValue attribute (0x26c), as files of LabVIEW 8.0 to 9.0 hold, holds the data slot its
    /// tdOffset attribute (0x127) names (see lw_data_slot)
    raw: BytesSpan,
    /// the label shown beside it; empty when it has none
    label: TextSpan,
    /// how it is shown: the characters its formatStyle attribute (0x74) packs in a number, as
    /// lw_object.label holds such a label; empty when it has none. A format string, when it has
    /// one, is a row of LW_T_OBJECT_TEXT
    format: TextSpan,
    /// the elements of an array, the members of a cluster or the parts of a complex number, in the
    /// order the file holds them
    elements: Run(.constant),
    /// the size of each dimension of an array
    dimensions: Run(.derived_word),
    /// for a path: its components, outermost first
    path_components: Run(.derived_text),
    /// for a path: how it is rooted
    path_base: PathBase,
    /// zero
    reserved_3: Reserved(u32),
    /// for a timestamp: the part of a second, in units of 2^-64 s
    fraction: u64,

    pub const meta: Meta(Constant) = .{
        .table = .constant,
        .layer = .derived,
    };
};

/// Bits of lw_type_view.flags.
pub const TypeViewFlags = packed struct(u32) {
    /// a cluster of a boolean, a 32-bit integer and a string: an error
    error_cluster: bool = false,
    _1: u31 = 0,
};

/// What one type comes to once the rows it points at are followed. Row i describes row i of LW_T_TYPE.
pub const TypeView = extern struct {
    /// this type with every typedef around it removed; its own row when it is no typedef
    resolved: Ref(.type),
    /// for an array (after `resolved`): its element type; otherwise LW_NONE
    element: Optional(Ref(.type)),
    /// for a cluster or a function (after `resolved`): its members or parameters, in order
    members: Run(.type_member),
    /// what kind of well-known type it is
    flags: TypeViewFlags,
    /// the type pool that holds the type, or LW_NONE
    pool: Optional(Ref(.type_pool)),

    pub const meta: Meta(TypeView) = .{
        .table = .type_view,
        .layer = .derived,
    };
};

/// Bits of a function parameter's flag word (lw_type_member.flags).
pub const ParameterFlags = packed struct(u32) {
    _0: u8 = 0,
    /// an output: the control on its slot is an indicator
    output: bool = false,
    /// not established
    bit9: bool = false,
    /// set only on outputs. The low byte of the word is then observed to name an input slot, mostly
    /// one of the same type code; not established
    bit10: bool = false,
    /// a recommended parameter
    recommended: bool = false,
    /// a required parameter. Whether a parameter with neither this nor
    /// LW_PARAMETER_FLAG_RECOMMENDED is optional is not established
    required: bool = false,
    _13: u2 = 0,
    /// set only on parameters whose type is a refnum of kind class instance (a LabVIEW class); not
    /// established
    bit15: bool = false,
    /// not established
    bit16: bool = false,
    /// not established
    bit17: bool = false,
    _18: u14 = 0,
};

/// One member of a cluster or one parameter of a function, in order. The members of the view of
/// lw_summary.connector, when that is a function type, are the slots of the connector pane.
pub const TypeMember = extern struct {
    /// its type, or LW_NONE when the index the file holds names no type
    type: Optional(Ref(.type)),
    /// for a parameter of a function: its flag word as the function's trailer holds it; 0 for a
    /// member of a cluster, and when the trailer is not read
    flags: ParameterFlags,

    pub const meta: Meta(TypeMember) = .{
        .table = .type_member,
        .layer = .derived,
    };
};

/// What one link is called: its first qualified name. Row i names link i.
pub const LinkName = extern struct {
    /// the parts of the name, outermost first; none when the link has no name. For a link of kind
    /// DyOM: the name of the LabVIEW class, whose last part is the last component of the link's
    /// path, a name ending in .lvclass; where the link has no name, that component names the class.
    /// The method's name is the LW_LINK_PART_KIND_TEXT part of slot LW_LINK_SLOT_MEMBER_NAME, which
    /// equals the label of the node that calls it
    texts: Run(.text),

    pub const meta: Meta(LinkName) = .{
        .table = .link_name,
        .layer = .derived,
    };
};

/// One path of a link. The rows follow the links, and the paths of one link follow its parts. The first
/// path of a link, of slot LW_LINK_SLOT_BASIC_PATH, is the file it links to. A path of slot
/// LW_LINK_SLOT_HEAP_PATH is the file of the LabVIEW library that owns the target; it is empty when the
/// link records none.
///
/// A relative path is read from the file that holds the link:
///   1. Each leading empty component goes up one level, the first to the folder of that file.
///   2. The components after them go down from there. A path is observed to continue past a .lvclass or
///      .llb file to a member inside it.
///   3. A relative path whose first component is not empty names no folder. For a link of kind IUVI or
///      VIVI, that component is the summary name of a document nested in the linking one. For a link of
///      kind NEXF, DSEF, DNDA or DNVA, it is the path's one component: a bare library or assembly name,
///      such as kernel32.dll or mscorlib.
/// A relative path in a document nested in another is observed to resolve against the outer file's path
/// followed by the instance as a folder, and some resolve one level higher.
pub const LinkPath = extern struct {
    /// the link it is a path of
    link: Ref(.link),
    /// the link part that holds the path
    link_part: Ref(.link_part),
    /// how it is rooted
    path_base: PathBase,
    /// its components, outermost first
    components: Run(.derived_text),
    /// 1 when it lies under the vi.lib folder of a LabVIEW installation: its first component is the
    /// vi.lib marker
    in_vi_lib: Bool(u32),

    pub const meta: Meta(LinkPath) = .{
        .table = .link_path,
        .layer = .derived,
        .sorted = &.{.link},
    };
};

/// Bits of lw_draw.flags.
pub const DrawFlags = packed struct(u32) {
    /// inside a disabled frame
    disabled: bool = false,
    /// a case frame chosen by an error
    error_case: bool = false,
    /// a tunnel drawn hollow
    hollow: bool = false,
    /// a tunnel drawn with a center dot
    center_dot: bool = false,
    /// a border terminal drawn as the square a visible wire attaches to
    wire_terminal: bool = false,
    /// a terminal drawn as a glyph on a structure's border
    glyph: bool = false,
    /// one of the rectangles an array shell wraps its elements in; `rect` is that rectangle. The
    /// object of an array's element is drawn once, on one cell, and cell k lies k element sizes on
    /// from it inside the shell. lw_constant.first_shown gives the element the display starts at;
    /// whether the drawn cell is that element is not established
    shell_wrap: bool = false,
    /// a label of a panel, drawn by a row of LW_DRAW_PART_WHOLE; the text of a diagram label is a
    /// row of LW_DRAW_PART_TEXT
    label: bool = false,
    _8: u24 = 0,
};

/// The part of an object that a row of LW_T_DRAW paints.
pub const DrawPart = enum(u32) {
    /// everything of the object that no other row of it draws
    whole,
    /// the filled box behind a label's text
    backing,
    /// a label's or caption's text. A diagram label with no text of its own under a constant (an
    /// ancestor with a row of LW_T_CONSTANT) shows the nearest such constant's value
    text,
    /// the arrow from a label to what it is attached to; the only row that draws the attachment
    /// arrow object (class 0x177)
    arrow,
    /// the strip of a case selector, without its text
    strip,
};

/// What a viewer paints for each diagram and each panel, in the order to paint it. A viewer that paints
/// the rows in order needs no ordering of its own. An object has one row, unless its parts are painted at
/// different times; then it has one row per part, each at its place in the order. An object with no row
/// is not drawn:
///   - the parts of a pane's part list (0xe1), its scroll bars among them, have no row, and some lie
///     outside the pane;
///   - the wire objects (class 0x1d) that hold the parts of a wire have no row, while the wire's signal
///     object has one with an empty `rect`, at the place in the order where its wire is painted.
/// Every page of a tab control has rows; which page the control shows is undecoded.
pub const Draw = extern struct {
    /// the object drawn
    object: Ref(.object),
    /// how it is drawn
    flags: DrawFlags,
    /// which part of the object
    part: DrawPart,
    /// what is drawn. The object's bounds, except where the flags say the row draws something else
    /// of the object. For an object under a constant whose shown label lies inside its bounds: the
    /// box or parts beside that label
    rect: Rect(i32),
    /// for a wire-terminal square: the wire whose color it takes; for a wire's signal object: that
    /// wire; otherwise LW_NONE
    wire: Optional(Ref(.wire)),
    /// for a glyph: the code of the picture drawn, as lw_terminal.glyph; otherwise LW_NONE
    glyph: Optional(u32),
    /// for an arrow: the object it points at; otherwise LW_NONE
    target: Optional(Ref(.object)),
    /// for an arrow, what it points at
    target_rect: Rect(i32),

    pub const meta: Meta(Draw) = .{
        .table = .draw,
        .layer = .derived,
    };
};

/// Bits of lw_label.flags.
pub const LabelFlags = packed struct(u32) {
    /// the label is hidden
    hidden: bool = false,
    /// the text is centered
    centered: bool = false,
    /// the text is inset
    inset: bool = false,
    /// the label has no backing box
    no_backing: bool = false,
    /// the text is bold
    bold: bool = false,
    _5: u27 = 0,
};

/// How one label is set. One row per label object.
pub const Label = extern struct {
    /// the label
    object: Ref(.object),
    /// the object it labels: the label object's parent, never LW_NONE
    owner: Ref(.object),
    /// how it is shown
    flags: LabelFlags,
    /// the font of its first run, or LW_NONE
    font: Optional(Ref(.font)),
    /// its font runs
    runs: Run(.text_run),
    /// its partRole attribute (0x0df); LW_NONE when it has none, which is observed mostly on free
    /// labels, those a diagram frame or a pane holds. 16: its owner's label. 82: its caption, which
    /// comes first where an owner has both. Other values are observed, and their meaning is not
    /// established
    part_role: Optional(u32),

    pub const meta: Meta(Label) = .{
        .table = .label,
        .layer = .derived,
        .sorted = &.{.object},
    };
};

/// One font run of a label.
pub const TextRun = extern struct {
    /// the character the run begins at, counted from 0
    start: u32,
    /// its font, or LW_NONE when the run names a font the table lacks. A run addresses fonts by its
    /// font id + 3, past the three leading slots of the font table
    font: Optional(Ref(.font)),
    /// its textColor attribute (0x29) as 0x00RRGGBB; LW_NONE when absent. A value whose high byte
    /// is 0x01 is held as the file holds it, and its meaning is not established
    color: Optional(u32),

    pub const meta: Meta(TextRun) = .{
        .table = .text_run,
        .layer = .derived,
    };
};

/// What a text of an object is.
pub const ObjectTextKind = enum(u32) {
    /// its description: the first 0x19 slot, empty slots counted, of the tip strip object (class
    /// 0xc1) under it. The file does not name the slot; this reading rests on the texts it holds
    help,
    /// its tip strip: the second 0x19 slot of that tip strip object. The file does not name the
    /// slot; this reading rests on the texts it holds
    tip,
    /// a format string for its value
    format,
    /// the name of a plot
    plot_name,
    /// the function a foreign call names
    symbol,
    /// the name of a method
    method,
    /// the label of an item
    item_label,
    /// one item of an enum or ring, in order; one row per item
    item,
    /// a 0x19 text inside a list of an object other than a tip strip. Such texts are observed as
    /// the names of the frames of some structures, the rows of a listbox and the entries of a graph
    /// legend; which of these a text is, is not established
    listed,
    /// the name of a property item (class 0x110) of a diagram: its propItemName attribute (0x231),
    /// such as App.UserName
    property_item,
};

/// One text an object carries besides its label. The rows of one object are contiguous and in the order
/// the file holds them.
pub const ObjectText = extern struct {
    /// the object the text belongs to, after the rules that hand a text to the object it describes
    object: Ref(.object),
    /// what the text is
    kind: ObjectTextKind,
    /// the text
    text: TextSpan,

    pub const meta: Meta(ObjectText) = .{
        .table = .object_text,
        .layer = .derived,
        .sorted = &.{.object},
    };
};

/// What kind of structure a structure is.
pub const StructureKind = enum(u32) {
    /// another kind
    other,
    /// a For Loop
    @"for",
    /// a While Loop
    @"while",
    /// a case structure
    case,
    /// a stacked sequence
    stacked_sequence,
    /// a flat sequence
    flat_sequence,
    /// a diagram disable structure
    disable,
    /// an event structure
    event,
    /// a timed loop
    timed_loop,
    /// an in-place element structure
    in_place,
    /// a MathScript node
    math_script,

    /// The values that no examined file holds.
    pub const not_observed = [_]StructureKind{.other};
};

/// One structure of a diagram: a loop, a case structure, a sequence and the like.
pub const Structure = extern struct {
    /// its object
    object: Ref(.object),
    /// what kind of structure it is
    kind: StructureKind,
    /// its frames, in order
    frames: Run(.frame),
    /// the frame the diagram shows, or LW_NONE. A flat sequence shows all its frames, whatever this
    /// names. Whether an object is drawn, its lw_draw rows alone say
    shown: Optional(Ref(.frame)),
    /// the frame taken when no case matches, or LW_NONE
    default_frame: Optional(Ref(.frame)),
    /// what its selector label shows; empty when it has none. The case frames of files saved by
    /// LabVIEW 8 and 9 hold no selector values in the form the reader reads; for them this label,
    /// the shown frame's selector, is all that is decoded
    label: TextSpan,

    pub const meta: Meta(Structure) = .{
        .table = .structure,
        .layer = .derived,
        .sorted = &.{.object},
    };
};

/// Bits of lw_frame.flags.
pub const FrameFlags = packed struct(u32) {
    /// the frame of a disable structure whose code does not run
    disabled: bool = false,
    _1: u31 = 0,
};

/// One frame of a structure. A frame's object has no bounds. A frame of a flat sequence lies at the
/// bounds of its object's parent, the sequence frame that holds it.
pub const Frame = extern struct {
    /// its object
    object: Ref(.object),
    /// the structure it is a frame of; LW_NONE for the top frame of a diagram, which every diagram
    /// has
    structure: Optional(Ref(.structure)),
    /// its place among the structure's frames, counted from 0
    index: u32,
    /// the selector values that choose it
    ranges: Run(.case_range),
    /// what holds of the frame
    flags: FrameFlags,

    pub const meta: Meta(Frame) = .{
        .table = .frame,
        .layer = .derived,
        .sorted = &.{.structure},
    };
};

/// How a case selector value is written.
pub const CaseTextForm = enum(u16) {
    /// the selector is a number: `low` and `high`
    number,
    /// the selector is a string: `text`
    text,
    /// the selector is a string of up to four characters packed in `low`; `text` holds them, as
    /// lw_object.label holds a packed label
    packed_text,
};

/// How one end of a selector range is bounded.
pub const Bound = enum(u8) {
    /// a single value, not a range
    single,
    /// the range includes this end
    inclusive,
    /// the range is unbounded at this end
    open,
};

/// One selector value, or range of values, that chooses a frame.
pub const CaseRange = extern struct {
    /// the low end
    low: i32,
    /// the high end
    high: i32,
    /// how the low end is bounded
    low_bound: Bound,
    /// how the high end is bounded
    high_bound: Bound,
    /// how the value is written
    text_form: CaseTextForm,
    /// the string, or the low end of a range of strings
    text: TextSpan,
    /// the high end of a range of strings; empty for a single string
    high_text: TextSpan,
    /// its place in the structure's list of ranges as the file holds it, counted from 0
    order: u32,

    pub const meta: Meta(CaseRange) = .{
        .table = .case_range,
        .layer = .derived,
    };
};

/// One reference from one object to another.
pub const Reference = extern struct {
    /// the object that refers
    owner: Ref(.object),
    /// the record that refers
    record: Ref(.record),
    /// the oid it names
    target_oid: u32,
    /// the object with that oid, or LW_NONE when no object has it
    target: Optional(Ref(.object)),
    /// the record's id, as lw_record.id; LW_T_ATTRIBUTE documents it
    record_id: u32,

    pub const meta: Meta(Reference) = .{
        .table = .reference,
        .layer = .derived,
    };
};

/// One text of the document that holds a byte of 0x80 or more, read in the document's code page; a text
/// that is not valid in that code page is read as Windows-1252. One row per distinct span, ascending by
/// `source.at`, then `source.len`. The key is `source`. A text with no row is ASCII, and is its own
/// UTF-8.
pub const Utf8Text = extern struct {
    /// the text as the file holds it
    source: BytesSpan,
    /// the same text in UTF-8
    utf8: Utf8Span,

    pub const meta: Meta(Utf8Text) = .{
        .table = .utf8_text,
        .layer = .derived,
        .key = &.{.source},
        .sorted = &.{.source},
    };
};

/// How much of one section the reader decodes. One row per section, in section order.
pub const Coverage = extern struct {
    /// the section
    section: Ref(.section),
    /// the length of its body, inflated; for a section that holds a file, the length of that file's
    /// LW_EMIT_FORM_INFLATED emission
    inflated_len: u32,
    /// how many of those bytes are undecoded. These count:
    /// 1. the bytes of every undecoded span;
    /// 2. the bytes of an LW_RECORD_SHAPE_BYTES record whose id has no row of LW_T_ATTRIBUTE, or
    /// one of value kind LW_VALUE_KIND_UNKNOWN or LW_VALUE_KIND_NUMBER;
    /// 3. the bytes of a defaultData record (attribute 0x25a) from which no control's default value
    /// of a kind other than LW_CONSTANT_KIND_UNDECODED was read. A value is read only when the walk
    /// of its type takes all of its bytes, the one 0x00 after an all-zero value included. A value
    /// read only in part, such as a cluster with a member the reader cannot read, is
    /// LW_CONSTANT_KIND_UNDECODED, and all its bytes count. A data slot's value is framed by its
    /// entry's type and does not count. For a section that holds a file, the sum of the inner
    /// document's counts, at most `inflated_len`
    undecoded: u32,
    /// where its stored bytes start in the bytes lw_parse was given, after the section's length
    /// word, counting lw_file.image_at. For a document from lw_open, the offset in its section's
    /// inflated body. 0 for a document an edit made
    stored_at: u32,
    /// how many stored bytes it has: its body, or for a compressed section the inflated length word
    /// and the zlib stream (see lw_file); 0 for a document an edit made
    stored_len: u32,

    pub const meta: Meta(Coverage) = .{
        .table = .coverage,
        .layer = .derived,
        .sorted = &.{.section},
    };
};

/// Why a section was not decoded, or was decoded only in part. Where a reason does not mention lw_fault.at,
/// the fault concerns the whole section, and `at` is 0.
pub const FaultReason = enum(u32) {
    /// the heap is too short to hold its length word
    heap_too_short,
    /// framing of the heap stopped at lw_fault.at
    heap_truncated,
    /// framing of the heap stopped at lw_fault.at
    heap_unknown_lead,
    /// framing of the heap stopped at lw_fault.at
    heap_marker,
    /// framing of the heap stopped at lw_fault.at
    heap_list_lead,
    /// framing of the heap stopped at lw_fault.at
    heap_item_tag,
    /// framing of the heap stopped at lw_fault.at
    heap_wide_escape,
    /// framing of the heap stopped at lw_fault.at
    heap_reference_form,
    /// framing of the heap stopped at lw_fault.at
    heap_close_list,
    /// framing of the heap stopped at lw_fault.at
    heap_close_unopened,
    /// framing of the heap stopped at lw_fault.at
    heap_close_mismatch,
    /// the body begins with the RSRC magic but does not parse as a file, or is nested too deep
    nested_file_refused,
    /// the body does not read as a type pool
    types_undecoded,
    /// the rows read from the body do not encode back to it; lw_fault.at is the first byte where
    /// they differ
    reencode_differs,
    /// the body does not read as a type map
    type_map_undecoded,
    /// the body does not read as a heap type list
    heap_type_list_undecoded,
    /// the body does not read as a link list
    link_undecoded,
    /// the walk of the links stopped at lw_fault.at
    link_stopped,
    /// no saving version, type map or type pool to read the data space by
    data_space_no_context,
    /// the body does not read as a data space
    data_space_undecoded,
    /// the walk of the default values stopped at lw_fault.at
    data_space_stopped,
    /// the body does not read in the form its section tag declares
    declared_undecoded,
    /// framing of the heap stopped at lw_fault.at
    heap_length_width,
    /// a heap in the BDHc/FPHc or BDHP/FPHP form: no object is derived from it
    older_form_not_derived,
};

/// Where decoding stopped, and why. A heap of a BDHc or FPHc section is framed into records (LW_T_C_HEAP),
/// and a BDHP or FPHP heap is opaque, but no object, node, wire or control is derived from either: each
/// such section has a fault of reason LW_FAULT_REASON_OLDER_FORM_NOT_DERIVED.
pub const Fault = extern struct {
    /// the section
    section: Ref(.section),
    /// an offset in the section's inflated body, as lw_fault_reason says; otherwise 0
    at: u32,
    /// why
    reason: FaultReason,

    pub const meta: Meta(Fault) = .{
        .table = .fault,
        .layer = .derived,
    };
};

/// Where one stored row lies in the file lw_emit writes in the LW_EMIT_FORM_INFLATED form, and where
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
    /// the table of the stored row
    table: Table,
    /// the field's index among the fields of the row, as the description numbers them, or LW_NO_FIELD
    /// for the row as a whole
    field_index: Optional(u16),
    /// the stored row
    row: AnyRow,
    /// where it starts in the LW_EMIT_FORM_INFLATED emission
    at: u32,
    /// how many bytes it takes
    len: u32,

    pub const meta: Meta(Extent) = .{
        .table = .extent,
        .layer = .derived,
        .select = &.{
            select(Extent, .row, .table, &.{}, .selected_table_row),
        },
    };
};

/// STORED: the container
pub const stored_the_container: Heading = .{};

/// What the RSRC image was found inside.
pub const Wrapper = enum(u16) {
    /// nothing: the bytes are the RSRC image
    none,
    /// a PNG image, in its niVI chunk
    png,
};

/// The file as a whole; one row. Offsets, sizes, the second copy of the header and all padding are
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
    /// what the file is: LVIN a VI, LVCC a control, LVAR a library, LMNU a menu
    kind: Fourcc,
    /// the program that wrote the file, as the header names it
    creator: Fourcc,
    /// the format version word of the header
    format: u16,
    /// what the RSRC image was found inside; lw_emit writes the image alone
    wrapper: Wrapper,
    /// where the RSRC image starts in the bytes lw_parse was given: 0 when unwrapped; in a PNG, the
    /// start of the niVI chunk's data, whose type is the four bytes at image_at - 4 and whose
    /// length is the big-endian u32 at image_at - 8; 0 for a document from lw_open
    image_at: u32,

    pub const meta: Meta(File) = .{
        .table = .file,
        .layer = .stored,
        .placed_fields = true,
    };
};

/// One section. The rows are in the order the file lists the sections, block by block. The key is the
/// tag and the id together: ((uint64_t)tag << 32) | (uint32_t)id.
pub const Section = extern struct {
    /// the section tag, which its block shares
    tag: Key(.tag, Fourcc),
    /// the section's id within its block
    id: i32,
    /// its name; empty when the section has none. A section of a VI that holds a file is observed
    /// to have none
    name: TextSpan,
    /// its place among the sections in the data area, counted from 0
    data_order: u32,
    /// its place among the named sections in the name table, counted from 0; LW_NONE when it has no
    /// name
    name_order: Optional(u32),
    /// 1 when its stored bytes are compressed (see lw_file)
    compressed: Bool(u16),
    /// the table that holds its head row; LW_T_FILE for a section that holds a file
    body_table: Table,
    /// its head row in that table. For LW_T_FILE, the section's place among the sections of this
    /// document that hold a file, in section order; lw_open gives that file
    body: AnyRow,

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

/// The body of a section the reader does not read.
pub const Opaque = extern struct {
    /// the section's body
    bytes: Undecoded,

    pub const meta: Meta(Opaque) = .{
        .table = .@"opaque",
        .layer = .stored,
        .placed_fields = true,
    };
};

/// A place where the file does not hold what a rule of the format implies. lw_emit applies every rule
/// except where a row here says otherwise, so a file that follows the rules has no rows.
pub const Deviation = extern struct {
    /// the rule the file breaks
    rule: Rule,
    /// the table of the row the rule applies to
    table: Table,
    /// that row
    row: AnyRow,
    /// what the file holds in place of what the rule implies
    bytes: BytesSpan,

    pub const meta: Meta(Deviation) = .{
        .table = .deviation,
        .layer = .stored,
        .select = &.{
            select(Deviation, .row, .table, &.{}, .selected_table_row),
        },
    };
};

/// The row of LW_T_WORD and of LW_T_DERIVED_WORD, which share it.
pub const Word = extern struct {
    /// one number of a list that a row owns
    value: u32,
};

/// lists of numbers owned by rows of stored tables
pub const word: Meta(Word) = .{
    .table = .word,
    .layer = .stored,
};

/// lists of numbers owned by rows of derived tables
pub const derived_word: Meta(Word) = .{
    .table = .derived_word,
    .layer = .derived,
};

/// The row of LW_T_TEXT and of LW_T_DERIVED_TEXT, which share it.
pub const Text = extern struct {
    /// one text of a list that a row owns
    text: TextSpan,
};

/// lists of texts owned by rows of stored tables
pub const text: Meta(Text) = .{
    .table = .text,
    .layer = .stored,
};

/// lists of texts owned by rows of derived tables
pub const derived_text: Meta(Text) = .{
    .table = .derived_text,
    .layer = .derived,
};

/// STORED: the heaps
pub const stored_the_heaps: Heading = .{};

/// One heap: the records of a block diagram or a front panel.
pub const Heap = extern struct {
    /// the section
    section: Ref(.section),
    /// its records, in file order
    records: Run(.record),
    /// what follows the last record the reader could frame
    rest: Undecoded,

    pub const meta: Meta(Heap) = .{
        .table = .heap,
        .layer = .stored,
        .placed_fields = true,
    };
};

/// What a record is. The comment of each shape says what lw_record.value and lw_record.extent hold.
pub const RecordShape = enum(u8) {
    /// opens an object. value: its oid. extent: its class code
    object,
    /// opens a list scope. value: its first row of LW_T_ITEM. extent: its item count
    list,
    /// an attribute that holds a number. value: the number. extent: the bytes it took, 0 to 4
    number,
    /// an attribute that holds bytes. value: their offset in the pool. extent: their length
    bytes,
    /// names another object. value: its oid. extent: 0
    reference,
    /// two bytes that open nothing. value: the first of them
    token,

    /// The values that no examined file holds.
    pub const not_observed = [_]RecordShape{.token};
};

/// Bits of lw_record.flags. All are clear in a record of lw_heap written the usual way.
pub const RecordFlags = packed struct(u8) {
    /// a length is written in the next wider of its three forms than it needs
    long_length: bool = false,
    /// the oid of an object or reference fits two bytes and is written in six
    wide_oid: bool = false,
    /// the scope this record opens is never closed
    unclosed: bool = false,
    /// an LW_RECORD_SHAPE_BYTES record whose id is an opcode, not an attribute id
    opcode: bool = false,
    /// an LW_RECORD_SHAPE_NUMBER record of no bytes that stands for 1, not 0
    one: bool = false,
    /// an LW_RECORD_SHAPE_LIST record whose items share one tag byte
    short_list: bool = false,
    /// an object or reference of lw_c_heap whose tag 0xfd has no oid after it; value: 0
    bare_oid: bool = false,
    /// an object or reference of lw_c_heap with the tag 0xf8 in place of 0xfd and no oid after it;
    /// value: 0
    void_oid: bool = false,

    /// The bits that no examined file sets.
    pub const not_observed = [_]std.meta.FieldEnum(RecordFlags){ .long_length, .unclosed };
};

/// One record of a heap. The rows are every record of every heap, in file order. Some records open a
/// scope that later records sit inside, which makes a heap's stream a tree. The record that closes a
/// scope is not a row: it follows from the record that opened it.
///
/// File layout: an lw_heap's body is a big-endian u32 length, then the records. A record begins with a
/// lead byte and an id byte; its id is the lead's low two bits (the page) above the id byte. By lead:
///   - 0x04 to 0x06: an LW_RECORD_SHAPE_NUMBER of no value bytes.
///   - above 0x1f with a low nibble of 4 to 6: an attribute. A high nibble of 0xc makes it an
///     LW_RECORD_SHAPE_BYTES record: its third byte is its length (or 0xff and a big-endian u16, or 0xfe
///     and a big-endian u32), then its bytes. Any other high nibble makes it an LW_RECORD_SHAPE_NUMBER
///     record, followed by its value, big-endian, in as many bytes as the high nibble says: 2 one, 4 two,
///     6 three, 8 four; 0 and 0xe none, 0xe being LW_RECORD_FLAG_ONE.
///   - 0x10 to 0x13 whose fourth byte is an item tag: opens a scope. It is an LW_RECORD_SHAPE_OBJECT
///     when its third byte is 2 and its items are 0xfe with the class code (big-endian u16), then 0xfd
///     with the oid. Otherwise it is an LW_RECORD_SHAPE_LIST of as many items as its third byte says:
///     big-endian u16 numbers after one 0xfb, or each a tag and a value (0xfd an oid; 0xfe or 0xfa a
///     big-endian u16).
///   - 0x14 to 0x17 whose third byte is 1 and fourth 0xfd: an LW_RECORD_SHAPE_REFERENCE, the oid after it.
///   - 0x08 to 0x0b: closes the open scope of that page and id byte, and is no row.
///   - any other lead up to 0x1f: an LW_RECORD_SHAPE_TOKEN of those two bytes.
/// An oid is a big-endian u16 below 0x8000, else 0x80 0x00 and a big-endian u32. An lw_c_heap differs
/// where lw_record_flags says.
pub const Record = extern struct {
    /// one past the last row inside its scope; its own row + 1 when it opens none
    end: u32,
    /// its id: 10 bits, the page in bits 8 and 9. The row of LW_T_ATTRIBUTE that documents it has
    /// the key (space << 16) | id, where space is the lw_id_space of the record's shape and flags;
    /// an LW_RECORD_SHAPE_OBJECT record's id is documented in none
    id: u16,
    /// what the record is
    shape: RecordShape,
    /// how it departs from the usual encoding
    flags: RecordFlags,
    /// by shape. Which bytes of LW_RECORD_SHAPE_BYTES records are undecoded, lw_coverage.undecoded
    /// says
    value: u32,
    /// by shape
    extent: u32,

    pub const meta: Meta(Record) = .{
        .table = .record,
        .layer = .stored,
        .placed_fields = true,
        .select = &.{
            select(Record, .value, .shape, &.{ .{ .when = .object, .is = .int }, .{ .when = .list, .is = .{ .rows = .item } }, .{ .when = .number, .is = .int }, .{ .when = .bytes, .is = .span }, .{ .when = .reference, .is = .int }, .{ .when = .token, .is = .int } }, .nothing),
        },
    };
};

/// How an item of a list is written.
pub const ItemKind = enum(u32) {
    /// a number
    number,
    /// an oid written in two bytes
    oid,
    /// an oid written in six bytes
    wide_oid,
    /// a number under the item tag 0xfa; how it differs from LW_ITEM_KIND_NUMBER is not established
    number_fa,

    /// The values that no examined file holds.
    pub const not_observed = [_]ItemKind{ .oid, .wide_oid };
};

/// One item of a record that is a list.
pub const Item = extern struct {
    /// a number or an oid
    value: u32,
    /// how it is written
    kind: ItemKind,

    pub const meta: Meta(Item) = .{
        .table = .item,
        .layer = .stored,
    };
};

/// STORED: types
pub const stored_types: Heading = .{};

/// How a type pool is written.
pub const TypeGrammar = enum(u32) {
    /// LabVIEW 8.6 and later: one pool per file, in the VCTP section
    pool,
    /// before 8.6: each section that needs types carries its own
    @"inline",
    /// a flattened variant's own: a numeric type carries its property byte and an enumeration none;
    /// the top-level list's count and indices are packed words
    variant,
};

/// One pool of type descriptors. Type index i of the pool is row types_first + i of LW_T_TYPE.
pub const TypePool = extern struct {
    /// the section
    section: Ref(.section),
    /// its types, in pool order
    types: Run(.type),
    /// how many rows follow those: base types nested inside typedefs
    nested_count: u32,
    /// the top-level list, each entry a type index of this pool
    top_types: Run(.word),
    /// how the pool is written
    grammar: TypeGrammar,

    pub const meta: Meta(TypePool) = .{
        .table = .type_pool,
        .layer = .stored,
    };
};

/// What a type descriptor holds beyond its code. The comment of each shape says what lw_type.a, b, c,
/// words, texts, extra_words and rest hold.
pub const TypeShape = enum(u8) {
    /// nothing more
    empty,
    /// a: the property byte (pool grammar only)
    numeric,
    /// a: the property byte. texts: the items
    @"enum",
    /// a: the maximum length, LW_NONE when unbounded
    string,
    /// a: the type index of the element. words: one size per dimension
    array,
    /// words: the type index of each member
    cluster,
    /// a connector pane. words: the type index of each parameter. a: the trailer's flag half-word.
    /// b: the connector pattern word: the pattern is 4800 + (b >> 3), from 4800 to 4835, and b & 7
    /// turns it, 1 a quarter turn clockwise and 2 a half turn, as the terminals of call sites lie.
    /// A turn of 3 or 6 is observed only on function types that no connector pane names, and its
    /// meaning is not established. c: the bytes of each parameter's flag word, 4 or 2; 0 when the
    /// trailer is not read, and rest then holds it. extra: each parameter's flag word
    /// (lw_parameter_flags), then one word per byte of the counted list that ends the trailer; role
    /// not known
    function,
    /// a: the flavor, a key of LW_T_MEASURE_FLAVOR
    measure,
    /// a: the kind, a key of LW_T_REFNUM_KIND. b: 1 when a client list is present. words: the type
    /// index of each client. texts, by kind:
    /// - a class instance: the qualified name of the LabVIEW class;
    /// - a control: the parts of the item's name;
    /// - a dot_net refnum: the type name;
    /// - a tag refnum of kind visa, ivi, user_defined, user_defined_tag or
    /// user_defined_tag_flattened: the name, then, except for visa, a second name whose role is not
    /// established. extra, by kind, when what follows is read:
    /// - a control: a flag half-word and an item half-word, then, when the item half-word is not 0,
    /// the four characters that name the item;
    /// - a class instance, or a data value reference: the byte after its name or client list;
    /// - an event registration: the half-word before its count, then per event a half-word, a word
    /// and a half-word;
    /// - a dot_net refnum: the word before its counted type name;
    /// - an auto_ref refnum: its lead byte, then the words after its count byte, five per entry and
    /// two more;
    /// - a tag refnum: its counted half-words, then the version word of the LabVIEW version that
    /// saved the document, as lw_save_record.version. rest: what follows when it is not read, and
    /// what follows a tag refnum's version
    refnum,
    /// a: the type index of the target
    pointer,
    /// a: the flag word. b: the row of LW_T_TYPE that holds the base. texts: the parts of its name.
    /// A typedef row carries no label: the label shown is its base's. A pool may hold a second
    /// typedef of the same name whose base is the plain integer of an enum's width, with no labels;
    /// it is read as stored
    typedef,
    /// a: the id
    poly,
    /// a: the kind. b: the four bytes before it; role not known. extra: the word after the kind,
    /// when the body holds one: the version word of the LabVIEW version that saved the document, as
    /// lw_save_record.version. rest: what follows it
    tag,
    /// rest: the whole body, undecoded. File layout of a fixed-point type (code 0x5f), 56 bytes: a
    /// flag byte, whose bit 0x08 is not established; a byte whose bit 0x40 is set for a signed
    /// type; a u16 word length; an i32 integer word length; then its minimum, its maximum and its
    /// delta. Each of those is a u16 lead, a u16 word length, an i32 integer word length and an i64
    /// mantissa, and its value is the mantissa times 2 to the power of the integer word length less
    /// the word length. Each value has a word length of its own. The lead is 0 or 1, and 1 for a
    /// negative value; role not known. The minimum and maximum are the range of the type's word
    /// length, integer word length and sign, and the delta is its step
    other,
    /// a: the size of its value in bytes, as the walk of the data space reads it
    block,
    /// a: the type index of the type it holds. b: the word before that index, which the walk of the
    /// data space reads as the size in bytes of an aligned block's value and as the number of
    /// elements of a repeated block
    block_of,
    /// a: the type index of the type it holds
    holder,
    /// words: the type index of each type it holds
    map,
    /// a: the property byte (not in the inline grammar). words: two half-words per unit, as stored,
    /// whose roles are not established
    unit,
};

/// One type descriptor.
pub const Type = extern struct {
    /// the type code
    code: TypeCodeKey,
    /// the flag byte, without the has-label bit, which has_label holds
    flags: u8,
    /// what it holds beyond its code; follows from code
    shape: TypeShape,
    /// 1 when the type carries a label, which may be empty; the flag byte says so apart from the
    /// label's length
    has_label: Bool(u8),
    /// the label the type carries, which may be empty
    label: TextSpan,
    /// by shape
    a: u32,
    /// by shape
    b: u32,
    /// by shape
    c: u32,
    /// by shape
    words: Run(.word),
    /// by shape
    texts: Run(.text),
    /// by shape
    extra_words: Run(.word),
    /// the part of the body the reader does not read
    rest: Undecoded,

    pub const meta: Meta(Type) = .{
        .table = .type,
        .layer = .stored,
        .placed_fields = true,
        .select = &.{
            select(Type, .a, .shape, &.{ .{ .when = .numeric, .is = .int }, .{ .when = .@"enum", .is = .int }, .{ .when = .string, .is = .int }, .{ .when = .array, .is = .int }, .{ .when = .function, .is = .int }, .{ .when = .measure, .is = .{ .code = .measure_flavor } }, .{ .when = .refnum, .is = .{ .code = .refnum_kind } }, .{ .when = .pointer, .is = .int }, .{ .when = .typedef, .is = .int }, .{ .when = .poly, .is = .int }, .{ .when = .tag, .is = .int }, .{ .when = .block, .is = .int }, .{ .when = .block_of, .is = .int }, .{ .when = .holder, .is = .int }, .{ .when = .unit, .is = .int } }, .nothing),
            select(Type, .b, .shape, &.{ .{ .when = .function, .is = .int }, .{ .when = .refnum, .is = .int }, .{ .when = .typedef, .is = .{ .row = .type } }, .{ .when = .tag, .is = .int }, .{ .when = .block_of, .is = .int } }, .nothing),
            select(Type, .c, .shape, &.{.{ .when = .function, .is = .int }}, .nothing),
        },
    };
};

/// How the entries of a type map name their types.
pub const TypeMapForm = enum(u32) {
    /// by top-level position in the file's pool
    indexed,
    /// by type index in the section's own pool
    @"inline",
};

/// Which top-level types have a default value in the data space, and how it is stored.
///
/// File layout: in LW_TYPE_MAP_FORM_INDEXED, packed words (see Flattened values): the entry count,
/// first_position, then each entry's flags. In LW_TYPE_MAP_FORM_INLINE, a zero u16, a u16 count, that
/// many type descriptors in the inline grammar, then packed words: the entry count and each entry's type
/// index and flags.
pub const TypeMap = extern struct {
    /// the section
    section: Ref(.section),
    /// how its entries name their types
    form: TypeMapForm,
    /// the pool its entries index: the file's pool, or in the inline form the section's own;
    /// LW_NONE in the indexed form when the document holds no VCTP pool
    pool: Optional(Ref(.type_pool)),
    /// indexed form: the top-level position its first entry describes, counted from 1
    first_position: u32,
    /// its entries
    entries: Run(.type_map_entry),

    pub const meta: Meta(TypeMap) = .{
        .table = .type_map,
        .layer = .stored,
    };
};

/// Bits of lw_type_map_entry.flags whose role is named; the others are carried as they are.
pub const TypeMapFlags = packed struct(u32) {
    /// the entry's whole value is stored
    whole_value: bool = false,
    _1: u1 = 0,
    /// a cluster entry of which one member is stored: member 2, counted from 0, before LabVIEW
    /// 10.0, and member 1 from 10.0
    panel_operation: bool = false,
    /// no value is stored
    bit3: bool = false,
    /// a cluster entry of which members 1 to 3, counted from 0, are stored
    chart_history: bool = false,
    /// read as a cluster entry of which member 3, counted from 0, is stored
    member3_stored: bool = false,
    /// read as a cluster entry of which member 2, counted from 0, is stored
    member2_stored: bool = false,
    _7: u2 = 0,
    /// read as leaving out the first of the members a cluster entry stores
    first_member_skipped: bool = false,
    /// no value is stored
    bit10: bool = false,
    /// no value is stored. Before LabVIEW 10.0, the value of a constant that names the entry is the
    /// default value of its type
    bit11: bool = false,
    _12: u1 = 0,
    /// the entry's whole value is stored, unless the entry has LW_TYPE_MAP_FLAG_BIT3,
    /// LW_TYPE_MAP_FLAG_BIT10 or LW_TYPE_MAP_FLAG_BIT11
    has_save_data: bool = false,
    _14: u18 = 0,

    /// The bits that no examined file sets.
    pub const not_observed = [_]std.meta.FieldEnum(TypeMapFlags){ .member3_stored, .member2_stored, .first_member_skipped, .bit10 };
};

/// One entry of a type map.
pub const TypeMapEntry = extern struct {
    /// LW_TYPE_MAP_FORM_INDEXED: a top-level position, counted from 1, always the map's
    /// first_position plus the entry's place in the map. LW_TYPE_MAP_FORM_INLINE: a type index,
    /// counted from 0
    type_index: u32,
    /// how its value is stored
    flags: TypeMapFlags,

    pub const meta: Meta(TypeMapEntry) = .{
        .table = .type_map_entry,
        .layer = .stored,
    };
};

/// How a heap type list is written. The comment of each form says what lw_heap_type_list's fields hold.
pub const HeapTypeListForm = enum(u32) {
    /// a: how many types the heaps use. b: the top-level position of the first, counted from 1. An
    /// object's typeDescIndex attribute (0x13a) is a position in that run, counted from 1
    compact,
    /// a: one word; role not known
    word,
    /// pool: the section's own pool. words: one type index per heap type; an object's typeDescIndex
    /// attribute (0x13a) is a position in words, counted from 1
    @"inline",
    /// rest: the whole body
    other,
};

/// Where the types that heap objects name begin.
pub const HeapTypeList = extern struct {
    /// the section
    section: Ref(.section),
    /// how it is written
    form: HeapTypeListForm,
    /// by form
    a: u32,
    /// by form
    b: u32,
    /// the section's own pool, or LW_NONE
    pool: Optional(Ref(.type_pool)),
    /// by form
    words: Run(.word),
    /// the part of the body the reader does not read
    rest: Undecoded,

    pub const meta: Meta(HeapTypeList) = .{
        .table = .heap_type_list,
        .layer = .stored,
        .placed_fields = true,
    };
};

/// The default values of a data space.
pub const DataSpace = extern struct {
    /// the section
    section: Ref(.section),
    /// its default values
    slots: Run(.data_slot),
    /// what follows the last value the reader could measure
    rest: Undecoded,

    pub const meta: Meta(DataSpace) = .{
        .table = .data_space,
        .layer = .stored,
        .placed_fields = true,
    };
};

/// One default value of a type-map entry, flattened by the entry's type. What an entry stores, by its
/// flags, first match:
///   1. LW_TYPE_MAP_FLAG_BIT3, LW_TYPE_MAP_FLAG_BIT10 or LW_TYPE_MAP_FLAG_BIT11: nothing, and it has no slot;
///   2. LW_TYPE_MAP_FLAG_HAS_SAVE_DATA or LW_TYPE_MAP_FLAG_WHOLE_VALUE: its whole value;
///   3. for a cluster entry, some of its members, end to end: with LW_TYPE_MAP_FLAG_PANEL_OPERATION
///      member 2 (counted from 0) in a file saved before LabVIEW 10.0 and member 1 from 10.0; with
///      LW_TYPE_MAP_FLAG_CHART_HISTORY members 1 to 3.
/// Before LabVIEW 10.0, every control and every diagram constant names its entry by its tdOffset
/// attribute (0x127): a place among the entries of the file's type map, counted from 0. From 10.0 none
/// does, and most entries are blocks of the compiled data space; which control or constant such an
/// entry belongs to is undecoded.
pub const DataSlot = extern struct {
    /// the entry it is the value of
    entry: Ref(.type_map_entry),
    /// the bytes between the previous value and this one
    rest: Undecoded,
    /// the flattened value; for a cluster entry that stores only some of its members, those members
    /// flattened end to end
    value: BytesSpan,

    pub const meta: Meta(DataSlot) = .{
        .table = .data_slot,
        .layer = .stored,
        .placed_fields = true,
    };
};

/// STORED: links
pub const stored_links: Heading = .{};

/// One list of the file's links. The links of a list are consecutive rows, and the lists cover LW_T_LINK
/// in order.
pub const LinkList = extern struct {
    /// the section
    section: Ref(.section),
    /// the list's version word
    version: u16,
    /// 1 when qualified_name and the words below are present in the file, between the root and the
    /// links; observed exactly in the files saved before LabVIEW 14
    has_library: Bool(u16),
    /// the four characters at the root of the list: in LIvi the file type, LVIN or in a control
    /// LVCC; else BDHP, FPHP or VIDS
    root: Fourcc,
    /// the file's own qualified name: the LabVIEW libraries that own it, outermost first, then its
    /// name, joined by ':'
    qualified_name: TextSpan,
    /// numbers; role not known
    words: Run(.word),
    /// its links
    links: Run(.link),
    /// what follows the last link the reader could read. Links carry no length of their own, so a
    /// link whose kind the grammar does not know ends the walk
    rest: Undecoded,

    pub const meta: Meta(LinkList) = .{
        .table = .link_list,
        .layer = .stored,
        .role_unknown = &.{.words},
        .placed_fields = true,
    };
};

/// One thing the file depends on: a VI it calls, a shared library, a LabVIEW class and the like. The
/// links of a list are consecutive rows.
pub const Link = extern struct {
    /// the link's kind, such as IUVI for a VI the file calls
    kind: Fourcc,
    /// its whole body, in file order
    parts: Run(.link_part),

    pub const meta: Meta(Link) = .{
        .table = .link,
        .layer = .stored,
    };
};

/// How a link part is written. The comment of each kind says what lw_link_part.value, extent and bytes
/// hold.
pub const LinkPartKind = enum(u16) {
    /// a qualified name. value: its first row of LW_T_TEXT. extent: its count
    name,
    /// a path. value: the path's four-character form. bytes: its body
    path,
    /// bytes: a text
    text,
    /// value: a number. extent: the bytes it took
    number,
    /// value: its first row of LW_T_WORD. extent: its count
    words,
    /// undecoded: bytes the grammar steps over; for slot LW_LINK_SLOT_API_CACHE_DATA, the bytes
    /// after a big-endian u32 that counts them
    skip,
};

/// Which piece of its kind's grammar a link part is.
pub const LinkSlot = enum(u16) {
    /// the target's qualified name: the LabVIEW libraries that own it, outermost first, then its
    /// name
    basic_name,
    /// the path of the target file: a link's first path
    basic_path,
    /// the four bytes after a path of no bytes; role not known
    path_empty_tail,
    /// the bytes after the basic path, in files of LabVIEW 8.5 and later; role not known
    basic_tail,
    /// a number of two bytes, or of four when its top bit is set; role not known
    two_word,
    /// from LabVIEW 14, a byte; unless it is 0xff, no LW_LINK_SLOT_VI_REFERENCE follows
    vi_reference_flag,
    /// twelve bytes of a typed link; role not known
    vi_reference,
    /// four bytes that end a typed link, from LabVIEW 12; role not known
    typed_tail,
    /// words: oids of objects of the linking file that use the target
    offsets,
    /// words of files before LabVIEW 8.6, read as LW_LINK_SLOT_OFFSETS
    legacy_offsets,
    /// the path of the file of the LabVIEW library that owns the target; empty when none is
    /// recorded
    heap_path,
    /// a name an IUVI link holds after its paths; role not known
    sub_vi_name,
    /// a byte; of a VIVI link, not 0 when a GUID follows
    flag,
    /// bytes of a fixed length; role not known
    fixed_skip,
    /// a qualified name of a list of names and paths
    name,
    /// the path that follows an LW_LINK_SLOT_NAME
    path,
    /// a boolean of one or two bytes; role not known
    boolean,
    /// a text with a four-byte length, whose role depends on the link's kind
    string,
    /// the number of entries of the list that follows
    count,
    /// the head of an API cache; role not known
    api_cache_head,
    /// numbers of an API cache; role not known
    api_cache,
    /// LW_LINK_SLOT_OFFSETS of a link of kind DyOM, PNOM or one whose kind ends in PI
    heap_api_offsets,
    /// four bytes before the offsets of a link to a file; role not known
    file_tail,
    /// the path of a .NET assembly, from LabVIEW 10
    assembly_path,
    /// one of the four names of a .NET assembly, before LabVIEW 8.5
    assembly_name,
    /// the name of the function a shared-library link calls
    function_name,
    /// a type descriptor, stepped over undecoded
    type_descriptor,
    /// a top-level type index after the type descriptors; role not known
    top_index,
    /// the owners of a member, outermost first
    member_owners,
    /// the length byte of a member's name record
    member_length,
    /// the tag byte of a member's name record; role not known
    member_tag,
    /// the member's name
    member_name,
    /// the GUID of a VIVI link, as 36 characters
    guid,
    /// the counted bytes of an API cache, held as LW_LINK_PART_KIND_SKIP; role not known
    api_cache_data,

    /// The values that no examined file holds.
    pub const not_observed = [_]LinkSlot{.assembly_name};
};

/// One piece of a link's body. The pieces of a link are in file order.
pub const LinkPart = extern struct {
    /// how it is written
    kind: LinkPartKind,
    /// which piece of the kind's grammar it is
    slot: LinkSlot,
    /// by kind
    value: u32,
    /// by kind
    extent: u32,
    /// by kind: a path's body, or a text
    bytes: BytesSpan,
    /// bytes the grammar steps over
    rest: Undecoded,

    pub const meta: Meta(LinkPart) = .{
        .table = .link_part,
        .layer = .stored,
        .placed_fields = true,
        .select = &.{
            select(LinkPart, .value, .kind, &.{ .{ .when = .name, .is = .{ .rows = .text } }, .{ .when = .path, .is = .fourcc }, .{ .when = .number, .is = .int }, .{ .when = .words, .is = .{ .rows = .word } } }, .nothing),
            select(LinkPart, .bytes, .kind, &.{ .{ .when = .path, .is = .span }, .{ .when = .text, .is = .text } }, .nothing),
        },
    };
};

/// STORED: declared sections
///
/// Every row below is the head row of one section, or a child of one. Signatures, counts, lengths,
/// checksums and words that repeat another field are not stored: lw_emit writes them.
pub const stored_declared_sections: Heading = .{};

/// How a text block is written. The comment of each form says what lw_text_block's fields hold.
pub const TextForm = enum(u32) {
    /// text: one Pascal string, a length byte and the text
    pascal,
    /// text: a u32 length and the text. slack: the zero bytes after it
    counted,
    /// a PTH0 path. value: its path type. texts: its components
    path,
    /// texts: a u32 count and one Pascal string per text
    list,
    /// the conditional-compilation symbols a VI was saved against, each name paired with its value:
    /// LabVIEW's own TARGET_TYPE, TARGET_BITNESS, RUN_TIME_ENGINE and OS, or ones a project defines.
    /// A u32 count, then that many names and that many values, each a u32 length and text. texts:
    /// the names, then the values
    symbols,
    /// two counted tables of entries, each a u32 length and text; the first table's entries are
    /// each led by two words, the second's by one. value: the first table's entry count. words: the
    /// leading words in file order. texts: the entries' texts in file order
    bookmarks,
    /// texts: a u32 count and one 256-byte field per text, a Pascal string and zero fill
    slots,
    /// a u32 count and that many PTH0 paths, each the magic, a u32 length of what follows it, a u16
    /// path type and a u16-counted list of Pascal strings. words: per path, its type and its
    /// component count. texts: the components in file order
    paths,
    /// texts: each a u32 length and the text, to the end of the section
    counted_list,
    /// texts: a u16 count and one Pascal string per text
    short_list,
};

/// A section made of texts.
pub const TextBlock = extern struct {
    /// the section
    section: Ref(.section),
    /// how it is written
    form: TextForm,
    /// by form
    value: u32,
    /// by form
    text: TextSpan,
    /// by form
    texts: Run(.text),
    /// by form
    words: Run(.word),
    /// how many zero bytes follow the text
    slack: u32,
    /// what follows the structure the form describes
    rest: Undecoded,

    pub const meta: Meta(TextBlock) = .{
        .table = .text_block,
        .layer = .stored,
        .placed_fields = true,
        .select = &.{
            select(TextBlock, .value, .form, &.{ .{ .when = .path, .is = .int }, .{ .when = .bookmarks, .is = .int } }, .nothing),
        },
    };
};

/// How a number block is written. The comment of each form says what lw_number_block's fields hold.
pub const NumberForm = enum(u32) {
    /// words: big-endian u32 words from the start of the body; rest follows them
    words,
    /// a big-endian u32 count, then words: that many big-endian u32 words
    counted,
    /// words: big-endian u16 numbers that fill the body
    halves,
    /// a little-endian u16 count, then words: that many little-endian u16 numbers
    little_counted,
    /// a big-endian u32 count, then records: that many lw_number_record of two big-endian u32 words
    /// and a byte
    records,
    /// a big-endian u32 count, then records: that many lw_number_record of a lead byte
    /// (lw_number_scope) and, unless the lead closes a scope, a big-endian u32 word
    scopes,
    /// value: how many zero bytes lead the body; rest follows them
    zeros,
    /// words: the bytes that fill the body
    bytes,
    /// words: little-endian u32 words from the start of the body; rest follows them
    little_words,
};

/// A section made of numbers: tables of object ids, small fixed records, counted lists.
pub const NumberBlock = extern struct {
    /// the section
    section: Ref(.section),
    /// how it is written
    form: NumberForm,
    /// by form
    value: u32,
    /// the numbers
    words: Run(.word),
    /// by form
    records: Run(.number_record),
    /// what follows the numbers the form describes
    rest: Undecoded,

    pub const meta: Meta(NumberBlock) = .{
        .table = .number_block,
        .layer = .stored,
        .placed_fields = true,
        .select = &.{
            select(NumberBlock, .value, .form, &.{.{ .when = .zeros, .is = .int }}, .nothing),
        },
    };
};

/// The lead byte of a record of form LW_NUMBER_FORM_SCOPES. The records that open and close scopes nest
/// as brackets.
pub const NumberScope = enum(u8) {
    /// no lead: a record of form LW_NUMBER_FORM_RECORDS
    none,
    /// a word follows
    item,
    /// a word follows; opens a scope
    open,
    /// no word follows; closes the scope opened last
    close,
};

/// One record of a number block of form LW_NUMBER_FORM_RECORDS or LW_NUMBER_FORM_SCOPES.
pub const NumberRecord = extern struct {
    /// the first word. LW_NUMBER_FORM_RECORDS: never less than the previous record's.
    /// LW_NUMBER_FORM_SCOPES: the word after the lead; zero after LW_NUMBER_SCOPE_CLOSE
    word: u32,
    /// LW_NUMBER_FORM_RECORDS: the second word. LW_NUMBER_FORM_SCOPES: zero
    unknown_4: u32,
    /// LW_NUMBER_FORM_RECORDS: the byte after the two words. LW_NUMBER_FORM_SCOPES: zero
    unknown_8: u8,
    /// LW_NUMBER_FORM_SCOPES: the lead. LW_NUMBER_FORM_RECORDS: LW_NUMBER_SCOPE_NONE
    scope: NumberScope,
    /// zero
    reserved: Reserved(u16),

    pub const meta: Meta(NumberRecord) = .{
        .table = .number_record,
        .layer = .stored,
        .role_unknown = &.{ .unknown_4, .unknown_8 },
        .placed_fields = true,
    };
};

/// How a digest section is written.
pub const DigestForm = enum(u32) {
    /// the digests alone
    plain,
    /// a little-endian u32 version, then the digests
    versioned,
};

/// A section of 16-byte digests. What a digest is computed from is not established. The first digest of
/// a BDPW section is observed to be the MD5 digest of no bytes in most files.
pub const Digest = extern struct {
    /// the section
    section: Ref(.section),
    /// how it is written
    form: DigestForm,
    /// LW_DIGEST_FORM_VERSIONED: the version word
    version: u32,
    /// the first 16-byte digest
    digest: Classed,
    /// the second 16-byte digest; empty when the section holds one
    second: Classed,
    /// the third 16-byte digest; empty when the section holds fewer
    third: Classed,
    /// what follows the third digest
    rest: Undecoded,

    pub const meta: Meta(Digest) = .{
        .table = .digest,
        .layer = .stored,
        .placed_fields = true,
    };
};

/// A version record: the version of LabVIEW that saved the file, or of a part of it.
pub const Version = extern struct {
    /// the section
    section: Ref(.section),
    /// the version word: the major version as a BCD byte in bits 24 to 31, the minor in bits 20 to
    /// 23, the patch in bits 16 to 19, a stage byte in bits 8 to 15 and a build byte in bits 0 to 7
    version: u32,
    /// the region code
    region: u16,
    /// zero
    reserved: Reserved(u16),
    /// the version as text
    version_text: TextSpan,
    /// the record's second text, after the version text
    info_text: TextSpan,
    /// what follows the two texts
    rest: Undecoded,

    pub const meta: Meta(Version) = .{
        .table = .version,
        .layer = .stored,
        .placed_fields = true,
    };
};

/// Bits of lw_save_record.status_flags: settings of the VI, the broken state recorded when it was saved,
/// and the edition that saved it. A bit without a comment is named, and its meaning is not established
/// beyond the name.
pub const ViStatusFlags = packed struct(u32) {
    /// a bad signal
    bad_signal: bool = false,
    /// a bad node
    bad_node: bool = false,
    /// a bad link to a sub-VI
    bad_sub_vi_link: bool = false,
    /// a bad sub-VI
    bad_sub_vi: bool = false,
    /// not reservable
    not_reservable: bool = false,
    /// several instances of the VI may run in parallel
    reentrant: bool = false,
    /// close the front panel after the VI runs, if it was closed before the call
    close_after_call: bool = false,
    /// reentrant instances are pooled
    pooled_reentrancy: bool = false,
    /// load the front panel
    load_panel: bool = false,
    /// the block diagram is not available
    no_diagram: bool = false,
    /// show the front panel when the VI is loaded
    show_panel_on_load: bool = false,
    /// a dynamic-dispatch VI
    dynamic_dispatch: bool = false,
    /// suspend when called
    breakpoint_set: bool = false,
    /// observed set in every file whose BDPW section's first digest is not the MD5 digest of no
    /// bytes, and in others; not every file it is set in has an owning library, and its meaning is
    /// not established
    library_protected: bool = false,
    /// run the VI when it opens
    run_on_open: bool = false,
    /// show the front panel when the VI is called
    show_panel_on_call: bool = false,
    /// the compile failed
    bad_compile: bool = false,
    /// a subroutine-priority VI; priority is then LW_VI_PRIORITY_SUBROUTINE
    subroutine: bool = false,
    /// record the data space
    record_data_space: bool = false,
    /// a compiler bug
    compiler_bug: bool = false,
    /// a typedef control
    typedef: bool = false,
    /// a strict-typedef control
    strict_typedef: bool = false,
    /// a bad data display object
    bad_data_display_object: bool = false,
    /// the control was changed in the control editor
    control_edit_changed: bool = false,
    /// save parallel
    save_parallel: bool = false,
    /// the owning library has a problem that stops the VI running
    library_issues_no_run: bool = false,
    /// automatic preallocation is allowed
    allow_auto_preallocation: bool = false,
    /// saved by an evaluation copy: its pictures carry a watermark
    evaluation: bool = false,
    /// saved by a student copy: its pictures carry a watermark
    student: bool = false,
    /// has insane items
    has_insane_items: bool = false,
    /// has property type issues
    property_type_issues: bool = false,
    /// a broken polymorphic VI
    broken_polymorphic_vi: bool = false,

    /// The bits that no examined file sets.
    pub const not_observed = [_]std.meta.FieldEnum(ViStatusFlags){ .not_reservable, .no_diagram, .dynamic_dispatch, .breakpoint_set, .bad_compile, .compiler_bug, .control_edit_changed, .broken_polymorphic_vi };
};

/// Bits of lw_save_record.option_flags. A bit's meaning is not established beyond its name, except where
/// its comment says more.
pub const ViOptionFlags = packed struct(u32) {
    /// tagged and not edited
    tagged_and_not_edited: bool = false,
    /// hide the caption of an instance VI
    hide_instance_vi_caption: bool = false,
    /// hidden from the hierarchy window and the lists of unopened sub-VIs
    system_vi: bool = false,
    /// a visible VI
    visible_vi: bool = false,
    /// a debug window VI
    debug_window_vi: bool = false,
    /// template mask
    template_mask: bool = false,
    /// transactions are disabled: the VI is a template
    suppress_transaction: bool = false,
    /// a dynamic-dispatch VI that always calls its parent
    always_calls_parent: bool = false,
    /// an undo or redo changed no types
    undo_redo_changed_no_types: bool = false,
    /// the diagram is safe to inline
    inlinable_diagram: bool = false,
    /// the compiled code is saved in a separate file
    source_only: bool = false,
    /// inline into static callers when the diagram allows
    inline_if_possible: bool = false,
    /// a transaction is failing
    transaction_failing: bool = false,
    /// SSE optimization is disabled
    sse_optimization_off: bool = false,
    /// student only
    student_only: bool = false,
    /// evaluation only
    evaluation_only: bool = false,
    /// a polymorphic VI that adapts to the wired type
    allow_polymorphic_type_adapt: bool = false,
    /// inlined into static callers
    should_inline: bool = false,
    /// recalculate the front panel's data space
    recalculate_panel_data_space: bool = false,
    /// a polymorphic VI, while polymorphic VIs are observed of kind LW_VI_KIND_POLYMORPHIC
    polymorphic_vi: bool = false,
    /// a LabVIEW class may be passed to a shared library
    can_pass_class_to_dll: bool = false,
    /// an undo or redo is in progress
    undo_redo_in_progress: bool = false,
    /// draw the instance icon rather than the polymorphic VI's
    draw_instance_icon: bool = false,
    /// show the polymorphic selector when the VI is placed on a diagram
    show_polymorphic_selector: bool = false,
    /// clear charts and other indicators when called
    clear_indicators_on_call: bool = false,
    /// show a grown view by default
    default_grown_view: bool = false,
    /// do not clone
    do_not_clone: bool = false,
    /// the private data of a LabVIEW class
    private_data_for_class: bool = false,
    /// an instance VI of an Express VI
    instance_vi: bool = false,
    /// automatic error handling
    default_error_handling: bool = false,
    /// a remote front panel
    remote_panel: bool = false,
    /// do not draw the halo of an instance
    suppress_instance_halo: bool = false,

    /// The bits that no examined file sets.
    pub const not_observed = [_]std.meta.FieldEnum(ViOptionFlags){ .tagged_and_not_edited, .debug_window_vi, .undo_redo_changed_no_types, .inline_if_possible, .transaction_failing, .sse_optimization_off, .student_only, .evaluation_only, .recalculate_panel_data_space, .polymorphic_vi, .can_pass_class_to_dll, .undo_redo_in_progress, .do_not_clone, .private_data_for_class };
};

/// Bits of lw_save_record.window_flags whose name is known.
pub const ViWindowFlags = packed struct(u16) {
    _0: u1 = 0,
    /// floating, or hidden when the LabVIEW software is not the active application;
    /// LW_VI_WINDOW_FLAG_BIT9 repeats it
    floating: bool = false,
    _2: u1 = 0,
    /// the user may close the window
    can_close: bool = false,
    /// the user may resize the window
    can_resize: bool = false,
    /// the user may minimize the window
    can_minimize: bool = false,
    /// the window runs transparently
    transparent: bool = false,
    _7: u2 = 0,
    /// observed set exactly when LW_VI_WINDOW_FLAG_FLOATING is
    bit9: bool = false,
    _10: u6 = 0,
};

/// Bits of lw_save_record.hidden_button_flags, the toolbar buttons hidden while the VI runs, whose name is
/// known.
pub const ViHiddenButtonFlags = packed struct(u16) {
    /// the Run button
    run: bool = false,
    _1: u4 = 0,
    /// the Run Continuously button
    run_continuously: bool = false,
    _6: u1 = 0,
    /// the Abort button
    abort: bool = false,
    _8: u8 = 0,
};

/// Bits of lw_save_record.panel_flags whose name is known.
pub const ViPanelFlags = packed struct(u16) {
    /// show the vertical scroll bar
    vertical_scroll_bar: bool = false,
    /// show the horizontal scroll bar
    horizontal_scroll_bar: bool = false,
    /// show the title bar
    title_bar: bool = false,
    /// show the toolbar while the VI runs
    toolbar: bool = false,
    /// show the menu bar while the VI runs
    menu_bar: bool = false,
    /// center the window when the VI runs
    auto_center: bool = false,
    /// maximize the window when the VI runs
    size_to_screen: bool = false,
    /// no default run-time shortcut menus on front-panel objects
    no_runtime_popup: bool = false,
    /// highlight the Boolean control whose shortcut key is Enter
    mark_return_button: bool = false,
    _9: u1 = 0,
    /// keep the window's proportions across monitor resolutions
    scale_proportionally: bool = false,
    _11: u5 = 0,
};

/// Bits of lw_save_record.state_flags whose name is known.
pub const ViStateFlags = packed struct(u32) {
    _0: u9 = 0,
    /// breakpoints, probes, highlighting and single-stepping are allowed
    debug_capable: bool = false,
    _10: u5 = 0,
    /// print the front panel every time the VI completes
    print_after_execution: bool = false,
    _16: u16 = 0,

    /// The bits that no examined file sets.
    pub const not_observed = [_]std.meta.FieldEnum(ViStateFlags){.print_after_execution};
};

/// The values of lw_save_record.priority that have a name; the file may hold others.
pub const ViPriority = enum(u16) {
    /// background priority
    background = 0,
    /// normal priority
    normal = 1,
    /// above normal priority
    above_normal = 2,
    /// high priority
    high = 3,
    /// time-critical priority
    time_critical = 4,
    /// subroutine priority, set together with LW_VI_STATUS_FLAG_SUBROUTINE
    subroutine = 5,
    _,

    /// The values that no examined file holds.
    pub const not_observed = [_]ViPriority{ .background, .high };
};

/// The values of lw_save_record.kind that have a name; the file may hold others.
pub const ViKind = enum(u16) {
    /// a dialog-box VI
    dialog = 0,
    /// a custom-probe VI
    probe = 1,
    /// a VI with a front panel and a block diagram
    standard = 2,
    /// a clipboard VI
    clipboard = 3,
    /// the VI behind a global variable
    global = 4,
    /// a hierarchy VI
    hierarchy = 5,
    /// a custom control or indicator
    control = 6,
    /// a configuration VI
    config = 7,
    /// a proxy-caller VI
    proxy_caller = 8,
    /// a proxy-callee VI
    proxy_callee = 9,
    /// a simulation subsystem
    subsystem = 10,
    /// a polymorphic VI. Its instances are the files of its VIVI links; its CPST section holds one
    /// menu text per instance, not the instances' names: the entry in the node's Select Type menu,
    /// where ':' nests submenus. Its CPSP section holds, per instance, the text drawn in the
    /// polymorphic VI selector
    polymorphic = 11,
    /// an XControl facade
    facade = 12,
    /// an XControl method
    method = 13,
    _,

    /// The values that no examined file holds.
    pub const not_observed = [_]ViKind{ .dialog, .probe, .clipboard, .hierarchy, .config, .proxy_caller, .proxy_callee, .subsystem };
};

/// The values of lw_save_record.execution_system that have a name; the file may hold others.
pub const ViExecutionSystem = enum(i32) {
    /// the caller's execution system
    same_as_caller = -1,
    /// the user interface
    user_interface = 0,
    /// standard
    standard = 1,
    /// instrument I/O
    instrument_io = 2,
    /// data acquisition
    data_acquisition = 3,
    /// other 1
    other1 = 4,
    /// other 2
    other2 = 5,
    _,

    /// The values that no examined file holds.
    pub const not_observed = [_]ViExecutionSystem{ .data_acquisition, .other1 };
};

/// The values of lw_save_record.control_style that have a name; the file may hold others.
pub const ViControlStyle = enum(u16) {
    /// modern
    modern = 0,
    /// classic
    classic = 1,
    /// system
    system = 2,
    /// silver
    silver = 3,
    /// NXG
    nxg = 4,
    _,
};

/// What follows the digest at offset 96 of a save record.
pub const SaveTailForm = enum(u32) {
    /// nothing follows digest_96
    none,
    /// unknown_112 and unknown_116
    words,
    /// those words, then unknown_120
    guid,
    /// those, then unknown_136 as one byte
    guid_byte,
    /// those words and unknown_120, then unknown_136 and unknown_140
    guid_words,
    /// those, then digest_144
    digest,
    /// rest: what follows digest_96 takes none of these forms
    other,

    /// The values that no examined file holds.
    pub const not_observed = [_]SaveTailForm{.other};
};

/// The save record: a version word, the VI's kind, its settings and its status bits.
pub const SaveRecord = extern struct {
    /// the section
    section: Ref(.section),
    /// a version word, laid out as lw_version.version, whose patch digit is 0. It is not the full
    /// version that saved the file, which the row lw_summary.version_row names holds
    version: u32,
    /// settings and status bits
    status_flags: ViStatusFlags,
    /// option bits
    option_flags: ViOptionFlags,
    /// further option bits
    flags_12: u32,
    /// state bits, some with a role not known
    state_flags: ViStateFlags,
    /// a word
    unknown_28: u32,
    /// the execution system
    execution_system: ViExecutionSystem,
    /// the front panel's grid size in pixels
    panel_grid: u32,
    /// the block diagram's grid size in pixels
    diagram_grid: u32,
    /// a half-word
    unknown_16: u16,
    /// window bits, some with a role not known
    window_flags: ViWindowFlags,
    /// the toolbar buttons hidden, and bits with a role not known
    hidden_button_flags: ViHiddenButtonFlags,
    /// front-panel bits, some with a role not known
    panel_flags: ViPanelFlags,
    /// the execution priority
    priority: ViPriority,
    /// the kind of VI
    kind: ViKind,
    /// the region code of the LabVIEW version that saved the file, as the version section of id 4
    /// gives it
    region: u16,
    /// the style of new controls
    control_style: ViControlStyle,
    /// a word, observed to be zero or four printable characters
    unknown_40: u32,
    /// the same word again
    unknown_44: u32,
    /// a word
    unknown_48: u32,
    /// 16 bytes: a version-4 GUID, in Microsoft's byte order or in big-endian order, or 16 zero
    /// bytes, in every file but a few
    unknown_52: BytesSpan,
    /// 16 bytes of the same form as unknown_52
    unknown_80: BytesSpan,
    /// the 16-byte digest at offset 96; empty when the record ends there. It is observed to be the
    /// MD5 digest of no bytes, also in files whose BDPW digest is not, so it is not the block-diagram
    /// password
    digest_96: Classed,
    /// which of the fields below follow digest_96
    tail_form: SaveTailForm,
    /// the word at offset 112
    unknown_112: u32,
    /// the word at offset 116
    unknown_116: u32,
    /// LW_SAVE_TAIL_FORM_GUID_BYTE: the byte at offset 136. LW_SAVE_TAIL_FORM_GUID_WORDS and
    /// LW_SAVE_TAIL_FORM_DIGEST: the word there
    unknown_136: u32,
    /// the word at offset 140
    unknown_140: u32,
    /// the 16 bytes at offset 120, of the same form as unknown_52
    unknown_120: BytesSpan,
    /// LW_SAVE_TAIL_FORM_DIGEST: the 16 bytes at offset 144, a digest. Some records are observed to
    /// hold the MD5 digest of no bytes, and others 16 zero bytes
    digest_144: Classed,
    /// LW_SAVE_TAIL_FORM_OTHER: what follows digest_96
    rest: Undecoded,

    pub const meta: Meta(SaveRecord) = .{
        .table = .save_record,
        .layer = .stored,
        .role_unknown = &.{ .unknown_28, .unknown_16, .unknown_40, .unknown_44, .unknown_48, .unknown_52, .unknown_80, .unknown_112, .unknown_116, .unknown_136, .unknown_140, .unknown_120 },
        .placed_fields = true,
    };
};

/// The revision history record.
pub const History = extern struct {
    /// the section
    section: Ref(.section),
    /// the record's format
    format_version: u32,
    /// history bits
    flags: u32,
    /// the revision number the History window shows
    revision: u32,
    /// a word
    zero_12: u32,
    /// a word
    zero_28: u32,
    /// a word
    zero_32: u32,
    /// the top of a rectangle
    unknown_rect_top: i16,
    /// the left of that rectangle
    unknown_rect_left: i16,
    /// the bottom of that rectangle
    unknown_rect_bottom: i16,
    /// the right of that rectangle
    unknown_rect_right: i16,
    /// a word
    unknown_16: u32,
    /// a word
    unknown_36: u32,

    pub const meta: Meta(History) = .{
        .table = .history,
        .layer = .stored,
        .role_unknown = &.{ .zero_12, .zero_28, .zero_32, .unknown_rect_top, .unknown_rect_left, .unknown_rect_bottom, .unknown_rect_right, .unknown_16, .unknown_36 },
        .placed_fields = true,
    };
};

/// The font table that the heaps' text runs name fonts from.
pub const FontTable = extern struct {
    /// the section
    section: Ref(.section),
    /// the table's format
    version: u16,
    /// the platform that saved it; LW_TEXT_ENCODING_BASIS_PLATFORM reads it
    platform: u16,
    /// how many of the leading fonts are predefined
    predefined_slots: u16,
    /// zero
    reserved: Reserved(u16),
    /// its fonts
    fonts: Run(.font),
    /// what follows the names
    rest: Undecoded,

    pub const meta: Meta(FontTable) = .{
        .table = .font_table,
        .layer = .stored,
        .placed_fields = true,
    };
};

/// One font of a font table.
///
/// File layout: the names follow the records as Pascal strings, packed in the order of the fonts that
/// have one.
pub const Font = extern struct {
    /// where its name lies, from the start of the body; 0 when it has none
    name_offset: u32,
    /// the point size; 0x8000 when unset
    size: u16,
    /// bits
    unknown_6: u8,
    /// style bits
    style: u8,
    /// the weight; 0x8000 when unset
    weight: u16,
    /// the pixel size it renders at
    resolved_size: u16,
    /// a metric
    unknown_12: u16,
    /// a metric
    unknown_14: u16,
    /// the font's name; empty when it has none
    name: TextSpan,

    pub const meta: Meta(Font) = .{
        .table = .font,
        .layer = .stored,
        .role_unknown = &.{ .unknown_6, .unknown_12, .unknown_14 },
        .placed_fields = true,
    };
};

/// How a type reference names its type.
pub const TypeRefForm = enum(u32) {
    /// index: a big-endian u16 top-level position, counted from 1, in the document's one VCTP pool
    index,
    /// pool: the section's own type pool, whose one top-level type is the type
    pool,
    /// a big-endian u16 equal to the body's length, then rest
    prefixed,
};

/// A section that names one type: the connector pane's (CONP, CPC2, CPD2) or the front panel's datalog
/// type (FPTD). The type the CONP section names is lw_summary.connector. CPC2 names a second connector type,
/// whose role beside CONP's is not established; in a polymorphic VI it is a function type where CONP
/// names the polymorphic VI type. A CPD2 section is observed to repeat the index of the CPC2 section
/// beside it.
///
/// FPTD names the type a datalog of the VI's panel would use, observed to be a datalog refnum whose record is a
/// two-member cluster, the second member being the cluster of the front panel's data items. The first
/// member's role is not known.
pub const TypeRef = extern struct {
    /// the section
    section: Ref(.section),
    /// how it names the type
    form: TypeRefForm,
    /// LW_TYPE_REF_FORM_INDEX: the top-level position, counted from 1, in the document's one VCTP
    /// pool
    index: u32,
    /// LW_TYPE_REF_FORM_POOL: the section's own pool; otherwise LW_NONE
    pool: Optional(Ref(.type_pool)),
    /// LW_TYPE_REF_FORM_PREFIXED: the bytes after the length
    rest: Undecoded,

    pub const meta: Meta(TypeRef) = .{
        .table = .type_ref,
        .layer = .stored,
        .placed_fields = true,
    };
};

/// A 32 by 32 icon of palette indices, rows top to bottom.
pub const Icon = extern struct {
    /// the section
    section: Ref(.section),
    /// bits per pixel: 8, 4 or 1
    depth: u32,
    /// the pixels: 32 * 32 * depth / 8 bytes. At 1 bit the pixels are packed most significant bit
    /// first, 1 black and 0 white. At 8 bits each byte is an index into the classic Macintosh
    /// 256-color system palette. At 4 bits each nibble is an index into a palette that is not
    /// established
    pixels: BytesSpan,

    pub const meta: Meta(Icon) = .{
        .table = .icon,
        .layer = .stored,
        .placed_fields = true,
    };
};

/// How a data-space image is written.
pub const ImageForm = enum(u32) {
    /// the geometry alone
    header,
    /// the head and six more bytes, then a PNG image
    png,
    /// the head and eight more bytes, then a PNG image
    padded_png,
    /// the head and six more bytes, then pixels
    raster,

    /// The values that no examined file holds.
    pub const not_observed = [_]ImageForm{.header};
};

/// A data-space image. The head repeats the geometry and holds zero words; lw_emit writes those.
pub const Image = extern struct {
    /// the section
    section: Ref(.section),
    /// how it is written
    form: ImageForm,
    /// the width the head records
    width: u16,
    /// the height the head records
    height: u16,
    /// bits per pixel
    depth: u16,
    /// not LW_IMAGE_FORM_HEADER: the half-word at offset 16
    unknown_16: u16,
    /// the raster's size in bytes; a negative value before a PNG image
    pixel_bytes: i32,
    /// the PNG forms: the PNG image; otherwise LW_NONE
    picture: Optional(Ref(.picture)),
    /// not LW_IMAGE_FORM_HEADER: the word at offset 12, the number of bytes after it
    length_12: u32,
    /// not LW_IMAGE_FORM_HEADER: the word at offset 18, the number of bytes after it
    length_18: u32,
    /// not LW_IMAGE_FORM_HEADER: the word at offset 40
    unknown_40: u32,
    /// not LW_IMAGE_FORM_HEADER: the half-word at offset 44
    unknown_44: u16,
    /// LW_IMAGE_FORM_PADDED_PNG: the half-word at offset 46
    unknown_46: u16,
    /// LW_IMAGE_FORM_HEADER: the 6 bytes after the geometry
    head: Undecoded,
    /// LW_IMAGE_FORM_RASTER: width * height * depth / 8 bytes of pixels, whose channel order and
    /// row padding are not established
    pixels: Classed,
    /// what follows the PNG image or the pixels
    rest: Undecoded,

    pub const meta: Meta(Image) = .{
        .table = .image,
        .layer = .stored,
        .role_unknown = &.{ .unknown_16, .unknown_40, .unknown_44, .unknown_46 },
        .placed_fields = true,
    };
};

/// Which picture format a picture is.
pub const PictureForm = enum(u32) {
    /// a PNG image
    png,
    /// an MNG animation
    mng,
};

/// A PNG or MNG stream. Its signature, chunk lengths and checksums are not stored.
pub const Picture = extern struct {
    /// the section
    section: Ref(.section),
    /// which format it is
    form: PictureForm,
    /// the width of the image, or of an MNG frame
    width: u32,
    /// the height of the image, or of an MNG frame
    height: u32,
    /// MNG: ticks per second
    ticks_per_second: u32,
    /// MNG: the layer count its header states
    layer_count: u32,
    /// MNG: the frame count its header states
    frame_count: u32,
    /// MNG: the play time
    play_time: u32,
    /// MNG: the simplicity profile
    simplicity_profile: u32,
    /// PNG: the bit depth
    bit_depth: u16,
    /// PNG: the color type
    color_type: u16,
    /// PNG: the compression method
    compression: u16,
    /// PNG: the filter method
    filter: u16,
    /// PNG: the interlace method
    interlace: u16,
    /// zero
    reserved: Reserved(u16),
    /// its chunks, the end chunk last
    chunks: Run(.picture_chunk),
    /// what follows the end chunk
    rest: Undecoded,

    pub const meta: Meta(Picture) = .{
        .table = .picture,
        .layer = .stored,
        .placed_fields = true,
    };
};

/// One chunk of a picture after its header.
pub const PictureChunk = extern struct {
    /// the chunk type
    type: Fourcc,
    /// the chunk's data; the file holds its checksum
    data: BytesSpan,

    pub const meta: Meta(PictureChunk) = .{
        .table = .picture_chunk,
        .layer = .stored,
        .placed_fields = true,
    };
};

/// How a code section is written.
pub const CodeForm = enum(u32) {
    /// only the header is read: rest holds what follows it
    image,
    /// regions, a fixup table and a trailer, laid out as lw_code says
    regions,
    /// one region, a list of entries, a list of pages and a trailer, laid out as lw_code says
    lists,
};

/// Compiled code for one architecture. The regions are classed as machine code and data for the
/// architecture; the reader frames every count, offset and word around them, and does not interpret
/// them. Integers in the file are little-endian, except `architecture`, and so are those of the imports
/// and fixups. Offsets are from the start of the section.
///
/// File layout: the header is five words, unknown_0, architecture, table_at, unknown_12 and unknown_16,
/// and the characters "code". LW_CODE_FORM_REGIONS and LW_CODE_FORM_LISTS are read for the
/// architectures i386 and m386, whose address words are 4 bytes, and wx64, mx64 and AM64, whose address
/// words are 8. After the header:
/// In LW_CODE_FORM_REGIONS:
///   1. unknown_24, unknown_28, an address word of zero, and the offset of the trailer as an address word;
///   2. `fill` zero bytes, then the regions back to back, up to table_at;
///   3. the fixup table: the word 0xBADEEBAD, the number of imports, the number of regions, two zero words
///      and each region's offset; each import as its two half-words, a count and that many fixups; then
///      each region's offset again, a count and that many fixups;
///   4. the trailer: the characters "CODE", trailer_unknown_4, two address words of zero, the trailer's
///      offset again, a count of texts, and each text as a word of its length and its bytes, padded with
///      zero bytes to a multiple of four.
/// In LW_CODE_FORM_LISTS:
///   1. unknown_24 and unknown_28 when unknown_12 has bit 0x100, an address word of zero, and the offset of
///      the trailer as an address word;
///   2. one region, up to table_at;
///   3. entries, then an address word of zero;
///   4. pages, then `fill` zero bytes up to the trailer;
///   5. the trailer: the characters "CODE", trailer_unknown_4, trailer_fill zero bytes, the trailer's offset
///      again as an address word, and, when `counted` is 1, a count of texts and the texts as in
///      LW_CODE_FORM_REGIONS.
pub const Code = extern struct {
    /// the section
    section: Ref(.section),
    /// how it is written
    form: CodeForm,
    /// the target architecture
    architecture: Fourcc,
    /// the word at offset 0; in LW_CODE_FORM_REGIONS, an offset that lies in a region
    unknown_0: u32,
    /// the word at offset 8: where the regions end, and where the fixup table begins in
    /// LW_CODE_FORM_REGIONS and the entries in LW_CODE_FORM_LISTS
    table_at: u32,
    /// the word at offset 12
    unknown_12: u32,
    /// the word at offset 16
    unknown_16: u32,
    /// LW_CODE_FORM_REGIONS, and LW_CODE_FORM_LISTS when unknown_12 has bit 0x100: the word at
    /// offset 24
    unknown_24: u32,
    /// LW_CODE_FORM_REGIONS, and LW_CODE_FORM_LISTS when unknown_12 has bit 0x100: the word at
    /// offset 28
    unknown_28: u32,
    /// LW_CODE_FORM_REGIONS: how many zero bytes lie between the header and the first region.
    /// LW_CODE_FORM_LISTS: how many lie between the pages and the trailer
    fill: u32,
    /// LW_CODE_FORM_REGIONS and LW_CODE_FORM_LISTS: the word after "CODE"
    trailer_unknown_4: u32,
    /// LW_CODE_FORM_LISTS: how many zero bytes lie between trailer_unknown_4 and the trailer's
    /// offset, a multiple of four
    trailer_fill: u32,
    /// LW_CODE_FORM_LISTS: 1 when the trailer ends with a count of texts, 0 when it ends with the
    /// trailer's offset
    counted: u32,
    /// its regions, in file order
    regions: Run(.code_region),
    /// the imports of its fixup table, in file order
    imports: Run(.code_import),
    /// the trailer's texts, printable ASCII; role not known
    texts: Run(.text),
    /// LW_CODE_FORM_LISTS: the list at table_at, eight bytes an entry: an offset word into the
    /// region and two half-words (role not known). The entry whose offset word is 1 closes the list
    /// and is its last
    entries: BytesSpan,
    /// LW_CODE_FORM_LISTS: a half-word count of 64 KiB pages, then for each page a half-word count
    /// and that many half-word offsets in it; each offset is the place of an address word in the
    /// region whose value is an offset into the region
    pages: BytesSpan,
    /// LW_CODE_FORM_IMAGE: what follows the header
    rest: Undecoded,

    pub const meta: Meta(Code) = .{
        .table = .code,
        .layer = .stored,
        .role_unknown = &.{ .unknown_0, .unknown_12, .unknown_16, .unknown_24, .unknown_28, .trailer_unknown_4, .texts, .entries },
        .placed_fields = true,
    };
};

/// One region of a code section: one of the regions of form LW_CODE_FORM_REGIONS, or the one region of
/// form LW_CODE_FORM_LISTS, which lists no fixups.
pub const CodeRegion = extern struct {
    /// where it begins in the section
    offset: u32,
    /// machine code and data for the section's architecture
    bytes: Classed,
    /// the fixups the table lists after this region's offset. Each one's unknown_8 word, added to
    /// that offset, does not pass the fixup table
    fixups: Run(.code_fixup),

    pub const meta: Meta(CodeRegion) = .{
        .table = .code_region,
        .layer = .stored,
        .placed_fields = true,
    };
};

/// One import of a code section's fixup table: two framed half-words and the fixups listed after
/// them.
pub const CodeImport = extern struct {
    /// the first half-word
    unknown_0: u16,
    /// the second half-word
    unknown_2: u16,
    /// its fixups
    fixups: Run(.code_fixup),

    pub const meta: Meta(CodeImport) = .{
        .table = .code_import,
        .layer = .stored,
        .role_unknown = &.{ .unknown_0, .unknown_2 },
        .placed_fields = true,
    };
};

/// One fixup of an import or a region of a code section: a place in a region, and the words the table
/// gives it.
pub const CodeFixup = extern struct {
    /// the first half-word. In i386 sections, a fixup whose unknown_0 is 2 lies right after a byte
    /// 0xE8, the x86 call opcode
    unknown_0: u16,
    /// the region the place lies in: its place among the section's regions, counted from 0
    region: u16,
    /// where the place lies, from the start of that region
    offset: u32,
    /// the third word; lw_code_region.fixups bounds it
    unknown_8: u32,

    pub const meta: Meta(CodeFixup) = .{
        .table = .code_fixup,
        .layer = .stored,
        .role_unknown = &.{ .unknown_0, .unknown_8 },
        .placed_fields = true,
    };
};

/// Which kind of tag store a tag store is.
pub const TagStoreForm = enum(u32) {
    /// entries: the VI's tags
    vi,
    /// the BDTS and FPTS sections. objects: an oid and a tag count per object. entries: their tags
    /// in turn
    diagram,
};

/// How a tag's value is framed. VI tag stores are observed to frame values bare in files saved by
/// LabVIEW 8 through 14, with a length from LabVIEW 15, and with a length that counts itself in LabVIEW 7.
pub const TagValueFraming = enum(u32) {
    /// the flattened variant alone
    bare,
    /// a big-endian u32 length, then the flattened variant
    length,
    /// a big-endian u32 length that counts its own four bytes, then the value
    self_length,
};

/// A store of name and value tags. A tag is a name and variant pair that VI Server's Set Tag method
/// attaches to an object and Get Tag reads back. A tag set with Is Persistent? true is saved with the
/// VI: in VITS when it belongs to the VI, in BDTS or FPTS when it belongs to an object of the block
/// diagram or the front panel. Names are free strings chosen by whoever sets them, so no closed set
/// exists.
pub const TagStore = extern struct {
    /// the section
    section: Ref(.section),
    /// which kind of store it is
    form: TagStoreForm,
    /// how its values are framed
    value_framing: TagValueFraming,
    /// LW_TAG_STORE_FORM_DIAGRAM: an oid and a tag count per object, two words each
    objects: Run(.word),
    /// its tags
    entries: Run(.tag_entry),
    /// what follows the last entry
    rest: Undecoded,

    pub const meta: Meta(TagStore) = .{
        .table = .tag_store,
        .layer = .stored,
        .placed_fields = true,
    };
};

/// One name and value tag: a name and a flattened variant.
pub const TagEntry = extern struct {
    /// the tag's name
    name: TextSpan,
    /// the value, when the reader frames it; otherwise LW_NONE
    variant: Optional(Ref(.variant)),
    /// the value, framed as its store says, when the reader does not frame it
    value: Undecoded,

    pub const meta: Meta(TagEntry) = .{
        .table = .tag_entry,
        .layer = .stored,
        .placed_fields = true,
    };
};

/// A flattened variant: the version word of the LabVIEW version that flattened it, its own types, the
/// value of its top-level type flattened by that type, and its attributes, each a u32-counted name and a
/// variant.
pub const Variant = extern struct {
    /// the section
    section: Ref(.section),
    /// the version word, laid out as lw_version.version
    version: u32,
    /// its types and top-level list: a pool of grammar LW_TYPE_GRAMMAR_VARIANT
    pool: Ref(.type_pool),
    /// an attribute's name; empty for a variant that is not an attribute
    name: TextSpan,
    /// the value of the one top-level type, flattened by it; empty when the list is empty
    data: BytesSpan,
    /// when the top-level type's code is 0x30, a string, and one of its bytes is below 0x20 other
    /// than tab, line feed and carriage return: the string's bytes after its length word, which
    /// `data` then holds alone, unless an icon edit frames them; empty otherwise
    classed: Classed,
    /// the icon edit that frames the string's bytes after its length word, for a value of the tag
    /// NI_IconEditor that the reader frames; otherwise LW_NONE
    icon_edit: Optional(Ref(.icon_edit)),
    /// its attributes, none of which has attributes of its own
    attributes: Run(.variant),

    pub const meta: Meta(Variant) = .{
        .table = .variant,
        .layer = .stored,
        .placed_fields = true,
    };
};

/// The icon editor's document, as a VI keeps it in its tag NI_IconEditor: the bytes of a string variant
/// after its length word, in the one form the reader frames.
///
/// File layout: the version text, a carriage return and a zero byte, then a flattened object of one
/// class level:
///   1. the u32 1, the count of levels;
///   2. the qualified name of its class: a byte that counts the bytes after it to the end of the name,
///      each part as a Pascal string, and a zero byte; then zero bytes up to a multiple of four from the
///      count;
///   3. the class version as four u16;
///   4. the u32 length of the object's data;
///   5. that data: data_unknown_0 and data_unknown_2 as u16; a path (the characters "PTH0", the u32 length
///      of what follows, the u16 path type, a u16 count and the components as Pascal strings); the
///      composite picture, u32-counted; a u32 count of layers and the layers, each a flattened object of
///      the same shape whose data lw_icon_layer describes; four u32-counted texts; four u32 words; the
///      font name, u32-counted; five bytes.
pub const IconEdit = extern struct {
    /// the version, in ASCII, before the carriage return
    version: TextSpan,
    /// the parts of the qualified name of its class
    class_name_parts: Run(.text),
    /// the major part of the class version
    class_major: u16,
    /// the minor part of the class version
    class_minor: u16,
    /// the fix part of the class version
    class_fix: u16,
    /// the build part of the class version
    class_build: u16,
    /// the first half-word of the object's data
    data_unknown_0: u16,
    /// the second half-word of the object's data
    data_unknown_2: u16,
    /// the path's type half-word
    path_type: u32,
    /// the path's components
    path_components: Run(.text),
    /// the picture after the path, as picture drawing instructions
    composite: Classed,
    /// its layers, in file order
    layers: Run(.icon_layer),
    /// the four texts after the layers; role not known
    texts: Run(.text),
    /// the four words after the texts; role not known
    words: Run(.word),
    /// the font name
    font: TextSpan,
    /// the five bytes after the font name, one per row; role not known
    end_bytes: Run(.word),

    pub const meta: Meta(IconEdit) = .{
        .table = .icon_edit,
        .layer = .stored,
        .role_unknown = &.{ .data_unknown_0, .data_unknown_2, .texts, .words, .end_bytes },
    };
};

/// How an icon layer's picture is read.
pub const IconPictureForm = enum(u32) {
    /// picture: the whole picture, not read
    other,
    /// one drawing instruction of opcode 0x1d: the pixel head and the pixels
    pixmap,
    /// one drawing instruction of opcode 0x28: the pixel head, the pixels and a mask
    masked,
};

/// One layer of an icon edit.
///
/// File layout: the layer's data is unknown_0 and unknown_4 as i32, its picture, u32-counted, its name,
/// u32-counted, then end_unknown_0, end_unknown_1 and end_unknown_2 as u16. A picture of form
/// LW_ICON_PICTURE_FORM_PIXMAP or LW_ICON_PICTURE_FORM_MASKED is one drawing instruction: the u16 opcode,
/// the u32 length of what follows, the u32 length of the pixels, rect_top, rect_left, rect_bottom and
/// rect_right as i16, depth as u16, picture_unknown_20 and picture_unknown_24 as u32, picture_unknown_28
/// as u16, the pixels and, for opcode 0x28, the mask.
pub const IconLayer = extern struct {
    /// the parts of the qualified name of its class
    class_name_parts: Run(.text),
    /// the major part of the class version
    class_major: u16,
    /// the minor part of the class version
    class_minor: u16,
    /// the fix part of the class version
    class_fix: u16,
    /// the build part of the class version
    class_build: u16,
    /// the first signed word of its data
    unknown_0: i32,
    /// the second signed word of its data
    unknown_4: i32,
    /// the layer's name
    name: TextSpan,
    /// the first byte after the name
    end_unknown_0: u8,
    /// the second byte after the name
    end_unknown_1: u8,
    /// the half-word after those two bytes
    end_unknown_2: u16,
    /// how its picture is read
    picture_form: IconPictureForm,
    /// the top of the rectangle the pixels fill
    rect_top: i16,
    /// the left of the rectangle the pixels fill
    rect_left: i16,
    /// the bottom of the rectangle the pixels fill
    rect_bottom: i16,
    /// the right of the rectangle the pixels fill
    rect_right: i16,
    /// bits per pixel
    depth: u16,
    /// the half-word at offset 28 of the instruction
    picture_unknown_28: u16,
    /// the word at offset 20 of the instruction
    picture_unknown_20: u32,
    /// the word at offset 24 of the instruction
    picture_unknown_24: u32,
    /// the pixels, whose row layout is not established
    pixels: Classed,
    /// LW_ICON_PICTURE_FORM_MASKED: what follows the pixels
    mask: Classed,
    /// LW_ICON_PICTURE_FORM_OTHER: the whole picture
    picture: Classed,

    pub const meta: Meta(IconLayer) = .{
        .table = .icon_layer,
        .layer = .stored,
        .role_unknown = &.{ .unknown_0, .unknown_4, .end_unknown_0, .end_unknown_1, .end_unknown_2, .picture_unknown_28, .picture_unknown_20, .picture_unknown_24 },
        .placed_fields = true,
    };
};

/// Print settings. Integers and floats in the file are little-endian, except unknown_40 and unknown_44.
/// The printable area in points over 72, plus the margins, is the paper's size in inches.
///
/// File layout: 28 zero bytes follow unknown_44, and 8 follow unknown_116.
pub const Print = extern struct {
    /// the section
    section: Ref(.section),
    /// a word
    zero_0: u32,
    /// a word: 1 or 0x01000000
    unknown_4: u32,
    /// a word
    zero_16: u32,
    /// a word
    zero_24: u32,
    /// how many pixels make a point
    pixels_per_point: FloatBits,
    /// the top margin in inches
    margin_top: FloatBits,
    /// the left margin in inches
    margin_left: FloatBits,
    /// the bottom margin in inches
    margin_bottom: FloatBits,
    /// the right margin in inches
    margin_right: FloatBits,
    /// a float: one half
    unknown_116: FloatBits,
    /// the printable area's height in pixels
    printable_height_pixels: u16,
    /// the printable area's width in pixels
    printable_width_pixels: u16,
    /// the printable area's height in points
    printable_height_points: u16,
    /// the printable area's width in points
    printable_width_points: u16,
    /// the printable area's height in points, a second time
    printable_height_points_again: u16,
    /// the printable area's width in points, a second time
    printable_width_points_again: u16,
    /// a word
    unknown_8: u32,
    /// a word
    unknown_12: u32,
    /// a word
    unknown_36: u32,
    /// a big-endian word
    unknown_40: u32,
    /// a big-endian word
    unknown_44: u32,
    /// a word
    unknown_76: u32,
    /// a word
    unknown_80: u32,
    /// a word
    unknown_84: u32,
    /// a word
    unknown_88: u32,
    /// a word
    unknown_108: u32,
    /// the big-endian u32 words after the record
    extra_words: Run(.word),

    pub const meta: Meta(Print) = .{
        .table = .print,
        .layer = .stored,
        .role_unknown = &.{ .zero_0, .unknown_4, .zero_16, .zero_24, .unknown_116, .unknown_8, .unknown_12, .unknown_36, .unknown_40, .unknown_44, .unknown_76, .unknown_80, .unknown_84, .unknown_88, .unknown_108 },
        .placed_fields = true,
    };
};

/// A Windows enhanced metafile. Integers in the file are little-endian.
pub const Metafile = extern struct {
    /// the section
    section: Ref(.section),
    /// the left of the bounds, in device units
    bounds_left: i32,
    /// the top of the bounds, in device units
    bounds_top: i32,
    /// the right of the bounds, in device units
    bounds_right: i32,
    /// the bottom of the bounds, in device units
    bounds_bottom: i32,
    /// the left of the frame, in hundredths of a millimeter
    frame_left: i32,
    /// the top of the frame, in hundredths of a millimeter
    frame_top: i32,
    /// the right of the frame, in hundredths of a millimeter
    frame_right: i32,
    /// the bottom of the frame, in hundredths of a millimeter
    frame_bottom: i32,
    /// the version the header states
    version: u32,
    /// the size the header states
    file_bytes: u32,
    /// the record count the header states
    header_record_count: u32,
    /// the number of handles the header states
    handle_count: u16,
    /// zero
    reserved: Reserved(u16),
    /// the length of the description
    description_length: u32,
    /// the offset of the description
    description_offset: u32,
    /// the number of palette entries
    palette_entries: u32,
    /// the reference device's width
    device_width: u32,
    /// the reference device's height
    device_height: u32,
    /// the reference device's width in millimeters
    device_width_mm: u32,
    /// the reference device's height in millimeters
    device_height_mm: u32,
    /// the rest of the header record
    header_rest: Undecoded,
    /// its records, the end record last
    records: Run(.metafile_record),
    /// what follows the end record
    rest: Undecoded,

    pub const meta: Meta(Metafile) = .{
        .table = .metafile,
        .layer = .stored,
        .placed_fields = true,
    };
};

/// One record of a metafile after its header. Records of the types below are read into words and
/// classed spans, when their sizes agree; other records keep their parameters in rest.
///
/// File layout, by record type of the open specification [MS-EMF]; every word is little-endian:
///   - 76 (EMR_BITBLT) and 81 (EMR_STRETCHDIBITS), when their offsets place the bitmap right after their
///     fixed fields: those fields (23 or 18 words, in the specification's order), the bitmap's header and
///     color table (bitmap_info), and its pixels (bits).
///   - 70 (EMR_COMMENT), whose data is a public comment holding a Windows metafile (identifier GDIC,
///     comment type 0x80000001): seven words (the data size, the identifier, the comment type, three words
///     not interpreted and the metafile's size), the metafile (windows_metafile), and the bytes that pad the
///     record (rest).
///   - 9, 10 and 11 (EMR_SETWINDOWEXTEX, EMR_SETWINDOWORGEX, EMR_SETVIEWPORTEXTEX): two words.
///   - 17 to 20, 24, 25, 37 and 48 (EMR_SETMAPMODE, EMR_SETBKMODE, EMR_SETPOLYFILLMODE, EMR_SETROP2,
///     EMR_SETTEXTCOLOR, EMR_SETBKCOLOR, EMR_SELECTOBJECT, EMR_SELECTPALETTE): one word.
///   - 38 (EMR_CREATEPEN): five words.
///   - 49 (EMR_CREATEPALETTE): a handle, the palette's version 0x300 and entry count as the low and high
///     halves of one word, and each entry.
///   - 14 (EMR_EOF): the entry count, the offset 16, each palette entry and the record's size.
///   - 75 (EMR_EXTSELECTCLIPRGN): the region's size, the mode and the region, a 32-byte header and its
///     rectangles.
pub const MetafileRecord = extern struct {
    /// the record type
    type: u32,
    /// the part of the record's parameters that is not read
    rest: Undecoded,
    /// the fixed fields of a bitmap record or a public comment record, or all of a record read as
    /// words
    words: Run(.word),
    /// a bitmap record's DIB header and color table, which its words place; empty when it has none
    bitmap_info: Classed,
    /// a bitmap record's DIB pixels, which its words place; empty when it has none
    bits: Classed,
    /// the Windows metafile that a public comment record's words place; empty when it has none
    windows_metafile: Classed,

    pub const meta: Meta(MetafileRecord) = .{
        .table = .metafile_record,
        .layer = .stored,
        .placed_fields = true,
    };
};

/// A text record (a TRec section): one piece of text on the panel or diagram of a file saved before
/// LabVIEW 8.6, which a label names by the section's id (attribute 0x12d): the text's bounds, a
/// background color and the text itself.
pub const TextRecord = extern struct {
    /// the section
    section: Ref(.section),
    /// a word
    unknown_8: u32,
    /// the background color as 0x00RRGGBB, 0x01000000 meaning transparent
    background: u32,
    /// a word
    zero_36: u32,
    /// the top of a rectangle
    rect_top: i16,
    /// the left of that rectangle
    rect_left: i16,
    /// the bottom of that rectangle
    rect_bottom: i16,
    /// the right of that rectangle
    rect_right: i16,
    /// the word at offset 0
    unknown_0: u32,
    /// the word at offset 4
    unknown_4: u32,
    /// the word at offset 20
    unknown_20: u32,
    /// the word at offset 24
    unknown_24: u32,
    /// the word at offset 28
    unknown_28: u32,
    /// the word at offset 32
    unknown_32: u32,
    /// the word at offset 44
    unknown_44: u32,
    /// the word at offset 48
    unknown_48: u32,
    /// the word at offset 52
    unknown_52: u32,
    /// the word at offset 56
    unknown_56: u32,
    /// the word at offset 60
    unknown_60: u32,
    /// the word at offset 64
    unknown_64: u32,
    /// the word at offset 68
    unknown_68: u32,
    /// its runs, each a u32 length and the text
    runs: Run(.text),

    pub const meta: Meta(TextRecord) = .{
        .table = .text_record,
        .layer = .stored,
        .role_unknown = &.{ .unknown_8, .zero_36, .unknown_0, .unknown_4, .unknown_20, .unknown_24, .unknown_28, .unknown_32, .unknown_44, .unknown_48, .unknown_52, .unknown_56, .unknown_60, .unknown_64, .unknown_68 },
        .placed_fields = true,
    };
};

/// A heap in the c encoding: a BDHc or FPHc section. Its records are read by the rules of lw_record,
/// except that an object or reference holds no oid (LW_RECORD_FLAG_BARE_OID, LW_RECORD_FLAG_VOID_OID).
///
/// File layout: a big-endian u32 that counts the bytes after it, the stream of records, a table of
/// big-endian u16 values, and a big-endian u32 that gives the table's length in bytes.
pub const CHeap = extern struct {
    /// the section
    section: Ref(.section),
    /// the records of the stream
    records: Run(.record),
    /// what follows the last record of the stream the reader could frame
    rest: Undecoded,
    /// the values of the table, in order
    values: Run(.word),

    pub const meta: Meta(CHeap) = .{
        .table = .c_heap,
        .layer = .stored,
        .placed_fields = true,
    };
};

/// A LabVIEW library's directory, an ADir section.
///
/// File layout: big-endian u32 words, the second the characters adir, then a big-endian u32 count and
/// that many entries.
pub const Directory = extern struct {
    /// the section
    section: Ref(.section),
    /// the word at offset 0
    unknown_0: u32,
    /// the word after adir: the directory's format
    version: u32,
    /// the word at offset 12
    unknown_12: u32,
    /// the word at offset 16
    unknown_16: u32,
    /// its entries
    entries: Run(.directory_entry),

    pub const meta: Meta(Directory) = .{
        .table = .directory,
        .layer = .stored,
        .role_unknown = &.{ .unknown_0, .unknown_12, .unknown_16 },
        .placed_fields = true,
    };
};

/// One entry of a directory: one member of the LabVIEW library.
///
/// File layout: eight big-endian u32 words and a Pascal string, then zero bytes up to a multiple of four
/// bytes from the start of the section.
pub const DirectoryEntry = extern struct {
    /// the id of the UCRF section that holds the member; the member is the row lw_find(doc,
    /// LW_T_SECTION, ((uint64_t)0x55435246 << 32) | id) gives, 0x55435246 being UCRF
    id: u32,
    /// the member's kind, as lw_file.kind gives it for a member that is a file
    kind: Fourcc,
    /// the member's lw_save_record.version, where the member has one
    version: u32,
    /// the word at offset 12
    unknown_12: u32,
    /// the word at offset 16
    unknown_16: u32,
    /// the word at offset 20
    unknown_20: u32,
    /// the word at offset 24
    unknown_24: u32,
    /// the word at offset 28
    unknown_28: u32,
    /// the member's name, as its UCRF section is named
    name: TextSpan,

    pub const meta: Meta(DirectoryEntry) = .{
        .table = .directory_entry,
        .layer = .stored,
        .role_unknown = &.{ .unknown_12, .unknown_16, .unknown_20, .unknown_24, .unknown_28 },
        .placed_fields = true,
    };
};

/// CATALOG
///
/// The spans of catalog rows point into the catalog pool, which lw_pool gives with a null document.
pub const catalog: Heading = .{};

/// How sure the reader is of a name it gives.
pub const Standing = enum(u16) {
    /// the reader gives no name
    unnamed,
    /// the name says only what part the thing plays, with its code: "Node (0x0189)"
    shape_only,
    /// the name is a reading that is not established
    inferred,
    /// the name is established
    confirmed,
};

/// What the reader knows of one section tag.
pub const Tag = extern struct {
    /// the section tag; the key
    tag: Fourcc,
    /// the table that usually holds the head row of a section with this tag; lw_section.body_table
    /// says which table does
    body_table: Table,
    /// zero
    reserved: Reserved(u16),
    /// its name
    name: CatalogText,
    /// what its sections hold
    doc: CatalogText,

    pub const meta: Meta(Tag) = .{
        .table = .tag,
        .layer = .catalog,
        .key = &.{.tag},
    };
};

/// What the reader knows of one object class of one heap.
pub const Class = extern struct {
    /// the class code; with `heap` above it, (heap << 16) | code is the key
    code: ClassCodeKey,
    /// the heap the code belongs to
    heap: HeapKind,
    /// the part its objects play in the tree
    role: ClassRole,
    /// how sure the reader is of the name
    standing: Standing,
    /// zero
    reserved: Reserved(u16),
    /// the name as a person reads it: "case structure"
    name: CatalogText,
    /// the name as a program uses it, lower case with underscores, unique within the heap and
    /// unchanged between versions of the reader: "case_structure"
    key: CatalogText,

    pub const meta: Meta(Class) = .{
        .table = .class,
        .layer = .catalog,
        .key = &.{ .code, .heap },
    };
};

/// Which records share one space of ids: the space of a record's shape and flags.
pub const IdSpace = enum(u16) {
    /// LW_RECORD_SHAPE_NUMBER, and LW_RECORD_SHAPE_BYTES without LW_RECORD_FLAG_OPCODE
    attribute,
    /// LW_RECORD_SHAPE_BYTES with LW_RECORD_FLAG_OPCODE
    opcode,
    /// LW_RECORD_SHAPE_REFERENCE
    reference,
    /// LW_RECORD_SHAPE_LIST
    list,
    /// LW_RECORD_SHAPE_TOKEN
    token,
};

/// How a record's value is read. The reader reads nothing of the bytes of an LW_RECORD_SHAPE_BYTES record
/// whose attribute is of kind LW_VALUE_KIND_UNKNOWN or LW_VALUE_KIND_NUMBER.
pub const ValueKind = enum(u16) {
    /// not known
    unknown,
    /// a number
    number,
    /// a set of flags
    flag,
    /// a color
    color,
    /// one of a set of named values
    @"enum",
    /// an index or count
    ordinal,
    /// a coordinate
    coordinate,
    /// a size
    size,
    /// a point
    point,
    /// up to four characters packed in a number, the first in the highest byte
    packed_text,
    /// a rectangle
    rect,
    /// a double
    f64,
    /// an oid
    oid,
    /// a text
    text,
    /// a table of texts
    string_table,
    /// a path
    path,
    /// a flattened value
    flattened,
    /// a number, or bytes: the compressed table of a wire's segments, which the wire derivation
    /// reads
    wire_table,
};

/// What the reader knows of one record id, in the id space of the record's shape and flags.
pub const Attribute = extern struct {
    /// the record id; with `id_space` above it, (space << 16) | id is the key
    id: u16,
    /// the id space
    id_space: IdSpace,
    /// how to read the record's value
    value_kind: ValueKind,
    /// how sure the reader is of the name
    standing: Standing,
    /// its name
    name: CatalogText,

    pub const meta: Meta(Attribute) = .{
        .table = .attribute,
        .layer = .catalog,
        .key = &.{ .id, .id_space },
    };
};

/// What kind of data a type code stands for, as a viewer or a code generator sorts types.
pub const TypeFamily = enum(u8) {
    /// another kind
    other,
    /// no data
    void,
    /// signed and unsigned integers of every width
    integer,
    /// real floating-point numbers of every width
    float,
    /// complex numbers
    complex,
    /// fixed-point numbers
    fixed_point,
    /// an integer with named values
    @"enum",
    /// booleans
    boolean,
    /// strings
    string,
    /// paths
    path,
    /// pictures
    picture,
    /// timestamps
    timestamp,
    /// arrays
    array,
    /// clusters
    cluster,
    /// variants
    variant,
    /// waveforms and digital data
    waveform,
    /// refnums
    refnum,
    /// an object of a LabVIEW class
    class,
    /// a connector pane
    function,
    /// a typedef
    typedef,
    /// names of channels, tasks, resources and the like
    tag,
};

/// What kind of number a type code's values are.
pub const NumericKind = enum(u8) {
    /// not a number: a boolean, or a code whose values have no fixed width
    none,
    /// a two's-complement integer
    signed,
    /// an unsigned integer, the value of an enum among them
    unsigned,
    /// a binary floating-point number; of 16 bytes, extended precision
    float,
    /// two floating-point numbers of half the width each, the real part and then the imaginary part
    complex,
};

/// What the reader knows of one type code.
pub const TypeCode = extern struct {
    /// the type code; the key
    code: TypeCodeKey,
    /// the bytes of one flattened value of the code, big-endian; 0 where the code fixes none
    width: u8,
    /// what kind of number its values are
    numeric_kind: NumericKind,
    /// what kind of data it stands for
    family: TypeFamily,
    /// its name
    name: CatalogText,

    pub const meta: Meta(TypeCode) = .{
        .table = .type_code,
        .layer = .catalog,
        .key = &.{.code},
    };
};

/// A number the format uses as a code, and its name: the row of LW_T_REFNUM_KIND and of
/// LW_T_MEASURE_FLAVOR, which share it.
pub const NamedCode = extern struct {
    /// the code; the key
    code: u32,
    /// its name
    name: CatalogText,
};

/// what the reader knows of each kind of refnum type
pub const refnum_kind: Meta(NamedCode) = .{
    .table = .refnum_kind,
    .layer = .catalog,
    .key = &.{.code},
};

/// what the reader knows of each flavor of measurement type
pub const measure_flavor: Meta(NamedCode) = .{
    .table = .measure_flavor,
    .layer = .catalog,
    .key = &.{.code},
};

/// How the name of a built-in function is known.
pub const NameBasis = enum(u32) {
    /// the id has no name
    none,
    /// a label that files give nodes with the id
    corpus_label,
    /// the position of the id among neighboring ids whose names are known
    adjacency,
    /// the icon drawn for the id, matched by eye to a documented function
    review,
    /// the names that files give the id's terminals, matched to the terminal list of one documented
    /// function
    terminal_names,
};

/// What the reader knows of one built-in function.
pub const Primitive = extern struct {
    /// the primResID attribute; the key
    id: u32,
    /// its name
    name: CatalogText,
    /// how the name is known
    name_basis: NameBasis,

    pub const meta: Meta(Primitive) = .{
        .table = .primitive,
        .layer = .catalog,
        .key = &.{.id},
    };
};

/// An axis of lw_primitive_terminal.offset that was not measured.
pub const not_measured: i16 = std.math.minInt(i16);

/// Where a wire meets a terminal of a node drawn at one size. These rows are not read from any file:
/// they are measurements the reader carries. The rows ascend by id, then by_class, terminal_index, width
/// and height, so the rows of one id are found by bisection.
pub const PrimitiveTerminal = extern struct {
    /// a key of LW_T_PRIMITIVE; or, when by_class is 1, the class code of a diagram node
    id: u32,
    /// the lw_terminal.index of the terminal, counted from 0
    terminal_index: u16,
    /// 1 when id is a class code
    by_class: Bool(u16),
    /// of the icon
    size: Size(i16),
    /// from the icon's left top; LW_NOT_MEASURED on an axis that was not measured
    offset: Point(i16),

    pub const meta: Meta(PrimitiveTerminal) = .{
        .table = .primitive_terminal,
        .layer = .catalog,
        .sorted = &.{.id},
        .select = &.{
            select(PrimitiveTerminal, .id, .by_class, &.{ .{ .when = false, .is = .{ .code = .primitive } }, .{ .when = true, .is = .int } }, .nothing),
        },
    };
};
