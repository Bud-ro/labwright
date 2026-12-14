#ifndef LABWRIGHT_RSRC_H
#define LABWRIGHT_RSRC_H

#include <stddef.h>
#include <stdint.h>
#ifndef __cplusplus
#if __STDC_VERSION__ < 202311L
#include <stdbool.h>
#endif
#endif

#ifdef __cplusplus
extern "C" {
#endif

/* Marks a function of the reader. The reader's own build defines it as what exports a symbol from
 * a shared library on the platform; a program that uses the reader sees it empty. */
#ifndef LW_API
#if defined(LW_BUILD) && defined(_WIN32)
#define LW_API __declspec(dllexport)
#elif defined(LW_BUILD) && defined(__GNUC__)
#define LW_API __attribute__((visibility("default")))
#else
#define LW_API
#endif
#endif

/* labwright_rsrc reads and writes the RSRC files of LabVIEW VIs, controls and libraries, and derives
 * from them what a program needs to show or convert such a file.
 *
 * The header needs C23 or C++11, because its enumerations state their underlying type. A field of a
 * row is declared with the enumeration it holds and keeps that enumeration's width.
 *
 * Comments. The comments of this header are the reader's documentation. tool/gen_docs.zig copies
 * them into lw_describe and the catalog table LW_T_ENUM_VALUE, and the bindings show them. The
 * generator relies on these rules:
 *   - A struct's or an enumeration's comment ends on the line before its typedef.
 *   - The comment of a row struct documents its table. Where several tables share one row struct,
 *     each table's comment is on its value of lw_table: the row type's name, a colon, then the text.
 *     Every other value of lw_table carries only the name of its row type.
 *   - A field's or a value's comment follows it on the same line and may continue on the lines
 *     below. A line declares at most one value that has a comment.
 *   - A run of rows, x_first and x_count, is one field named x. Its comment is on x_first.
 *   - An array member's comment begins with the names of its elements, separated by commas and ended
 *     by a colon. The rest is the comment of each element. The description gives one field per
 *     element, named for the member and the element: lw_object.bounds gives bounds_left and so on.
 *   - An enumeration whose comment begins "Bits of" is a set of flags, and its name ends in _flags.
 *   - The values of an enumeration lw_x are named LW_X_ and a name. The values of a set of flags
 *     lw_x_flags are named LW_X_FLAG_ and a name. A binding names a value by the name alone. The
 *     values of lw_table (LW_T_), of the row enumerations (LW_NO_) and LW_NONE, LW_NO_TABLE and
 *     LW_NO_FIELD are named otherwise.
 *   - A field's comment may begin with a kind that its declaration does not show: "text:" for a span
 *     of text, "undecoded:" for type LW_FIELD_TYPE_UNDECODED and "classed:" for type
 *     LW_FIELD_TYPE_CLASSED. The description drops the kind, because lw_field.type gives it.
 *   - The first sentence of a comment is a complete summary. The bindings show it alone first.
 *
 * Degrees of knowledge. Comments use these terms, each with one meaning:
 *   - "undecoded": bytes the reader carries and writes back without decoding their structure.
 *   - "classed": bytes whose kind is known, such as machine code, a digest or pixels, but which the
 *     reader does not interpret.
 *   - "role not known": a field the reader isolates and writes back but whose meaning is not known.
 *   - "not established": a reading that the evidence does not settle.
 *   - "observed": a statement about the files examined. It is not a rule, and the reader does not
 *     rely on it.
 *   - "not observed": a value that the reading of the format defines but that no examined file
 *     holds. A corpus law fails when a file holds such a value, so the mark stays true.
 * These terms are the TODO markers of the format work: a search for them lists the open questions.
 *
 * Table conventions. A comment states only where a field departs from these.
 *   - Rows. Rows are numbered from 0. A field that holds a row has its table's row type
 *     (lw_frame_row). It is named for that table (frame), for the table after a qualifier
 *     (default_frame, net_type), or for the part the row plays (parent, owner). Where that name would
 *     also name a value of a related table, it ends in _row (lw_control.label_row beside
 *     lw_object.label). A number that is not a row is never named for a table alone
 *     (lw_primitive_terminal.terminal_index).
 *   - None. A row field that can name no row holds LW_NONE and is marked LW_FIELD_FLAG_NULLABLE, and
 *     its comment says when. A row field without the mark always names a row. A narrower field that
 *     can hold no value holds all ones (LW_NO_TABLE, LW_NO_FIELD) and is marked the same way. A field
 *     that holds one row or none is a row field, never a run.
 *   - Runs. A run of rows is two members, x_first and x_count, where x names what the rows are. An
 *     empty run has x_count 0. A member named x_count with no x_first beside it is a count, not a run.
 *   - Counting. A place, index or position is counted from 0 or from 1, as its comment says. An
 *     offset (a field named offset or at, or ending in _offset or _at) counts bytes from 0, from the
 *     start that its comment names.
 *   - Rectangles. Coordinates are pixels, x to the right and y downward. A rectangle's right and
 *     bottom are one past its last column and row. A derived row holds a rectangle as left, top,
 *     right, bottom. A stored row keeps the file's order, which the member names show (rect_top,
 *     rect_left, rect_bottom, rect_right).
 *   - Byte order. Integers in rows are in the machine's byte order. Integers in the file are
 *     big-endian unless the comment of the struct, of its form or of the field says otherwise.
 *   - Bytes not understood. A stored field named for an offset n holds the bytes at offset n of the
 *     record its table reads, or of the part its name begins with: trailer_unknown_4 lies at offset 4
 *     of the trailer. An unknown_n field has a role not known. A zero_n field holds zero in every
 *     file, which a corpus law checks. A digest_n, flags_n or length_n field has a known kind and a
 *     role not known. A rectangle whose role is not known is unknown_rect_top and so on.
 *     LW_FIELD_FLAG_ROLE_UNKNOWN marks exactly the fields whose role is not known: the unknown_ and
 *     zero_ fields, and the runs and spans whose comment says "role not known". A comment on such a
 *     field says only what else is known. A field named reserved, or reserved_1, reserved_2 and so
 *     on, is padding that the file does not hold, and is zero. An undecoded field that follows or
 *     lies between what a row reads is named rest, except where a row holds two (lw_image.head,
 *     lw_metafile.header_rest).
 *   - File layout. Where a stored row's comment also says how the file encodes the row, that part
 *     follows a line "File layout:", after what the row holds. A program that only reads rows can
 *     skip it.
 */

/* Overview.
 *
 * Files. An RSRC file is a container of sections. Each section has a four-character section tag (an
 *   lw_fourcc) and an integer id. The sections of one tag form a block. A section may have a name,
 *   and may be stored compressed with zlib. lw_file describes the container and says how it is laid
 *   out; lw_section describes each section; LW_T_TAG documents every section tag the reader knows.
 *   A file may also be carried in a PNG image, which lw_parse unwraps.
 * Head rows and runs. Each section has exactly one head row: row lw_section.body of the table
 *   lw_section.body_table. A section that the reader does not read has its head row in LW_T_OPAQUE.
 *   A section that holds a whole RSRC file, such as an Express VI instance or a library member, has
 *   body_table LW_T_FILE, and lw_open gives the document inside it. A head row owns runs of rows in
 *   other tables: a heap owns its records, a type pool its types. The rows of one owner are
 *   contiguous and in file order.
 * Heaps and objects. The block diagram and the front panel are each a heap: a stream of records
 *   (LW_T_RECORD) that nest into a tree. An object record opens an object. Each object has an object
 *   id, its oid, unique within the file, and an object class; LW_T_CLASS documents the class codes of
 *   each heap. The other records inside an object are its attributes, lists and references, and
 *   LW_T_ATTRIBUTE documents their ids. LW_T_OBJECT is the tree of the objects of both heaps.
 * Types. Types are kept in type pools (LW_T_TYPE_POOL), and each type is a row of LW_T_TYPE. A type
 *   index counts the types of one pool from 0: type index i of a pool is row types_first + i. Some
 *   places hold a top-level position instead: a position counted from 1 in the pool's top-level
 *   list, whose entries are type indices. LW_T_TYPE_VIEW resolves typedefs and lists the members of
 *   clusters and the parameters of functions.
 * Flattened values. A flattened value is a value written as bytes by its type, the way the file
 *   stores default values, constants and variants. A span of flattened bytes (lw_constant.raw,
 *   lw_data_slot.value, lw_variant.data) holds exactly the bytes the file holds. The reader decodes
 *   values of the kinds lw_constant_kind names; it leaves other values undecoded.
 * Links. The links (LW_T_LINK) are the file's dependencies, such as the VIs it calls, the shared
 *   libraries it calls into and the LabVIEW classes it uses. Each has names and paths.
 * Where to start. A program that shows or converts a file needs only the derived tables, and enters
 *   them at LW_T_SUMMARY, which has one row. lw_summary.diagram and lw_summary.panel are the roots of
 *   the two object trees, lw_summary.connector is the connector pane's type, and
 *   lw_summary.version_row is the version that saved the file. The other tables to read are
 *   LW_T_CONTROL (the front panel's controls), LW_T_NODE, LW_T_TERMINAL, LW_T_WIRE and LW_T_WIRE_END
 *   (the block diagram), LW_T_CONSTANT (diagram constants and default values), LW_T_TYPE_VIEW,
 *   LW_T_LINK_NAME, LW_T_LINK_PATH, LW_T_LABEL, and LW_T_DRAW (what to paint, in order). Each of
 *   their rows names its object, a row of LW_T_OBJECT.
 * Text. A text span of a document's rows (type LW_FIELD_TYPE_TEXT) holds the bytes the file holds,
 *   in the code page lw_summary.text_encoding names. To read it as UTF-8, call
 *   lw_find(doc, LW_T_UTF8_TEXT, ((uint64_t)span.at << 32) | span.len). The row found holds the
 *   text in UTF-8. When no row is found, the text is ASCII. lw_utf8_text.utf8 and every text of a
 *   catalog row are UTF-8.
 * Pools and offsets. A span's `at` is an offset in the document's byte pool (lw_pool), not in the
 *   file. LW_T_EXTENT places stored rows in the file lw_emit writes in the LW_EMIT_FORM_INFLATED
 *   form. lw_coverage.stored_at places a section in the bytes given to lw_parse.
 * Not understood. From the largest to the smallest grain: a section with its head row in
 *   LW_T_OPAQUE (LW_T_FAULT says why when a reading failed); a field of type
 *   LW_FIELD_TYPE_UNDECODED; a field of type LW_FIELD_TYPE_CLASSED; a field marked
 *   LW_FIELD_FLAG_ROLE_UNKNOWN. LW_T_COVERAGE counts the undecoded bytes of each section, as
 *   lw_coverage.undecoded defines them. It does not count classed bytes, nor fields whose role is
 *   not known.
 * Versions. A LabVIEW version is written major.minor, as 8.6 or 10.0. lw_version.version says how a
 *   version word holds it. These versions change the layout of the file:
 *   - 8.6: one type pool per file (the VCTP section) replaces the types each section carried;
 *     a label's text is in the heap, not in a TRec section; a diagram structure's bounds are added
 *     to its children's.
 *   - 10.0: a control or diagram constant no longer names its default value in the data space by a
 *     tdOffset attribute, and most entries of the data space are blocks of the compiled data space.
 *   Link grammars change at further versions, as lw_link_slot says.
 */

#define LW_NONE UINT32_MAX /* a row, or a uint32_t that has no value */
#define LW_NO_TABLE UINT16_MAX /* a table, or a uint16_t that has no value */
#define LW_NO_FIELD UINT16_MAX /* a field index that has no value */

/* A parsed file, read through lw_rows, lw_pool and lw_find. */
typedef struct lw_doc lw_doc;
/* An edit in progress, from lw_edit_begin to lw_edit_commit or lw_edit_abort. */
typedef struct lw_edit lw_edit;
enum lw_table : uint16_t;
typedef enum lw_table lw_table;

/* The outcome of a function that can fail. The functions take and return it as an int32_t. The rows
 * of LW_T_ENUM_VALUE whose type is "lw_status" give each status's name and meaning. */
typedef enum lw_status : int32_t {
  LW_STATUS_OK = 0,             /* the call succeeded */
  LW_STATUS_NOT_RSRC,           /* the bytes are not an RSRC file, nor a PNG image that carries one */
  LW_STATUS_TOO_LARGE,          /* a size passes what the reader will allocate: see the function */
  LW_STATUS_OUT_OF_MEMORY,      /* memory ran out */
  LW_STATUS_BUFFER_TOO_SMALL,   /* lw_emit: the buffer is smaller than the file, whose size *len holds */
  LW_STATUS_INVALID_EDIT,       /* lw_edit_commit: the new tables do not describe a file, as the lw_refusal says;
                                   lw_edit_table: a table that is not stored */
  LW_STATUS_NO_FILE_INSIDE,     /* the bytes are a PNG image that carries no RSRC file */
  LW_STATUS_TRUNCATED,          /* the bytes begin as an RSRC file or a PNG image but end before the end they
                                   give themselves; bytes that are a non-empty proper prefix of the six-byte RSRC
                                   magic are truncated too */
  LW_STATUS_DAMAGED,            /* the bytes begin as an RSRC file, or a PNG image that carries one, but what
                                   follows does not hold together: an offset or count points where nothing can be,
                                   or a checksum does not match. lw_emit: stored tables that do not describe a
                                   file, which no document from lw_parse or lw_edit_commit has */
  LW_STATUS_BAD_ARGUMENT        /* a null pointer where one is needed, or a value the function does not take: see
                                   the function */
} lw_status;

/* A run of bytes in a pool: `len` bytes from offset `at`. */
typedef struct lw_span {
  uint32_t at;  /* the offset of the first byte in the pool */
  uint32_t len; /* the number of bytes */
} lw_span;

/* Four characters held in a word, the first in the high byte: LVIN is 0x4C56494E. */
typedef uint32_t lw_fourcc;

/* The bits of an IEEE single-precision float. Read it in C by copying the bits into a float. */
typedef uint32_t lw_float_bits;

/* A type code: the key of a row of LW_T_TYPE_CODE. */
typedef uint8_t lw_type_code_key;

/* A class code. With its heap, it is the key of a row of LW_T_CLASS. */
typedef uint16_t lw_class_code_key;

/* ---- Contracts ------------------------------------------------------------------------- */

/* These rules hold for every function below; a function's comment adds only what is its own.
 *
 * Out-parameters. On success a function writes every out-parameter it was given. On failure it sets
 * an out-parameter that receives a document or an edit to null, and leaves the others unchanged
 * unless its comment says otherwise.
 *
 * Null pointers. A null pointer where a function needs one is LW_STATUS_BAD_ARGUMENT. A function that
 * returns no status says what it returns instead. lw_retain, lw_release and lw_edit_abort do nothing
 * with a null pointer.
 *
 * Ownership. lw_parse and lw_edit_commit give a new document that holds one reference, which belongs
 * to the caller. lw_retain adds a reference and lw_release drops one. The last lw_release frees the
 * document. Every pointer obtained from a document (its rows, its pool, an inner document from
 * lw_open) stays valid until the document is freed. Catalog rows, the catalog pool and every pointer
 * of the description (lw_describe) are static: they stay valid for the life of the process.
 *
 * Threading. Every function may be called from any thread. lw_retain and lw_release are atomic. Any
 * number of threads may read one document at the same time, including first calls that build a
 * derived table: one thread builds it and the others wait for it. A thread must not drop the last
 * reference to a document while another thread still uses the document. An lw_edit must be used by
 * one thread at a time.
 *
 * Memory. lw_parse, lw_emit and the edit functions return LW_STATUS_OUT_OF_MEMORY when memory runs
 * out. lw_rows, lw_find and lw_pool return no status. When building a derived table or the catalog
 * table LW_T_ENUM_VALUE fails for them, because memory runs out, a table or pool would pass 4 GiB, or
 * the stored tables do not describe a file, they end the process with a message on standard error.
 * They never return a partial or empty table in place of a table they could not build.
 *
 * Cost. lw_parse reads every stored table. A derived table is built by the first call that needs it
 * and kept for the life of the document; lw_rows says which tables are built together. lw_find scans
 * the table row by row.
 */

/* ---- Reading --------------------------------------------------------------------------- */

/* Parses a file: an RSRC image, or a PNG image that carries one. On success *doc is a new document,
 * and the caller holds its one reference. The document keeps no reference to `bytes`. A null `bytes`
 * with `len` 0 is LW_STATUS_NOT_RSRC.
 *
 * Returns LW_STATUS_NOT_RSRC, LW_STATUS_NO_FILE_INSIDE, LW_STATUS_TRUNCATED or LW_STATUS_DAMAGED for
 * bytes that are not a whole RSRC file; LW_STATUS_TOO_LARGE when the RSRC image passes 4 GiB, its
 * sections inflate to more than 256 MiB in all, or its pool would pass 4 GiB;
 * LW_STATUS_OUT_OF_MEMORY; and LW_STATUS_BAD_ARGUMENT for a null `doc`, or a null `bytes` with `len`
 * above 0. On failure *doc is null.
 *
 * Bytes after the end of the RSRC image are kept as a deviation (LW_RULE_TRAILING_BYTES). A section
 * the reader cannot read does not fail the parse: its head row is in LW_T_OPAQUE. LW_T_FAULT holds a
 * row for that section when a reading was tried and failed. It holds none when the reader has no
 * reading for the section tag, or when a section of a tag that holds files holds no RSRC image. */
LW_API lw_status lw_parse(const uint8_t *bytes, size_t len, lw_doc **doc);

/* The rows of one table, and their number in *count (`count` may be null). Cast the pointer to the
 * table's row type; it is aligned for that type. A table with no rows gives null and a count of 0, as
 * do a value that is not a table and a document table asked of a null document. A catalog table
 * gives the same rows whatever `doc` is, null included.
 *
 * The first call for a derived table builds it together with the other tables of its group, and
 * first builds the groups it reads. The groups are: object and reference; summary; object_text,
 * label and text_run; structure, frame and case_range; constant and derived_word; node, terminal,
 * wire, wire_end, wire_segment, control, draw and derived_text; link_name and link_path; type_view
 * and type_member; utf8_text; coverage; extent. Building one group may build others along the way.
 * Out of memory: see Contracts. */
LW_API const void *lw_rows(const lw_doc *doc, lw_table table, uint32_t *count);

/* The byte pool that the spans of the document's rows point into, and its length in *len (`len` may
 * be null). With a null document, the catalog pool, which the spans of catalog rows point into. An
 * empty pool is a null pointer and a length of 0.
 *
 * Building a derived table may lengthen a document's pool, and the pool may then move to a new
 * address. A pointer returned earlier stays valid until the document is freed, and still holds the
 * bytes it held, but a span of a row built later may lie past its end. To read such a span, call
 * lw_pool again after lw_rows. */
LW_API const uint8_t *lw_pool(const lw_doc *doc, size_t *len);

/* The first row of `table` whose key equals `key`, or LW_NONE. The fields with lw_field.is_key make
 * the key; lw_field.is_key says how their parts combine. The tables with a key are LW_T_SECTION
 * (((uint64_t)tag << 32) | (uint32_t)id), LW_T_OBJECT (the oid), LW_T_UTF8_TEXT (the source span) and
 * the catalog tables except LW_T_PRIMITIVE_TERMINAL and LW_T_ENUM_VALUE. A value that is not a table,
 * a table without a key and a document table asked of a null document also give LW_NONE. A catalog
 * table is searched whatever `doc` is. Out of memory: see Contracts. */
LW_API uint32_t lw_find(const lw_doc *doc, lw_table table, uint64_t key);

/* The document held in a section whose lw_section.body_table is LW_T_FILE, such as an Express VI
 * instance or a library member. `section` is a row of LW_T_SECTION. Returns LW_STATUS_BAD_ARGUMENT
 * for a null `doc` or `inner` and for any other section; *inner is then null.
 *
 * The inner document belongs to the outer one and needs no release. It stays valid as long as the
 * outer document, or a document an edit made from it, is alive. Each call for one section gives the
 * same pointer. A caller that keeps the inner document longer calls lw_retain on it, and later
 * lw_release. */
LW_API lw_status lw_open(const lw_doc *doc, uint32_t section, lw_doc **inner);

/* Adds a reference to the document. */
LW_API void lw_retain(const lw_doc *doc);

/* Drops a reference to the document. The last reference dropped frees the document and every
 * pointer obtained from it. */
LW_API void lw_release(const lw_doc *doc);

/* ---- Writing --------------------------------------------------------------------------- */

/* How lw_emit writes compressed sections. */
typedef enum lw_emit_form : int32_t {
  LW_EMIT_FORM_STORED,   /* compressed sections are compressed again; the bytes may differ from those parsed */
  LW_EMIT_FORM_INFLATED  /* compressed sections, at every depth of nesting, are written inflated; the round trip
                            and LW_T_EXTENT are stated in this form */
} lw_emit_form;

/* Writes the file that the document's stored tables describe into `out`, and its size into *len
 * (`len` may be null). For a document from lw_open, writes the inner file. A PNG wrapper is not
 * written: lw_emit writes the RSRC image alone.
 *
 * When `cap` is less than the size, writes nothing to `out`, sets *len and returns
 * LW_STATUS_BUFFER_TOO_SMALL, so a first call with `cap` 0 gives the size. Returns
 * LW_STATUS_BAD_ARGUMENT for a null `doc`, for a `form` that is not a value of lw_emit_form, and for a
 * null `out` when `cap` suffices (*len is then set); LW_STATUS_TOO_LARGE when the file would pass
 * 4 GiB; LW_STATUS_DAMAGED as that status says; and LW_STATUS_OUT_OF_MEMORY.
 *
 * Round trip. Take any RSRC image x that lw_parse accepts. Its LW_EMIT_FORM_INFLATED emission is x
 * with each compressed section's stored bytes replaced by the body they inflate to. A section that
 * holds a file holds that file's own LW_EMIT_FORM_INFLATED emission, at every depth. So when no
 * section at any depth is compressed, the emission is x itself. The LW_EMIT_FORM_STORED emission need
 * not equal x, but it parses to a document whose LW_EMIT_FORM_INFLATED emission is the same. */
LW_API lw_status lw_emit(const lw_doc *doc, lw_emit_form form, uint8_t *out, size_t cap, size_t *len);

/* ---- Editing --------------------------------------------------------------------------- */

/* A rule of the format that a deviation or a refusal names. Each is the key of a row of
 * LW_T_RULE_INFO, which describes it. A rule that names bytes says what the bytes of its deviation
 * hold. */
typedef enum lw_rule : uint16_t {
  LW_RULE_HEADER_COPY,    /* the info area begins with a copy of the 32-byte file header; bytes: the copy the file
                             holds */
  LW_RULE_RESERVED_WORDS, /* the three words after the header copy are 0, 0 and 32; bytes: the 12 bytes the file
                             holds */
  LW_RULE_DATA_SIZE,      /* the header's data size is the info offset less the data offset; bytes: the word the
                             file holds */
  LW_RULE_DATA_LEAD,      /* the first section of the data area starts at the data offset; bytes: what lies before
                             it */
  LW_RULE_TRAILING_BYTES, /* the file ends where the info area ends; bytes: what follows it */
  LW_RULE_SECTION_GAP,    /* a section's stored bytes are followed by zero bytes up to the next multiple of 4;
                             bytes: what follows them up to the next section or the info area */
  LW_RULE_DESCRIPTOR_WORD8, /* the word at offset 8 of a section descriptor is zero; bytes: the word the file holds */
  LW_RULE_DESCRIPTOR_WORD16, /* the word at offset 16 of a section descriptor is zero; bytes: the word the file
                                holds */
  LW_RULE_HEAP_LENGTH,    /* a heap begins with its body length less 4; bytes: the word the file holds */
  LW_RULE_TYPE_LENGTH,    /* a type descriptor begins with its own length; bytes: the word the file holds, which
                             for a base nested in a typedef exceeds its extent */
  LW_RULE_LINK_COUNT,     /* a link list's entry count is the number of links it holds; bytes: the count the file
                             holds where the walk stopped early */
  LW_RULE_LINK_TERMINATOR, /* a link list ends with the word 3; bytes: the word the file holds */
  LW_RULE_ROW_RANGE,      /* every row a field names lies inside its table */
  LW_RULE_SPAN_RANGE,     /* every span lies inside the pool */
  LW_RULE_TABLE_CODE,     /* a table field names a table that can hold the row */
  LW_RULE_BOOLEAN,        /* every boolean field holds 0 or 1 */
  LW_RULE_FILE_ROW,       /* LW_T_FILE has exactly one row */
  LW_RULE_BLOCK_ORDER,    /* the sections of one tag are contiguous */
  LW_RULE_DATA_ORDER,     /* data_order numbers the sections 0 to n-1 */
  LW_RULE_NAME_ORDER,     /* name_order numbers the named sections 0 to n-1, and an unnamed section has an empty
                             name */
  LW_RULE_SECTION_BODY,   /* each head row belongs to exactly one section and names it back */
  LW_RULE_DEVIATION_TARGET, /* a deviation names a row of its rule's table, with bytes of the rule's size */
  LW_RULE_HEAP_RECORDS,   /* the heaps, then the c heaps, own consecutive runs of records in section order */
  LW_RULE_RECORD_SCOPE,   /* scopes nest, and only an unclosed scope's record lies open at the end of its heap */
  LW_RULE_RECORD_FORM,    /* a record's fields can be written as one record form */
  LW_RULE_ITEM_FORM,      /* an item's kind and value fit the list that holds it */
  LW_RULE_TYPED_FORM,     /* the rows of a typed section can be written as its body */
  LW_RULE_C_HEAP_VALUES   /* a c heap holds one value per object or reference whose oid tag 0xfd stands bare, and
                             four per number of no bytes whose id is 0x1f, 0x22, 0x23, 0x2d, 0x4a, 0x4c, 0x5f,
                             0x7a, 0x87, 0x8b, 0xd6, 0x10d, 0x129, 0x163 or 0x164 */
} lw_rule;

/* Why lw_edit_commit refused: the first rule it found broken, and where. */
typedef struct lw_refusal {
  lw_table table;        /* the table of the row that breaks the rule */
  uint16_t field_index;  /* the field that breaks it, an index into lw_describe(table)->fields */
  uint32_t row;          /* the row that breaks it */
  lw_rule rule;          /* the rule */
  uint16_t reserved;     /* zero */
} lw_refusal;

/* Starts an edit that makes a new document from `base`. On success *edit is the edit, and it holds a
 * reference to `base`, so the caller may release `base` before the edit ends. Returns
 * LW_STATUS_BAD_ARGUMENT for a null `base` or `edit` and LW_STATUS_OUT_OF_MEMORY; *edit is then null.
 *
 * An edit replaces whole stored tables. lw_edit_commit or lw_edit_abort ends it, and nothing may use
 * it after that. Every table that is not replaced is shared between `base` and the new document.
 * Replacing a table renumbers its rows: the caller replaces every other table whose rows refer into it
 * with rows that use the new numbers. A document from lw_open may be the base, but the new document
 * is a file of its own: the edit does not change the outer document. */
LW_API lw_status lw_edit_begin(const lw_doc *base, lw_edit **edit);

/* Adds `len` bytes to the pool of the new document, and sets *at to where they lie. The new pool
 * begins with the stored bytes of the base's pool, so spans of the base's stored rows stay valid in
 * the new document. Returns LW_STATUS_BAD_ARGUMENT for a null `edit` or `at`, or a null `bytes` with
 * `len` above 0; LW_STATUS_TOO_LARGE when the pool would pass 4 GiB; and LW_STATUS_OUT_OF_MEMORY.
 * After a failure, lw_edit_commit returns the same status. */
LW_API lw_status lw_edit_bytes(lw_edit *edit, const uint8_t *bytes, size_t len, lw_span *at);

/* Replaces one stored table with `count` rows copied from `rows`. A later call for the same table
 * replaces the rows again. Returns LW_STATUS_INVALID_EDIT for a `table` that is not a stored table;
 * LW_STATUS_BAD_ARGUMENT for a null `edit`, or a null `rows` with `count` above 0;
 * LW_STATUS_TOO_LARGE when the rows would pass 4 GiB; and LW_STATUS_OUT_OF_MEMORY. A failed call
 * leaves the edit as it was. Write zero in every reserved field. */
LW_API lw_status lw_edit_table(lw_edit *edit, lw_table table, const void *rows, uint32_t count);

/* Checks the new tables and makes the new document, then ends the edit whether it succeeds or not.
 * The check covers every row and span in range, every count consistent and every rule of the format
 * that the stored tables must satisfy. On success *doc is the new document, and the caller holds its
 * one reference; `base` is unchanged either way. Replacing LW_T_SECTION drops the base's rows of
 * LW_T_FAULT, which describe the base's sections.
 *
 * Returns LW_STATUS_INVALID_EDIT when a rule is broken, and then writes the first broken rule to
 * *refusal (`refusal` may be null; it is written for no other status); LW_STATUS_BAD_ARGUMENT for a
 * null `edit` or `doc` (the edit, if given, is ended); the status of a failed lw_edit_bytes; and
 * LW_STATUS_OUT_OF_MEMORY. On failure *doc is null. */
LW_API lw_status lw_edit_commit(lw_edit *edit, lw_doc **doc, lw_refusal *refusal);

/* Ends the edit without making a document, and releases its reference to the base. Must not be called
 * after lw_edit_commit, which has already ended the edit. */
LW_API void lw_edit_abort(lw_edit *edit);

/* ---- Describing ------------------------------------------------------------------------ */

/* The layer of a table: where its rows come from. */
typedef enum lw_layer : uint8_t {
  LW_LAYER_STORED,  /* what the file says and nothing else can give; lw_emit writes the file from these tables
                       alone */
  LW_LAYER_DERIVED, /* what the stored tables mean, built by the reader when first asked for; lw_emit never
                       reads them */
  LW_LAYER_CATALOG  /* what the reader knows without a file: class names, attribute names, built-in functions;
                       read with any document, null included */
} lw_layer;

/* How a field's bytes are read. */
typedef enum lw_field_type : uint8_t {
  LW_FIELD_TYPE_U8,     /* uint8_t */
  LW_FIELD_TYPE_U16,    /* uint16_t */
  LW_FIELD_TYPE_U32,    /* uint32_t */
  LW_FIELD_TYPE_U64,    /* uint64_t */
  LW_FIELD_TYPE_I16,    /* int16_t */
  LW_FIELD_TYPE_I32,    /* int32_t */
  LW_FIELD_TYPE_I64,    /* int64_t */
  LW_FIELD_TYPE_F32,    /* float, or lw_float_bits */
  LW_FIELD_TYPE_F64,    /* double */
  LW_FIELD_TYPE_FOURCC, /* an lw_fourcc; with lw_field.refers, a key of that catalog table */
  LW_FIELD_TYPE_TABLE,  /* a uint16_t table number that says which table another field of the row, of type
                           LW_FIELD_TYPE_ROW and refers LW_NO_TABLE, names a row of */
  LW_FIELD_TYPE_TABLE_ID, /* a uint16_t table number that no other field depends on */
  LW_FIELD_TYPE_SPAN,   /* an lw_span of bytes whose meaning the field's comment states */
  LW_FIELD_TYPE_UNDECODED, /* an lw_span of undecoded bytes */
  LW_FIELD_TYPE_TEXT,   /* an lw_span of text. With lw_field.refers (LW_T_UTF8_TEXT), the bytes the file holds,
                           in the code page lw_summary.text_encoding names: the row lw_find gives for the span
                           holds them in UTF-8, read as Windows-1252 where they are not valid in that code page,
                           and a text with no row is ASCII. Without lw_field.refers, UTF-8 */
  LW_FIELD_TYPE_ROW,    /* a uint32_t row of the table lw_field.refers names, or LW_NONE where the field is marked
                           LW_FIELD_FLAG_NULLABLE */
  LW_FIELD_TYPE_ROWS,   /* a run: the two members x_first and x_count, a uint32_t first row and a uint32_t count,
                           in the table lw_field.refers names */
  LW_FIELD_TYPE_CODE,   /* an unsigned integer of lw_field.size bytes whose values are keys of the catalog table
                           lw_field.refers names; that table need not hold every value */
  LW_FIELD_TYPE_CLASSED, /* an lw_span of classed bytes, whose kind the field's comment states */
  LW_FIELD_TYPE_BOOL    /* an unsigned integer of lw_field.size bytes, 0 for false and 1 for true: a bool of one
                           byte, or a uint16_t or uint32_t */
} lw_field_type;

/* Bits of lw_field.flags. */
typedef enum lw_field_flags : uint16_t {
  LW_FIELD_FLAG_NULLABLE = 1, /* the field holds all ones (LW_NONE, LW_NO_TABLE, LW_NO_FIELD) when it has no value;
                                 a row field among them can name no row */
  LW_FIELD_FLAG_OPEN = 2,     /* the enumeration in lw_field.values names some, not all, of the values the field
                                 holds */
  LW_FIELD_FLAG_SORTED = 4,   /* the rows are in non-decreasing order of this field, so the rows that hold one value
                                 of it are found by bisection */
  LW_FIELD_FLAG_ROLE_UNKNOWN = 8 /* a field of a stored table whose role is not known; lw_coverage does not count it
                                    undecoded */
} lw_field_flags;

/* One meaning of a field whose meaning depends on its selector. The case holds when the selector's
 * value, masked by `mask`, equals `value`. A case of type LW_FIELD_TYPE_ROWS or LW_FIELD_TYPE_SPAN reads
 * this field and the field after it as one: first and count, or at and len. */
typedef struct lw_case {
  uint32_t value;   /* the selector's value, after the mask, for which the case holds */
  uint32_t mask;    /* the bits of the selector the case looks at */
  lw_field_type type; /* the field's type when the case holds */
  uint8_t reserved; /* zero */
  lw_table refers;  /* as lw_field.refers, for that type */
} lw_case;

/* One field of a table's row. An array member is described as one field per element, as the comment
 * rules above say: lw_object.bounds is bounds_left, bounds_top, bounds_right and bounds_bottom. */
typedef struct lw_field {
  const char *name; /* the field's name; a run's name without _first and _count */
  const char *doc;  /* the field's comment in this header, without its kind */
  uint16_t offset;  /* in bytes from the start of the row */
  uint16_t size;    /* in bytes */
  lw_field_type type; /* how its bytes are read */
  uint8_t is_key;   /* 0 when the field is no part of the table's key; otherwise its part's number, from 1. The key
                       lw_find matches places part 1 in the lowest bits and each later part directly above the one
                       before, each as wide as its field. An integer part is its bits as stored; a span part is
                       ((uint64_t)at << 32) | len */
  lw_table refers;  /* the table a field of type LW_FIELD_TYPE_ROW, LW_FIELD_TYPE_ROWS, LW_FIELD_TYPE_CODE,
                       LW_FIELD_TYPE_FOURCC or LW_FIELD_TYPE_TEXT refers to, as the type says; otherwise LW_NO_TABLE */
  const char *values; /* the enumeration whose values an integer field holds, by the name LW_T_ENUM_VALUE gives
                         it; null when it holds none */
  lw_field_flags flags; /* what else holds of the field */
  uint16_t case_count; /* how many cases `cases` holds */
  const char *selector; /* the name of the field of the same row that this field's meaning depends on, or null.
                           The first of `cases` that holds gives this field's type and refers. When none holds:
                           1. a field of type LW_FIELD_TYPE_ROW whose refers is LW_NO_TABLE names a row of the
                              table its selector, a field of type LW_FIELD_TYPE_TABLE, names;
                           2. a field of type LW_FIELD_TYPE_CODE is the first part of a catalog key, and its
                              selector holds the next part (lw_object.class_code and lw_object.heap);
                           3. any other field holds nothing, which is 0 or all ones */
  const lw_case *cases; /* the cases, in the order they are tried */
} lw_field;

/* One table and the fields of its row. */
typedef struct lw_table_info {
  const char *table;      /* the table, as its LW_T_ constant spells it in lower case: "derived_word" */
  const char *name;       /* its row type: "lw_word" */
  const char *doc;        /* the table's comment in this header */
  const lw_field *fields; /* its fields, in the order of the row's members */
  uint16_t field_count;   /* how many fields `fields` holds */
  uint16_t row_size;      /* the size of a row in bytes */
  lw_layer layer;         /* where its rows come from */
  uint8_t placed_fields;  /* 1 when LW_T_EXTENT may place single fields of this table's rows, 0 when it places
                             only whole rows */
} lw_table_info;

/* The description of one table, or null when `table` is not a table. The description and the catalog
 * table LW_T_ENUM_VALUE are enough to generate a binding for another language, or to build one at run
 * time, without this header. A binding can check its row layouts against row_size. */
LW_API const lw_table_info *lw_describe(lw_table table);

/* The number of tables: one more than the last value of lw_table. */
LW_API uint16_t lw_table_count(void);

/* ======================================================================================== */
/* Tables                                                                                     */
/* ======================================================================================== */

/* Every table, by number. Each value's comment names its row type. Every row type is a struct without
 * padding, laid out the same on every platform, whatever the table's layer. */
typedef enum lw_table : uint16_t {
  /* STORED: the container */
  LW_T_FILE,          /* lw_file */
  LW_T_SECTION,       /* lw_section */
  LW_T_OPAQUE,        /* lw_opaque */
  LW_T_DEVIATION,     /* lw_deviation */
  LW_T_WORD,          /* lw_word: lists of numbers owned by rows of stored tables */
  LW_T_TEXT,          /* lw_text: lists of texts owned by rows of stored tables */

  /* STORED: the heaps (block diagram and front panel) */
  LW_T_HEAP,          /* lw_heap */
  LW_T_RECORD,        /* lw_record */
  LW_T_ITEM,          /* lw_item */

  /* STORED: types and data */
  LW_T_TYPE_POOL,     /* lw_type_pool */
  LW_T_TYPE,          /* lw_type */
  LW_T_TYPE_MAP,      /* lw_type_map */
  LW_T_TYPE_MAP_ENTRY, /* lw_type_map_entry */
  LW_T_HEAP_TYPE_LIST,    /* lw_heap_type_list */
  LW_T_DATA_SPACE,    /* lw_data_space */
  LW_T_DATA_SLOT,     /* lw_data_slot */

  /* STORED: link info */
  LW_T_LINK_LIST,     /* lw_link_list */
  LW_T_LINK,          /* lw_link */
  LW_T_LINK_PART,     /* lw_link_part */

  /* STORED: declared sections */
  LW_T_TEXT_BLOCK,    /* lw_text_block */
  LW_T_NUMBER_BLOCK,  /* lw_number_block */
  LW_T_NUMBER_RECORD, /* lw_number_record */
  LW_T_DIGEST,        /* lw_digest */
  LW_T_VERSION,       /* lw_version */
  LW_T_SAVE_RECORD,   /* lw_save_record */
  LW_T_HISTORY,       /* lw_history */
  LW_T_FONT_TABLE,    /* lw_font_table */
  LW_T_FONT,          /* lw_font */
  LW_T_TYPE_REF,      /* lw_type_ref */
  LW_T_ICON,          /* lw_icon */
  LW_T_IMAGE,         /* lw_image */
  LW_T_PICTURE,       /* lw_picture */
  LW_T_PICTURE_CHUNK, /* lw_picture_chunk */
  LW_T_CODE,          /* lw_code */
  LW_T_CODE_REGION,   /* lw_code_region */
  LW_T_CODE_IMPORT,   /* lw_code_import */
  LW_T_CODE_FIXUP,    /* lw_code_fixup */
  LW_T_TAG_STORE,     /* lw_tag_store */
  LW_T_TAG_ENTRY,     /* lw_tag_entry */
  LW_T_VARIANT,       /* lw_variant */
  LW_T_ICON_EDIT,     /* lw_icon_edit */
  LW_T_ICON_LAYER,    /* lw_icon_layer */
  LW_T_PRINT,         /* lw_print */
  LW_T_METAFILE,      /* lw_metafile */
  LW_T_METAFILE_RECORD, /* lw_metafile_record */
  LW_T_TEXT_RECORD,   /* lw_text_record */
  LW_T_C_HEAP,        /* lw_c_heap */
  LW_T_DIRECTORY,     /* lw_directory */
  LW_T_DIRECTORY_ENTRY, /* lw_directory_entry */

  /* DERIVED */
  LW_T_FAULT,         /* lw_fault */
  LW_T_OBJECT,        /* lw_object */
  LW_T_REFERENCE,     /* lw_reference */
  LW_T_EXTENT,        /* lw_extent */
  LW_T_NODE,          /* lw_node */
  LW_T_TERMINAL,      /* lw_terminal */
  LW_T_WIRE,          /* lw_wire */
  LW_T_WIRE_END,      /* lw_wire_end */
  LW_T_WIRE_SEGMENT,  /* lw_wire_segment */
  LW_T_STRUCTURE,     /* lw_structure */
  LW_T_FRAME,         /* lw_frame */
  LW_T_CASE_RANGE,    /* lw_case_range */
  LW_T_CONSTANT,      /* lw_constant */
  LW_T_CONTROL,       /* lw_control */
  LW_T_DRAW,          /* lw_draw */
  LW_T_DERIVED_WORD,  /* lw_word: lists of numbers owned by rows of derived tables */
  LW_T_DERIVED_TEXT,  /* lw_text: lists of texts owned by rows of derived tables */
  LW_T_LINK_NAME,     /* lw_link_name */
  LW_T_LINK_PATH,     /* lw_link_path */
  LW_T_TYPE_VIEW,     /* lw_type_view */
  LW_T_TYPE_MEMBER,   /* lw_type_member */
  LW_T_SUMMARY,       /* lw_summary */
  LW_T_UTF8_TEXT,     /* lw_utf8_text */
  LW_T_COVERAGE,      /* lw_coverage */
  LW_T_OBJECT_TEXT,   /* lw_object_text */
  LW_T_LABEL,         /* lw_label */
  LW_T_TEXT_RUN,      /* lw_text_run */

  /* CATALOG */
  LW_T_TAG,           /* lw_tag */
  LW_T_CLASS,         /* lw_class */
  LW_T_ATTRIBUTE,     /* lw_attribute */
  LW_T_TYPE_CODE,     /* lw_type_code */
  LW_T_REFNUM_KIND,   /* lw_named_code: what the reader knows of each kind of refnum type */
  LW_T_MEASURE_FLAVOR, /* lw_named_code: what the reader knows of each flavor of measurement type */
  LW_T_PRIMITIVE,     /* lw_primitive */
  LW_T_PRIMITIVE_TERMINAL, /* lw_primitive_terminal */
  LW_T_RULE_INFO,          /* lw_rule_info */
  LW_T_ENUM_VALUE,          /* lw_enum_value */

  LW_T_COUNT_
} lw_table;

/* A row of one table, by the table it is a row of: a field of type lw_frame_row holds a row of
 * LW_T_FRAME, or LW_NONE. Each is an enumeration of one value, LW_NONE, so that it indexes rows as an
 * integer does while a compiler can tell the rows of two tables apart and warn when one is used where
 * the other is expected. There is one for each table some field refers to. The first row of a run
 * (x_first) has the row type of the run's table. */
typedef enum lw_section_row : uint32_t { LW_NO_SECTION = LW_NONE } lw_section_row;
typedef enum lw_word_row : uint32_t { LW_NO_WORD = LW_NONE } lw_word_row;
typedef enum lw_text_row : uint32_t { LW_NO_TEXT = LW_NONE } lw_text_row;
typedef enum lw_record_row : uint32_t { LW_NO_RECORD = LW_NONE } lw_record_row;
typedef enum lw_type_pool_row : uint32_t { LW_NO_TYPE_POOL = LW_NONE } lw_type_pool_row;
typedef enum lw_type_row : uint32_t { LW_NO_TYPE = LW_NONE } lw_type_row;
typedef enum lw_type_map_entry_row : uint32_t { LW_NO_TYPE_MAP_ENTRY = LW_NONE } lw_type_map_entry_row;
typedef enum lw_data_slot_row : uint32_t { LW_NO_DATA_SLOT = LW_NONE } lw_data_slot_row;
typedef enum lw_link_row : uint32_t { LW_NO_LINK = LW_NONE } lw_link_row;
typedef enum lw_link_part_row : uint32_t { LW_NO_LINK_PART = LW_NONE } lw_link_part_row;
typedef enum lw_number_record_row : uint32_t { LW_NO_NUMBER_RECORD = LW_NONE } lw_number_record_row;
typedef enum lw_version_row : uint32_t { LW_NO_VERSION = LW_NONE } lw_version_row;
typedef enum lw_font_row : uint32_t { LW_NO_FONT = LW_NONE } lw_font_row;
typedef enum lw_picture_row : uint32_t { LW_NO_PICTURE = LW_NONE } lw_picture_row;
typedef enum lw_picture_chunk_row : uint32_t { LW_NO_PICTURE_CHUNK = LW_NONE } lw_picture_chunk_row;
typedef enum lw_code_region_row : uint32_t { LW_NO_CODE_REGION = LW_NONE } lw_code_region_row;
typedef enum lw_code_import_row : uint32_t { LW_NO_CODE_IMPORT = LW_NONE } lw_code_import_row;
typedef enum lw_code_fixup_row : uint32_t { LW_NO_CODE_FIXUP = LW_NONE } lw_code_fixup_row;
typedef enum lw_tag_entry_row : uint32_t { LW_NO_TAG_ENTRY = LW_NONE } lw_tag_entry_row;
typedef enum lw_variant_row : uint32_t { LW_NO_VARIANT = LW_NONE } lw_variant_row;
typedef enum lw_icon_edit_row : uint32_t { LW_NO_ICON_EDIT = LW_NONE } lw_icon_edit_row;
typedef enum lw_icon_layer_row : uint32_t { LW_NO_ICON_LAYER = LW_NONE } lw_icon_layer_row;
typedef enum lw_metafile_record_row : uint32_t { LW_NO_METAFILE_RECORD = LW_NONE } lw_metafile_record_row;
typedef enum lw_directory_entry_row : uint32_t { LW_NO_DIRECTORY_ENTRY = LW_NONE } lw_directory_entry_row;
typedef enum lw_object_row : uint32_t { LW_NO_OBJECT = LW_NONE } lw_object_row;
typedef enum lw_node_row : uint32_t { LW_NO_NODE = LW_NONE } lw_node_row;
typedef enum lw_terminal_row : uint32_t { LW_NO_TERMINAL = LW_NONE } lw_terminal_row;
typedef enum lw_wire_row : uint32_t { LW_NO_WIRE = LW_NONE } lw_wire_row;
typedef enum lw_wire_end_row : uint32_t { LW_NO_WIRE_END = LW_NONE } lw_wire_end_row;
typedef enum lw_wire_segment_row : uint32_t { LW_NO_WIRE_SEGMENT = LW_NONE } lw_wire_segment_row;
typedef enum lw_structure_row : uint32_t { LW_NO_STRUCTURE = LW_NONE } lw_structure_row;
typedef enum lw_frame_row : uint32_t { LW_NO_FRAME = LW_NONE } lw_frame_row;
typedef enum lw_case_range_row : uint32_t { LW_NO_CASE_RANGE = LW_NONE } lw_case_range_row;
typedef enum lw_constant_row : uint32_t { LW_NO_CONSTANT = LW_NONE } lw_constant_row;
typedef enum lw_control_row : uint32_t { LW_NO_CONTROL = LW_NONE } lw_control_row;
typedef enum lw_derived_word_row : uint32_t { LW_NO_DERIVED_WORD = LW_NONE } lw_derived_word_row;
typedef enum lw_derived_text_row : uint32_t { LW_NO_DERIVED_TEXT = LW_NONE } lw_derived_text_row;
typedef enum lw_type_member_row : uint32_t { LW_NO_TYPE_MEMBER = LW_NONE } lw_type_member_row;
typedef enum lw_label_row : uint32_t { LW_NO_LABEL = LW_NONE } lw_label_row;
typedef enum lw_text_run_row : uint32_t { LW_NO_TEXT_RUN = LW_NONE } lw_text_run_row;
typedef enum lw_item_row : uint32_t { LW_NO_ITEM = LW_NONE } lw_item_row;
typedef enum lw_image_row : uint32_t { LW_NO_IMAGE = LW_NONE } lw_image_row;

/* ---- DERIVED: where to start ----------------------------------------------------------- */

/* The code page of a document's texts. A file holds its texts as bytes in the code page of the
 * machine that saved it, and names that code page nowhere. These are the code pages the reader can
 * take a document's texts to be in. */
typedef enum lw_text_encoding : uint32_t {
  LW_TEXT_ENCODING_WINDOWS_1252, /* code page 1252 */
  LW_TEXT_ENCODING_SHIFT_JIS,    /* code page 932 */
  LW_TEXT_ENCODING_GBK,          /* code page 936 */
  LW_TEXT_ENCODING_BIG5,         /* code page 950 */
  LW_TEXT_ENCODING_EUC_KR,       /* code page 949 */
  LW_TEXT_ENCODING_UTF_8         /* UTF-8 */
} lw_text_encoding;

/* Why the reader takes a document's texts to be in the code page it names. */
typedef enum lw_text_encoding_basis : uint32_t {
  LW_TEXT_ENCODING_BASIS_ASCII,    /* no text holds a byte of 0x80 or more; the code page is Windows-1252 */
  LW_TEXT_ENCODING_BASIS_REGION,   /* lw_save_record.region names a locale */
  LW_TEXT_ENCODING_BASIS_PLATFORM, /* the platform of the font table is one whose texts are UTF-8 */
  LW_TEXT_ENCODING_BASIS_FONT,     /* a font of the font table has a name that belongs to one locale */
  LW_TEXT_ENCODING_BASIS_DETECTED  /* a guess from the bytes of the texts */
} lw_text_encoding_basis;

/* The file at a glance; one row. */
typedef struct lw_summary {
  lw_span name;             /* text: the file's name, as the file records it; empty for a library (LVAR) */
  lw_span title;            /* text: its window title; empty when it has none, and for a library */
  lw_version_row version_row;   /* the version of LabVIEW that saved the file, or LW_NONE */
  lw_derived_text_row libraries_first; /* the LabVIEW libraries that own the file, outermost first. For a
                               document nested in a VI: the VI's libraries, then the VI's name, then the text
                               "Instance" */
  uint32_t libraries_count;
  lw_object_row diagram;    /* the root of its main block diagram, or LW_NONE */
  lw_object_row panel;      /* the root of its main front panel, or LW_NONE */
  lw_text_encoding text_encoding; /* the code page its texts are taken to be in */
  lw_text_encoding_basis text_encoding_basis; /* why the reader takes that code page */
  lw_type_row connector;    /* the type its CONP section names. For a file whose save record's kind is not
                               LW_VI_KIND_CONTROL, LW_VI_KIND_GLOBAL or LW_VI_KIND_POLYMORPHIC, it is a function
                               type: the members of its view (LW_T_TYPE_VIEW) are the slots of the connector pane,
                               in order. For those three kinds it is not a function type and resolves to none.
                               LW_NONE when the file has no CONP section that names a type, and for a library */
} lw_summary;

/* How lw_object.carries is known. */
typedef enum lw_carries_basis : uint8_t {
  LW_CARRIES_BASIS_UNKNOWN,     /* nothing says; `carries` is 0 */
  LW_CARRIES_BASIS_TYPE,        /* from the object's type */
  LW_CARRIES_BASIS_EVIDENCE,    /* the object has no type; from the records it holds: a format string, a path,
                                   items, a symbol */
  LW_CARRIES_BASIS_CATALOG      /* nothing in the file says; from what the reader knows of the built-in function
                                   that produces it */
} lw_carries_basis;

/* What part an object class plays in the tree. */
typedef enum lw_class_role : uint8_t {
  LW_CLASS_ROLE_UNKNOWN,           /* not known */
  LW_CLASS_ROLE_ROOT,              /* the root of a diagram or panel */
  LW_CLASS_ROLE_STRUCTURE,         /* a structure: a loop, a case structure, a sequence */
  LW_CLASS_ROLE_FRAME,             /* a frame of a structure, or the top frame of a diagram */
  LW_CLASS_ROLE_NODE,              /* a node of a diagram */
  LW_CLASS_ROLE_TERMINAL,          /* a terminal */
  LW_CLASS_ROLE_TERMINAL_CLUSTER,  /* a group of terminals */
  LW_CLASS_ROLE_WIRE,              /* a wire or a part of one */
  LW_CLASS_ROLE_DECORATION,        /* a decoration */
  LW_CLASS_ROLE_PANE,              /* a pane */
  LW_CLASS_ROLE_CONTAINER,         /* a container of other objects */
  LW_CLASS_ROLE_CONTROL,           /* a control or indicator */
  LW_CLASS_ROLE_PART               /* a part of another object */
} lw_class_role;

/* Which heap an object belongs to. */
typedef enum lw_heap_kind : uint8_t {
  LW_HEAP_KIND_DIAGRAM,        /* the block diagram: the heap of a BDHb section, or of a BDHc section */
  LW_HEAP_KIND_PANEL           /* the front panel: the heap of an FPHb section, or of an FPHc section */
} lw_heap_kind;

/* Bits of lw_object.flags and lw_terminal.part_flags whose meaning is known. A bit means what its name
 * says only on the kind of object its comment names. */
typedef enum lw_object_flags : uint32_t {
  LW_OBJECT_FLAG_INDICATOR = 0x1,              /* a control that shows a value and takes none. On the part that
                                                  draws a terminal (lw_terminal.part_flags), it is observed set where
                                                  the terminal gives its wire's value, as on terminals named "error
                                                  out", and clear where the terminal takes it */
  LW_OBJECT_FLAG_LABEL_HIDDEN = 0x8,           /* the object's label is hidden */
  LW_OBJECT_FLAG_LABEL_NO_BACKING = 0x800,     /* the object's label is drawn without its backing box */
  LW_OBJECT_FLAG_INPUT = 0x4000,               /* a terminal that takes its wire's value. A terminal with this bit
                                                  whose drawing part has LW_OBJECT_FLAG_INDICATOR gives its value
                                                  instead, and is never wired */
  LW_OBJECT_FLAG_SINK = 0x8000,                /* a terminal that takes its wire's value */
  LW_OBJECT_FLAG_CONCATENATE = 0x10000,        /* on Build Array: the inputs are joined; on a loop condition: stop if
                                                  true. On a Bundle or Unbundle By Name node (class 0x63), it is
                                                  observed set on Unbundle By Name and clear on Bundle By Name, with
                                                  exceptions */
  LW_OBJECT_FLAG_BIT20 = 0x100000,             /* on a tunnel, together with LW_OBJECT_FLAG_BIT21: the tunnel is drawn
                                                  with a center dot (LW_DRAW_FLAG_CENTER_DOT); alone, not established */
  LW_OBJECT_FLAG_BIT21 = 0x200000,             /* on a tunnel, together with LW_OBJECT_FLAG_BIT20: the tunnel is drawn
                                                  with a center dot; alone, not established */
  LW_OBJECT_FLAG_CONVERT_LEGACY = 0x400000,    /* convert legacy */
  LW_OBJECT_FLAG_GLYPH_HIDDEN = 0x800000,      /* a terminal drawn without its glyph */
  LW_OBJECT_FLAG_TUNNEL_HOLLOW = 0x1000000,    /* on a tunnel: the tunnel is drawn hollow (LW_DRAW_FLAG_HOLLOW) */
  LW_OBJECT_FLAG_CASE_INSENSITIVE = 0x1000000, /* the same bit on a case structure: Case Insensitive Match of
                                                  string selector values. It is also observed set on case structures
                                                  whose selector values are all numbers, and on some with none */
  LW_OBJECT_FLAG_READ_LINES = 0x4000000        /* read lines */
} lw_object_flags;

/* One object of a diagram or a panel: a node, a wire, a terminal, a control, a label. The key is the
 * oid, which is unique across both heaps of a file.
 *
 * Rows are in the order the heaps hold the objects. So an object's descendants are the rows after it
 * up to `end`, and its children are found by starting at the row after it and stepping to each
 * child's `end`. The rows of one heap ascend by `record`, so the object a record opens is found by
 * bisection. */
typedef struct lw_object {
  uint32_t oid;           /* the object id */
  lw_record_row record;   /* the record that opens it */
  lw_object_row parent;   /* its parent, or LW_NONE at the root */
  uint32_t end;           /* one past its last descendant */
  lw_class_code_key class_code; /* its class code, which with `heap` is the key of its row of LW_T_CLASS */
  lw_heap_kind heap;      /* the heap it belongs to */
  lw_class_role role;     /* the role of its class, after the rules that give a role to a class of unknown role */
  lw_object_flags flags;  /* its objFlags attribute, 0 when it has none */
  int32_t bounds[4];      /* left, top, right, bottom: in the coordinates of its diagram or panel. These are the
                             bounds the file records for the object, added to those of its bounded ancestors. A
                             label's bounds are added to its owner's, and a flat sequence frame holder's to the
                             sequence's.
                             On a panel:
                             1. The outermost panes lie at 0, 0, and the position they record is not applied, so
                                panel coordinates are those of the window's content. An outermost pane's parent is
                                the panel root frame (class 0x4c), the child of lw_summary.panel that holds them.
                             2. An object of a pane's member list (list 0x14e) lies at the pane's top left, plus
                                the bounds it records, plus the pane's origin (attribute 0xd0: top, then left; 0, 0
                                when absent). In the pane of a cluster, it also adds the tops and lefts that the
                                pane and its ancestors record, up to the first ancestor that records none.
                             3. A free label (class 0xa) of a member list keeps that place. The decorations (class
                                0x9) and free labels of an outermost pane's member list also add that pane's
                                recorded top left.
                             Most members so placed are observed inside their pane; the placement of the others is
                             undecoded.
                             On a diagram:
                             1. The bounded objects of a pane's member list (list 0x14e), except its decorations
                                (class 0x9), are moved together with what they hold, so that the least of their
                                tops and the least of their lefts are the pane's. Decorations are not moved.
                             2. Members of panes of 32 by 32 or 16 by 10, observed to be panes of clusters shown as
                                icons, often lie outside them; the flag that says so is undecoded. Nothing under a
                                member that lies outside its diagram pane has an lw_draw row.
                             3. In files saved before LabVIEW 8.6, a structure's bounds are not added to its
                                children's: they share its space.
                             4. An attachment arrow (class 0x177) records bounds relative to the top left of the
                                label whose attachment reference (0x28a) names it, and these bounds do not apply
                                that. The arrow has no lw_draw row of its own: the label's LW_DRAW_PART_ARROW row
                                draws it.
                             Document bounds (opcode 0x5f) are not applied */
  uint16_t has_bounds;    /* 1 when the file records bounds for it; they may be empty, as a wire's are */
  lw_type_code_key carries; /* key of LW_T_TYPE_CODE: the kind of data it holds or shows when carries_basis is not
                             LW_CARRIES_BASIS_UNKNOWN; otherwise 0 */
  lw_carries_basis carries_basis; /* how `carries` is known */
  uint32_t depth;         /* how many objects enclose it */
  lw_span label;          /* text: its label's text; empty when it has none. The text comes from, in order:
                             1. its own text record (opcode 0x22), as a label object holds;
                             2. for a label that names a TRec section by its attribute 0x12d (LabVIEW 8.5 and
                                earlier), that section's one run; empty when the section holds no run or more than
                                one;
                             3. for a node, its label child's text.
                             A control's label is lw_control.label_row. A label the file packs in a number
                             (attribute 0x22: up to four characters, the first in the highest byte) is the span of
                             those characters, which the reader adds to the pool after the stored bytes */
  lw_type_row type;       /* its type: its own, else that of the object it stands for; LW_NONE when it has none */
  uint32_t colors[4];     /* background, foreground, content, chrome: 0x00RRGGBB; LW_NONE when absent or
                             transparent. Foreground is the fgColor attribute (0x6f), not the color of a label's
                             text, which is lw_text_run.color */
} lw_object;

/* Bits of lw_control.flags. */
typedef enum lw_control_flags : uint8_t {
  LW_CONTROL_FLAG_HAS_MINIMUM = 1, /* `minimum` holds the control's minimum */
  LW_CONTROL_FLAG_HAS_MAXIMUM = 2  /* `maximum` holds the control's maximum */
} lw_control_flags;

/* One control or indicator of a panel; one row per data container. The members of a cluster and the
 * elements of an array have no row: read their lw_object.type and lw_object.carries, the lw_label rows
 * they own and their rows of LW_T_OBJECT_TEXT. A control file (LVCC) has at most one control. Where its
 * save record has LW_VI_STATUS_FLAG_TYPEDEF, its connector (lw_summary.connector) is observed to be a
 * typedef whose base is a type row apart from the control's type, of the same code and shape. Where the
 * save record has neither LW_VI_STATUS_FLAG_TYPEDEF nor LW_VI_STATUS_FLAG_STRICT_TYPEDEF, the connector
 * is observed to be the control's own type row. */
typedef struct lw_control {
  lw_object_row object;     /* its data container */
  lw_object_row display;    /* the object that draws it, or LW_NONE. Its description and tip strip
                               (LW_OBJECT_TEXT_KIND_HELP, LW_OBJECT_TEXT_KIND_TIP) are rows of this object, never of
                               `object` */
  lw_type_row type;         /* its type, or LW_NONE */
  uint32_t pane_index;      /* its slot on the connector pane, counted from 0: the index of a member of the view of
                               lw_summary.connector, taken from the control's conNum attribute (0x044). 0 when it has
                               no conNum and is the only such control of the panel. LW_NONE when:
                               1. its conNum is 255, matches no member, or is shared with another control;
                               2. it has no typeDesc attribute (0x13a);
                               3. the connector is not a function type */
  bool indicator;           /* 1 for an indicator, 0 for a control */
  lw_control_flags flags;   /* which of minimum and maximum it has */
  uint16_t reserved;        /* zero */
  lw_derived_text_row items_first; /* the items of an enum or ring; of a boolean, the texts of its button (1, 2 or 4
                               of them). The values of a ring's items are its list 0x1ea (ring_values), one record
                               per item in item order: a number, or for a ring of type DBL (code 0x0a) eight bytes
                               holding the double. A ring without that list has its item indices as values, and an
                               enum never has one */
  uint32_t items_count;
  lw_node_row terminal_node; /* the node that stands for it on the diagram, or LW_NONE */
  double minimum;           /* its minimum, when flags has LW_CONTROL_FLAG_HAS_MINIMUM */
  double maximum;           /* its maximum, when flags has LW_CONTROL_FLAG_HAS_MAXIMUM */
  lw_label_row label_row;   /* its label: the label of `display` whose partRole attribute is 16, else that of a
                               child of `object`; LW_NONE when it has none. The text is the label object's
                               lw_object.label */
  lw_constant_row default_value; /* its default value, a row of LW_T_CONSTANT whose object is `object`, read by
                               `type`; LW_NONE when the file stores none, and the value is then the default value of
                               its type. It comes from the defaultData attribute (0x25a) of `object`; in a file saved
                               before LabVIEW 10.0 without one, from the data slot that its tdOffset attribute
                               (0x127) names (see lw_data_slot). An array within it has no element rows: its
                               elements are in its raw */
} lw_control;

/* What a node is. The comment of each kind says what lw_node.what holds for it. */
typedef enum lw_node_kind : uint32_t {
  LW_NODE_KIND_OTHER,          /* its object's class, a row of LW_T_CLASS, says what it is */
  LW_NODE_KIND_PRIMITIVE,      /* a built-in function. what: its key of LW_T_PRIMITIVE. variant: the word that selects
                                  which of its forms is drawn, 0 when it has one form */
  LW_NODE_KIND_SUB_VI,         /* a call of another file. what: the row of LW_T_LINK of the called file, or LW_NONE.
                                  The link is the one a LIbd section lists the call under: its offsets words (parts
                                  of slot LW_LINK_SLOT_OFFSETS, LW_LINK_SLOT_LEGACY_OFFSETS or
                                  LW_LINK_SLOT_HEAP_API_OFFSETS) list the oid of the call, or else of the call's first
                                  descendant that a link of a kind it calls lists. Of those links, it is the one of
                                  kind PUPV for a polymorphic VI call, SVVI for a strictly typed static VI reference,
                                  DyOM for a class method call, and IUVI otherwise. A strictly typed static VI
                                  reference labeled with the file's own name, bare or qualified by its libraries,
                                  names no link */
  LW_NODE_KIND_STRUCTURE,      /* a structure. what: its row of LW_T_STRUCTURE */
  LW_NODE_KIND_CONSTANT,       /* a constant. what: its row of LW_T_CONSTANT */
  LW_NODE_KIND_FOREIGN_CALL,   /* a call into a shared library: see `text` and `path` */
  LW_NODE_KIND_PANEL_TERMINAL, /* stands for a control of the panel. what: that row of LW_T_CONTROL, or LW_NONE. Its
                                  object holds no label text: its caption is the control's label */
  LW_NODE_KIND_BORDER,         /* a border node of an in-place element structure, which stands for one of its
                                  terminals. what: that row of LW_T_TERMINAL; LW_NONE when it stands for none. Only
                                  an array element or cluster member border node is given one. border: which data it
                                  works on */
  LW_NODE_KIND_XNODE,          /* an XNode, drawn as an image the file holds for it. what: the row of LW_T_IMAGE of
                                  that image, or LW_NONE */
  LW_NODE_KIND_VARIABLE        /* a local or global variable (class 0x32): one terminal that reads or writes the
                                  value of a control. what: the row of LW_T_LINK, of kind IUVI, of the global VI
                                  whose control it is, chosen as for LW_NODE_KIND_SUB_VI; LW_NONE when it has no
                                  link. A variable with no link is labeled with a VI's name, observed most often the
                                  file's own. Which control it names is undecoded */
} lw_node_kind;

/* Which data an in-place element border node works on. */
typedef enum lw_border_kind : uint32_t {
  LW_BORDER_KIND_OTHER,          /* another kind of border node, or a node that is not a border node */
  LW_BORDER_KIND_ARRAY_ELEMENT,  /* an element of an array */
  LW_BORDER_KIND_CLUSTER_MEMBER  /* a member of a cluster */
} lw_border_kind;

/* How a path is rooted. */
typedef enum lw_path_base : uint32_t {
  LW_PATH_BASE_ABSOLUTE,         /* from the root of a volume */
  LW_PATH_BASE_RELATIVE,         /* from a folder: see lw_link_path */
  LW_PATH_BASE_NOT_A_PATH,       /* the path type that holds no path */
  LW_PATH_BASE_UNC,              /* a network path */
  LW_PATH_BASE_OTHER,            /* a form the reader does not read: see the link part's bytes */
  LW_PATH_BASE_NONE              /* no path: the row has none, or its part is a PTH0 path of no bytes */
} lw_path_base;

/* One node of a diagram: a thing that data flows through. */
typedef struct lw_node {
  lw_object_row object;     /* its object */
  lw_node_kind kind;        /* what it is */
  uint32_t what;            /* by kind: a primResID, or a row of LW_T_LINK, LW_T_STRUCTURE, LW_T_CONSTANT,
                               LW_T_CONTROL, LW_T_TERMINAL or LW_T_IMAGE; LW_NONE when it has none */
  uint32_t variant;         /* LW_NODE_KIND_PRIMITIVE: the word that selects which of its forms is drawn, 0 when it
                               has one form; 0 for other kinds */
  lw_border_kind border;    /* LW_NODE_KIND_BORDER: which data it works on; LW_BORDER_KIND_OTHER for other kinds */
  lw_frame_row frame;       /* the frame that most closely encloses it; for a node with `inside`, it may be a frame
                               of that node's inner diagram */
  lw_node_row inside;       /* the node whose own inner diagram it is part of; LW_NONE for a node of the main
                               diagram. Being inside such a node does not hide a node */
  lw_terminal_row terminals_first; /* its terminals, in the order it holds them */
  uint32_t terminals_count;
  lw_span text;             /* text: LW_NODE_KIND_FOREIGN_CALL: the symbol it calls */
  lw_span path;             /* LW_NODE_KIND_FOREIGN_CALL: the shared library, as a path body */
  lw_path_base path_base;   /* how `path` is rooted */
  lw_derived_text_row path_components_first; /* the components of `path`, outermost first */
  uint32_t path_components_count;
  lw_object_row diagram;    /* the root of the heap it is in */
} lw_node;

/* Whether a terminal gives or takes its wire's value. */
typedef enum lw_direction : uint8_t {
  LW_DIRECTION_UNKNOWN, /* not known */
  LW_DIRECTION_SOURCE,  /* the terminal gives the wire's value */
  LW_DIRECTION_SINK     /* the terminal takes the wire's value */
} lw_direction;

/* What part a terminal plays on its node or structure. */
typedef enum lw_terminal_role : uint8_t {
  LW_TERMINAL_ROLE_PLAIN,            /* a terminal of a node */
  LW_TERMINAL_ROLE_TUNNEL,           /* a tunnel through a structure's border */
  LW_TERMINAL_ROLE_SHIFT_LEFT,       /* the side of a shift register that gives the previous iteration's value */
  LW_TERMINAL_ROLE_SHIFT_RIGHT,      /* the side of a shift register that takes this iteration's value */
  LW_TERMINAL_ROLE_ITERATION,        /* a loop's iteration terminal */
  LW_TERMINAL_ROLE_COUNT,            /* a loop's count terminal */
  LW_TERMINAL_ROLE_LOOP_CONDITION,   /* stops or continues a loop */
  LW_TERMINAL_ROLE_TUNNEL_CONDITION, /* decides whether a conditional tunnel takes this iteration's value */
  LW_TERMINAL_ROLE_SELECTOR,         /* a case structure's selector */
  LW_TERMINAL_ROLE_SEQUENCE_TUNNEL,  /* a tunnel on the border of a stacked sequence */
  LW_TERMINAL_ROLE_FRAME_TUNNEL,     /* a tunnel on the border between frames of a flat sequence */
  LW_TERMINAL_ROLE_IN_PLACE_ARRAY,   /* an array border node of an in-place element structure */
  LW_TERMINAL_ROLE_IN_PLACE_INDEX,   /* an index border node of an in-place element structure */
  LW_TERMINAL_ROLE_IN_PLACE_ELEMENT  /* an element border node of an in-place element structure */
} lw_terminal_role;

/* Bits of lw_terminal.flags. */
typedef enum lw_terminal_flags : uint8_t {
  LW_TERMINAL_FLAG_AUTO_INDEX = 1,   /* a tunnel that indexes an array per iteration */
  LW_TERMINAL_FLAG_HAS_ATTACH = 2,   /* `attach` holds where a wire attaches */
  LW_TERMINAL_FLAG_HAS_RECT = 4,     /* `rect` holds the terminal's rectangle */
  LW_TERMINAL_FLAG_INVERTED = 8      /* a condition that acts when false */
} lw_terminal_flags;

/* One place where a wire can attach to a node. */
typedef struct lw_terminal {
  lw_object_row object;     /* the terminal's object, the one wire ends name */
  lw_node_row node;         /* the node that owns it */
  uint32_t index;           /* its place among the node's terminals, counted from 0. On a sub-VI call, the slot of
                               the callee's connector pane it stands for. A terminal for a slot the callee leaves
                               unused is observed to have an empty name and the void type */
  lw_wire_row wire;         /* the wire attached to it, or LW_NONE */
  lw_object_row stands_for; /* the object its dcoRef attribute names, or LW_NONE */
  lw_type_row type;         /* its object's type, else the type of the part that draws it (its first child); LW_NONE
                               when neither has one. On a call's terminal of a LabVIEW class type: the class on the
                               caller's wire, which may differ from the class the callee's slot declares */
  lw_direction direction;   /* whether it gives or takes the wire's value. The first rule that applies decides:
                               1. it stands for an indicator, or its objFlags has LW_OBJECT_FLAG_SINK: a sink;
                               2. it stands for a control, or part_flags has LW_OBJECT_FLAG_INDICATOR: a source;
                               3. its objFlags has LW_OBJECT_FLAG_INPUT: a sink;
                               4. it is a constant's terminal: a source;
                               5. part_flags is not 0: a sink;
                               6. it is the only end of its wire that is not a sink: a source;
                               7. otherwise LW_DIRECTION_UNKNOWN.
                               Rules 2 and 5 rest on an observed reading of part_flags */
  lw_terminal_role role;    /* what part it plays */
  lw_terminal_flags flags;  /* which of `attach` and `rect` hold values, and how a tunnel or condition acts */
  uint8_t reserved;         /* zero */
  lw_terminal_row pair;     /* the terminal it works with: the other side of a shift register or in-place pair, or
                               the tunnel a condition decides; LW_NONE when it has none */
  lw_frame_row frame;       /* the frame it faces: for a terminal on a structure's border, the frame its inner side
                               is in; otherwise its node's frame */
  lw_object_row border;     /* the tunnel, shift register or other border object of a structure that this terminal
                               is one side of; LW_NONE when it is not on a border */
  lw_object_flags part_flags; /* the objFlags of the part that draws it, 0 when it has none */
  uint32_t glyph;           /* the code of the picture drawn for it: its termBMPs attribute, else that of the part
                               that draws it, else that of its `border` object; LW_NONE when it has none */
  lw_span name;             /* text: the name of the cluster member or parameter it carries; empty when none */
  int32_t attach[2];        /* x, y: in diagram coordinates, when flags has LW_TERMINAL_FLAG_HAS_ATTACH. The center
                               of `rect`, moved 4 toward the inside of its loop for a shift register; for a terminal
                               of a built-in function with no rect, the point LW_T_PRIMITIVE_TERMINAL gives on its
                               icon. A wire need not be drawn to it: the drawn end is in the wire's lw_wire_end */
  int32_t rect[4];          /* left, top, right, bottom: the terminal itself, when flags has LW_TERMINAL_FLAG_HAS_RECT */
} lw_terminal;

/* Bits of lw_wire.net_flags. */
typedef enum lw_net_flags : uint32_t {
  LW_NET_FLAG_ERROR = 1          /* some end of the net is an error cluster */
} lw_net_flags;

/* Bits of lw_wire.flags. */
typedef enum lw_wire_flags : uint8_t {
  LW_WIRE_FLAG_HAS_TYPE_CODE = 1, /* the wire records type_code */
  LW_WIRE_FLAG_HAS_DIMENSIONS = 2, /* the wire records `dimensions` */
  LW_WIRE_FLAG_ENDS_DISAGREE = 4 /* its ends have types that name different classes or different shapes, so `type`
                                    is one reading among several */
} lw_wire_flags;

/* How the route the file holds for a wire was placed. A placed route that lies wholly under drawn
 * nodes keeps its fidelity; its segments are then only the stub legs that show beside those nodes, or
 * none. */
typedef enum lw_route_fidelity : uint8_t {
  LW_ROUTE_FIDELITY_NONE,            /* no segments: only the ends are known, because the file holds no route or the
                                        reader did not place it. The terminal geometry of files saved by LabVIEW 8.0
                                        to 8.5 is undecoded */
  LW_ROUTE_FIDELITY_WALKED,          /* placed from one end; the far end was not checked */
  LW_ROUTE_FIDELITY_CLOSED,          /* placed, and it arrives at the far end */
  LW_ROUTE_FIDELITY_STUB             /* the file gives no usable route; the segments are short legs drawn at the ends */
} lw_route_fidelity;

/* One wire: the wire of one signal object. Four fields describe what it carries: `type` and `net_type`
 * are rows of LW_T_TYPE, type_code with `dimensions` is what the wire records, and net_carries is the
 * kind of data alone. When `type` and `net_type` are both LW_NONE, type_code with `dimensions` is all
 * that is known of the wire's type. */
typedef struct lw_wire {
  lw_object_row object;     /* its signal object, which stands for the whole wire; the wire objects (class 0x1d) under
                               it hold its parts */
  lw_type_code_key type_code; /* key of LW_T_TYPE_CODE: the type code the wire records. For a scalar code,
                               type_code and `dimensions` describe the whole type */
  uint8_t dimensions;       /* how many array dimensions surround that type */
  lw_route_fidelity route_fidelity; /* how its route was placed */
  lw_wire_flags flags;      /* which of type_code and dimensions the wire records, and whether its ends disagree */
  uint8_t type_depth;       /* the depth the wire records beside its type code, from which `dimensions` follows */
  uint8_t reserved_1;       /* zero */
  uint16_t reserved_2;      /* zero */
  lw_type_row type;         /* its type, taken from its ends, the source first, each end's object typed as
                               lw_terminal.type is; LW_NONE when no end has a type that fits the wire */
  lw_frame_row frame;       /* the frame that most closely encloses it */
  lw_node_row inside;       /* the node whose own inner diagram it is part of, or LW_NONE */
  uint32_t net;             /* a number shared by the wires that carry one value. Wires joined through tunnels, or
                               that meet at a point or on a terminal, share a net, but not through a terminal with
                               LW_TERMINAL_FLAG_AUTO_INDEX, nor at a point on such a terminal */
  lw_type_row net_type;     /* the net's type: from any wire of it that has a `type`, else from the end that drives
                               one of its wires, else from any end; LW_NONE when nothing says */
  lw_type_code_key net_carries; /* key of LW_T_TYPE_CODE: the kind of data in the net, as lw_object.carries of the
                               terminal that drives it; 0 when not known, which is also the key of the void type
                               code */
  uint8_t reserved_3;       /* zero */
  uint16_t reserved_4;      /* zero */
  lw_net_flags net_flags;   /* what holds of the whole net */
  lw_wire_end_row source;   /* the end that gives the wire's value: its only end that is not a sink; else its only
                               end that is a source; LW_NONE when it has neither */
  lw_wire_end_row ends_first; /* its ends, in record order */
  uint32_t ends_count;
  lw_wire_segment_row segments_first; /* its straight runs */
  uint32_t segments_count;
} lw_wire;

/* How the drawn end of a wire at one of its ends was placed. A viewer that draws its own picture
 * inside `anchor` uses it to carry the end on to that picture's edge. */
typedef enum lw_end_placement : uint32_t {
  LW_END_PLACEMENT_NONE,              /* the wire has no segment at this end */
  LW_END_PLACEMENT_ROUTE,             /* where the route in the file puts it */
  LW_END_PLACEMENT_FACE,              /* on a face of `anchor`, or of a part inside it, that the wire meets; put there,
                                         not where the route in the file ends */
  LW_END_PLACEMENT_CENTER,            /* at the middle of `anchor`: the head of a wire that leaves an icon */
  LW_END_PLACEMENT_CLOSING,           /* one step past the route's own end, in the direction that closes it onto
                                         `anchor` */
  LW_END_PLACEMENT_STUB_STRAIGHT,     /* the end of a straight stub */
  LW_END_PLACEMENT_STUB_BENT          /* the end of a stub with a bend */
} lw_end_placement;

/* Bits of lw_wire_end.flags. */
typedef enum lw_wire_end_flags : uint32_t {
  LW_WIRE_END_FLAG_HAS_ANCHOR = 1, /* `anchor` holds a rectangle */
  LW_WIRE_END_FLAG_HAS_MEETS = 2,  /* `meets` holds a rectangle */
  LW_WIRE_END_FLAG_BEHIND = 4      /* the face of `anchor` the wire heads for lies behind its last turn: a viewer whose
                                      picture of the thing is smaller than `anchor` drops the last run if its picture's
                                      face is behind too */
} lw_wire_end_flags;

/* One end of a wire. */
typedef struct lw_wire_end {
  lw_wire_row wire;         /* the wire it is an end of */
  lw_terminal_row terminal; /* the terminal it names, or LW_NONE when it names none */
  lw_object_row object;     /* the object it names, or LW_NONE when no object has that oid */
  uint32_t object_oid;      /* the oid it names */
  lw_type_row type;         /* the type this end says flows, read as lw_wire.type is; LW_NONE when it says nothing
                               that fits the wire */
  lw_wire_end_flags flags;  /* which of `anchor` and `meets` hold rectangles, and whether the face the wire heads for
                               lies behind its last turn */
  int32_t anchor[4];        /* left, top, right, bottom: the thing the end is on: the node's icon, the structure's
                               border piece, the constant */
  int32_t meets[4];         /* left, top, right, bottom: the small box on it where the wire arrives */
  lw_wire_segment_row segment; /* the wire segment whose point is this end's drawn end, or LW_NONE */
  uint32_t segment_point;   /* 0 when that point is the segment's `from`, 1 when it is its `to` */
  lw_end_placement placement; /* how the drawn end was placed */
  int32_t heading[2];       /* x, y: steps of -1, 0 or 1, the direction the wire travels as it arrives here */
} lw_wire_end;

/* How a wire forks at a point: the junction code of the route the file holds, which names the directions
 * its branches leave in. A branch that would go back the way the route came goes left instead. */
typedef enum lw_junction : uint16_t {
  LW_JUNCTION_NONE,         /* no fork: the wire only turns or ends here */
  LW_JUNCTION_CROSS,        /* code 0x04: branches leave up, down and right */
  LW_JUNCTION_DOWN_RIGHT,   /* code 0x05: branches leave down and right */
  LW_JUNCTION_UP_RIGHT,     /* code 0x06: branches leave up and right */
  LW_JUNCTION_UP_DOWN,      /* code 0x07: branches leave up and down */
  LW_JUNCTION_ORIGIN        /* several runs leave the wire's first point */
} lw_junction;

/* One straight run of a wire, in diagram coordinates, as a viewer draws it: the route the file holds,
 * moved and trimmed to meet what its ends are on. A route that is a single point is one segment whose
 * ends are equal. */
typedef struct lw_wire_segment {
  int32_t from[2];          /* x, y: in diagram coordinates */
  int32_t to[2];            /* x, y: in diagram coordinates */
  lw_junction from_junction; /* how the wire forks at `from` */
  lw_junction to_junction;  /* how the wire forks at `to` */
} lw_wire_segment;

/* How a constant's value is held. The comment of each kind names the fields that hold it. */
typedef enum lw_constant_kind : uint8_t {
  LW_CONSTANT_KIND_UNDECODED,    /* undecoded: only `raw` holds the value, which the reader does not read by its type.
                                    `raw` is empty where the file holds the value as a number, and where the reader
                                    finds no value for the constant */
  LW_CONSTANT_KIND_INTEGER,      /* integer */
  LW_CONSTANT_KIND_FLOAT,        /* number */
  LW_CONSTANT_KIND_BOOLEAN,      /* integer: 0 or 1 */
  LW_CONSTANT_KIND_TEXT,         /* text */
  LW_CONSTANT_KIND_PATH,         /* text: a path body. path_components: its components. path_base: how it is rooted */
  LW_CONSTANT_KIND_ARRAY,        /* integer: its element count. dimensions: its dimensions. elements: one row of
                                    LW_T_CONSTANT per element. An array has no element rows when it has more than
                                    LW_CONSTANT_ELEMENT_ROWS_MAX elements of a fixed-size type (a number or a boolean),
                                    or lies within a control's default value (lw_control.default_value); `raw` then
                                    holds the elements after the dimensions, read by the element type */
  LW_CONSTANT_KIND_CLUSTER,      /* elements: one row of LW_T_CONSTANT per member, in member order */
  LW_CONSTANT_KIND_REFNUM,       /* integer: the refnum the file holds */
  LW_CONSTANT_KIND_TIMESTAMP,    /* integer: whole seconds since 1904-01-01 00:00 UTC. fraction: the part of a second */
  LW_CONSTANT_KIND_TYPE_DEFAULT, /* the default value of its type, and `raw` is empty: a constant of a file saved
                                    before LabVIEW 10.0 with no constValue attribute (0x26c), whose type-map entry has
                                    LW_TYPE_MAP_FLAG_BIT11 and no data slot */
  LW_CONSTANT_KIND_COMPLEX       /* elements: two rows of LW_T_CONSTANT of kind LW_CONSTANT_KIND_FLOAT and type LW_NONE,
                                    the real part and then the imaginary part */
} lw_constant_kind;

/* The most elements of a fixed-size type for which an array constant is given rows of LW_T_CONSTANT. */
#define LW_CONSTANT_ELEMENT_ROWS_MAX 4096

/* One constant value. The rows are the constants of the diagrams, read by their types, then the default
 * values of the controls (lw_control.default_value), then the elements and members of both. */
typedef struct lw_constant {
  lw_object_row object;     /* the object it belongs to, or LW_NONE:
                               1. a diagram constant: the constant node's object, which has no bounds; exactly one of
                                  its children has bounds;
                               2. a control's default value: the control's data container, lw_control.object;
                               3. the k-th member of a cluster that has an object: the object named by the k-th
                                  reference of the member list (0x55) of the cluster's first cluster display
                                  (class 0x53);
                               4. an element of an array, or a member of a cluster that has no object: LW_NONE */
  lw_type_row type;         /* its type, or LW_NONE when it has none */
  lw_constant_kind kind;    /* how its value is held */
  uint8_t reserved_1;       /* zero */
  uint16_t reserved_2;      /* zero */
  uint32_t first_shown;     /* for an array: the index, counted from 0, of the element its display starts at, from
                               the arrayElementValue attribute of the array index group of its array object; 0 when
                               it has none */
  int64_t integer;          /* an integer or boolean value */
  double number;            /* a floating-point value; for an extended-precision value (type code 0x0b), the nearest
                               double, while `raw` is exact */
  lw_span text;             /* text: a text, or a path body */
  lw_span raw;              /* the flattened value as the file holds it; empty when the file holds it as a number.
                               After a value whose every byte is zero, the file holds one more byte 0x00, for a reason
                               not established; `raw` leaves that byte out of a value read by its type. A constant
                               with no constValue attribute (0x26c), as files of LabVIEW 8.0 to 9.0 hold, holds the
                               data slot its tdOffset attribute (0x127) names (see lw_data_slot) */
  lw_span label;            /* text: the label shown beside it; empty when it has none */
  lw_span format;           /* text: how it is shown: the characters its formatStyle attribute (0x74) packs in a
                               number, as lw_object.label holds such a label; empty when it has none. A format string,
                               when it has one, is a row of LW_T_OBJECT_TEXT */
  lw_constant_row elements_first; /* the elements of an array, the members of a cluster or the parts of a complex
                               number, in the order the file holds them */
  uint32_t elements_count;
  lw_derived_word_row dimensions_first; /* the size of each dimension of an array */
  uint32_t dimensions_count;
  lw_derived_text_row path_components_first; /* for a path: its components, outermost first */
  uint32_t path_components_count;
  lw_path_base path_base;   /* for a path: how it is rooted */
  uint32_t reserved_3;      /* zero */
  uint64_t fraction;        /* for a timestamp: the part of a second, in units of 2^-64 s */
} lw_constant;

/* Bits of lw_type_view.flags. */
typedef enum lw_type_view_flags : uint32_t {
  LW_TYPE_VIEW_FLAG_ERROR_CLUSTER = 1u << 0 /* a cluster of a boolean, a 32-bit integer and a string: an error */
} lw_type_view_flags;

/* What one type comes to once the rows it points at are followed. Row i describes row i of LW_T_TYPE. */
typedef struct lw_type_view {
  lw_type_row resolved;     /* this type with every typedef around it removed; its own row when it is no typedef */
  lw_type_row element;      /* for an array (after `resolved`): its element type; otherwise LW_NONE */
  lw_type_member_row members_first; /* for a cluster or a function (after `resolved`): its members or parameters,
                               in order */
  uint32_t members_count;
  lw_type_view_flags flags; /* what kind of well-known type it is */
  lw_type_pool_row pool;    /* the type pool that holds the type, or LW_NONE */
} lw_type_view;

/* Bits of a function parameter's flag word (lw_type_member.flags). */
typedef enum lw_parameter_flags : uint32_t {
  LW_PARAMETER_FLAG_OUTPUT = 0x100,      /* an output: the control on its slot is an indicator */
  LW_PARAMETER_FLAG_BIT9 = 0x200,        /* not established */
  LW_PARAMETER_FLAG_BIT10 = 0x400,       /* set only on outputs. The low byte of the word is then observed to name an
                                            input slot, mostly one of the same type code; not established */
  LW_PARAMETER_FLAG_RECOMMENDED = 0x800, /* a recommended parameter */
  LW_PARAMETER_FLAG_REQUIRED = 0x1000,   /* a required parameter. Whether a parameter with neither this nor
                                            LW_PARAMETER_FLAG_RECOMMENDED is optional is not established */
  LW_PARAMETER_FLAG_BIT15 = 0x8000,      /* set only on parameters whose type is a refnum of kind class instance (a
                                            LabVIEW class); not established */
  LW_PARAMETER_FLAG_BIT16 = 0x10000,     /* not established */
  LW_PARAMETER_FLAG_BIT17 = 0x20000      /* not established */
} lw_parameter_flags;

/* One member of a cluster or one parameter of a function, in order. The members of the view of
 * lw_summary.connector, when that is a function type, are the slots of the connector pane. */
typedef struct lw_type_member {
  lw_type_row type;         /* its type, or LW_NONE when the index the file holds names no type */
  lw_parameter_flags flags; /* for a parameter of a function: its flag word as the function's trailer holds it; 0
                               for a member of a cluster, and when the trailer is not read */
} lw_type_member;

/* What one link is called: its first qualified name. Row i names link i. */
typedef struct lw_link_name {
  lw_text_row texts_first;  /* the parts of the name, outermost first; none when the link has no name. For a link of
                               kind DyOM: the name of the LabVIEW class, whose last part is the last component of the
                               link's path, a name ending in .lvclass; where the link has no name, that component
                               names the class. The method's name is the LW_LINK_PART_KIND_TEXT part of slot
                               LW_LINK_SLOT_MEMBER_NAME, which equals the label of the node that calls it */
  uint32_t texts_count;
} lw_link_name;

/* One path of a link. The rows follow the links, and the paths of one link follow its parts. The first
 * path of a link, of slot LW_LINK_SLOT_BASIC_PATH, is the file it links to. A path of slot
 * LW_LINK_SLOT_HEAP_PATH is the file of the LabVIEW library that owns the target; it is empty when the
 * link records none.
 *
 * A relative path is read from the file that holds the link:
 *   1. Each leading empty component goes up one level, the first to the folder of that file.
 *   2. The components after them go down from there. A path is observed to continue past a .lvclass or
 *      .llb file to a member inside it.
 *   3. A relative path whose first component is not empty names no folder. For a link of kind IUVI or
 *      VIVI, that component is the summary name of a document nested in the linking one. For a link of
 *      kind NEXF, DSEF, DNDA or DNVA, it is the path's one component: a bare library or assembly name,
 *      such as kernel32.dll or mscorlib.
 * A relative path in a document nested in another is observed to resolve against the outer file's path
 * followed by the instance as a folder, and some resolve one level higher. */
typedef struct lw_link_path {
  lw_link_row link;         /* the link it is a path of */
  lw_link_part_row link_part; /* the link part that holds the path */
  lw_path_base path_base;   /* how it is rooted */
  lw_derived_text_row components_first; /* its components, outermost first */
  uint32_t components_count;
  uint32_t in_vi_lib;       /* 1 when it lies under the vi.lib folder of a LabVIEW installation: its first component is the
                               vi.lib marker */
} lw_link_path;

/* Bits of lw_draw.flags. */
typedef enum lw_draw_flags : uint32_t {
  LW_DRAW_FLAG_DISABLED = 1,     /* inside a disabled frame */
  LW_DRAW_FLAG_ERROR_CASE = 2,   /* a case frame chosen by an error */
  LW_DRAW_FLAG_HOLLOW = 4,       /* a tunnel drawn hollow */
  LW_DRAW_FLAG_CENTER_DOT = 8,   /* a tunnel drawn with a center dot */
  LW_DRAW_FLAG_WIRE_TERMINAL = 16, /* a border terminal drawn as the square a visible wire attaches to */
  LW_DRAW_FLAG_GLYPH = 32,       /* a terminal drawn as a glyph on a structure's border */
  LW_DRAW_FLAG_SHELL_WRAP = 64,  /* one of the rectangles an array shell wraps its elements in; `rect` is that
                                    rectangle. The object of an array's element is drawn once, on one cell, and cell k
                                    lies k element sizes on from it inside the shell. lw_constant.first_shown gives the
                                    element the display starts at; whether the drawn cell is that element is not
                                    established */
  LW_DRAW_FLAG_LABEL = 128       /* a label of a panel, drawn by a row of LW_DRAW_PART_WHOLE; the text of a diagram
                                    label is a row of LW_DRAW_PART_TEXT */
} lw_draw_flags;

/* The part of an object that a row of LW_T_DRAW paints. */
typedef enum lw_draw_part : uint32_t {
  LW_DRAW_PART_WHOLE,            /* everything of the object that no other row of it draws */
  LW_DRAW_PART_BACKING,          /* the filled box behind a label's text */
  LW_DRAW_PART_TEXT,             /* a label's or caption's text. A diagram label with no text of its own under a
                                    constant (an ancestor with a row of LW_T_CONSTANT) shows the nearest such
                                    constant's value */
  LW_DRAW_PART_ARROW,            /* the arrow from a label to what it is attached to; the only row that draws the
                                    attachment arrow object (class 0x177) */
  LW_DRAW_PART_STRIP             /* the strip of a case selector, without its text */
} lw_draw_part;

/* What a viewer paints for each diagram and each panel, in the order to paint it. A viewer that paints
 * the rows in order needs no ordering of its own. An object has one row, unless its parts are painted at
 * different times; then it has one row per part, each at its place in the order. An object with no row
 * is not drawn:
 *   - the parts of a pane's part list (0xe1), its scroll bars among them, have no row, and some lie
 *     outside the pane;
 *   - the wire objects (class 0x1d) that hold the parts of a wire have no row, while the wire's signal
 *     object has one with an empty `rect`, at the place in the order where its wire is painted.
 * Every page of a tab control has rows; which page the control shows is undecoded. */
typedef struct lw_draw {
  lw_object_row object;     /* the object drawn */
  lw_draw_flags flags;      /* how it is drawn */
  lw_draw_part part;        /* which part of the object */
  int32_t rect[4];          /* left, top, right, bottom: what is drawn. The object's bounds, except where the flags
                               say the row draws something else of the object. For an object under a constant whose
                               shown label lies inside its bounds: the box or parts beside that label */
  lw_wire_row wire;         /* for a wire-terminal square: the wire whose color it takes; for a wire's signal object:
                               that wire; otherwise LW_NONE */
  uint32_t glyph;           /* for a glyph: the code of the picture drawn, as lw_terminal.glyph; otherwise LW_NONE */
  lw_object_row target;     /* for an arrow: the object it points at; otherwise LW_NONE */
  int32_t target_rect[4];   /* left, top, right, bottom: for an arrow, what it points at */
} lw_draw;

/* Bits of lw_label.flags. */
typedef enum lw_label_flags : uint32_t {
  LW_LABEL_FLAG_HIDDEN = 1,      /* the label is hidden */
  LW_LABEL_FLAG_CENTERED = 2,    /* the text is centered */
  LW_LABEL_FLAG_INSET = 4,       /* the text is inset */
  LW_LABEL_FLAG_NO_BACKING = 8,  /* the label has no backing box */
  LW_LABEL_FLAG_BOLD = 16        /* the text is bold */
} lw_label_flags;

/* How one label is set. One row per label object. */
typedef struct lw_label {
  lw_object_row object;     /* the label */
  lw_object_row owner;      /* the object it labels: the label object's parent, never LW_NONE */
  lw_label_flags flags;     /* how it is shown */
  lw_font_row font;         /* the font of its first run, or LW_NONE */
  lw_text_run_row runs_first; /* its font runs */
  uint32_t runs_count;
  uint32_t part_role;       /* its partRole attribute (0x0df); LW_NONE when it has none, which is observed mostly on
                               free labels, those a diagram frame or a pane holds. 16: its owner's label. 82: its
                               caption, which comes first where an owner has both. Other values are observed, and
                               their meaning is not established */
} lw_label;

/* One font run of a label. */
typedef struct lw_text_run {
  uint32_t start;           /* the character the run begins at, counted from 0 */
  lw_font_row font;         /* its font, or LW_NONE when the run names a font the table lacks */
  uint32_t color;           /* its textColor attribute (0x29) as 0x00RRGGBB; LW_NONE when absent. A value whose high
                               byte is 0x01 is held as the file holds it, and its meaning is not established */
} lw_text_run;

/* What a text of an object is. */
typedef enum lw_object_text_kind : uint32_t {
  LW_OBJECT_TEXT_KIND_HELP,      /* its description: the first 0x19 slot, empty slots counted, of the tip strip
                                    object (class 0xc1) under it. The file does not name the slot; this reading rests on
                                    the texts it holds */
  LW_OBJECT_TEXT_KIND_TIP,       /* its tip strip: the second 0x19 slot of that tip strip object. The file does not name
                                    the slot; this reading rests on the texts it holds */
  LW_OBJECT_TEXT_KIND_FORMAT,    /* a format string for its value */
  LW_OBJECT_TEXT_KIND_PLOT_NAME, /* the name of a plot */
  LW_OBJECT_TEXT_KIND_SYMBOL,    /* the function a foreign call names */
  LW_OBJECT_TEXT_KIND_METHOD,    /* the name of a method */
  LW_OBJECT_TEXT_KIND_ITEM_LABEL, /* the label of an item */
  LW_OBJECT_TEXT_KIND_ITEM,      /* one item of an enum or ring, in order; one row per item */
  LW_OBJECT_TEXT_KIND_LISTED,    /* a 0x19 text inside a list of an object other than a tip strip. Such texts are
                                    observed as the names of the frames of some structures, the rows of a listbox and
                                    the entries of a graph legend; which of these a text is, is not established */
  LW_OBJECT_TEXT_KIND_PROPERTY_ITEM /* the name of a property item (class 0x110) of a diagram: its propItemName
                                       attribute (0x231), such as App.UserName */
} lw_object_text_kind;

/* One text an object carries besides its label. The rows of one object are contiguous and in the order
 * the file holds them. */
typedef struct lw_object_text {
  lw_object_row object;     /* the object the text belongs to, after the rules that hand a text to the object it
                               describes */
  lw_object_text_kind kind; /* what the text is */
  lw_span text;             /* text: the text */
} lw_object_text;

/* What kind of structure a structure is. */
typedef enum lw_structure_kind : uint32_t {
  LW_STRUCTURE_KIND_OTHER,            /* another kind; not observed */
  LW_STRUCTURE_KIND_FOR,              /* a For Loop */
  LW_STRUCTURE_KIND_WHILE,            /* a While Loop */
  LW_STRUCTURE_KIND_CASE,             /* a case structure */
  LW_STRUCTURE_KIND_STACKED_SEQUENCE, /* a stacked sequence */
  LW_STRUCTURE_KIND_FLAT_SEQUENCE,    /* a flat sequence */
  LW_STRUCTURE_KIND_DISABLE,          /* a diagram disable structure */
  LW_STRUCTURE_KIND_EVENT,            /* an event structure */
  LW_STRUCTURE_KIND_TIMED_LOOP,       /* a timed loop */
  LW_STRUCTURE_KIND_IN_PLACE,         /* an in-place element structure */
  LW_STRUCTURE_KIND_MATH_SCRIPT       /* a MathScript node */
} lw_structure_kind;

/* One structure of a diagram: a loop, a case structure, a sequence and the like. */
typedef struct lw_structure {
  lw_object_row object;     /* its object */
  lw_structure_kind kind;   /* what kind of structure it is */
  lw_frame_row frames_first; /* its frames, in order */
  uint32_t frames_count;
  lw_frame_row shown;       /* the frame the diagram shows, or LW_NONE. A flat sequence shows all its frames,
                               whatever this names. Whether an object is drawn, its lw_draw rows alone say */
  lw_frame_row default_frame; /* the frame taken when no case matches, or LW_NONE */
  lw_span label;            /* text: what its selector label shows; empty when it has none. The case frames of files
                               saved by LabVIEW 8 and 9 hold no selector values in the form the reader reads; for
                               them this label, the shown frame's selector, is all that is decoded */
} lw_structure;

/* Bits of lw_frame.flags. */
typedef enum lw_frame_flags : uint32_t {
  LW_FRAME_FLAG_DISABLED = 1     /* the frame of a disable structure whose code does not run */
} lw_frame_flags;

/* One frame of a structure. A frame's object has no bounds. A frame of a flat sequence lies at the
 * bounds of its object's parent, the sequence frame that holds it. */
typedef struct lw_frame {
  lw_object_row object;       /* its object */
  lw_structure_row structure; /* the structure it is a frame of; LW_NONE for the top frame of a diagram, which every
                                 diagram has */
  uint32_t index;             /* its place among the structure's frames, counted from 0 */
  lw_case_range_row ranges_first; /* the selector values that choose it */
  uint32_t ranges_count;
  lw_frame_flags flags;       /* what holds of the frame */
} lw_frame;

/* How a case selector value is written. */
typedef enum lw_case_text_form : uint16_t {
  LW_CASE_TEXT_FORM_NUMBER,           /* the selector is a number: `low` and `high` */
  LW_CASE_TEXT_FORM_TEXT,             /* the selector is a string: `text` */
  LW_CASE_TEXT_FORM_PACKED_TEXT       /* the selector is a string of up to four characters packed in `low`; `text`
                                         holds them, as lw_object.label holds a packed label */
} lw_case_text_form;

/* How one end of a selector range is bounded. */
typedef enum lw_bound : uint8_t {
  LW_BOUND_SINGLE,    /* a single value, not a range */
  LW_BOUND_INCLUSIVE, /* the range includes this end */
  LW_BOUND_OPEN       /* the range is unbounded at this end */
} lw_bound;

/* One selector value, or range of values, that chooses a frame. */
typedef struct lw_case_range {
  int32_t low;              /* the low end */
  int32_t high;             /* the high end */
  lw_bound low_bound;       /* how the low end is bounded */
  lw_bound high_bound;      /* how the high end is bounded */
  lw_case_text_form text_form; /* how the value is written */
  lw_span text;             /* text: the string, or the low end of a range of strings */
  lw_span high_text;        /* text: the high end of a range of strings; empty for a single string */
  uint32_t order;           /* its place in the structure's list of ranges as the file holds it, counted from 0 */
} lw_case_range;

/* One reference from one object to another. */
typedef struct lw_reference {
  lw_object_row owner;      /* the object that refers */
  lw_record_row record;     /* the record that refers */
  uint32_t target_oid;      /* the oid it names */
  lw_object_row target;     /* the object with that oid, or LW_NONE when no object has it */
  uint32_t record_id;       /* the record's id, as lw_record.id; LW_T_ATTRIBUTE documents it */
} lw_reference;

/* One text of the document that holds a byte of 0x80 or more, read in the document's code page; a text
 * that is not valid in that code page is read as Windows-1252. One row per distinct span, ascending by
 * `source.at`, then `source.len`. The key is `source`. A text with no row is ASCII, and is its own
 * UTF-8. */
typedef struct lw_utf8_text {
  lw_span source;           /* the text as the file holds it */
  lw_span utf8;             /* text: the same text in UTF-8 */
} lw_utf8_text;

/* How much of one section the reader decodes. One row per section, in section order. */
typedef struct lw_coverage {
  lw_section_row section;   /* the section */
  uint32_t inflated_len;    /* the length of its body, inflated; for a section that holds a file, the length of that
                               file's LW_EMIT_FORM_INFLATED emission */
  uint32_t undecoded;       /* how many of those bytes are undecoded. These count:
                               1. the bytes of every field of type LW_FIELD_TYPE_UNDECODED;
                               2. the bytes of an LW_RECORD_SHAPE_BYTES record whose id has no row of LW_T_ATTRIBUTE,
                                  or one of value kind LW_VALUE_KIND_UNKNOWN or LW_VALUE_KIND_NUMBER;
                               3. the bytes of a defaultData record (attribute 0x25a) from which no control's default
                                  value of a kind other than LW_CONSTANT_KIND_UNDECODED was read.
                               A value is read only when the walk of its type takes all of its bytes, the one 0x00
                               after an all-zero value included. A value read only in part, such as a cluster with a
                               member the reader cannot read, is LW_CONSTANT_KIND_UNDECODED, and all its bytes count.
                               A data slot's value is framed by its entry's type and does not count. For a section
                               that holds a file, the sum of the inner document's counts, at most `inflated_len` */
  uint32_t stored_at;       /* where its stored bytes start in the bytes lw_parse was given, after the section's
                               length word, counting lw_file.image_at. For a document from lw_open, the offset in its
                               section's inflated body. 0 for a document an edit made */
  uint32_t stored_len;      /* how many stored bytes it has: its body, or for a compressed section the inflated
                               length word and the zlib stream (see lw_file); 0 for a document an edit made */
} lw_coverage;

/* Why a section was not decoded, or was decoded only in part. Where a reason does not mention lw_fault.at,
 * the fault concerns the whole section, and `at` is 0. */
typedef enum lw_fault_reason : uint32_t {
  LW_FAULT_REASON_HEAP_TOO_SHORT,           /* the heap is too short to hold its length word */
  LW_FAULT_REASON_HEAP_TRUNCATED,           /* framing of the heap stopped at lw_fault.at */
  LW_FAULT_REASON_HEAP_UNKNOWN_LEAD,        /* framing of the heap stopped at lw_fault.at */
  LW_FAULT_REASON_HEAP_MARKER,              /* framing of the heap stopped at lw_fault.at */
  LW_FAULT_REASON_HEAP_LIST_LEAD,           /* framing of the heap stopped at lw_fault.at */
  LW_FAULT_REASON_HEAP_ITEM_TAG,            /* framing of the heap stopped at lw_fault.at */
  LW_FAULT_REASON_HEAP_WIDE_ESCAPE,         /* framing of the heap stopped at lw_fault.at */
  LW_FAULT_REASON_HEAP_REFERENCE_FORM,      /* framing of the heap stopped at lw_fault.at */
  LW_FAULT_REASON_HEAP_CLOSE_LIST,          /* framing of the heap stopped at lw_fault.at */
  LW_FAULT_REASON_HEAP_CLOSE_UNOPENED,      /* framing of the heap stopped at lw_fault.at */
  LW_FAULT_REASON_HEAP_CLOSE_MISMATCH,      /* framing of the heap stopped at lw_fault.at */
  LW_FAULT_REASON_NESTED_FILE_REFUSED,      /* the body begins with the RSRC magic but does not parse as a file, or is nested too
                                               deep */
  LW_FAULT_REASON_TYPES_UNDECODED,          /* the body does not read as a type pool */
  LW_FAULT_REASON_REENCODE_DIFFERS,         /* the rows read from the body do not encode back to it; lw_fault.at is the
                                               first byte where they differ */
  LW_FAULT_REASON_TYPE_MAP_UNDECODED,       /* the body does not read as a type map */
  LW_FAULT_REASON_HEAP_TYPE_LIST_UNDECODED, /* the body does not read as a heap type list */
  LW_FAULT_REASON_LINK_UNDECODED,           /* the body does not read as a link list */
  LW_FAULT_REASON_LINK_STOPPED,             /* the walk of the links stopped at lw_fault.at */
  LW_FAULT_REASON_DATA_SPACE_NO_CONTEXT,    /* no saving version, type map or type pool to read the data space by */
  LW_FAULT_REASON_DATA_SPACE_UNDECODED,     /* the body does not read as a data space */
  LW_FAULT_REASON_DATA_SPACE_STOPPED,       /* the walk of the default values stopped at lw_fault.at */
  LW_FAULT_REASON_DECLARED_UNDECODED,       /* the body does not read in the form its section tag declares */
  LW_FAULT_REASON_HEAP_LENGTH_WIDTH,        /* framing of the heap stopped at lw_fault.at */
  LW_FAULT_REASON_OLDER_FORM_NOT_DERIVED    /* a heap in the BDHc/FPHc or BDHP/FPHP form: no object is derived from it */
} lw_fault_reason;

/* Where decoding stopped, and why. A heap of a BDHc or FPHc section is framed into records (LW_T_C_HEAP),
 * and a BDHP or FPHP heap is opaque, but no object, node, wire or control is derived from either: each
 * such section has a fault of reason LW_FAULT_REASON_OLDER_FORM_NOT_DERIVED. */
typedef struct lw_fault {
  lw_section_row section;   /* the section */
  uint32_t at;              /* an offset in the section's inflated body, as lw_fault_reason says; otherwise 0 */
  lw_fault_reason reason;   /* why */
} lw_fault;

/* Where one stored row lies in the file lw_emit writes in the LW_EMIT_FORM_INFLATED form, and where
 * single fields of it lie. lw_file describes the container's layout and how its offsets map to the
 * bytes given to lw_parse.
 *
 * Every stored row of the document has at least one extent of its own, whose field is LW_NO_FIELD. It
 * covers all that is written for the row, the length words and padding of its parts included. A row
 * that writes nothing, such as a code region or a number block of no bytes, has an extent of length 0.
 * The rows of a document nested in a section are not here: the inner document's own LW_T_EXTENT places
 * them in its own emission, which is the section's body inflated.
 *
 * A field extent covers the field's own bytes and nothing else: a text without its length, or the bytes
 * of an LW_RECORD_SHAPE_BYTES record (its `value`) without the record's head. A field extent lies inside
 * its row's extent, except for the fields of LW_T_SECTION, which lie in the info area: its tag in the
 * entry of its block, which the block's sections share, its id in its descriptor and its name in the
 * name table. Only the tables whose lw_table_info.placed_fields is 1 have field extents, and not for
 * every field. These fields have no extent:
 *   1. a field that has no bytes of its own;
 *   2. lw_font.name, whose bytes follow the font entries of its table, outside the font's row extent;
 *   3. the value of an LW_RECORD_SHAPE_NUMBER record, which is the last `extent` bytes of the record's
 *      row extent, big-endian.
 *
 * The container's own framing has no extent of its own. The extent of an LW_T_SECTION row covers its
 * length word and its body. The padding after a section, the info area, the block list, the descriptors
 * and the name table lie only in the extent of the LW_T_FILE row. Where a row of LW_T_DEVIATION, such
 * as one of rule LW_RULE_SECTION_GAP, holds some of those bytes, that row has its own extent.
 *
 * The rows are in file order, a row before its fields. Where several extents cover the same bytes, the
 * extent of a row comes before those of the rows it holds through runs or through row fields other than
 * a section's; remaining ties are in table order, then row order. */
typedef struct lw_extent {
  lw_table table;           /* the table of the stored row */
  uint16_t field_index;     /* an index into lw_describe(table)->fields, or LW_NO_FIELD for the row as a whole */
  uint32_t row;             /* the stored row */
  uint32_t at;              /* where it starts in the LW_EMIT_FORM_INFLATED emission */
  uint32_t len;             /* how many bytes it takes */
} lw_extent;

/* ---- STORED: the container ------------------------------------------------------------- */

/* What the RSRC image was found inside. */
typedef enum lw_wrapper : uint16_t {
  LW_WRAPPER_NONE, /* nothing: the bytes are the RSRC image */
  LW_WRAPPER_PNG   /* a PNG image, in its niVI chunk */
} lw_wrapper;

/* The file as a whole; one row. Offsets, sizes, the second copy of the header and all padding are
 * not stored: lw_emit works them out.
 *
 * File layout: the RSRC image starts at image_at of the bytes given to lw_parse. Its first 32 bytes are
 * the header. The first section starts at offset 32 of the image, plus the length of the bytes of the
 * deviation of rule LW_RULE_DATA_LEAD when there is one. The sections follow in data_order. Each is a
 * big-endian u32 length and that many stored bytes, then the bytes of the section's deviation of rule
 * LW_RULE_SECTION_GAP when it has one, else zero bytes up to the next offset of the image that is a
 * multiple of 4. The info area starts where the last section's padding ends; it holds a copy of the
 * header, the block list, the section descriptors and the name table.
 * When lw_section.compressed is 0, a section's stored bytes are its body. When it is 1, they are a
 * big-endian u32, the length of the body inflated, then a zlib stream (RFC 1950) that inflates to the
 * body; that word, the stream and the padding after them are not in the LW_EMIT_FORM_INFLATED form.
 * lw_section.compressed says which a section is: the stored bytes are not to be sniffed. Byte k of a
 * section's body is byte at + 4 + k of the LW_EMIT_FORM_INFLATED emission, where `at` is that of the
 * section's row extent (LW_T_EXTENT); a byte of a compressed section has no stored position of its own.
 * A document from lw_open was parsed from its section's inflated body. */
typedef struct lw_file {
  lw_fourcc kind;         /* what the file is: LVIN a VI, LVCC a control, LVAR a library, LMNU a menu */
  lw_fourcc creator;      /* the program that wrote the file, as the header names it */
  uint16_t format;        /* the format version word of the header */
  lw_wrapper wrapper;     /* what the RSRC image was found inside; lw_emit writes the image alone */
  uint32_t image_at;      /* where the RSRC image starts in the bytes lw_parse was given: 0 when unwrapped; in a PNG,
                             the start of the niVI chunk's data, whose type is the four bytes at image_at - 4 and
                             whose length is the big-endian u32 at image_at - 8; 0 for a document from lw_open */
} lw_file;

/* One section. The rows are in the order the file lists the sections, block by block. The key is the
 * tag and the id together: ((uint64_t)tag << 32) | (uint32_t)id. */
typedef struct lw_section {
  lw_fourcc tag;          /* the section tag, which its block shares */
  int32_t id;             /* the section's id within its block */
  lw_span name;           /* text: its name; empty when the section has none. A section of a VI that holds a file
                             is observed to have none */
  uint32_t data_order;    /* its place among the sections in the data area, counted from 0 */
  uint32_t name_order;    /* its place among the named sections in the name table, counted from 0; LW_NONE when it
                             has no name */
  uint16_t compressed;    /* 1 when its stored bytes are compressed (see lw_file) */
  lw_table body_table;    /* the table that holds its head row; LW_T_FILE for a section that holds a file */
  uint32_t body;          /* its head row in that table. For LW_T_FILE, the section's place among the sections of
                             this document that hold a file, in section order; lw_open gives that file */
} lw_section;

/* The body of a section the reader does not read. */
typedef struct lw_opaque {
  lw_span bytes;          /* undecoded: the section's body */
} lw_opaque;

/* A place where the file does not hold what a rule of the format implies. lw_emit applies every rule
 * except where a row here says otherwise, so a file that follows the rules has no rows. */
typedef struct lw_deviation {
  lw_rule rule;           /* the rule the file breaks */
  lw_table table;         /* the table of the row the rule applies to */
  uint32_t row;           /* that row */
  lw_span bytes;          /* what the file holds in place of what the rule implies */
} lw_deviation;

/* The row of LW_T_WORD and of LW_T_DERIVED_WORD, which share it. */
typedef struct lw_word {
  uint32_t value;         /* one number of a list that a row owns */
} lw_word;

/* The row of LW_T_TEXT and of LW_T_DERIVED_TEXT, which share it. */
typedef struct lw_text {
  lw_span text;           /* text: one text of a list that a row owns */
} lw_text;

/* ---- STORED: the heaps ----------------------------------------------------------------- */

/* One heap: the records of a block diagram or a front panel. */
typedef struct lw_heap {
  lw_section_row section; /* the section */
  lw_record_row records_first; /* its records, in file order */
  uint32_t records_count;
  lw_span rest;           /* undecoded: what follows the last record the reader could frame */
} lw_heap;

/* What a record is. The comment of each shape says what lw_record.value and lw_record.extent hold. */
typedef enum lw_record_shape : uint8_t {
  LW_RECORD_SHAPE_OBJECT,       /* opens an object. value: its oid. extent: its class code */
  LW_RECORD_SHAPE_LIST,         /* opens a list scope. value: its first row of LW_T_ITEM. extent: its item count */
  LW_RECORD_SHAPE_NUMBER,       /* an attribute that holds a number. value: the number. extent: the bytes it took, 0
                                   to 4 */
  LW_RECORD_SHAPE_BYTES,        /* an attribute that holds bytes. value: their offset in the pool. extent: their
                                   length */
  LW_RECORD_SHAPE_REFERENCE,    /* names another object. value: its oid. extent: 0 */
  LW_RECORD_SHAPE_TOKEN         /* two bytes that open nothing. value: the first of them; not observed */
} lw_record_shape;

/* Bits of lw_record.flags. All are clear in a record of lw_heap written the usual way. */
typedef enum lw_record_flags : uint8_t {
  LW_RECORD_FLAG_LONG_LENGTH = 1,  /* a length is written in the next wider of its three forms than it needs; not observed */
  LW_RECORD_FLAG_WIDE_OID = 2,     /* the oid of an object or reference fits two bytes and is written in six */
  LW_RECORD_FLAG_UNCLOSED = 4,     /* the scope this record opens is never closed; not observed */
  LW_RECORD_FLAG_OPCODE = 8,       /* an LW_RECORD_SHAPE_BYTES record whose id is an opcode, not an attribute id */
  LW_RECORD_FLAG_ONE = 16,         /* an LW_RECORD_SHAPE_NUMBER record of no bytes that stands for 1, not 0 */
  LW_RECORD_FLAG_SHORT_LIST = 32,  /* an LW_RECORD_SHAPE_LIST record whose items share one tag byte */
  LW_RECORD_FLAG_BARE_OID = 64,    /* an object or reference of lw_c_heap whose tag 0xfd has no oid after it; value: 0 */
  LW_RECORD_FLAG_VOID_OID = 128    /* an object or reference of lw_c_heap with the tag 0xf8 in place of 0xfd and no oid
                                      after it; value: 0 */
} lw_record_flags;

/* One record of a heap. The rows are every record of every heap, in file order. Some records open a
 * scope that later records sit inside, which makes a heap's stream a tree. The record that closes a
 * scope is not a row: it follows from the record that opened it.
 *
 * File layout: an lw_heap's body is a big-endian u32 length, then the records. A record begins with a
 * lead byte and an id byte; its id is the lead's low two bits (the page) above the id byte. By lead:
 *   - 0x04 to 0x06: an LW_RECORD_SHAPE_NUMBER of no value bytes.
 *   - above 0x1f with a low nibble of 4 to 6: an attribute. A high nibble of 0xc makes it an
 *     LW_RECORD_SHAPE_BYTES record: its third byte is its length (or 0xff and a big-endian u16, or 0xfe
 *     and a big-endian u32), then its bytes. Any other high nibble makes it an LW_RECORD_SHAPE_NUMBER
 *     record, followed by its value, big-endian, in as many bytes as the high nibble says: 2 one, 4 two,
 *     6 three, 8 four; 0 and 0xe none, 0xe being LW_RECORD_FLAG_ONE.
 *   - 0x10 to 0x13 whose fourth byte is an item tag: opens a scope. It is an LW_RECORD_SHAPE_OBJECT
 *     when its third byte is 2 and its items are 0xfe with the class code (big-endian u16), then 0xfd
 *     with the oid. Otherwise it is an LW_RECORD_SHAPE_LIST of as many items as its third byte says:
 *     big-endian u16 numbers after one 0xfb, or each a tag and a value (0xfd an oid; 0xfe or 0xfa a
 *     big-endian u16).
 *   - 0x14 to 0x17 whose third byte is 1 and fourth 0xfd: an LW_RECORD_SHAPE_REFERENCE, the oid after it.
 *   - 0x08 to 0x0b: closes the open scope of that page and id byte, and is no row.
 *   - any other lead up to 0x1f: an LW_RECORD_SHAPE_TOKEN of those two bytes.
 * An oid is a big-endian u16 below 0x8000, else 0x80 0x00 and a big-endian u32. An lw_c_heap differs
 * where lw_record_flags says. */
typedef struct lw_record {
  uint32_t end;           /* one past the last row inside its scope; its own row + 1 when it opens none */
  uint16_t id;            /* its id: 10 bits, the page in bits 8 and 9. The row of LW_T_ATTRIBUTE that documents
                             it has the key (space << 16) | id, where space is the lw_id_space of the record's shape
                             and flags; an LW_RECORD_SHAPE_OBJECT record's id is documented in none */
  lw_record_shape shape;  /* what the record is */
  lw_record_flags flags;  /* how it departs from the usual encoding */
  uint32_t value;         /* by shape. Which bytes of LW_RECORD_SHAPE_BYTES records are undecoded,
                             lw_coverage.undecoded says */
  uint32_t extent;        /* by shape */
} lw_record;

/* How an item of a list is written. */
typedef enum lw_item_kind : uint32_t {
  LW_ITEM_KIND_NUMBER,         /* a number */
  LW_ITEM_KIND_OID,            /* an oid written in two bytes; not observed */
  LW_ITEM_KIND_WIDE_OID,       /* an oid written in six bytes; not observed */
  LW_ITEM_KIND_NUMBER_FA       /* a number under the item tag 0xfa; how it differs from LW_ITEM_KIND_NUMBER is not
                                  established */
} lw_item_kind;

/* One item of a record that is a list. */
typedef struct lw_item {
  uint32_t value;         /* a number or an oid */
  lw_item_kind kind;      /* how it is written */
} lw_item;

/* ---- STORED: types ------------------------------------------------------------------------ */

/* How a type pool is written. */
typedef enum lw_type_grammar : uint32_t {
  LW_TYPE_GRAMMAR_POOL,        /* LabVIEW 8.6 and later: one pool per file, in the VCTP section */
  LW_TYPE_GRAMMAR_INLINE,      /* before 8.6: each section that needs types carries its own */
  LW_TYPE_GRAMMAR_VARIANT      /* a flattened variant's own: a numeric type carries its property byte and an
                                  enumeration none; the top-level list's count and indices are packed words */
} lw_type_grammar;

/* One pool of type descriptors. Type index i of the pool is row types_first + i of LW_T_TYPE. */
typedef struct lw_type_pool {
  lw_section_row section; /* the section */
  lw_type_row types_first; /* its types, in pool order */
  uint32_t types_count;
  uint32_t nested_count;  /* how many rows follow those: base types nested inside typedefs */
  lw_word_row top_types_first; /* the top-level list, each entry a type index of this pool */
  uint32_t top_types_count;
  lw_type_grammar grammar; /* how the pool is written */
} lw_type_pool;

/* What a type descriptor holds beyond its code. The comment of each shape says what lw_type.a, b, c,
 * words, texts, extra_words and rest hold. */
typedef enum lw_type_shape : uint8_t {
  LW_TYPE_SHAPE_EMPTY,          /* nothing more */
  LW_TYPE_SHAPE_NUMERIC,        /* a: the property byte (pool grammar only) */
  LW_TYPE_SHAPE_ENUM,           /* a: the property byte. texts: the items */
  LW_TYPE_SHAPE_STRING,         /* a: the maximum length, LW_NONE when unbounded */
  LW_TYPE_SHAPE_ARRAY,          /* a: the type index of the element. words: one size per dimension */
  LW_TYPE_SHAPE_CLUSTER,        /* words: the type index of each member */
  LW_TYPE_SHAPE_FUNCTION,       /* a connector pane. words: the type index of each parameter. a: the trailer's flag
                                   half-word. b: the connector pattern word: the pattern is 4800 + (b >> 3), from
                                   4800 to 4835, and b & 7 turns it, 1 a quarter turn clockwise and 2 a half turn, as
                                   the terminals of call sites lie. A turn of 3 or 6 is observed only on function types
                                   that no connector pane names, and its meaning is not established. c: the bytes of
                                   each parameter's flag word, 4 or 2; 0 when the trailer is not read, and rest then
                                   holds it. extra: each parameter's flag word (lw_parameter_flags), then one word per
                                   byte of the counted list that ends the trailer; role not known */
  LW_TYPE_SHAPE_MEASURE,        /* a: the flavor, a key of LW_T_MEASURE_FLAVOR */
  LW_TYPE_SHAPE_REFNUM,         /* a: the kind, a key of LW_T_REFNUM_KIND. b: 1 when a client list is present. words:
                                   the type index of each client. texts, by kind:
                                   - a class instance: the qualified name of the LabVIEW class;
                                   - a control: the parts of the item's name;
                                   - a dot_net refnum: the type name;
                                   - a tag refnum of kind visa, ivi, user_defined, user_defined_tag or
                                     user_defined_tag_flattened: the name, then, except for visa, a second name whose
                                     role is not established.
                                   extra, by kind, when what follows is read:
                                   - a control: a flag half-word and an item half-word, then, when the item
                                     half-word is not 0, the four characters that name the item;
                                   - a class instance, or a data value reference: the byte after its name or client
                                     list;
                                   - an event registration: the half-word before its count, then per event a
                                     half-word, a word and a half-word;
                                   - a dot_net refnum: the word before its counted type name;
                                   - an auto_ref refnum: its lead byte, then the words after its count byte, five per
                                     entry and two more;
                                   - a tag refnum: its counted half-words, then the version word of the LabVIEW
                                     version that saved the document, as lw_save_record.version.
                                   rest: what follows when it is not read, and what follows a tag refnum's version */
  LW_TYPE_SHAPE_POINTER,        /* a: the type index of the target */
  LW_TYPE_SHAPE_TYPEDEF,        /* a: the flag word. b: the row of LW_T_TYPE that holds the base. texts: the parts of
                                   its name. A typedef row carries no label: the label shown is its base's. A pool may
                                   hold a second typedef of the same name whose base is the plain integer of an enum's
                                   width, with no labels; it is read as stored */
  LW_TYPE_SHAPE_POLY,           /* a: the id */
  LW_TYPE_SHAPE_TAG,            /* a: the kind. b: the four bytes before it; role not known. extra: the word
                                   after the kind, when the body holds one: the version word of the LabVIEW version
                                   that saved the document, as lw_save_record.version. rest: what follows it */
  LW_TYPE_SHAPE_OTHER,          /* rest: the whole body, undecoded.
                                   File layout of a fixed-point type (code 0x5f), 56 bytes: a flag byte, whose bit 0x08
                                   is not established; a byte whose bit 0x40 is set for a signed type; a u16 word
                                   length; an i32 integer word length; then its minimum, its maximum and its delta.
                                   Each of those is a u16 lead, a u16 word length, an i32 integer word length and an
                                   i64 mantissa, and its value is the mantissa times 2 to the power of the integer word
                                   length less the word length. Each value has a word length of its own. The lead is 0
                                   or 1, and 1 for a negative value; role not known. The minimum and maximum
                                   are the range of the type's word length, integer word length and sign, and the delta
                                   is its step */
  LW_TYPE_SHAPE_BLOCK,          /* a: the size of its value in bytes, as the walk of the data space reads it */
  LW_TYPE_SHAPE_BLOCK_OF,       /* a: the type index of the type it holds. b: the word before that index, which the walk
                                   of the data space reads as the size in bytes of an aligned block's value and as the
                                   number of elements of a repeated block */
  LW_TYPE_SHAPE_HOLDER,         /* a: the type index of the type it holds */
  LW_TYPE_SHAPE_MAP,            /* words: the type index of each type it holds */
  LW_TYPE_SHAPE_UNIT            /* a: the property byte (not in the inline grammar). words: two half-words per unit, as
                                   stored, whose roles are not established */
} lw_type_shape;

/* One type descriptor. */
typedef struct lw_type {
  lw_type_code_key code;  /* the type code */
  uint8_t flags;          /* the flag byte, without the has-label bit, which has_label holds */
  lw_type_shape shape;    /* what it holds beyond its code; follows from code */
  bool has_label;         /* 1 when the type carries a label, which may be empty; the flag byte says so apart from
                             the label's length */
  lw_span label;          /* text: the label the type carries, which may be empty */
  uint32_t a;             /* by shape */
  uint32_t b;             /* by shape */
  uint32_t c;             /* by shape */
  lw_word_row words_first; /* by shape */
  uint32_t words_count;
  lw_text_row texts_first; /* by shape */
  uint32_t texts_count;
  lw_word_row extra_words_first; /* by shape */
  uint32_t extra_words_count;
  lw_span rest;           /* undecoded: the part of the body the reader does not read */
} lw_type;

/* How the entries of a type map name their types. */
typedef enum lw_type_map_form : uint32_t {
  LW_TYPE_MAP_FORM_INDEXED, /* by top-level position in the file's pool */
  LW_TYPE_MAP_FORM_INLINE   /* by type index in the section's own pool */
} lw_type_map_form;

/* Which top-level types have a default value in the data space, and how it is stored. */
typedef struct lw_type_map {
  lw_section_row section; /* the section */
  lw_type_map_form form;  /* how its entries name their types */
  lw_type_pool_row pool;  /* the pool its entries index: the file's pool, or in the inline form the section's own;
                             LW_NONE in the indexed form when the document holds no VCTP pool */
  uint32_t first_position; /* indexed form: the top-level position its first entry describes, counted from 1 */
  lw_type_map_entry_row entries_first; /* its entries */
  uint32_t entries_count;
} lw_type_map;

/* Bits of lw_type_map_entry.flags whose role is named; the others are carried as they are. */
typedef enum lw_type_map_flags : uint32_t {
  LW_TYPE_MAP_FLAG_WHOLE_VALUE = 0x0001,       /* the entry's whole value is stored */
  LW_TYPE_MAP_FLAG_PANEL_OPERATION = 0x0004,   /* a cluster entry of which one member is stored: member 2, counted
                                                  from 0, before LabVIEW 10.0, and member 1 from 10.0 */
  LW_TYPE_MAP_FLAG_BIT3 = 0x0008,              /* no value is stored */
  LW_TYPE_MAP_FLAG_CHART_HISTORY = 0x0010,     /* a cluster entry of which members 1 to 3, counted from 0, are
                                                  stored */
  LW_TYPE_MAP_FLAG_MEMBER3_STORED = 0x0020,    /* read as a cluster entry of which member 3, counted from 0, is
                                                  stored; not observed */
  LW_TYPE_MAP_FLAG_MEMBER2_STORED = 0x0040,    /* read as a cluster entry of which member 2, counted from 0, is
                                                  stored; not observed */
  LW_TYPE_MAP_FLAG_FIRST_MEMBER_SKIPPED = 0x0200, /* read as leaving out the first of the members a cluster entry
                                                  stores; not observed */
  LW_TYPE_MAP_FLAG_BIT10 = 0x0400,             /* no value is stored; not observed */
  LW_TYPE_MAP_FLAG_BIT11 = 0x0800,             /* no value is stored. Before LabVIEW 10.0, the value of a constant
                                                  that names the entry is the default value of its type */
  LW_TYPE_MAP_FLAG_HAS_SAVE_DATA = 0x2000      /* the entry's whole value is stored, unless the entry has
                                                  LW_TYPE_MAP_FLAG_BIT3, LW_TYPE_MAP_FLAG_BIT10 or
                                                  LW_TYPE_MAP_FLAG_BIT11 */
} lw_type_map_flags;

/* One entry of a type map. */
typedef struct lw_type_map_entry {
  uint32_t type_index;    /* LW_TYPE_MAP_FORM_INDEXED: a top-level position, counted from 1, always the map's
                             first_position plus the entry's place in the map. LW_TYPE_MAP_FORM_INLINE: a type index,
                             counted from 0 */
  lw_type_map_flags flags; /* how its value is stored */
} lw_type_map_entry;

/* How a heap type list is written. The comment of each form says what lw_heap_type_list's fields hold. */
typedef enum lw_heap_type_list_form : uint32_t {
  LW_HEAP_TYPE_LIST_FORM_COMPACT,  /* a: how many types the heaps use. b: the top-level position of the first, counted
                                      from 1 */
  LW_HEAP_TYPE_LIST_FORM_WORD,     /* a: one word; role not known */
  LW_HEAP_TYPE_LIST_FORM_INLINE,   /* pool: the section's own pool. words: one type index per heap type; an object's
                                      typeDescIndex attribute (0x13a) is a position in words, counted from 1 */
  LW_HEAP_TYPE_LIST_FORM_OTHER     /* rest: the whole body */
} lw_heap_type_list_form;

/* Where the types that heap objects name begin. */
typedef struct lw_heap_type_list {
  lw_section_row section; /* the section */
  lw_heap_type_list_form form; /* how it is written */
  uint32_t a;             /* by form */
  uint32_t b;             /* by form */
  lw_type_pool_row pool;  /* the section's own pool, or LW_NONE */
  lw_word_row words_first; /* by form */
  uint32_t words_count;
  lw_span rest;           /* undecoded: the part of the body the reader does not read */
} lw_heap_type_list;

/* The default values of a data space. */
typedef struct lw_data_space {
  lw_section_row section; /* the section */
  lw_data_slot_row slots_first; /* its default values */
  uint32_t slots_count;
  lw_span rest;           /* undecoded: what follows the last value the reader could measure */
} lw_data_space;

/* One default value of a type-map entry, flattened by the entry's type. What an entry stores, by its
 * flags, first match:
 *   1. LW_TYPE_MAP_FLAG_BIT3, LW_TYPE_MAP_FLAG_BIT10 or LW_TYPE_MAP_FLAG_BIT11: nothing, and it has no slot;
 *   2. LW_TYPE_MAP_FLAG_HAS_SAVE_DATA or LW_TYPE_MAP_FLAG_WHOLE_VALUE: its whole value;
 *   3. for a cluster entry, some of its members, end to end: with LW_TYPE_MAP_FLAG_PANEL_OPERATION
 *      member 2 (counted from 0) in a file saved before LabVIEW 10.0 and member 1 from 10.0; with
 *      LW_TYPE_MAP_FLAG_CHART_HISTORY members 1 to 3.
 * Before LabVIEW 10.0, every control and every diagram constant names its entry by its tdOffset
 * attribute (0x127): a place among the entries of the file's type map, counted from 0. From 10.0 none
 * does, and most entries are blocks of the compiled data space; which control or constant such an
 * entry belongs to is undecoded. */
typedef struct lw_data_slot {
  lw_type_map_entry_row entry; /* the entry it is the value of */
  lw_span rest;           /* undecoded: the bytes between the previous value and this one */
  lw_span value;          /* the flattened value; for a cluster entry that stores only some of its members, those
                             members flattened end to end */
} lw_data_slot;

/* ---- STORED: links ------------------------------------------------------------------------ */

/* One list of the file's links. The links of a list are consecutive rows, and the lists cover LW_T_LINK
 * in order. */
typedef struct lw_link_list {
  lw_section_row section; /* the section */
  uint16_t version;       /* the list's version word */
  uint16_t has_library;   /* 1 when qualified_name and the words below are present in the file */
  lw_fourcc root;         /* the four characters at the root of the list */
  lw_span qualified_name; /* text: the file's own qualified name: the LabVIEW libraries that own it, outermost
                             first, then its name, joined by ':' */
  lw_word_row words_first; /* numbers; role not known */
  uint32_t words_count;
  lw_link_row links_first; /* its links */
  uint32_t links_count;
  lw_span rest;           /* undecoded: what follows the last link the reader could read */
} lw_link_list;

/* One thing the file depends on: a VI it calls, a shared library, a LabVIEW class and the like. The
 * links of a list are consecutive rows. */
typedef struct lw_link {
  lw_fourcc kind;         /* the link's kind, such as IUVI for a VI the file calls */
  lw_link_part_row parts_first; /* its whole body, in file order */
  uint32_t parts_count;
} lw_link;

/* How a link part is written. The comment of each kind says what lw_link_part.value, extent and bytes
 * hold. */
typedef enum lw_link_part_kind : uint16_t {
  LW_LINK_PART_KIND_NAME,           /* a qualified name. value: its first row of LW_T_TEXT. extent: its count */
  LW_LINK_PART_KIND_PATH,           /* a path. value: the path's four-character form. bytes: its body */
  LW_LINK_PART_KIND_TEXT,           /* bytes: a text */
  LW_LINK_PART_KIND_NUMBER,         /* value: a number. extent: the bytes it took */
  LW_LINK_PART_KIND_WORDS,          /* value: its first row of LW_T_WORD. extent: its count */
  LW_LINK_PART_KIND_SKIP            /* undecoded: bytes the grammar steps over; for slot LW_LINK_SLOT_API_CACHE_DATA, the
                                       bytes after a big-endian u32 that counts them */
} lw_link_part_kind;

/* Which piece of its kind's grammar a link part is. */
typedef enum lw_link_slot : uint16_t {
  LW_LINK_SLOT_BASIC_NAME, /* the target's qualified name: the LabVIEW libraries that own it, outermost first, then its
                              name */
  LW_LINK_SLOT_BASIC_PATH, /* the path of the target file: a link's first path */
  LW_LINK_SLOT_PATH_EMPTY_TAIL, /* the four bytes after a path of no bytes; role not known */
  LW_LINK_SLOT_BASIC_TAIL, /* the bytes after the basic path, in files of LabVIEW 8.5 and later; role not known */
  LW_LINK_SLOT_TWO_WORD, /* a number of two bytes, or of four when its top bit is set; role not known */
  LW_LINK_SLOT_VI_REFERENCE_FLAG, /* from LabVIEW 14, a byte; unless it is 0xff, no LW_LINK_SLOT_VI_REFERENCE follows */
  LW_LINK_SLOT_VI_REFERENCE, /* twelve bytes of a typed link; role not known */
  LW_LINK_SLOT_TYPED_TAIL, /* four bytes that end a typed link, from LabVIEW 12; role not known */
  LW_LINK_SLOT_OFFSETS, /* words: oids of objects of the linking file that use the target */
  LW_LINK_SLOT_LEGACY_OFFSETS, /* words of files before LabVIEW 8.6, read as LW_LINK_SLOT_OFFSETS */
  LW_LINK_SLOT_HEAP_PATH, /* the path of the file of the LabVIEW library that owns the target; empty when none is
                             recorded */
  LW_LINK_SLOT_SUB_VI_NAME, /* a name an IUVI link holds after its paths; role not known */
  LW_LINK_SLOT_FLAG, /* a byte; of a VIVI link, not 0 when a GUID follows */
  LW_LINK_SLOT_FIXED_SKIP, /* bytes of a fixed length; role not known */
  LW_LINK_SLOT_NAME, /* a qualified name of a list of names and paths */
  LW_LINK_SLOT_PATH, /* the path that follows an LW_LINK_SLOT_NAME */
  LW_LINK_SLOT_BOOLEAN, /* a boolean of one or two bytes; role not known */
  LW_LINK_SLOT_STRING, /* a text with a four-byte length, whose role depends on the link's kind */
  LW_LINK_SLOT_COUNT, /* the number of entries of the list that follows */
  LW_LINK_SLOT_API_CACHE_HEAD, /* the head of an API cache; role not known */
  LW_LINK_SLOT_API_CACHE, /* numbers of an API cache; role not known */
  LW_LINK_SLOT_HEAP_API_OFFSETS, /* LW_LINK_SLOT_OFFSETS of a link of kind DyOM, PNOM or one whose kind ends in PI */
  LW_LINK_SLOT_FILE_TAIL, /* four bytes before the offsets of a link to a file; role not known */
  LW_LINK_SLOT_ASSEMBLY_PATH, /* the path of a .NET assembly, from LabVIEW 10 */
  LW_LINK_SLOT_ASSEMBLY_NAME, /* one of the four names of a .NET assembly, before LabVIEW 8.5; not observed */
  LW_LINK_SLOT_FUNCTION_NAME, /* the name of the function a shared-library link calls */
  LW_LINK_SLOT_TYPE_DESCRIPTOR, /* a type descriptor, stepped over undecoded */
  LW_LINK_SLOT_TOP_INDEX, /* a top-level type index after the type descriptors; role not known */
  LW_LINK_SLOT_MEMBER_OWNERS, /* the owners of a member, outermost first */
  LW_LINK_SLOT_MEMBER_LENGTH, /* the length byte of a member's name record */
  LW_LINK_SLOT_MEMBER_TAG, /* the tag byte of a member's name record; role not known */
  LW_LINK_SLOT_MEMBER_NAME, /* the member's name */
  LW_LINK_SLOT_GUID, /* the GUID of a VIVI link, as 36 characters */
  LW_LINK_SLOT_API_CACHE_DATA /* the counted bytes of an API cache, held as LW_LINK_PART_KIND_SKIP; role not known */
} lw_link_slot;

/* One piece of a link's body. The pieces of a link are in file order. */
typedef struct lw_link_part {
  lw_link_part_kind kind; /* how it is written */
  lw_link_slot slot;      /* which piece of the kind's grammar it is */
  uint32_t value;         /* by kind */
  uint32_t extent;        /* by kind */
  lw_span bytes;          /* by kind: a path's body, or a text */
  lw_span rest;           /* undecoded: bytes the grammar steps over */
} lw_link_part;

/* ---- STORED: declared sections ---------------------------------------------------------- */

/* Every row below is the head row of one section, or a child of one. Signatures, counts, lengths,
 * checksums and words that repeat another field are not stored: lw_emit writes them. */

/* How a text block is written. The comment of each form says what lw_text_block's fields hold. */
typedef enum lw_text_form : uint32_t {
  LW_TEXT_FORM_PASCAL,         /* text: one Pascal string, a length byte and the text */
  LW_TEXT_FORM_COUNTED,        /* text: a u32 length and the text. slack: the zero bytes after it */
  LW_TEXT_FORM_PATH,           /* a PTH0 path. value: its path type. texts: its components */
  LW_TEXT_FORM_LIST,           /* texts: a u32 count and one Pascal string per text */
  LW_TEXT_FORM_SYMBOLS,        /* a u32 count, then that many names and that many values, each a u32 length and text.
                                  texts: the names, then the values */
  LW_TEXT_FORM_BOOKMARKS,      /* two counted tables of entries, each a u32 length and text; the first table's entries
                                  are each led by two words, the second's by one. value: the first table's entry count.
                                  words: the leading words in file order. texts: the entries' texts in file order */
  LW_TEXT_FORM_SLOTS,          /* texts: a u32 count and one 256-byte field per text, a Pascal string and zero fill */
  LW_TEXT_FORM_PATHS,          /* a u32 count and that many PTH0 paths, each the magic, a u32 length of what follows
                                  it, a u16 path type and a u16-counted list of Pascal strings. words: per path, its
                                  type and its component count. texts: the components in file order */
  LW_TEXT_FORM_COUNTED_LIST,   /* texts: each a u32 length and the text, to the end of the section */
  LW_TEXT_FORM_SHORT_LIST      /* texts: a u16 count and one Pascal string per text */
} lw_text_form;

/* A section made of texts. */
typedef struct lw_text_block {
  lw_section_row section; /* the section */
  lw_text_form form;      /* how it is written */
  uint32_t value;         /* by form */
  lw_span text;           /* text: by form */
  lw_text_row texts_first; /* by form */
  uint32_t texts_count;
  lw_word_row words_first; /* by form */
  uint32_t words_count;
  uint32_t slack;         /* how many zero bytes follow the text */
  lw_span rest;           /* undecoded: what follows the structure the form describes */
} lw_text_block;

/* How a number block is written. The comment of each form says what lw_number_block's fields hold. */
typedef enum lw_number_form : uint32_t {
  LW_NUMBER_FORM_WORDS,       /* words: big-endian u32 words from the start of the body; rest follows them */
  LW_NUMBER_FORM_COUNTED,     /* a big-endian u32 count, then words: that many big-endian u32 words */
  LW_NUMBER_FORM_HALVES,      /* words: big-endian u16 numbers that fill the body */
  LW_NUMBER_FORM_LITTLE_COUNTED, /* a little-endian u16 count, then words: that many little-endian u16 numbers */
  LW_NUMBER_FORM_RECORDS,     /* a big-endian u32 count, then records: that many lw_number_record of two big-endian
                                 u32 words and a byte */
  LW_NUMBER_FORM_SCOPES,      /* a big-endian u32 count, then records: that many lw_number_record of a lead byte
                                 (lw_number_scope) and, unless the lead closes a scope, a big-endian u32 word */
  LW_NUMBER_FORM_ZEROS,       /* value: how many zero bytes lead the body; rest follows them */
  LW_NUMBER_FORM_BYTES,       /* words: the bytes that fill the body */
  LW_NUMBER_FORM_LITTLE_WORDS /* words: little-endian u32 words from the start of the body; rest follows them */
} lw_number_form;

/* A section made of numbers: tables of object ids, small fixed records, counted lists. */
typedef struct lw_number_block {
  lw_section_row section; /* the section */
  lw_number_form form;    /* how it is written */
  uint32_t value;         /* by form */
  lw_word_row words_first; /* the numbers */
  uint32_t words_count;
  lw_number_record_row records_first; /* by form */
  uint32_t records_count;
  lw_span rest;           /* undecoded: what follows the numbers the form describes */
} lw_number_block;

/* The lead byte of a record of form LW_NUMBER_FORM_SCOPES. The records that open and close scopes nest
 * as brackets. */
typedef enum lw_number_scope : uint8_t {
  LW_NUMBER_SCOPE_NONE,          /* no lead: a record of form LW_NUMBER_FORM_RECORDS */
  LW_NUMBER_SCOPE_ITEM,          /* a word follows */
  LW_NUMBER_SCOPE_OPEN,          /* a word follows; opens a scope */
  LW_NUMBER_SCOPE_CLOSE          /* no word follows; closes the scope opened last */
} lw_number_scope;

/* One record of a number block of form LW_NUMBER_FORM_RECORDS or LW_NUMBER_FORM_SCOPES. */
typedef struct lw_number_record {
  uint32_t word;          /* the first word. LW_NUMBER_FORM_RECORDS: never less than the previous record's.
                             LW_NUMBER_FORM_SCOPES: the word after the lead; zero after LW_NUMBER_SCOPE_CLOSE */
  uint32_t unknown_4;     /* LW_NUMBER_FORM_RECORDS: the second word. LW_NUMBER_FORM_SCOPES: zero */
  uint8_t unknown_8;      /* LW_NUMBER_FORM_RECORDS: the byte after the two words. LW_NUMBER_FORM_SCOPES: zero */
  lw_number_scope scope;  /* LW_NUMBER_FORM_SCOPES: the lead. LW_NUMBER_FORM_RECORDS: LW_NUMBER_SCOPE_NONE */
  uint16_t reserved;      /* zero */
} lw_number_record;

/* How a digest section is written. */
typedef enum lw_digest_form : uint32_t {
  LW_DIGEST_FORM_PLAIN,        /* the digests alone */
  LW_DIGEST_FORM_VERSIONED     /* a little-endian u32 version, then the digests */
} lw_digest_form;

/* A section of 16-byte digests. What a digest is computed from is not established. The first digest of
 * a BDPW section is observed to be the MD5 digest of no bytes in most files. */
typedef struct lw_digest {
  lw_section_row section; /* the section */
  lw_digest_form form;    /* how it is written */
  uint32_t version;       /* LW_DIGEST_FORM_VERSIONED: the version word */
  lw_span digest;         /* classed: the first 16-byte digest */
  lw_span second;         /* classed: the second 16-byte digest; empty when the section holds one */
  lw_span third;          /* classed: the third 16-byte digest; empty when the section holds fewer */
  lw_span rest;           /* undecoded: what follows the third digest */
} lw_digest;

/* A version record: the version of LabVIEW that saved the file, or of a part of it. */
typedef struct lw_version {
  lw_section_row section; /* the section */
  uint32_t version;       /* the version word: the major version as a BCD byte in bits 24 to 31, the minor in bits
                             20 to 23, the patch in bits 16 to 19, a stage byte in bits 8 to 15 and a build byte in
                             bits 0 to 7 */
  uint16_t region;        /* the region code */
  uint16_t reserved;      /* zero */
  lw_span version_text;   /* text: the version as text */
  lw_span info_text;      /* text: the record's second text, after the version text */
  lw_span rest;           /* undecoded: what follows the two texts */
} lw_version;

/* Bits of lw_save_record.status_flags: settings of the VI, the broken state recorded when it was saved,
 * and the edition that saved it. A bit without a comment is named, and its meaning is not established
 * beyond the name. */
typedef enum lw_vi_status_flags : uint32_t {
  LW_VI_STATUS_FLAG_BAD_SIGNAL = 0x1,              /* a bad signal */
  LW_VI_STATUS_FLAG_BAD_NODE = 0x2,                /* a bad node */
  LW_VI_STATUS_FLAG_BAD_SUB_VI_LINK = 0x4,         /* a bad link to a sub-VI */
  LW_VI_STATUS_FLAG_BAD_SUB_VI = 0x8,              /* a bad sub-VI */
  LW_VI_STATUS_FLAG_NOT_RESERVABLE = 0x10,         /* not reservable; not observed */
  LW_VI_STATUS_FLAG_REENTRANT = 0x20,              /* several instances of the VI may run in parallel */
  LW_VI_STATUS_FLAG_CLOSE_AFTER_CALL = 0x40,       /* close the front panel after the VI runs, if it was closed before
                                                      the call */
  LW_VI_STATUS_FLAG_POOLED_REENTRANCY = 0x80,      /* reentrant instances are pooled */
  LW_VI_STATUS_FLAG_LOAD_PANEL = 0x100,            /* load the front panel */
  LW_VI_STATUS_FLAG_NO_DIAGRAM = 0x200,            /* the block diagram is not available; not observed */
  LW_VI_STATUS_FLAG_SHOW_PANEL_ON_LOAD = 0x400,    /* show the front panel when the VI is loaded */
  LW_VI_STATUS_FLAG_DYNAMIC_DISPATCH = 0x800,      /* a dynamic-dispatch VI; not observed */
  LW_VI_STATUS_FLAG_BREAKPOINT_SET = 0x1000,       /* suspend when called; not observed */
  LW_VI_STATUS_FLAG_LIBRARY_PROTECTED = 0x2000,    /* observed set in every file whose BDPW section's first digest is not
                                                      the MD5 digest of no bytes, and in others; not every file it is set
                                                      in has an owning library, and its meaning is not established */
  LW_VI_STATUS_FLAG_RUN_ON_OPEN = 0x4000,          /* run the VI when it opens */
  LW_VI_STATUS_FLAG_SHOW_PANEL_ON_CALL = 0x8000,   /* show the front panel when the VI is called */
  LW_VI_STATUS_FLAG_BAD_COMPILE = 0x10000,         /* the compile failed; not observed */
  LW_VI_STATUS_FLAG_SUBROUTINE = 0x20000,          /* a subroutine-priority VI; priority is then
                                                      LW_VI_PRIORITY_SUBROUTINE */
  LW_VI_STATUS_FLAG_RECORD_DATA_SPACE = 0x40000,   /* record the data space */
  LW_VI_STATUS_FLAG_COMPILER_BUG = 0x80000,        /* a compiler bug; not observed */
  LW_VI_STATUS_FLAG_TYPEDEF = 0x100000,            /* a typedef control */
  LW_VI_STATUS_FLAG_STRICT_TYPEDEF = 0x200000,     /* a strict-typedef control */
  LW_VI_STATUS_FLAG_BAD_DATA_DISPLAY_OBJECT = 0x400000, /* a bad data display object */
  LW_VI_STATUS_FLAG_CONTROL_EDIT_CHANGED = 0x800000, /* the control was changed in the control editor; not observed */
  LW_VI_STATUS_FLAG_SAVE_PARALLEL = 0x1000000,     /* save parallel */
  LW_VI_STATUS_FLAG_LIBRARY_ISSUES_NO_RUN = 0x2000000, /* the owning library has a problem that stops the VI running */
  LW_VI_STATUS_FLAG_ALLOW_AUTO_PREALLOCATION = 0x4000000, /* automatic preallocation is allowed */
  LW_VI_STATUS_FLAG_EVALUATION = 0x8000000,        /* saved by an evaluation copy: its pictures carry a watermark */
  LW_VI_STATUS_FLAG_STUDENT = 0x10000000,          /* saved by a student copy: its pictures carry a watermark */
  LW_VI_STATUS_FLAG_HAS_INSANE_ITEMS = 0x20000000, /* has insane items */
  LW_VI_STATUS_FLAG_PROPERTY_TYPE_ISSUES = 0x40000000, /* has property type issues */
  LW_VI_STATUS_FLAG_BROKEN_POLYMORPHIC_VI = 0x80000000 /* a broken polymorphic VI; not observed */
} lw_vi_status_flags;

/* Bits of lw_save_record.option_flags. A bit's meaning is not established beyond its name, except where
 * its comment says more. */
typedef enum lw_vi_option_flags : uint32_t {
  LW_VI_OPTION_FLAG_TAGGED_AND_NOT_EDITED = 0x1,       /* tagged and not edited; not observed */
  LW_VI_OPTION_FLAG_HIDE_INSTANCE_VI_CAPTION = 0x2,    /* hide the caption of an instance VI */
  LW_VI_OPTION_FLAG_SYSTEM_VI = 0x4,                   /* hidden from the hierarchy window and the lists of unopened
                                                          sub-VIs */
  LW_VI_OPTION_FLAG_VISIBLE_VI = 0x8,                  /* a visible VI */
  LW_VI_OPTION_FLAG_DEBUG_WINDOW_VI = 0x10,            /* a debug window VI; not observed */
  LW_VI_OPTION_FLAG_TEMPLATE_MASK = 0x20,              /* template mask */
  LW_VI_OPTION_FLAG_SUPPRESS_TRANSACTION = 0x40,       /* transactions are disabled: the VI is a template */
  LW_VI_OPTION_FLAG_ALWAYS_CALLS_PARENT = 0x80,        /* a dynamic-dispatch VI that always calls its parent */
  LW_VI_OPTION_FLAG_UNDO_REDO_CHANGED_NO_TYPES = 0x100, /* an undo or redo changed no types; not observed */
  LW_VI_OPTION_FLAG_INLINABLE_DIAGRAM = 0x200,         /* the diagram is safe to inline */
  LW_VI_OPTION_FLAG_SOURCE_ONLY = 0x400,               /* the compiled code is saved in a separate file */
  LW_VI_OPTION_FLAG_INLINE_IF_POSSIBLE = 0x800,        /* inline into static callers when the diagram allows; not observed */
  LW_VI_OPTION_FLAG_TRANSACTION_FAILING = 0x1000,      /* a transaction is failing; not observed */
  LW_VI_OPTION_FLAG_SSE_OPTIMIZATION_OFF = 0x2000,     /* SSE optimization is disabled; not observed */
  LW_VI_OPTION_FLAG_STUDENT_ONLY = 0x4000,             /* student only; not observed */
  LW_VI_OPTION_FLAG_EVALUATION_ONLY = 0x8000,          /* evaluation only; not observed */
  LW_VI_OPTION_FLAG_ALLOW_POLYMORPHIC_TYPE_ADAPT = 0x10000, /* a polymorphic VI that adapts to the wired type */
  LW_VI_OPTION_FLAG_SHOULD_INLINE = 0x20000,           /* inlined into static callers */
  LW_VI_OPTION_FLAG_RECALCULATE_PANEL_DATA_SPACE = 0x40000, /* recalculate the front panel's data space; not observed */
  LW_VI_OPTION_FLAG_POLYMORPHIC_VI = 0x80000,          /* a polymorphic VI; not observed, while polymorphic VIs are observed of
                                                          kind LW_VI_KIND_POLYMORPHIC */
  LW_VI_OPTION_FLAG_CAN_PASS_CLASS_TO_DLL = 0x100000,  /* a LabVIEW class may be passed to a shared library; not observed */
  LW_VI_OPTION_FLAG_UNDO_REDO_IN_PROGRESS = 0x200000,  /* an undo or redo is in progress; not observed */
  LW_VI_OPTION_FLAG_DRAW_INSTANCE_ICON = 0x400000,     /* draw the instance icon rather than the polymorphic VI's */
  LW_VI_OPTION_FLAG_SHOW_POLYMORPHIC_SELECTOR = 0x800000, /* show the polymorphic selector when the VI is placed on a
                                                          diagram */
  LW_VI_OPTION_FLAG_CLEAR_INDICATORS_ON_CALL = 0x1000000, /* clear charts and other indicators when called */
  LW_VI_OPTION_FLAG_DEFAULT_GROWN_VIEW = 0x2000000,    /* show a grown view by default */
  LW_VI_OPTION_FLAG_DO_NOT_CLONE = 0x4000000,          /* do not clone; not observed */
  LW_VI_OPTION_FLAG_PRIVATE_DATA_FOR_CLASS = 0x8000000, /* the private data of a LabVIEW class; not observed */
  LW_VI_OPTION_FLAG_INSTANCE_VI = 0x10000000,          /* an instance VI of an Express VI */
  LW_VI_OPTION_FLAG_DEFAULT_ERROR_HANDLING = 0x20000000, /* automatic error handling */
  LW_VI_OPTION_FLAG_REMOTE_PANEL = 0x40000000,         /* a remote front panel */
  LW_VI_OPTION_FLAG_SUPPRESS_INSTANCE_HALO = 0x80000000 /* do not draw the halo of an instance */
} lw_vi_option_flags;

/* Bits of lw_save_record.window_flags whose name is known. */
typedef enum lw_vi_window_flags : uint16_t {
  LW_VI_WINDOW_FLAG_FLOATING = 0x2, /* floating, or hidden when the LabVIEW software is not the active application;
                                       LW_VI_WINDOW_FLAG_BIT9 repeats it */
  LW_VI_WINDOW_FLAG_CAN_CLOSE = 0x8, /* the user may close the window */
  LW_VI_WINDOW_FLAG_CAN_RESIZE = 0x10, /* the user may resize the window */
  LW_VI_WINDOW_FLAG_CAN_MINIMIZE = 0x20, /* the user may minimize the window */
  LW_VI_WINDOW_FLAG_TRANSPARENT = 0x40, /* the window runs transparently */
  LW_VI_WINDOW_FLAG_BIT9 = 0x200    /* observed set exactly when LW_VI_WINDOW_FLAG_FLOATING is */
} lw_vi_window_flags;

/* Bits of lw_save_record.hidden_button_flags, the toolbar buttons hidden while the VI runs, whose name is
 * known. */
typedef enum lw_vi_hidden_button_flags : uint16_t {
  LW_VI_HIDDEN_BUTTON_FLAG_RUN = 0x1,               /* the Run button */
  LW_VI_HIDDEN_BUTTON_FLAG_RUN_CONTINUOUSLY = 0x20, /* the Run Continuously button */
  LW_VI_HIDDEN_BUTTON_FLAG_ABORT = 0x80             /* the Abort button */
} lw_vi_hidden_button_flags;

/* Bits of lw_save_record.panel_flags whose name is known. */
typedef enum lw_vi_panel_flags : uint16_t {
  LW_VI_PANEL_FLAG_VERTICAL_SCROLL_BAR = 0x1,   /* show the vertical scroll bar */
  LW_VI_PANEL_FLAG_HORIZONTAL_SCROLL_BAR = 0x2, /* show the horizontal scroll bar */
  LW_VI_PANEL_FLAG_TITLE_BAR = 0x4,             /* show the title bar */
  LW_VI_PANEL_FLAG_TOOLBAR = 0x8,               /* show the toolbar while the VI runs */
  LW_VI_PANEL_FLAG_MENU_BAR = 0x10,             /* show the menu bar while the VI runs */
  LW_VI_PANEL_FLAG_AUTO_CENTER = 0x20,          /* center the window when the VI runs */
  LW_VI_PANEL_FLAG_SIZE_TO_SCREEN = 0x40,       /* maximize the window when the VI runs */
  LW_VI_PANEL_FLAG_NO_RUNTIME_POPUP = 0x80,     /* no default run-time shortcut menus on front-panel objects */
  LW_VI_PANEL_FLAG_MARK_RETURN_BUTTON = 0x100,  /* highlight the Boolean control whose shortcut key is Enter */
  LW_VI_PANEL_FLAG_SCALE_PROPORTIONALLY = 0x400 /* keep the window's proportions across monitor resolutions */
} lw_vi_panel_flags;

/* Bits of lw_save_record.state_flags whose name is known. */
typedef enum lw_vi_state_flags : uint32_t {
  LW_VI_STATE_FLAG_DEBUG_CAPABLE = 0x200, /* breakpoints, probes, highlighting and single-stepping are allowed */
  LW_VI_STATE_FLAG_PRINT_AFTER_EXECUTION = 0x8000 /* print the front panel every time the VI completes; not observed */
} lw_vi_state_flags;

/* The values of lw_save_record.priority that have a name; the file may hold others. */
typedef enum lw_vi_priority : uint16_t {
  LW_VI_PRIORITY_BACKGROUND = 0,    /* background priority; not observed */
  LW_VI_PRIORITY_NORMAL = 1,        /* normal priority */
  LW_VI_PRIORITY_ABOVE_NORMAL = 2,  /* above normal priority */
  LW_VI_PRIORITY_HIGH = 3,          /* high priority; not observed */
  LW_VI_PRIORITY_TIME_CRITICAL = 4, /* time-critical priority */
  LW_VI_PRIORITY_SUBROUTINE = 5     /* subroutine priority, set together with LW_VI_STATUS_FLAG_SUBROUTINE */
} lw_vi_priority;

/* The values of lw_save_record.kind that have a name; the file may hold others. */
typedef enum lw_vi_kind : uint16_t {
  LW_VI_KIND_DIALOG = 0,          /* a dialog-box VI; not observed */
  LW_VI_KIND_PROBE = 1,           /* a custom-probe VI; not observed */
  LW_VI_KIND_STANDARD = 2,        /* a VI with a front panel and a block diagram */
  LW_VI_KIND_CLIPBOARD = 3,       /* a clipboard VI; not observed */
  LW_VI_KIND_GLOBAL = 4,          /* the VI behind a global variable */
  LW_VI_KIND_HIERARCHY = 5,       /* a hierarchy VI; not observed */
  LW_VI_KIND_CONTROL = 6,         /* a custom control or indicator */
  LW_VI_KIND_CONFIG = 7,          /* a configuration VI; not observed */
  LW_VI_KIND_PROXY_CALLER = 8,    /* a proxy-caller VI; not observed */
  LW_VI_KIND_PROXY_CALLEE = 9,    /* a proxy-callee VI; not observed */
  LW_VI_KIND_SUBSYSTEM = 10,      /* a simulation subsystem; not observed */
  LW_VI_KIND_POLYMORPHIC = 11,    /* a polymorphic VI. Its instances are the files of its VIVI links; its CPST section
                                     holds one menu text per instance, not the instances' names */
  LW_VI_KIND_FACADE = 12,         /* an XControl facade */
  LW_VI_KIND_METHOD = 13          /* an XControl method */
} lw_vi_kind;

/* The values of lw_save_record.execution_system that have a name; the file may hold others. */
typedef enum lw_vi_execution_system : int32_t {
  LW_VI_EXECUTION_SYSTEM_SAME_AS_CALLER = -1,  /* the caller's execution system */
  LW_VI_EXECUTION_SYSTEM_USER_INTERFACE = 0,   /* the user interface */
  LW_VI_EXECUTION_SYSTEM_STANDARD = 1,         /* standard */
  LW_VI_EXECUTION_SYSTEM_INSTRUMENT_IO = 2,    /* instrument I/O */
  LW_VI_EXECUTION_SYSTEM_DATA_ACQUISITION = 3, /* data acquisition; not observed */
  LW_VI_EXECUTION_SYSTEM_OTHER1 = 4,           /* other 1; not observed */
  LW_VI_EXECUTION_SYSTEM_OTHER2 = 5            /* other 2 */
} lw_vi_execution_system;

/* The values of lw_save_record.control_style that have a name; the file may hold others. */
typedef enum lw_vi_control_style : uint16_t {
  LW_VI_CONTROL_STYLE_MODERN = 0,  /* modern */
  LW_VI_CONTROL_STYLE_CLASSIC = 1, /* classic */
  LW_VI_CONTROL_STYLE_SYSTEM = 2,  /* system */
  LW_VI_CONTROL_STYLE_SILVER = 3,  /* silver */
  LW_VI_CONTROL_STYLE_NXG = 4      /* NXG */
} lw_vi_control_style;

/* What follows the digest at offset 96 of a save record. */
typedef enum lw_save_tail_form : uint32_t {
  LW_SAVE_TAIL_FORM_NONE,       /* nothing follows digest_96 */
  LW_SAVE_TAIL_FORM_WORDS,      /* unknown_112 and unknown_116 */
  LW_SAVE_TAIL_FORM_GUID,       /* those words, then unknown_120 */
  LW_SAVE_TAIL_FORM_GUID_BYTE,  /* those, then unknown_136 as one byte */
  LW_SAVE_TAIL_FORM_GUID_WORDS, /* those words and unknown_120, then unknown_136 and unknown_140 */
  LW_SAVE_TAIL_FORM_DIGEST,     /* those, then digest_144 */
  LW_SAVE_TAIL_FORM_OTHER       /* rest: what follows digest_96 takes none of these forms; not observed */
} lw_save_tail_form;

/* The save record: a version word, the VI's kind, its settings and its status bits. */
typedef struct lw_save_record {
  lw_section_row section; /* the section */
  uint32_t version;       /* a version word, laid out as lw_version.version, whose patch digit is 0. It is not the
                             full version that saved the file, which the row lw_summary.version_row names holds */
  lw_vi_status_flags status_flags; /* settings and status bits */
  lw_vi_option_flags option_flags; /* option bits */
  uint32_t flags_12;      /* further option bits */
  lw_vi_state_flags state_flags; /* state bits, some with a role not known */
  uint32_t unknown_28;    /* a word */
  lw_vi_execution_system execution_system; /* the execution system */
  uint32_t panel_grid;    /* the front panel's grid size */
  uint32_t diagram_grid;  /* the block diagram's grid size */
  uint16_t unknown_16;    /* a half-word */
  lw_vi_window_flags window_flags; /* window bits, some with a role not known */
  lw_vi_hidden_button_flags hidden_button_flags; /* the toolbar buttons hidden, and bits with a role not known */
  lw_vi_panel_flags panel_flags; /* front-panel bits, some with a role not known */
  lw_vi_priority priority; /* the execution priority */
  lw_vi_kind kind;        /* the kind of VI */
  uint16_t region;        /* the region code of the LabVIEW version that saved the file, as the version section of id 4
                             gives it */
  lw_vi_control_style control_style; /* the style of new controls */
  uint32_t unknown_40;    /* a word, observed to be zero or four printable characters */
  uint32_t unknown_44;    /* the same word again */
  uint32_t unknown_48;    /* a word */
  lw_span unknown_52;     /* 16 bytes: a version-4 GUID, in Microsoft's byte order or in big-endian order, or 16 zero
                             bytes, in every file but a few */
  lw_span unknown_80;     /* 16 bytes of the same form as unknown_52 */
  lw_span digest_96;      /* classed: the 16-byte digest at offset 96; empty when the record ends there */
  lw_save_tail_form tail_form; /* which of the fields below follow digest_96 */
  uint32_t unknown_112;   /* the word at offset 112 */
  uint32_t unknown_116;   /* the word at offset 116 */
  uint32_t unknown_136;   /* LW_SAVE_TAIL_FORM_GUID_BYTE: the byte at offset 136. LW_SAVE_TAIL_FORM_GUID_WORDS and
                             LW_SAVE_TAIL_FORM_DIGEST: the word there */
  uint32_t unknown_140;   /* the word at offset 140 */
  lw_span unknown_120;    /* the 16 bytes at offset 120, of the same form as unknown_52 */
  lw_span digest_144;     /* classed: LW_SAVE_TAIL_FORM_DIGEST: the 16 bytes at offset 144, a digest. Some records are
                             observed to hold the MD5 digest of no bytes, and others 16 zero bytes */
  lw_span rest;           /* undecoded: LW_SAVE_TAIL_FORM_OTHER: what follows digest_96 */
} lw_save_record;

/* The revision history record. */
typedef struct lw_history {
  lw_section_row section; /* the section */
  uint32_t format_version; /* the record's format */
  uint32_t flags;         /* history bits */
  uint32_t revision;      /* the revision number */
  uint32_t zero_12;       /* a word */
  uint32_t zero_28;       /* a word */
  uint32_t zero_32;       /* a word */
  int16_t unknown_rect_top;    /* the top of a rectangle */
  int16_t unknown_rect_left;   /* the left of that rectangle */
  int16_t unknown_rect_bottom; /* the bottom of that rectangle */
  int16_t unknown_rect_right;  /* the right of that rectangle */
  uint32_t unknown_16;    /* a word */
  uint32_t unknown_36;    /* a word */
} lw_history;

/* The font table that the heaps' text runs name fonts from. */
typedef struct lw_font_table {
  lw_section_row section; /* the section */
  uint16_t version;       /* the table's format */
  uint16_t platform;      /* the platform that saved it; LW_TEXT_ENCODING_BASIS_PLATFORM reads it */
  uint16_t predefined_slots; /* how many of the leading fonts are predefined */
  uint16_t reserved;      /* zero */
  lw_font_row fonts_first; /* its fonts */
  uint32_t fonts_count;
  lw_span rest;           /* undecoded: what follows the names */
} lw_font_table;

/* One font of a font table.
 *
 * File layout: the names follow the records as Pascal strings, packed in the order of the fonts that
 * have one. */
typedef struct lw_font {
  uint32_t name_offset;   /* where its name lies, from the start of the body; 0 when it has none */
  uint16_t size;          /* the point size */
  uint8_t unknown_6;      /* bits */
  uint8_t style;          /* style bits */
  uint16_t weight;        /* the weight */
  uint16_t resolved_size; /* the pixel size it renders at */
  uint16_t unknown_12;    /* a metric */
  uint16_t unknown_14;    /* a metric */
  lw_span name;           /* text: the font's name; empty when it has none */
} lw_font;

/* How a type reference names its type. */
typedef enum lw_type_ref_form : uint32_t {
  LW_TYPE_REF_FORM_INDEX,      /* index: a big-endian u16 top-level position, counted from 1, in the document's one
                                  VCTP pool */
  LW_TYPE_REF_FORM_POOL,       /* pool: the section's own type pool, whose one top-level type is the type */
  LW_TYPE_REF_FORM_PREFIXED    /* a big-endian u16 equal to the body's length, then rest */
} lw_type_ref_form;

/* A section that names one type: the connector pane's (CONP, CPC2, CPD2) or the front panel's datalog
 * type (FPTD). The type the CONP section names is lw_summary.connector. */
typedef struct lw_type_ref {
  lw_section_row section; /* the section */
  lw_type_ref_form form;  /* how it names the type */
  uint32_t index;         /* LW_TYPE_REF_FORM_INDEX: the top-level position, counted from 1, in the document's one
                             VCTP pool */
  lw_type_pool_row pool;  /* LW_TYPE_REF_FORM_POOL: the section's own pool; otherwise LW_NONE */
  lw_span rest;           /* undecoded: LW_TYPE_REF_FORM_PREFIXED: the bytes after the length */
} lw_type_ref;

/* A 32 by 32 icon of palette indices, rows top to bottom. */
typedef struct lw_icon {
  lw_section_row section; /* the section */
  uint32_t depth;         /* bits per pixel: 8, 4 or 1 */
  lw_span pixels;         /* the pixels: 32 * 32 * depth / 8 bytes. At 1 bit the pixels are packed most significant
                             bit first, 1 black and 0 white. At 8 bits each byte is an index into the classic
                             Macintosh 256-color system palette. At 4 bits each nibble is an index into a palette that
                             is not established */
} lw_icon;

/* How a data-space image is written. */
typedef enum lw_image_form : uint32_t {
  LW_IMAGE_FORM_HEADER,        /* the geometry alone; not observed */
  LW_IMAGE_FORM_PNG,           /* the head and six more bytes, then a PNG image */
  LW_IMAGE_FORM_PADDED_PNG,    /* the head and eight more bytes, then a PNG image */
  LW_IMAGE_FORM_RASTER         /* the head and six more bytes, then pixels */
} lw_image_form;

/* A data-space image. The head repeats the geometry and holds zero words; lw_emit writes those. */
typedef struct lw_image {
  lw_section_row section; /* the section */
  lw_image_form form;     /* how it is written */
  uint16_t width;         /* the width the head records */
  uint16_t height;        /* the height the head records */
  uint16_t depth;         /* bits per pixel */
  uint16_t unknown_16;    /* not LW_IMAGE_FORM_HEADER: the half-word at offset 16 */
  int32_t pixel_bytes;    /* the raster's size in bytes; another value before a PNG image */
  lw_picture_row picture; /* the PNG forms: the PNG image; otherwise LW_NONE */
  uint32_t length_12;     /* not LW_IMAGE_FORM_HEADER: the word at offset 12, the number of bytes after it */
  uint32_t length_18;     /* not LW_IMAGE_FORM_HEADER: the word at offset 18, the number of bytes after it */
  uint32_t unknown_40;    /* not LW_IMAGE_FORM_HEADER: the word at offset 40 */
  uint16_t unknown_44;    /* not LW_IMAGE_FORM_HEADER: the half-word at offset 44 */
  uint16_t unknown_46;    /* LW_IMAGE_FORM_PADDED_PNG: the half-word at offset 46 */
  lw_span head;           /* undecoded: LW_IMAGE_FORM_HEADER: the 6 bytes after the geometry */
  lw_span pixels;         /* classed: LW_IMAGE_FORM_RASTER: width * height * depth / 8 bytes of pixels, whose channel
                             order and row padding are not established */
  lw_span rest;           /* undecoded: what follows the PNG image or the pixels */
} lw_image;

/* Which picture format a picture is. */
typedef enum lw_picture_form : uint32_t {
  LW_PICTURE_FORM_PNG, /* a PNG image */
  LW_PICTURE_FORM_MNG  /* an MNG animation */
} lw_picture_form;

/* A PNG or MNG stream. Its signature, chunk lengths and checksums are not stored. */
typedef struct lw_picture {
  lw_section_row section; /* the section */
  lw_picture_form form;   /* which format it is */
  uint32_t width;         /* the width of the image, or of an MNG frame */
  uint32_t height;        /* the height of the image, or of an MNG frame */
  uint32_t ticks_per_second; /* MNG: ticks per second */
  uint32_t layer_count;   /* MNG: the layer count its header states */
  uint32_t frame_count;   /* MNG: the frame count its header states */
  uint32_t play_time;     /* MNG: the play time */
  uint32_t simplicity_profile; /* MNG: the simplicity profile */
  uint16_t bit_depth;     /* PNG: the bit depth */
  uint16_t color_type;    /* PNG: the color type */
  uint16_t compression;   /* PNG: the compression method */
  uint16_t filter;        /* PNG: the filter method */
  uint16_t interlace;     /* PNG: the interlace method */
  uint16_t reserved;      /* zero */
  lw_picture_chunk_row chunks_first; /* its chunks, the end chunk last */
  uint32_t chunks_count;
  lw_span rest;           /* undecoded: what follows the end chunk */
} lw_picture;

/* One chunk of a picture after its header. */
typedef struct lw_picture_chunk {
  lw_fourcc type;         /* the chunk type */
  lw_span data;           /* the chunk's data; the file holds its checksum */
} lw_picture_chunk;

/* How a code section is written. */
typedef enum lw_code_form : uint32_t {
  LW_CODE_FORM_IMAGE,          /* only the header is read: rest holds what follows it */
  LW_CODE_FORM_REGIONS,        /* regions, a fixup table and a trailer, laid out as lw_code says */
  LW_CODE_FORM_LISTS           /* one region, a list of entries, a list of pages and a trailer, laid out as lw_code says */
} lw_code_form;

/* Compiled code for one architecture. The regions are classed as machine code and data for the
 * architecture; the reader frames every count, offset and word around them, and does not interpret
 * them. Integers in the file are little-endian, except `architecture`, and so are those of the imports
 * and fixups. Offsets are from the start of the section.
 *
 * File layout: the header is five words, unknown_0, architecture, table_at, unknown_12 and unknown_16,
 * and the characters "code". LW_CODE_FORM_REGIONS and LW_CODE_FORM_LISTS are read for the
 * architectures i386 and m386, whose address words are 4 bytes, and wx64, mx64 and AM64, whose address
 * words are 8. After the header:
 * In LW_CODE_FORM_REGIONS:
 *   1. unknown_24, unknown_28, an address word of zero, and the offset of the trailer as an address word;
 *   2. `fill` zero bytes, then the regions back to back, up to table_at;
 *   3. the fixup table: the word 0xBADEEBAD, the number of imports, the number of regions, two zero words
 *      and each region's offset; each import as its two half-words, a count and that many fixups; then
 *      each region's offset again, a count and that many fixups;
 *   4. the trailer: the characters "CODE", trailer_unknown_4, two address words of zero, the trailer's
 *      offset again, a count of texts, and each text as a word of its length and its bytes, padded with
 *      zero bytes to a multiple of four.
 * In LW_CODE_FORM_LISTS:
 *   1. unknown_24 and unknown_28 when unknown_12 has bit 0x100, an address word of zero, and the offset of
 *      the trailer as an address word;
 *   2. one region, up to table_at;
 *   3. entries, then an address word of zero;
 *   4. pages, then `fill` zero bytes up to the trailer;
 *   5. the trailer: the characters "CODE", trailer_unknown_4, trailer_fill zero bytes, the trailer's offset
 *      again as an address word, and, when `counted` is 1, a count of texts and the texts as in
 *      LW_CODE_FORM_REGIONS. */
typedef struct lw_code {
  lw_section_row section; /* the section */
  lw_code_form form;      /* how it is written */
  lw_fourcc architecture; /* the target architecture */
  uint32_t unknown_0;     /* the word at offset 0; in LW_CODE_FORM_REGIONS, an offset that lies in a region */
  uint32_t table_at;      /* the word at offset 8: where the regions end, and where the fixup table begins in
                             LW_CODE_FORM_REGIONS and the entries in LW_CODE_FORM_LISTS */
  uint32_t unknown_12;    /* the word at offset 12 */
  uint32_t unknown_16;    /* the word at offset 16 */
  uint32_t unknown_24;    /* LW_CODE_FORM_REGIONS, and LW_CODE_FORM_LISTS when unknown_12 has bit 0x100: the word at
                             offset 24 */
  uint32_t unknown_28;    /* LW_CODE_FORM_REGIONS, and LW_CODE_FORM_LISTS when unknown_12 has bit 0x100: the word at
                             offset 28 */
  uint32_t fill;          /* LW_CODE_FORM_REGIONS: how many zero bytes lie between the header and the first region.
                             LW_CODE_FORM_LISTS: how many lie between the pages and the trailer */
  uint32_t trailer_unknown_4; /* LW_CODE_FORM_REGIONS and LW_CODE_FORM_LISTS: the word after "CODE" */
  uint32_t trailer_fill;  /* LW_CODE_FORM_LISTS: how many zero bytes lie between trailer_unknown_4 and the trailer's
                             offset, a multiple of four */
  uint32_t counted;       /* LW_CODE_FORM_LISTS: 1 when the trailer ends with a count of texts, 0 when it ends with the
                             trailer's offset */
  lw_code_region_row regions_first; /* its regions, in file order */
  uint32_t regions_count;
  lw_code_import_row imports_first; /* the imports of its fixup table, in file order */
  uint32_t imports_count;
  lw_text_row texts_first; /* the trailer's texts, printable ASCII; role not known */
  uint32_t texts_count;
  lw_span entries;        /* LW_CODE_FORM_LISTS: the list at table_at, eight bytes an entry: an offset word into the
                             region and two half-words (role not known). The entry whose offset word is 1
                             closes the list and is its last */
  lw_span pages;          /* LW_CODE_FORM_LISTS: a half-word count of 64 KiB pages, then for each page a half-word
                             count and that many half-word offsets in it; each offset is the place of an address
                             word in the region whose value is an offset into the region */
  lw_span rest;           /* undecoded: LW_CODE_FORM_IMAGE: what follows the header */
} lw_code;

/* One region of a code section: one of the regions of form LW_CODE_FORM_REGIONS, or the one region of
 * form LW_CODE_FORM_LISTS, which lists no fixups. */
typedef struct lw_code_region {
  uint32_t offset;        /* where it begins in the section */
  lw_span bytes;          /* classed: machine code and data for the section's architecture */
  lw_code_fixup_row fixups_first; /* the fixups the table lists after this region's offset. Each one's unknown_8 word,
                             added to that offset, does not pass the fixup table */
  uint32_t fixups_count;
} lw_code_region;

/* One import of a code section's fixup table: two framed half-words and the fixups listed after
 * them. */
typedef struct lw_code_import {
  uint16_t unknown_0;     /* the first half-word */
  uint16_t unknown_2;     /* the second half-word */
  lw_code_fixup_row fixups_first; /* its fixups */
  uint32_t fixups_count;
} lw_code_import;

/* One fixup of an import or a region of a code section: a place in a region, and the words the table
 * gives it. */
typedef struct lw_code_fixup {
  uint16_t unknown_0;     /* the first half-word. In i386 sections, a fixup whose unknown_0 is 2 lies right after a
                             byte 0xE8, the x86 call opcode */
  uint16_t region;        /* the region the place lies in: its place among the section's regions, counted from 0 */
  uint32_t offset;        /* where the place lies, from the start of that region */
  uint32_t unknown_8;     /* the third word; lw_code_region.fixups bounds it */
} lw_code_fixup;

/* Which kind of tag store a tag store is. */
typedef enum lw_tag_store_form : uint32_t {
  LW_TAG_STORE_FORM_VI,             /* entries: the VI's tags */
  LW_TAG_STORE_FORM_DIAGRAM         /* the BDTS and FPTS sections. objects: an oid and a tag count per object. entries:
                                       their tags in turn */
} lw_tag_store_form;

/* How a tag's value is framed. */
typedef enum lw_tag_value_framing : uint32_t {
  LW_TAG_VALUE_FRAMING_BARE,      /* the flattened variant alone */
  LW_TAG_VALUE_FRAMING_LENGTH,    /* a big-endian u32 length, then the flattened variant */
  LW_TAG_VALUE_FRAMING_SELF_LENGTH /* a big-endian u32 length that counts its own four bytes, then the value */
} lw_tag_value_framing;

/* A store of name and value tags. */
typedef struct lw_tag_store {
  lw_section_row section; /* the section */
  lw_tag_store_form form; /* which kind of store it is */
  lw_tag_value_framing value_framing; /* how its values are framed */
  lw_word_row objects_first; /* LW_TAG_STORE_FORM_DIAGRAM: an oid and a tag count per object, two words each */
  uint32_t objects_count;
  lw_tag_entry_row entries_first; /* its tags */
  uint32_t entries_count;
  lw_span rest;           /* undecoded: what follows the last entry */
} lw_tag_store;

/* One name and value tag: a name and a flattened variant. */
typedef struct lw_tag_entry {
  lw_span name;           /* text: the tag's name */
  lw_variant_row variant; /* the value, when the reader frames it; otherwise LW_NONE */
  lw_span value;          /* undecoded: the value, framed as its store says, when the reader does not frame it */
} lw_tag_entry;

/* A flattened variant: the version word of the LabVIEW version that flattened it, its own types, the
 * value of its top-level type flattened by that type, and its attributes, each a u32-counted name and a
 * variant. */
typedef struct lw_variant {
  lw_section_row section; /* the section */
  uint32_t version;       /* the version word, laid out as lw_version.version */
  lw_type_pool_row pool;  /* its types and top-level list: a pool of grammar LW_TYPE_GRAMMAR_VARIANT */
  lw_span name;           /* text: an attribute's name; empty for a variant that is not an attribute */
  lw_span data;           /* the value of the one top-level type, flattened by it; empty when the list is empty */
  lw_span classed;        /* classed: when the top-level type's code is 0x30, a string, and one of its bytes is below
                             0x20 other than tab, line feed and carriage return: the string's bytes after its length
                             word, which `data` then holds alone, unless an icon edit frames them; empty otherwise */
  lw_icon_edit_row icon_edit; /* the icon edit that frames the string's bytes after its length word, for a value of the
                             tag NI_IconEditor that the reader frames; otherwise LW_NONE */
  lw_variant_row attributes_first; /* its attributes, none of which has attributes of its own */
  uint32_t attributes_count;
} lw_variant;

/* The icon editor's document, as a VI keeps it in its tag NI_IconEditor: the bytes of a string variant
 * after its length word, in the one form the reader frames.
 *
 * File layout: the version text, a carriage return and a zero byte, then a flattened object of one
 * class level:
 *   1. the u32 1, the count of levels;
 *   2. the qualified name of its class: a byte that counts the bytes after it to the end of the name,
 *      each part as a Pascal string, and a zero byte; then zero bytes up to a multiple of four from the
 *      count;
 *   3. the class version as four u16;
 *   4. the u32 length of the object's data;
 *   5. that data: data_unknown_0 and data_unknown_2 as u16; a path (the characters "PTH0", the u32 length
 *      of what follows, the u16 path type, a u16 count and the components as Pascal strings); the
 *      composite picture, u32-counted; a u32 count of layers and the layers, each a flattened object of
 *      the same shape whose data lw_icon_layer describes; four u32-counted texts; four u32 words; the
 *      font name, u32-counted; five bytes. */
typedef struct lw_icon_edit {
  lw_span version;        /* text: the version, in ASCII, before the carriage return */
  lw_text_row class_name_parts_first; /* the parts of the qualified name of its class */
  uint32_t class_name_parts_count;
  uint16_t class_major;   /* the major part of the class version */
  uint16_t class_minor;   /* the minor part of the class version */
  uint16_t class_fix;     /* the fix part of the class version */
  uint16_t class_build;   /* the build part of the class version */
  uint16_t data_unknown_0; /* the first half-word of the object's data */
  uint16_t data_unknown_2; /* the second half-word of the object's data */
  uint32_t path_type;     /* the path's type half-word */
  lw_text_row path_components_first; /* the path's components */
  uint32_t path_components_count;
  lw_span composite;      /* classed: the picture after the path, as picture drawing instructions */
  lw_icon_layer_row layers_first; /* its layers, in file order */
  uint32_t layers_count;
  lw_text_row texts_first; /* the four texts after the layers; role not known */
  uint32_t texts_count;
  lw_word_row words_first; /* the four words after the texts; role not known */
  uint32_t words_count;
  lw_span font;           /* text: the font name */
  lw_word_row end_bytes_first; /* the five bytes after the font name, one per row; role not known */
  uint32_t end_bytes_count;
} lw_icon_edit;

/* How an icon layer's picture is read. */
typedef enum lw_icon_picture_form : uint32_t {
  LW_ICON_PICTURE_FORM_OTHER,  /* picture: the whole picture, not read */
  LW_ICON_PICTURE_FORM_PIXMAP, /* one drawing instruction of opcode 0x1d: the pixel head and the pixels */
  LW_ICON_PICTURE_FORM_MASKED  /* one drawing instruction of opcode 0x28: the pixel head, the pixels and a mask */
} lw_icon_picture_form;

/* One layer of an icon edit.
 *
 * File layout: the layer's data is unknown_0 and unknown_4 as i32, its picture, u32-counted, its name,
 * u32-counted, then end_unknown_0, end_unknown_1 and end_unknown_2 as u16. A picture of form
 * LW_ICON_PICTURE_FORM_PIXMAP or LW_ICON_PICTURE_FORM_MASKED is one drawing instruction: the u16 opcode,
 * the u32 length of what follows, the u32 length of the pixels, rect_top, rect_left, rect_bottom and
 * rect_right as i16, depth as u16, picture_unknown_20 and picture_unknown_24 as u32, picture_unknown_28
 * as u16, the pixels and, for opcode 0x28, the mask. */
typedef struct lw_icon_layer {
  lw_text_row class_name_parts_first; /* the parts of the qualified name of its class */
  uint32_t class_name_parts_count;
  uint16_t class_major;   /* the major part of the class version */
  uint16_t class_minor;   /* the minor part of the class version */
  uint16_t class_fix;     /* the fix part of the class version */
  uint16_t class_build;   /* the build part of the class version */
  int32_t unknown_0;      /* the first signed word of its data */
  int32_t unknown_4;      /* the second signed word of its data */
  lw_span name;           /* text: the layer's name */
  uint8_t end_unknown_0;  /* the first byte after the name */
  uint8_t end_unknown_1;  /* the second byte after the name */
  uint16_t end_unknown_2; /* the half-word after those two bytes */
  lw_icon_picture_form picture_form; /* how its picture is read */
  int16_t rect_top;       /* the top of the rectangle the pixels fill */
  int16_t rect_left;      /* the left of the rectangle the pixels fill */
  int16_t rect_bottom;    /* the bottom of the rectangle the pixels fill */
  int16_t rect_right;     /* the right of the rectangle the pixels fill */
  uint16_t depth;         /* bits per pixel */
  uint16_t picture_unknown_28; /* the half-word at offset 28 of the instruction */
  uint32_t picture_unknown_20; /* the word at offset 20 of the instruction */
  uint32_t picture_unknown_24; /* the word at offset 24 of the instruction */
  lw_span pixels;         /* classed: the pixels, whose row layout is not established */
  lw_span mask;           /* classed: LW_ICON_PICTURE_FORM_MASKED: what follows the pixels */
  lw_span picture;        /* classed: LW_ICON_PICTURE_FORM_OTHER: the whole picture */
} lw_icon_layer;

/* Print settings. Integers and floats in the file are little-endian, except unknown_40 and unknown_44.
 *
 * File layout: 28 zero bytes follow unknown_44, and 8 follow unknown_116. */
typedef struct lw_print {
  lw_section_row section; /* the section */
  uint32_t zero_0;        /* a word */
  uint32_t unknown_4;     /* a word: 1 or 0x01000000 */
  uint32_t zero_16;       /* a word */
  uint32_t zero_24;       /* a word */
  lw_float_bits pixels_per_point; /* how many pixels make a point */
  lw_float_bits margin_top; /* the top margin */
  lw_float_bits margin_left; /* the left margin */
  lw_float_bits margin_bottom; /* the bottom margin */
  lw_float_bits margin_right; /* the right margin */
  lw_float_bits unknown_116; /* a float: one half */
  uint16_t printable_height_pixels; /* the printable area's height in pixels */
  uint16_t printable_width_pixels; /* the printable area's width in pixels */
  uint16_t printable_height_points; /* the printable area's height in points */
  uint16_t printable_width_points; /* the printable area's width in points */
  uint16_t printable_height_points_again; /* the printable area's height in points, a second time */
  uint16_t printable_width_points_again; /* the printable area's width in points, a second time */
  uint32_t unknown_8;     /* a word */
  uint32_t unknown_12;    /* a word */
  uint32_t unknown_36;    /* a word */
  uint32_t unknown_40;    /* a big-endian word */
  uint32_t unknown_44;    /* a big-endian word */
  uint32_t unknown_76;    /* a word */
  uint32_t unknown_80;    /* a word */
  uint32_t unknown_84;    /* a word */
  uint32_t unknown_88;    /* a word */
  uint32_t unknown_108;   /* a word */
  lw_word_row extra_words_first; /* the big-endian u32 words after the record */
  uint32_t extra_words_count;
} lw_print;

/* A Windows enhanced metafile. Integers in the file are little-endian. */
typedef struct lw_metafile {
  lw_section_row section; /* the section */
  int32_t bounds_left;    /* the left of the bounds, in device units */
  int32_t bounds_top;     /* the top of the bounds, in device units */
  int32_t bounds_right;   /* the right of the bounds, in device units */
  int32_t bounds_bottom;  /* the bottom of the bounds, in device units */
  int32_t frame_left;     /* the left of the frame, in hundredths of a millimeter */
  int32_t frame_top;      /* the top of the frame, in hundredths of a millimeter */
  int32_t frame_right;    /* the right of the frame, in hundredths of a millimeter */
  int32_t frame_bottom;   /* the bottom of the frame, in hundredths of a millimeter */
  uint32_t version;       /* the version the header states */
  uint32_t file_bytes;    /* the size the header states */
  uint32_t header_record_count; /* the record count the header states */
  uint16_t handle_count;  /* the number of handles the header states */
  uint16_t reserved;      /* zero */
  uint32_t description_length; /* the length of the description */
  uint32_t description_offset; /* the offset of the description */
  uint32_t palette_entries; /* the number of palette entries */
  uint32_t device_width;  /* the reference device's width */
  uint32_t device_height; /* the reference device's height */
  uint32_t device_width_mm; /* the reference device's width in millimeters */
  uint32_t device_height_mm; /* the reference device's height in millimeters */
  lw_span header_rest;    /* undecoded: the rest of the header record */
  lw_metafile_record_row records_first; /* its records, the end record last */
  uint32_t records_count;
  lw_span rest;           /* undecoded: what follows the end record */
} lw_metafile;

/* One record of a metafile after its header. Records of the types below are read into words and
 * classed spans, when their sizes agree; other records keep their parameters in rest.
 *
 * File layout, by record type of the open specification [MS-EMF]; every word is little-endian:
 *   - 76 (EMR_BITBLT) and 81 (EMR_STRETCHDIBITS), when their offsets place the bitmap right after their
 *     fixed fields: those fields (23 or 18 words, in the specification's order), the bitmap's header and
 *     color table (bitmap_info), and its pixels (bits).
 *   - 70 (EMR_COMMENT), whose data is a public comment holding a Windows metafile (identifier GDIC,
 *     comment type 0x80000001): seven words (the data size, the identifier, the comment type, three words
 *     not interpreted and the metafile's size), the metafile (windows_metafile), and the bytes that pad the
 *     record (rest).
 *   - 9, 10 and 11 (EMR_SETWINDOWEXTEX, EMR_SETWINDOWORGEX, EMR_SETVIEWPORTEXTEX): two words.
 *   - 17 to 20, 24, 25, 37 and 48 (EMR_SETMAPMODE, EMR_SETBKMODE, EMR_SETPOLYFILLMODE, EMR_SETROP2,
 *     EMR_SETTEXTCOLOR, EMR_SETBKCOLOR, EMR_SELECTOBJECT, EMR_SELECTPALETTE): one word.
 *   - 38 (EMR_CREATEPEN): five words.
 *   - 49 (EMR_CREATEPALETTE): a handle, the palette's version 0x300 and entry count as the low and high
 *     halves of one word, and each entry.
 *   - 14 (EMR_EOF): the entry count, the offset 16, each palette entry and the record's size.
 *   - 75 (EMR_EXTSELECTCLIPRGN): the region's size, the mode and the region, a 32-byte header and its
 *     rectangles. */
typedef struct lw_metafile_record {
  uint32_t type;          /* the record type */
  lw_span rest;           /* undecoded: the part of the record's parameters that is not read */
  lw_word_row words_first; /* the fixed fields of a bitmap record or a public comment record, or all of a record
                             read as words */
  uint32_t words_count;
  lw_span bitmap_info;    /* classed: a bitmap record's DIB header and color table, which its words place; empty when
                             it has none */
  lw_span bits;           /* classed: a bitmap record's DIB pixels, which its words place; empty when it has none */
  lw_span windows_metafile; /* classed: the Windows metafile that a public comment record's words place; empty when it
                               has none */
} lw_metafile_record;

/* A text record (a TRec section). */
typedef struct lw_text_record {
  lw_section_row section; /* the section */
  uint32_t unknown_8;     /* a word */
  uint32_t background;    /* the background color as 0x00RRGGBB */
  uint32_t zero_36;       /* a word */
  int16_t rect_top;       /* the top of a rectangle */
  int16_t rect_left;      /* the left of that rectangle */
  int16_t rect_bottom;    /* the bottom of that rectangle */
  int16_t rect_right;     /* the right of that rectangle */
  uint32_t unknown_0;     /* the word at offset 0 */
  uint32_t unknown_4;     /* the word at offset 4 */
  uint32_t unknown_20;    /* the word at offset 20 */
  uint32_t unknown_24;    /* the word at offset 24 */
  uint32_t unknown_28;    /* the word at offset 28 */
  uint32_t unknown_32;    /* the word at offset 32 */
  uint32_t unknown_44;    /* the word at offset 44 */
  uint32_t unknown_48;    /* the word at offset 48 */
  uint32_t unknown_52;    /* the word at offset 52 */
  uint32_t unknown_56;    /* the word at offset 56 */
  uint32_t unknown_60;    /* the word at offset 60 */
  uint32_t unknown_64;    /* the word at offset 64 */
  uint32_t unknown_68;    /* the word at offset 68 */
  lw_text_row runs_first; /* its runs, each a u32 length and the text */
  uint32_t runs_count;
} lw_text_record;

/* A heap in the c encoding: a BDHc or FPHc section. Its records are read by the rules of lw_record,
 * except that an object or reference holds no oid (LW_RECORD_FLAG_BARE_OID, LW_RECORD_FLAG_VOID_OID).
 *
 * File layout: a big-endian u32 that counts the bytes after it, the stream of records, a table of
 * big-endian u16 values, and a big-endian u32 that gives the table's length in bytes. */
typedef struct lw_c_heap {
  lw_section_row section; /* the section */
  lw_record_row records_first; /* the records of the stream */
  uint32_t records_count;
  lw_span rest;           /* undecoded: what follows the last record of the stream the reader could frame */
  lw_word_row values_first; /* the values of the table, in order */
  uint32_t values_count;
} lw_c_heap;

/* A LabVIEW library's directory, an ADir section.
 *
 * File layout: big-endian u32 words, the second the characters adir, then a big-endian u32 count and
 * that many entries. */
typedef struct lw_directory {
  lw_section_row section; /* the section */
  uint32_t unknown_0;     /* the word at offset 0 */
  uint32_t version;       /* the word after adir: the directory's format */
  uint32_t unknown_12;    /* the word at offset 12 */
  uint32_t unknown_16;    /* the word at offset 16 */
  lw_directory_entry_row entries_first; /* its entries */
  uint32_t entries_count;
} lw_directory;

/* One entry of a directory: one member of the LabVIEW library.
 *
 * File layout: eight big-endian u32 words and a Pascal string, then zero bytes up to a multiple of four
 * bytes from the start of the section. */
typedef struct lw_directory_entry {
  uint32_t id;            /* the id of the UCRF section that holds the member; the member is
                             the row lw_find(doc, LW_T_SECTION, ((uint64_t)0x55435246 << 32) | id) gives, 0x55435246
                             being UCRF */
  lw_fourcc kind;         /* the member's kind, as lw_file.kind gives it for a member that is a file */
  uint32_t version;       /* the member's lw_save_record.version, where the member has one */
  uint32_t unknown_12;    /* the word at offset 12 */
  uint32_t unknown_16;    /* the word at offset 16 */
  uint32_t unknown_20;    /* the word at offset 20 */
  uint32_t unknown_24;    /* the word at offset 24 */
  uint32_t unknown_28;    /* the word at offset 28 */
  lw_span name;           /* text: the member's name, as its UCRF section is named */
} lw_directory_entry;

/* ---- CATALOG ------------------------------------------------------------------------- */

/* The spans of catalog rows point into the catalog pool, which lw_pool gives with a null document. */

/* How sure the reader is of a name it gives. */
typedef enum lw_standing : uint16_t {
  LW_STANDING_UNNAMED,    /* the reader gives no name */
  LW_STANDING_SHAPE_ONLY, /* the name says only what part the thing plays, with its code: "Node (0x0189)" */
  LW_STANDING_INFERRED,   /* the name is a reading that is not established */
  LW_STANDING_CONFIRMED   /* the name is established */
} lw_standing;

/* What the reader knows of one section tag. */
typedef struct lw_tag {
  lw_fourcc tag;          /* the section tag; the key */
  lw_table body_table;    /* the table that usually holds the head row of a section with this tag;
                             lw_section.body_table says which table does */
  uint16_t reserved;      /* zero */
  lw_span name;           /* text: its name */
  lw_span doc;            /* text: what its sections hold */
} lw_tag;

/* What the reader knows of one object class of one heap. */
typedef struct lw_class {
  lw_class_code_key code; /* the class code; with `heap` above it, (heap << 16) | code is the key */
  lw_heap_kind heap;      /* the heap the code belongs to */
  lw_class_role role;     /* the part its objects play in the tree */
  lw_standing standing;   /* how sure the reader is of the name */
  uint16_t reserved;      /* zero */
  lw_span name;           /* text: the name as a person reads it: "case structure" */
  lw_span key;            /* text: the name as a program uses it, lower case with underscores, unique within the
                             heap and unchanged between versions of the reader: "case_structure" */
} lw_class;

/* Which records share one space of ids: the space of a record's shape and flags. */
typedef enum lw_id_space : uint16_t {
  LW_ID_SPACE_ATTRIBUTE,       /* LW_RECORD_SHAPE_NUMBER, and LW_RECORD_SHAPE_BYTES without LW_RECORD_FLAG_OPCODE */
  LW_ID_SPACE_OPCODE,          /* LW_RECORD_SHAPE_BYTES with LW_RECORD_FLAG_OPCODE */
  LW_ID_SPACE_REFERENCE,       /* LW_RECORD_SHAPE_REFERENCE */
  LW_ID_SPACE_LIST,            /* LW_RECORD_SHAPE_LIST */
  LW_ID_SPACE_TOKEN            /* LW_RECORD_SHAPE_TOKEN */
} lw_id_space;

/* How a record's value is read. The reader reads nothing of the bytes of an LW_RECORD_SHAPE_BYTES record
 * whose attribute is of kind LW_VALUE_KIND_UNKNOWN or LW_VALUE_KIND_NUMBER. */
typedef enum lw_value_kind : uint16_t {
  LW_VALUE_KIND_UNKNOWN,       /* not known */
  LW_VALUE_KIND_NUMBER,        /* a number */
  LW_VALUE_KIND_FLAG,          /* a set of flags */
  LW_VALUE_KIND_COLOR,         /* a color */
  LW_VALUE_KIND_ENUM,          /* one of a set of named values */
  LW_VALUE_KIND_ORDINAL,       /* an index or count */
  LW_VALUE_KIND_COORDINATE,    /* a coordinate */
  LW_VALUE_KIND_SIZE,          /* a size */
  LW_VALUE_KIND_POINT,         /* a point */
  LW_VALUE_KIND_PACKED_TEXT,   /* up to four characters packed in a number, the first in the highest byte */
  LW_VALUE_KIND_RECT,          /* a rectangle */
  LW_VALUE_KIND_F64,           /* a double */
  LW_VALUE_KIND_OID,           /* an oid */
  LW_VALUE_KIND_TEXT,          /* a text */
  LW_VALUE_KIND_STRING_TABLE,  /* a table of texts */
  LW_VALUE_KIND_PATH,          /* a path */
  LW_VALUE_KIND_FLATTENED,     /* a flattened value */
  LW_VALUE_KIND_WIRE_TABLE     /* a number, or bytes: the compressed table of a wire's segments, which the wire
                                  derivation reads */
} lw_value_kind;

/* What the reader knows of one record id, in the id space of the record's shape and flags. */
typedef struct lw_attribute {
  uint16_t id;            /* the record id; with `id_space` above it, (space << 16) | id is the key */
  lw_id_space id_space;   /* the id space */
  lw_value_kind value_kind; /* how to read the record's value */
  lw_standing standing;   /* how sure the reader is of the name */
  lw_span name;           /* text: its name */
} lw_attribute;

/* What kind of data a type code stands for, as a viewer or a code generator sorts types. */
typedef enum lw_type_family : uint8_t {
  LW_TYPE_FAMILY_OTHER,        /* another kind */
  LW_TYPE_FAMILY_VOID,         /* no data */
  LW_TYPE_FAMILY_INTEGER,      /* signed and unsigned integers of every width */
  LW_TYPE_FAMILY_FLOAT,        /* real floating-point numbers of every width */
  LW_TYPE_FAMILY_COMPLEX,      /* complex numbers */
  LW_TYPE_FAMILY_FIXED_POINT,  /* fixed-point numbers */
  LW_TYPE_FAMILY_ENUM,         /* an integer with named values */
  LW_TYPE_FAMILY_BOOLEAN,      /* booleans */
  LW_TYPE_FAMILY_STRING,       /* strings */
  LW_TYPE_FAMILY_PATH,         /* paths */
  LW_TYPE_FAMILY_PICTURE,      /* pictures */
  LW_TYPE_FAMILY_TIMESTAMP,    /* timestamps */
  LW_TYPE_FAMILY_ARRAY,        /* arrays */
  LW_TYPE_FAMILY_CLUSTER,      /* clusters */
  LW_TYPE_FAMILY_VARIANT,      /* variants */
  LW_TYPE_FAMILY_WAVEFORM,     /* waveforms and digital data */
  LW_TYPE_FAMILY_REFNUM,       /* refnums */
  LW_TYPE_FAMILY_CLASS,        /* an object of a LabVIEW class */
  LW_TYPE_FAMILY_FUNCTION,     /* a connector pane */
  LW_TYPE_FAMILY_TYPEDEF,      /* a typedef */
  LW_TYPE_FAMILY_TAG           /* names of channels, tasks, resources and the like */
} lw_type_family;

/* What kind of number a type code's values are. */
typedef enum lw_numeric_kind : uint8_t {
  LW_NUMERIC_KIND_NONE,        /* not a number: a boolean, or a code whose values have no fixed width */
  LW_NUMERIC_KIND_SIGNED,      /* a two's-complement integer */
  LW_NUMERIC_KIND_UNSIGNED,    /* an unsigned integer, the value of an enum among them */
  LW_NUMERIC_KIND_FLOAT,       /* a binary floating-point number; of 16 bytes, extended precision */
  LW_NUMERIC_KIND_COMPLEX      /* two floating-point numbers of half the width each, the real part and then the
                                  imaginary part */
} lw_numeric_kind;

/* What the reader knows of one type code. */
typedef struct lw_type_code {
  lw_type_code_key code;  /* the type code; the key */
  uint8_t width;          /* the bytes of one flattened value of the code, big-endian; 0 where the code fixes none */
  lw_numeric_kind numeric_kind; /* what kind of number its values are */
  lw_type_family family;  /* what kind of data it stands for */
  lw_span name;           /* text: its name */
} lw_type_code;

/* A number the format uses as a code, and its name: the row of LW_T_REFNUM_KIND and of
 * LW_T_MEASURE_FLAVOR, which share it. */
typedef struct lw_named_code {
  uint32_t code;          /* the code; the key */
  lw_span name;           /* text: its name */
} lw_named_code;

/* How the name of a built-in function is known. */
typedef enum lw_name_basis : uint32_t {
  LW_NAME_BASIS_NONE,           /* the id has no name */
  LW_NAME_BASIS_CORPUS_LABEL,   /* a label that files give nodes with the id */
  LW_NAME_BASIS_ADJACENCY,      /* the position of the id among neighboring ids whose names are known */
  LW_NAME_BASIS_REVIEW,         /* the icon drawn for the id, matched by eye to a documented function */
  LW_NAME_BASIS_TERMINAL_NAMES  /* the names that files give the id's terminals, matched to the terminal list of one
                                   documented function */
} lw_name_basis;

/* What the reader knows of one built-in function. */
typedef struct lw_primitive {
  uint32_t id;              /* the primResID attribute; the key */
  lw_span name;             /* text: its name */
  lw_name_basis name_basis; /* how the name is known */
} lw_primitive;

/* An axis of lw_primitive_terminal.offset that was not measured. */
#define LW_NOT_MEASURED INT16_MIN

/* Where a wire meets a terminal of a node drawn at one size. These rows are not read from any file:
 * they are measurements the reader carries. The rows ascend by id, then by_class, terminal_index, width
 * and height, so the rows of one id are found by bisection. */
typedef struct lw_primitive_terminal {
  uint32_t id;              /* a key of LW_T_PRIMITIVE; or, when by_class is 1, the class code of a diagram node */
  uint16_t terminal_index;  /* the lw_terminal.index of the terminal, counted from 0 */
  uint16_t by_class;        /* 1 when id is a class code */
  int16_t size[2];          /* width, height: of the icon */
  int16_t offset[2];        /* x, y: from the icon's left top; LW_NOT_MEASURED on an axis that was not measured */
} lw_primitive_terminal;

/* One value of one enumeration of this header. The table holds every enumeration except lw_table and the
 * row enumerations (lw_section_row and the like), and holds LW_NONE, LW_NO_TABLE and LW_NO_FIELD as the
 * enumeration lw_sentinel. The rows of one enumeration are contiguous and in declaration order, and the
 * enumerations are in the order this header declares them. */
typedef struct lw_enum_value {
  lw_span type;           /* text: the enumeration, as lw_field.values names it: "lw_record_shape" */
  lw_span name;           /* text: the value's name after its enumeration's prefix, in lower case: "object" for
                             LW_RECORD_SHAPE_OBJECT; for lw_sentinel, the name after LW_: "none" */
  lw_span doc;            /* text: the value's comment in this header, or empty */
  uint32_t value;         /* the value; a negative value as its bits */
  uint32_t is_flag;       /* 1 when the enumeration's values are bits to be combined */
} lw_enum_value;

/* What the reader knows of one rule that deviations and refusals name. */
typedef struct lw_rule_info {
  lw_rule rule;           /* the rule; the key */
  lw_table table;         /* the table whose rows it applies to; LW_NO_TABLE for a rule that the rows of every table
                             obey */
  uint32_t reserved;      /* zero */
  lw_span name;           /* text: its name */
  lw_span doc;            /* text: what it says */
} lw_rule_info;

#ifdef __cplusplus
}
#endif

#endif
