//! DRAFT: labwright_rsrc reads and writes the RSRC files of LabVIEW VIs, controls and libraries, and derives
//! from them what a program needs to show or convert such a file.
//!
//! The header needs C23 or C++11, because its enumerations state their underlying type. A field of a
//! row is declared with the enumeration it holds and keeps that enumeration's width.
//!
//! Comments. This header is generated. The same declarations and comments are written to
//! description/labwright_rsrc.json, from which the bindings for other languages are generated. In
//! this header:
//!   - The comment of a row struct documents its table. Each value of lw_table carries only the name
//!     of its row type.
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
//!   A file may also be carried in a PNG image, which lw_parse_png unwraps.
//! Head rows and runs. Each section has exactly one head row: row lw_section.body of the table
//!   lw_section.body_table. A section that the reader does not read has its head row in LW_T_OPAQUE.
//!   A section that holds a whole RSRC file, such as an Express VI instance or a library member, has
//!   body_table LW_T_FILE, and lw_inner gives the document inside it. A head row owns runs of rows in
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
//!   form. lw_coverage.stored_at places a section in the bytes given to lw_parse or lw_parse_png.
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

const catalog_pool = @import("catalog/pool.zig");
const declarations = @import("declarations.zig");
const emit_file = @import("container/emit.zig");
const erased = @import("erased.zig");
const keys = @import("keys.zig");
const lazy = @import("derive/lazy.zig");
const lw = @import("labwright_rsrc.zig");
const schema = @import("schema.zig");
const std = @import("std");
const storage = @import("storage.zig");
const Doc = lw.Doc;
const EmitForm = lw.Doc.EmitForm;
const OpenTable = declarations.Open(Table);
const Table = lw.Table;
const none = schema.none;
const gpa = std.heap.c_allocator;

/// DRAFT: The outcome of a function that can fail. The functions take and return it as an int32_t.
pub const Status = enum(i32) {
    /// DRAFT: the call succeeded
    ok = 0,
    /// DRAFT: the bytes are not an RSRC file, or, for lw_parse_png, do not begin as a PNG image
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

const EditHandle = struct {
    edit: lw.Edit,
    failed: ?Status = null,

    fn end(h: *EditHandle) void {
        h.edit.deinit();
        gpa.destroy(h);
    }
};

fn Named(T: type) type {
    return struct {
        zig: T,

        pub const is_c_name = true;
    };
}

/// DRAFT: The C declaration of the Zig declaration `zig`: the name of the declaration that holds it is its C name.
fn names(comptime zig: anytype) Named(@TypeOf(zig)) {
    return .{ .zig = zig };
}

/// DRAFT: The C name of type `T`: the entry that names it, or null when none does.
pub fn nameOf(T: type) ?[:0]const u8 {
    @setEvalBranchQuota(1_000_000);
    inline for (@typeInfo(@This()).@"struct".decl_names) |name| {
        const V = @TypeOf(@field(@This(), name));
        if (@typeInfo(V) == .@"struct" and @hasDecl(V, "is_c_name") and @FieldType(V, "zig") == type and @field(@This(), name).zig == T) return name;
    }
    return null;
}

/// DRAFT: What the header writes at a declaration that names no Zig declaration.
const Note = enum {
    /// DRAFT: A heading: its doc comment's first line is the title, the rest the text under it.
    heading,
    /// DRAFT: The groups of derived tables that one call builds together, which the generator lists.
    build_groups,

    pub const in_c_header = true;
};

pub const lw_none = names(schema.none);
pub const lw_no_table = names(schema.no_table);
pub const lw_no_field = names(schema.no_field);
/// DRAFT: A parsed file, read through lw_rows, lw_pool and lw_find.
pub const lw_doc = names(lw.Doc);
/// DRAFT: An edit in progress, from lw_edit_begin to lw_edit_commit or lw_edit_abort.
pub const lw_edit = names(EditHandle);
pub const lw_status = names(Status);
pub const lw_span = names(lw.fields.Span);
/// DRAFT: Four characters held in a word, the first in the high byte: LVIN is 0x4C56494E.
pub const lw_fourcc = names(lw.fields.Fourcc);
/// DRAFT: The bits of an IEEE single-precision float. Read it in C by copying the bits into a float.
pub const lw_float_bits = names(lw.fields.FloatBits);
/// DRAFT: A LabVIEW version held in a word: the major version as a BCD byte in bits 24 to 31, the minor in
/// bits 20 to 23, the patch in bits 16 to 19, the stage byte (lw_version_stage) in bits 8 to 15 and the
/// build byte in bits 0 to 7. 0x08608001 is 8.6 release build 1.
pub const lw_version_word = names(lw.fields.VersionWord);
pub const lw_version_stage = names(lw.fields.VersionWord.Stage);
/// DRAFT: A type index: a type of a pool counted from 0, type index i being row types_first + i of
/// LW_T_TYPE. The description's types_in of the row's table says which pool.
pub const lw_type_index = names(lw.Type.Index);
/// DRAFT: A top-level position: an entry of a pool's top-level list counted from 1, position p being the
/// type index that row top_types_first + p - 1 of LW_T_WORD holds. The description's types_in of the
/// row's table says which pool.
pub const lw_top_position = names(lw.Type.TopPosition);
pub const lw_type_code_key = names(lw.catalog.TypeCode.Key);
pub const lw_class_code_key = names(lw.catalog.Class.Code);

/// DRAFT: Contracts
///
/// These rules hold for every function below; a function's comment adds only what is its own.
///
/// Out-parameters. On success a function writes every out-parameter it was given. On failure it sets
/// an out-parameter that receives a document or an edit to null, and leaves the others unchanged
/// unless its comment says otherwise.
///
/// Null pointers. A null pointer where a function needs one is LW_STATUS_BAD_ARGUMENT. A function that
/// returns no status says what it returns instead. lw_free and lw_edit_abort do nothing with a null
/// pointer.
///
/// Ownership. lw_parse, lw_parse_png and lw_edit_commit give a new document that belongs to the caller,
/// its one owner, who frees it with lw_free once nothing uses it. Nothing counts its users: the owner
/// decides when it is done. Every pointer obtained from a document (its rows, its pool, an inner
/// document from lw_inner) stays valid until the document is freed, and is invalid after. An inner
/// document belongs to the document that holds it and is never freed on its own. Catalog rows and the
/// catalog pool are static: they stay valid for the life of the process.
///
/// Threading. Every function may be called from any thread. Any number of threads may read one
/// document at the same time, including first calls that build a derived table: one thread builds it
/// and the others wait for it. lw_free must not be called while any thread still uses the document or
/// anything obtained from it; the owner waits for every reader to finish first. An lw_edit must be
/// used by one thread at a time.
///
/// Memory. lw_parse, lw_parse_png, lw_emit and the edit functions return LW_STATUS_OUT_OF_MEMORY when memory runs
/// out. lw_rows, lw_find and lw_pool return no status. When building a derived table fails for them,
/// because memory runs out, a table or pool would pass 4 GiB, or the stored tables do not describe a file, they end the process with a message on standard error.
/// They never return a partial or empty table in place of a table they could not build.
///
/// Cost. lw_parse and lw_parse_png read every stored table. A derived table is built by the first call that needs it
/// and kept for the life of the document; lw_rows says which tables are built together. lw_find scans
/// the table row by row.
pub const contracts: Note = .heading;

/// DRAFT: Reading
pub const reading: Note = .heading;
/// DRAFT: The groups of derived tables that one call builds together.
pub const lw_build_groups: Note = .build_groups;

/// DRAFT: Writing
pub const writing: Note = .heading;
pub const lw_emit_form = names(lw.Doc.EmitForm);

/// DRAFT: Editing
pub const editing: Note = .heading;
pub const lw_rule = names(lw.Deviation.Rule);
pub const lw_refusal = names(lw.Edit.Refusal);

/// DRAFT: Tables
pub const tables: Note = .heading;
pub const lw_table = names(lw.Table);

/// DRAFT: DERIVED: where to start
pub const derived_where_to_start: Note = .heading;
pub const lw_text_encoding = names(lw.Summary.TextEncoding);
pub const lw_text_encoding_basis = names(lw.Summary.TextEncodingBasis);
pub const lw_summary = names(lw.Summary);
pub const lw_carries_basis = names(lw.Object.CarriesBasis);
pub const lw_class_role = names(lw.catalog.Class.Role);
pub const lw_heap_kind = names(lw.Heap.Kind);
pub const lw_object_flags = names(lw.Object.Flags);
pub const lw_object = names(lw.Object);
pub const lw_control_flags = names(lw.Control.Flags);
pub const lw_control = names(lw.Control);
pub const lw_node_kind = names(lw.Node.Kind);
pub const lw_border_kind = names(lw.Node.BorderKind);
pub const lw_path_base = names(lw.LinkPath.Base);
pub const lw_node = names(lw.Node);
pub const lw_direction = names(lw.Terminal.Direction);
pub const lw_terminal_role = names(lw.Terminal.Role);
pub const lw_terminal_flags = names(lw.Terminal.Flags);
pub const lw_terminal = names(lw.Terminal);
pub const lw_net_flags = names(lw.Wire.NetFlags);
pub const lw_wire_flags = names(lw.Wire.Flags);
pub const lw_route_fidelity = names(lw.Wire.RouteFidelity);
pub const lw_wire = names(lw.Wire);
pub const lw_end_placement = names(lw.WireEnd.Placement);
pub const lw_wire_end_flags = names(lw.WireEnd.Flags);
pub const lw_wire_end = names(lw.WireEnd);
pub const lw_junction = names(lw.WireSegment.Junction);
pub const lw_wire_segment = names(lw.WireSegment);
pub const lw_constant_kind = names(lw.Constant.Kind);
pub const lw_constant_element_rows_max = names(lw.Constant.element_rows_max);
pub const lw_constant = names(lw.Constant);
pub const lw_type_view_flags = names(lw.TypeView.Flags);
pub const lw_type_view = names(lw.TypeView);
pub const lw_parameter_flags = names(lw.TypeMember.Flags);
pub const lw_type_member = names(lw.TypeMember);
pub const lw_link_name = names(lw.LinkName);
pub const lw_link_path = names(lw.LinkPath);
pub const lw_draw_flags = names(lw.Draw.Flags);
pub const lw_draw_part = names(lw.Draw.Part);
pub const lw_draw = names(lw.Draw);
pub const lw_label_flags = names(lw.Label.Flags);
pub const lw_label = names(lw.Label);
pub const lw_text_run = names(lw.TextRun);
pub const lw_object_text_kind = names(lw.ObjectText.Kind);
pub const lw_object_text = names(lw.ObjectText);
pub const lw_structure_kind = names(lw.Structure.Kind);
pub const lw_structure = names(lw.Structure);
pub const lw_frame_flags = names(lw.Frame.Flags);
pub const lw_frame = names(lw.Frame);
pub const lw_case_text_form = names(lw.CaseRange.TextForm);
pub const lw_bound = names(lw.CaseRange.Bound);
pub const lw_case_range = names(lw.CaseRange);
pub const lw_reference = names(lw.Reference);
pub const lw_utf8_text = names(lw.Utf8Text);
pub const lw_coverage = names(lw.Coverage);
pub const lw_fault_reason = names(lw.Fault.Reason);
pub const lw_fault = names(lw.Fault);
pub const lw_extent = names(lw.Extent);
pub const lw_undecoded_why = names(lw.UndecodedRange.Why);
pub const lw_undecoded_range = names(lw.UndecodedRange);
pub const lw_derived_word = names(lw.DerivedWord);
pub const lw_derived_text = names(lw.DerivedText);

/// DRAFT: STORED: the container
pub const stored_the_container: Note = .heading;
pub const lw_wrapper = names(lw.File.Wrapper);
pub const lw_file = names(lw.File);
pub const lw_section = names(lw.Section);
pub const lw_opaque = names(lw.Opaque);
pub const lw_deviation = names(lw.Deviation);
pub const lw_word = names(lw.Word);
pub const lw_text = names(lw.Text);

/// DRAFT: STORED: the heaps
pub const stored_the_heaps: Note = .heading;
pub const lw_heap = names(lw.Heap);
pub const lw_record_shape = names(lw.Record.Shape);
pub const lw_record_flags = names(lw.Record.Flags);
pub const lw_record = names(lw.Record);
pub const lw_item_kind = names(lw.Item.Kind);
pub const lw_item = names(lw.Item);

/// DRAFT: STORED: types
pub const stored_types: Note = .heading;
pub const lw_type_grammar = names(lw.TypePool.Grammar);
pub const lw_type_pool = names(lw.TypePool);
pub const lw_type_shape = names(lw.Type.Shape);
pub const lw_type = names(lw.Type);
pub const lw_type_map_form = names(lw.TypeMap.Form);
pub const lw_type_map = names(lw.TypeMap);
pub const lw_type_map_flags = names(lw.TypeMapEntry.Flags);
pub const lw_type_map_entry = names(lw.TypeMapEntry);
pub const lw_heap_type_list_form = names(lw.HeapTypeList.Form);
pub const lw_heap_type_list = names(lw.HeapTypeList);
pub const lw_data_space = names(lw.DataSpace);
pub const lw_data_slot = names(lw.DataSlot);

/// DRAFT: STORED: links
pub const stored_links: Note = .heading;
pub const lw_link_list = names(lw.LinkList);
pub const lw_link = names(lw.Link);
pub const lw_link_part_kind = names(lw.LinkPart.Kind);
pub const lw_link_slot = names(lw.LinkPart.Slot);
pub const lw_link_part = names(lw.LinkPart);

/// DRAFT: STORED: declared sections
///
/// Every row below is the head row of one section, or a child of one. Signatures, counts, lengths,
/// checksums and words that repeat another field are not stored: lw_emit writes them.
pub const stored_declared_sections: Note = .heading;
pub const lw_text_form = names(lw.TextBlock.Form);
pub const lw_text_block = names(lw.TextBlock);
pub const lw_number_form = names(lw.NumberBlock.Form);
pub const lw_number_block = names(lw.NumberBlock);
pub const lw_number_scope = names(lw.NumberRecord.Scope);
pub const lw_number_record = names(lw.NumberRecord);
pub const lw_digest_form = names(lw.Digest.Form);
pub const lw_digest = names(lw.Digest);
pub const lw_version = names(lw.Version);
pub const lw_vi_status_flags = names(lw.SaveRecord.StatusFlags);
pub const lw_vi_option_flags = names(lw.SaveRecord.OptionFlags);
pub const lw_vi_window_flags = names(lw.SaveRecord.WindowFlags);
pub const lw_vi_hidden_button_flags = names(lw.SaveRecord.HiddenButtonFlags);
pub const lw_vi_panel_flags = names(lw.SaveRecord.PanelFlags);
pub const lw_vi_state_flags = names(lw.SaveRecord.StateFlags);
pub const lw_vi_priority = names(lw.SaveRecord.Priority);
pub const lw_vi_kind = names(lw.SaveRecord.Kind);
pub const lw_vi_execution_system = names(lw.SaveRecord.ExecutionSystem);
pub const lw_vi_control_style = names(lw.SaveRecord.ControlStyle);
pub const lw_save_tail_form = names(lw.SaveRecord.TailForm);
pub const lw_save_record = names(lw.SaveRecord);
pub const lw_history = names(lw.History);
pub const lw_font_table = names(lw.FontTable);
pub const lw_font = names(lw.Font);
pub const lw_type_ref_form = names(lw.TypeRef.Form);
pub const lw_type_ref = names(lw.TypeRef);
pub const lw_icon = names(lw.Icon);
pub const lw_image_form = names(lw.Image.Form);
pub const lw_image = names(lw.Image);
pub const lw_picture_form = names(lw.Picture.Form);
pub const lw_picture = names(lw.Picture);
pub const lw_picture_chunk = names(lw.PictureChunk);
pub const lw_code_form = names(lw.Code.Form);
pub const lw_code = names(lw.Code);
pub const lw_code_region = names(lw.CodeRegion);
pub const lw_code_import = names(lw.CodeImport);
pub const lw_code_fixup = names(lw.CodeFixup);
pub const lw_tag_store_form = names(lw.TagStore.Form);
pub const lw_tag_value_framing = names(lw.TagStore.ValueFraming);
pub const lw_tag_store = names(lw.TagStore);
pub const lw_tag_entry = names(lw.TagEntry);
pub const lw_variant = names(lw.Variant);
pub const lw_icon_edit = names(lw.IconEdit);
pub const lw_icon_picture_form = names(lw.IconLayer.PictureForm);
pub const lw_icon_layer = names(lw.IconLayer);
pub const lw_print = names(lw.Print);
pub const lw_metafile = names(lw.Metafile);
pub const lw_metafile_record = names(lw.MetafileRecord);
pub const lw_text_record = names(lw.TextRecord);
pub const lw_c_heap = names(lw.CHeap);
pub const lw_directory = names(lw.Directory);
pub const lw_directory_entry = names(lw.DirectoryEntry);

/// DRAFT: CATALOG
///
/// The spans of catalog rows point into the catalog pool, which lw_pool gives with a null document.
pub const catalog: Note = .heading;
pub const lw_standing = names(lw.catalog.Standing);
pub const lw_tag = names(lw.catalog.Tag);
pub const lw_class = names(lw.catalog.Class);
pub const lw_id_space = names(lw.catalog.Attribute.IdSpace);
pub const lw_value_kind = names(lw.catalog.Attribute.ValueKind);
pub const lw_attribute = names(lw.catalog.Attribute);
pub const lw_type_family = names(lw.catalog.TypeCode.Family);
pub const lw_numeric_kind = names(lw.catalog.TypeCode.NumericKind);
pub const lw_type_code = names(lw.catalog.TypeCode);
pub const lw_refnum_kind = names(lw.catalog.RefnumKind);
pub const lw_measure_flavor = names(lw.catalog.MeasureFlavor);
pub const lw_name_basis = names(lw.catalog.Primitive.NameBasis);
pub const lw_primitive = names(lw.catalog.Primitive);
pub const lw_not_measured = names(lw.catalog.PrimitiveTerminal.not_measured);
pub const lw_primitive_terminal = names(lw.catalog.PrimitiveTerminal);

/// DRAFT: Functions
pub const functions: Note = .heading;

/// DRAFT: What the header says of each C function besides its prototype.
pub const signatures: Signatures(@This()) = .{
    .lw_parse = .{ .exposes = exposes("Doc.parse"), .roles = .{ .in, .{ .length_of = 0 }, .out }, .statuses = &.{ .not_rsrc, .truncated, .damaged, .too_large, .out_of_memory, .bad_argument } },
    .lw_parse_png = .{ .exposes = exposes("Doc.parsePng"), .roles = .{ .in, .{ .length_of = 0 }, .out }, .statuses = &.{ .not_rsrc, .no_file_inside, .truncated, .damaged, .too_large, .out_of_memory, .bad_argument } },
    .lw_rows = .{ .exposes = exposes("Doc.rows"), .roles = .{ .in, .in, .optional_out } },
    .lw_pool = .{ .exposes = exposes("Doc.pool"), .roles = .{ .in, .optional_out } },
    .lw_find = .{ .exposes = exposes("Doc.find"), .roles = .{ .in, .in, .in } },
    .lw_inner = .{ .exposes = exposes("Doc.inner"), .roles = .{ .in, .in, .out }, .statuses = &.{.bad_argument} },
    .lw_free = .{ .exposes = exposes("Doc.deinit"), .roles = .{.in} },
    .lw_table_count = .{},
    .lw_row_size = .{ .roles = .{.in} },
    .lw_emit = .{ .exposes = exposes("Doc.emit"), .roles = .{ .in, .in, .out, .{ .capacity_of = 2 }, .optional_out }, .statuses = &.{ .buffer_too_small, .bad_argument, .too_large, .damaged, .out_of_memory } },
    .lw_edit_begin = .{ .exposes = exposes("Edit.begin"), .roles = .{ .in, .out }, .statuses = &.{ .bad_argument, .out_of_memory } },
    .lw_edit_bytes = .{ .exposes = exposes("Edit.bytes"), .roles = .{ .in, .in, .{ .length_of = 1 }, .out }, .statuses = &.{ .bad_argument, .too_large, .out_of_memory } },
    .lw_edit_table = .{ .exposes = exposes("Edit.replace"), .roles = .{ .in, .in, .in, .{ .length_of = 2 } }, .statuses = &.{ .invalid_edit, .bad_argument, .too_large, .out_of_memory } },
    .lw_edit_commit = .{ .exposes = exposes("Edit.commit"), .roles = .{ .consumed, .out, .optional_out }, .statuses = &.{ .invalid_edit, .bad_argument, .too_large, .out_of_memory } },
    .lw_edit_abort = .{ .exposes = exposes("Edit.deinit"), .roles = .{.consumed} },
};

/// DRAFT: Parses the bytes of an RSRC file. On success *doc is a new document that belongs to the caller,
/// who frees it with lw_free. The document keeps no reference to `bytes`. A null `bytes` with `len` 0 is
/// LW_STATUS_NOT_RSRC.
///
/// Returns LW_STATUS_NOT_RSRC, LW_STATUS_TRUNCATED or LW_STATUS_DAMAGED for bytes that are not a whole
/// RSRC file; LW_STATUS_TOO_LARGE when the RSRC image passes 4 GiB, its sections inflate to more than
/// 256 MiB in all, or its pool would pass 4 GiB; LW_STATUS_OUT_OF_MEMORY; and LW_STATUS_BAD_ARGUMENT
/// for a null `doc`, or a null `bytes` with `len` above 0. On failure *doc is null.
///
/// Bytes after the end of the RSRC image are kept as a deviation (LW_RULE_TRAILING_BYTES). A section
/// the reader cannot read does not fail the parse: its head row is in LW_T_OPAQUE. LW_T_FAULT holds a
/// row for that section when a reading was tried and failed. It holds none when the reader has no
/// reading for the section tag, or when a section of a tag that holds files holds no RSRC image.
pub export fn lw_parse(bytes: ?[*]const u8, len: usize, doc: ?*?*Doc) callconv(.c) Status {
    const dst = doc orelse return .bad_argument;
    dst.* = null;
    const src: []const u8 = if (len == 0) &.{} else (bytes orelse return .bad_argument)[0..len];
    dst.* = Doc.parse(gpa, src) catch |e| return status(e);
    return .ok;
}

/// DRAFT: Parses the RSRC file that a PNG image carries in its niVI chunk, as lw_parse parses the bytes of
/// one. Returns LW_STATUS_NOT_RSRC for bytes that do not begin with the PNG signature,
/// LW_STATUS_NO_FILE_INSIDE for a PNG image with no niVI chunk, and LW_STATUS_TRUNCATED or
/// LW_STATUS_DAMAGED for a PNG image cut short or a niVI chunk whose CRC does not match; otherwise it
/// returns what lw_parse returns. lw_file.image_at gives where the RSRC image starts in `bytes`.
pub export fn lw_parse_png(bytes: ?[*]const u8, len: usize, doc: ?*?*Doc) callconv(.c) Status {
    const dst = doc orelse return .bad_argument;
    dst.* = null;
    const src: []const u8 = if (len == 0) &.{} else (bytes orelse return .bad_argument)[0..len];
    dst.* = Doc.parsePng(gpa, src) catch |e| return status(e);
    return .ok;
}

/// DRAFT: The rows of one table, and their number in *count (`count` may be null). Cast the pointer to the
/// table's row type; it is aligned for that type. A table with no rows gives null and a count of 0, as
/// do a value that is not a table and a document table asked of a null document. A catalog table
/// gives the same rows whatever `doc` is, null included.
///
/// The first call for a derived table builds it together with the other tables of its group
/// (lw_build_groups), and first builds the groups it reads. Building one group may build others along
/// the way. Out of memory: see Contracts.
pub export fn lw_rows(doc: ?*Doc, table: OpenTable, count: ?*u32) callconv(.c) ?*const anyopaque {
    var r: erased.Rows = .{ .ptr = null, .count = 0 };
    defer if (count) |c| {
        c.* = r.count;
    };
    const t = Table.of(@backingInt(table)) orelse return null;
    if (t.layer() == .catalog) {
        r = catalog_pool.erasedRows(t);
    } else {
        r = lazy.table(doc orelse return null, t) catch |e| fatal(e, t);
    }
    return r.ptr;
}

/// DRAFT: The byte pool that the spans of the document's rows point into, and its length in *len (`len` may
/// be null). With a null document, the catalog pool, which the spans of catalog rows point into. An
/// empty pool is a null pointer and a length of 0.
///
/// Building a derived table may lengthen a document's pool, and the pool may then move to a new
/// address. A pointer returned earlier stays valid until the document is freed, and still holds the
/// bytes it held, but a span of a row built later may lie past its end. To read such a span, call
/// lw_pool again after lw_rows.
pub export fn lw_pool(doc: ?*const Doc, len: ?*usize) callconv(.c) ?[*]const u8 {
    const pool: []const u8 = if (doc) |d| d.pool() else &catalog_pool.bytes;
    if (len) |l| l.* = pool.len;
    return if (pool.len == 0) null else pool.ptr;
}

/// DRAFT: The first row of `table` whose key equals `key`, or LW_NONE. The key is made of the fields the
/// description lists as the table's key: part 1 in the lowest bits and each later part directly above
/// the one before, each as wide as its field; a span part is ((uint64_t)at << 32) | len. The tables
/// with a key are LW_T_SECTION (((uint64_t)tag << 32) | (uint32_t)id), LW_T_OBJECT (the oid),
/// LW_T_UTF8_TEXT (the source span) and the catalog tables except LW_T_PRIMITIVE_TERMINAL. A value that is not a table,
/// a table without a key and a document table asked of a null document also give LW_NONE. A catalog
/// table is searched whatever `doc` is. Out of memory: see Contracts.
pub export fn lw_find(doc: ?*Doc, table: OpenTable, key: u64) callconv(.c) u32 {
    const t = Table.of(@backingInt(table)) orelse return none;
    const rows = if (t.layer() == .catalog) catalog_pool.erasedRows(t) else lazy.table(doc orelse return none, t) catch |e| fatal(e, t);
    return keys.find(t, rows, key) orelse none;
}

/// DRAFT: The document held in a section whose lw_section.body_table is LW_T_FILE, such as an Express VI
/// instance or a library member. `section` is a row of LW_T_SECTION. Returns LW_STATUS_BAD_ARGUMENT
/// for a null `doc` or `inner` and for any other section; *inner is then null.
///
/// The inner document is borrowed: it belongs to the outer document, stays valid until the outer
/// document is freed, and is never passed to lw_free. Each call for one section gives the same pointer.
pub export fn lw_inner(doc: ?*const Doc, section: u32, inner: ?*?*Doc) callconv(.c) Status {
    const dst = inner orelse return .bad_argument;
    dst.* = null;
    const d = doc orelse return .bad_argument;
    dst.* = storage.innerOf(d, section) orelse return .bad_argument;
    return .ok;
}

/// DRAFT: Frees a document that lw_parse, lw_parse_png or lw_edit_commit gave, its inner documents and
/// every pointer obtained from it. No thread may use the document during or after the call. A document
/// from lw_inner is never freed with it.
pub export fn lw_free(doc: ?*Doc) callconv(.c) void {
    if (doc) |d| d.deinit();
}

/// DRAFT: The number of tables: one more than the last value of lw_table. A binding compares it, and
/// lw_row_size, with the tables it was generated for, to refuse a library built from other
/// declarations.
pub export fn lw_table_count() callconv(.c) u16 {
    return Table.count;
}

/// DRAFT: The size in bytes of a row of `table`, or 0 for a value that is not a table.
pub export fn lw_row_size(table: OpenTable) callconv(.c) u16 {
    const t = Table.of(@backingInt(table)) orelse return 0;
    return @intCast(erased.rowSize(t));
}

/// DRAFT: Writes the file that the document's stored tables describe into `out`, and its size into *len
/// (`len` may be null). For a document from lw_inner, writes the inner file. A PNG wrapper is not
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
pub export fn lw_emit(doc: ?*const Doc, form: EmitForm, out: ?[*]u8, cap: usize, len: ?*usize) callconv(.c) Status {
    const d = doc orelse return .bad_argument;
    const f = for (std.enums.values(EmitForm)) |v| {
        if (v == form) break v;
    } else return .bad_argument;
    var p = emit_file.plan(d, f) catch |e| return status(e);
    defer p.deinit();
    const total: usize = @intCast(p.total);
    if (len) |l| l.* = total;
    if (cap < total) return .buffer_too_small;
    const dst = out orelse return .bad_argument;
    emit_file.write(&p, dst[0..total]) catch |e| return status(e);
    return .ok;
}

/// DRAFT: Starts an edit that makes a new document from `base`. On success *edit is the edit. The edit does
/// not hold `base`: `base` must outlive the edit, and must not be freed until lw_edit_commit or
/// lw_edit_abort has ended it. Returns LW_STATUS_BAD_ARGUMENT for a null `base` or `edit` and
/// LW_STATUS_OUT_OF_MEMORY; *edit is then null.
///
/// An edit replaces whole stored tables. lw_edit_commit or lw_edit_abort ends it, and nothing may use
/// it after that. Every table that is not replaced is copied from `base` into the new document.
/// Replacing a table renumbers its rows: the caller replaces every other table whose rows refer into it
/// with rows that use the new numbers. A document from lw_inner may be the base, but the new document
/// is a file of its own: the edit does not change the outer document.
pub export fn lw_edit_begin(base: ?*const Doc, edit: ?*?*EditHandle) callconv(.c) Status {
    const dst = edit orelse return .bad_argument;
    dst.* = null;
    const d = base orelse return .bad_argument;
    const h = gpa.create(EditHandle) catch return .out_of_memory;
    h.* = .{ .edit = .begin(gpa, d) };
    dst.* = h;
    return .ok;
}

/// DRAFT: Adds `len` bytes to the pool of the new document, and sets *at to where they lie. The new pool
/// begins with the stored bytes of the base's pool, so spans of the base's stored rows stay valid in
/// the new document. Returns LW_STATUS_BAD_ARGUMENT for a null `edit` or `at`, or a null `bytes` with
/// `len` above 0; LW_STATUS_TOO_LARGE when the pool would pass 4 GiB; and LW_STATUS_OUT_OF_MEMORY.
/// After a failure, lw_edit_commit returns the same status.
pub export fn lw_edit_bytes(edit: ?*EditHandle, bytes: ?[*]const u8, len: usize, at: ?*lw.fields.Span) callconv(.c) Status {
    const h = edit orelse return .bad_argument;
    const dst = at orelse return .bad_argument;
    const src: []const u8 = if (len == 0) &.{} else (bytes orelse return .bad_argument)[0..len];
    dst.* = h.edit.bytes(src) catch |err| {
        const s = sizeStatus(err);
        h.failed = s;
        return s;
    };
    return .ok;
}

/// DRAFT: Replaces one stored table with `count` rows copied from `rows`. A later call for the same table
/// replaces the rows again. Returns LW_STATUS_INVALID_EDIT for a `table` that is not a stored table;
/// LW_STATUS_BAD_ARGUMENT for a null `edit`, or a null `rows` with `count` above 0;
/// LW_STATUS_TOO_LARGE when the rows would pass 4 GiB; and LW_STATUS_OUT_OF_MEMORY. A failed call
/// leaves the edit as it was. Write zero in every reserved field.
pub export fn lw_edit_table(edit: ?*EditHandle, table: OpenTable, rows: ?*const anyopaque, count: u32) callconv(.c) Status {
    const h = edit orelse return .bad_argument;
    const t = Table.of(@backingInt(table)) orelse return .invalid_edit;
    if (!t.isStored()) return .invalid_edit;
    const size = @as(u64, count) * erased.rowSize(t);
    if (size > std.math.maxInt(u32)) return .too_large;
    const src: []const u8 = if (size == 0) &.{} else @as([*]const u8, @ptrCast(rows orelse return .bad_argument))[0..@intCast(size)];
    erased.replace(&h.edit, t, src) catch |err| return sizeStatus(err);
    return .ok;
}

/// DRAFT: Checks the new tables and makes the new document, then ends the edit whether it succeeds or not.
/// The check covers every row and span in range, every count consistent and every rule of the format
/// that the stored tables must satisfy. On success *doc is the new document, which shares nothing with
/// `base` and belongs to the caller, who frees it with lw_free; `base` is unchanged either way. Replacing LW_T_SECTION drops the base's rows of
/// LW_T_FAULT, which describe the base's sections.
///
/// Returns LW_STATUS_INVALID_EDIT when a rule is broken, and then writes the first broken rule to
/// *refusal (`refusal` may be null; it is written for no other status); LW_STATUS_BAD_ARGUMENT for a
/// null `edit` or `doc` (the edit, if given, is ended); the status of a failed lw_edit_bytes; and
/// LW_STATUS_OUT_OF_MEMORY. On failure *doc is null.
pub export fn lw_edit_commit(edit: ?*EditHandle, doc: ?*?*Doc, refusal: ?*lw.Edit.Refusal) callconv(.c) Status {
    if (doc) |dst| dst.* = null;
    const h = edit orelse return .bad_argument;
    defer h.end();
    const dst = doc orelse return .bad_argument;
    if (h.failed) |s| return s;
    dst.* = h.edit.commit(refusal) catch |err| return switch (err) {
        error.OutOfMemory => .out_of_memory,
        error.Refused => .invalid_edit,
    };
    return .ok;
}

/// DRAFT: Ends the edit without making a document. Must not be called after lw_edit_commit, which has already
/// ended the edit.
pub export fn lw_edit_abort(edit: ?*EditHandle) callconv(.c) void {
    if (edit) |h| h.end();
}

fn sizeStatus(e: error{ OutOfMemory, TooLarge }) Status {
    return switch (e) {
        error.OutOfMemory => .out_of_memory,
        error.TooLarge => .too_large,
    };
}

fn fatal(e: Doc.DeriveError, t: ?Table) noreturn {
    const what = switch (e) {
        error.OutOfMemory => "out of memory",
        error.TooLarge => "a table or pool past 4 GiB",
        error.Damaged => "stored tables that do not describe a file",
    };
    std.debug.panic("labwright_rsrc: {s} while computing {s}", .{ what, if (t) |x| @tagName(x) else "the catalog pool" });
}

/// DRAFT: The `lw_status` that `lw_parse` and `lw_parse_png` return for `e`.
pub fn status(e: Doc.ParseError) Status {
    return switch (e) {
        error.OutOfMemory => .out_of_memory,
        error.TooLarge => .too_large,
        error.NotRsrc => .not_rsrc,
        error.NoFileInside => .no_file_inside,
        error.Truncated => .truncated,
        error.Damaged => .damaged,
    };
}

/// DRAFT: What a parameter of a function is for.
const Role = union(enum) {
    /// DRAFT: A value the function reads.
    in,
    /// DRAFT: Where the function writes a result; never null.
    out,
    /// DRAFT: Where the function writes a result, or null when the caller does not want it.
    optional_out,
    /// DRAFT: The number of bytes or rows of the parameter at this index of the function.
    length_of: u8,
    /// DRAFT: The number of bytes the parameter at this index of the function can take.
    capacity_of: u8,
    /// DRAFT: An edit that the function ends.
    consumed,
};

/// DRAFT: What the C header says of a function besides its prototype: what each parameter is for and the
/// statuses it returns.
fn Signature(comptime param_count: usize) type {
    return struct {
        /// DRAFT: The Zig function the C function exposes, as a path from the root of the library, or null.
        exposes: ?[]const u8 = null,
        /// DRAFT: What each parameter is for, in order.
        roles: [param_count]Role = @splat(.in),
        /// DRAFT: The statuses the function returns other than success, when it returns one.
        statuses: []const Status = &.{},
    };
}

/// DRAFT: `path`, a path from the root of the library to a public function: a compile error otherwise.
fn exposes(comptime path: []const u8) []const u8 {
    comptime {
        var it = std.mem.splitScalar(u8, path, '.');
        var Namespace: type = lw;
        while (it.next()) |name| {
            if (!@hasDecl(Namespace, name)) @compileError(path ++ " names no public declaration of the library");
            const D = @TypeOf(@field(Namespace, name));
            if (it.peek() == null) {
                if (@typeInfo(D) != .@"fn") @compileError(path ++ " is not a function");
            } else if (D == type) Namespace = @field(Namespace, name) else @compileError(path ++ " passes through " ++ name ++ ", which is not a type");
        }
    }
    return path;
}

/// DRAFT: One field for each function of `Lib` whose name begins with `lw_`, in source order, holding its
/// `Signature`: every such function has an entry, and every entry names one.
fn Signatures(Lib: type) type {
    @setEvalBranchQuota(100_000);
    const all = @typeInfo(Lib).@"struct".decl_names;
    var n = 0;
    for (all) |name| n += @intFromBool(isFunction(Lib, name));
    var fields: [n][]const u8 = undefined;
    var types: [n]type = undefined;
    var k = 0;
    for (all) |name| {
        if (!isFunction(Lib, name)) continue;
        fields[k] = name;
        types[k] = Signature(@typeInfo(@TypeOf(@field(Lib, name))).@"fn".param_types.len);
        k += 1;
    }
    return @Struct(.auto, null, &fields, &types, &@splat(.{}));
}

fn isFunction(Lib: type, comptime name: []const u8) bool {
    return std.mem.startsWith(u8, name, "lw_") and @typeInfo(@TypeOf(@field(Lib, name))) == .@"fn";
}
