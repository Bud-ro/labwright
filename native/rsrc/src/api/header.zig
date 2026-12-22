//! DRAFT: labwright_rsrc reads and writes the RSRC files of LabVIEW VIs, controls and libraries, and derives
//! from them what a program needs to show or convert such a file.
//!
//! The header needs C23 or C++11, because its enumerations state their underlying type. A field of a
//! row is declared with the enumeration it holds and keeps that enumeration's width.
//!
//! Comments. tool/gen_api.zig generates this header from src/api.zig and src/labwright_rsrc.zig,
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
//!     The comment is the kind alone when nothing else needs saying. The description gives the kind as
//!     the field's type.
//!   - A value's comment ends "; not observed" when no examined file holds it, or is "not observed"
//!     alone, which the description gives as the value's "observed".
//!   - A value's comment ends "; role not known" when the reader isolates it but its role is not
//!     known, or is "role not known" alone, which the description gives as the value's
//!     "role_unknown".
//!   - A declaration whose name and type say all there is to say has no comment.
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
//!   field whose role is not known. LW_T_COVERAGE counts the undecoded bytes of each section, and
//!   LW_T_UNDECODED_RANGE places them and says why each counts. Neither counts classed bytes, nor
//!   fields whose role is not known.
//! Versions. A LabVIEW version is written major.minor, as 8.6 or 10.0. lw_version_word says how a
//!   version word holds it. These versions change the layout of the file:
//!   - 8.6: one type pool per file (the VCTP section) replaces the types each section carried;
//!     a label's text is in the heap, not in a TRec section; a diagram structure's bounds are added
//!     to its children's.
//!   - 10.0: a control or diagram constant no longer names its default value in the data space by a
//!     tdOffset attribute, and most entries of the data space are blocks of the compiled data space.
//!   Link grammars change at further versions, as lw_link_slot says.

const std = @import("std");
const api = @import("../api.zig");
const table = api.table;
const Key = api.Key;

/// DRAFT: a row, or a uint32_t that has no value
pub const none: u32 = std.math.maxInt(u32);

/// DRAFT: a table, or a uint16_t that has no value
pub const no_table: u16 = std.math.maxInt(u16);

/// DRAFT: a field index that has no value
pub const no_field: u16 = std.math.maxInt(u16);

/// DRAFT: A parsed file, read through lw_rows, lw_pool and lw_find.
pub const Doc = @import("../doc.zig").Doc;

/// DRAFT: An edit in progress, from lw_edit_begin to lw_edit_commit or lw_edit_abort.
pub const Edit = @import("../edit.zig").Edit;

/// DRAFT: The outcome of a function that can fail. The functions take and return it as an int32_t.
pub const Status = enum(i32) {
    /// DRAFT: the call succeeded
    ok = 0,
    /// DRAFT: the bytes are not an RSRC file, nor a PNG image that carries one
    not_rsrc = 1,
    /// DRAFT: a size passes what the reader will allocate: see the function
    too_large = 2,
    /// DRAFT: memory ran out
    out_of_memory = 3,
    /// DRAFT: lw_emit: the buffer is smaller than the file, whose size *len holds
    buffer_too_small = 4,
    /// DRAFT: lw_edit_commit: the new tables do not describe a file, as the lw_refusal says;
    /// lw_edit_table: a table that is not stored
    invalid_edit = 5,
    /// DRAFT: the bytes are a PNG image that carries no RSRC file
    no_file_inside = 6,
    /// DRAFT: the bytes begin as an RSRC file or a PNG image but end before the end they give themselves;
    /// bytes that are a non-empty proper prefix of the six-byte RSRC magic are truncated too
    truncated = 7,
    /// DRAFT: the bytes begin as an RSRC file, or a PNG image that carries one, but what follows does not
    /// hold together: an offset or count points where nothing can be, or a checksum does not match.
    /// lw_emit: stored tables that do not describe a file, which no document from lw_parse or
    /// lw_edit_commit has
    damaged = 8,
    /// DRAFT: a null pointer where one is needed, or a value the function does not take: see the function
    bad_argument = 9,
    _,
};

/// DRAFT: A run of bytes in a pool: `len` bytes from offset `at`.
pub const Span = extern struct {
    at: u32,
    len: u32,

    /// DRAFT: The empty span.
    pub const empty: Span = .{ .at = 0, .len = 0 };

    /// DRAFT: The span of the same bytes as `s`, a span of any kind.
    pub fn of(s: anytype) Span {
        return .{ .at = s.at, .len = s.len };
    }
};

/// DRAFT: Four characters held in a word, the first in the high byte: LVIN is 0x4C56494E.
pub const Fourcc = table.Fourcc;

/// DRAFT: The bits of an IEEE single-precision float. Read it in C by copying the bits into a float.
pub const FloatBits = table.FloatBits;

/// DRAFT: A LabVIEW version held in a word: the major version as a BCD byte in bits 24 to 31, the minor in
/// bits 20 to 23, the patch in bits 16 to 19, the stage byte (lw_version_stage) in bits 8 to 15 and the
/// build byte in bits 0 to 7. 0x08608001 is 8.6 release build 1.
pub const VersionWord = table.VersionWord;

/// DRAFT: The stage byte of a version word.
pub const VersionStage = enum(u8) {
    development = 0x20,
    alpha = 0x40,
    beta = 0x60,
    release = 0x80,
    _,
};

/// DRAFT: A type index: a type of a pool counted from 0, type index i being row types_first + i of
/// LW_T_TYPE. The description's types_in of the row's table says which pool.
pub const TypeIndex = table.TypeIndex;

/// DRAFT: A top-level position: an entry of a pool's top-level list counted from 1, position p being the
/// type index that row top_types_first + p - 1 of LW_T_WORD holds. The description's types_in of the
/// row's table says which pool.
pub const TopPosition = table.TopPosition;

/// DRAFT: A type code: the key of a row of LW_T_TYPE_CODE.
pub const TypeCodeKey = Key(.type_code, u8);

/// DRAFT: A class code. With its heap, it is the key of a row of LW_T_CLASS.
pub const ClassCodeKey = Key(.class, u16);
