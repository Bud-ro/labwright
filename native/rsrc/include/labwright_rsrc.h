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

/* Marks a function of the library. Defined by the library's own build as what exports a symbol
 * from a shared library on the platform; empty for a program that uses the library. */
#ifndef LW_API
#if defined(LW_BUILD) && defined(_WIN32)
#define LW_API __declspec(dllexport)
#elif defined(LW_BUILD) && defined(__GNUC__)
#define LW_API __attribute__((visibility("default")))
#else
#define LW_API
#endif
#endif

/* labwright_rsrc reads, understands and writes LabVIEW RSRC files (VIs, controls, libraries).
 *
 * The header is C23, or C++11: its enumerations state their underlying type, so that a field of
 * a row can be declared with the enumeration it holds and keep its width.
 *
 * A parsed file is a DOCUMENT: an immutable set of TABLES. A table is an array of fixed-size
 * rows; each kind of thing in the format has one row type, declared below as a plain C struct.
 * A row names another row by its number in that row's table, and names bytes by a span into the
 * document's one byte pool. Nothing else is needed to read a document: get a table, index it.
 *
 * Tables come in three layers. The layer of a table is part of its description.
 *
 *   STORED     what the file says and cannot be worked out from anything else. These tables are
 *              complete: lw_emit writes the file from them alone. For every RSRC image x lw_parse
 *              accepts, lw_emit in LW_EMIT_FORM_INFLATED form equals x with the stored bytes of each
 *              compressed section (lw_section.compressed) replaced by the body they inflate to, a
 *              section that holds a file (LW_T_FILE) being that file in its own inflated form, and
 *              so at every depth; when no section at any depth is compressed, that is x itself.
 *              LW_EMIT_FORM_STORED compresses those
 *              sections again, and its bytes need not equal x: what is promised of them is that
 *              they parse to a document whose inflated form is the same.
 *              Bytes the library does not yet understand are still stored: a section it cannot
 *              read at all is one row of LW_T_OPAQUE, and a part of a structure it cannot read
 *              is a field of type LW_FIELD_TYPE_UNDECODED in that structure's row. Bytes it frames and can name
 *              the kind of, but does not interpret, such as machine code, are a field of type
 *              LW_FIELD_TYPE_CLASSED.
 *   DERIVED    what the stored tables mean: the object tree, positions on the diagram, wires and
 *              their ends, resolved types. Computed by the library when first asked for; never
 *              read by lw_emit.
 *   CATALOG  what the library knows without a file: class names, attribute names, primitives.
 *              Read with a null document.
 *
 * A document never changes. An edit makes a new document from an old one by replacing whole
 * stored tables; every table that was not replaced is shared between the two, so keeping old
 * documents for undo costs only what changed.
 *
 * Every function is safe to call from any thread. A document may be read from many threads.
 *
 * The comments of this header are the documentation of the library: lw_describe and the catalog
 * table LW_T_ENUM_VALUE give them, generated from this header, and so do the bindings. They follow these
 * rules, which the generator relies on.
 *
 *   A struct's or an enumeration's comment ends on the line before its typedef. The comment of a
 *   row struct documents its table, but for a row struct several tables share, whose tables each
 *   have their comment in lw_table: the row type's name, a colon and the table's text. The comment
 *   on any other value of lw_table is the name of its row type alone.
 *   A field's or a value's comment follows it on its line and may run on over the next lines; a
 *   line declares one value that has a comment. A run of rows, x_first and x_count, is one field
 *   named x, and its comment is x_first's.
 *   An array member's comment begins with the names of its elements, separated by commas and ended
 *   by a colon, and the rest is the comment of each element. The description gives one field per
 *   element, named the member's name, an underscore and the element's name.
 *   An enumeration whose comment begins "Bits of" is a set of flags, and its name ends in _flags.
 *   The values of an enumeration lw_x are named LW_X_ and a name, those of a set of flags
 *   lw_x_flags LW_X_FLAG_ and a name, and a binding names a value by that name alone. A bit whose
 *   meaning is not established is named BIT and its number: LW_PARAMETER_FLAG_BIT9 is 1 << 9. The
 *   values of lw_table (LW_T_), of the row types (LW_NO_) and LW_NONE, LW_NO_TABLE and LW_NO_FIELD
 *   are named otherwise.
 *   A comment may begin with the kind of span a declaration does not show: "text:" for a span of
 *   text, "undecoded:" and "classed:" for spans of the field types LW_FIELD_TYPE_UNDECODED and
 *   LW_FIELD_TYPE_CLASSED. The description drops the kind, which lw_field.type gives.
 *   The first sentence of a comment says what the declaration is or holds; bindings show it
 *   first and the rest after it.
 *
 * The tables keep these conventions, and a comment says only where a field departs from them.
 *
 *   Rows. Rows are numbered from 0. A field that holds a row has its table's row type (lw_frame_row)
 *   and is named for that table (frame), for it after a qualifier (default_frame, net_type) or for the
 *   part the row plays (parent, owner); where that name also names a value in a related table, it
 *   ends in _row (lw_control.label_row beside lw_object.label). A number that is not a row is not
 *   named for a table alone (lw_primitive_terminal.terminal_index).
 *   None. A row field that can name no row holds LW_NONE and is marked LW_FIELD_FLAG_NULLABLE, and
 *   its comment says when; a row field without the mark always names a row. A narrower field that can
 *   hold no value holds all ones, LW_NO_TABLE or LW_NO_FIELD, and is marked the same way. A row that
 *   holds one row or none holds it in a row field, not in a run.
 *   Runs. A run of rows is two members, x_first and x_count, x plural or collective and naming what
 *   the rows are; a run of no rows has x_count 0. A member named x_count with no x_first beside it is
 *   a count its comment explains, not a run.
 *   Counting. A place, index or position is counted from 0 or counted from 1, as its comment says. An
 *   offset (a field named offset or at, or ending in _offset or _at) counts bytes from 0 from the start
 *   its comment names.
 *   Rectangles. Coordinates are pixels, x to the right and y downward, and a rectangle's right and
 *   bottom are one past its last column and row. A derived row holds a rectangle as left, top, right,
 *   bottom; a stored row keeps the order of the file, which its members' names show (rect_top,
 *   rect_left, rect_bottom, rect_right).
 *   Byte order. Integers in rows are in the machine's byte order. Integers in the file are big-endian
 *   unless the comment of the struct, of its form or of the field says otherwise.
 *   Bytes not understood. A stored field named for its offset n holds the bytes at offset n of the
 *   record its table reads, or of the part its name begins with (trailer_unknown_4 lies at offset 4
 *   of the trailer): unknown_n bytes whose role is not known, zero_n bytes that are zero in every
 *   record observed, digest_96, flags_12 and length_12 bytes whose kind is known and whose role is
 *   not; a rectangle whose role is not known is unknown_rect_top and so on (lw_history). LW_FIELD_FLAG_ROLE_UNKNOWN marks exactly the fields whose role is not known: the unknown_
 *   and zero_ fields, and the runs and spans whose comment says so. A field named reserved, or
 *   reserved_1, reserved_2 and on where a row has several, is padding the file does not hold, and is
 *   zero. Undecoded bytes that follow or lie between what a row reads are named rest, but where a row
 *   holds two such runs of bytes (lw_image.head, lw_metafile.header_rest).
 */

#define LW_NONE UINT32_MAX /* a row, or a uint32_t that has no value */
#define LW_NO_TABLE UINT16_MAX /* a table, or a uint16_t that has no value */
#define LW_NO_FIELD UINT16_MAX /* a field index that has no value */

typedef struct lw_doc lw_doc;
typedef struct lw_edit lw_edit;
enum lw_table : uint16_t;
typedef enum lw_table lw_table;

/* Every enumeration has a fixed underlying type: the functions take and return lw_status and
 * lw_emit_form as int32_t, and lw_table as uint16_t. */
typedef enum lw_status : int32_t {
  LW_STATUS_OK = 0,
  LW_STATUS_NOT_RSRC,          /* the bytes are not an RSRC file, nor a PNG that carries one */
  LW_STATUS_TOO_LARGE,         /* a size in the file exceeds what the library will allocate */
  LW_STATUS_OUT_OF_MEMORY,
  LW_STATUS_BUFFER_TOO_SMALL,  /* lw_emit: *len holds the size needed */
  LW_STATUS_INVALID_EDIT,      /* lw_edit_commit: the new tables do not describe a file; see lw_refusal */
  LW_STATUS_NO_FILE_INSIDE,    /* the bytes are a PNG that carries no RSRC file */
  LW_STATUS_TRUNCATED,         /* the bytes begin as an RSRC file, or a PNG, but end before the end it gives itself;
                           bytes that are a non-empty proper prefix of the six-byte RSRC magic included */
  LW_STATUS_DAMAGED,           /* the bytes begin as an RSRC file, or a PNG that carries one, but what follows does not
                           hold together: an offset or count that points where nothing can be, a checksum that
                           does not match; lw_emit: stored tables that do not describe a file, which no document
                           lw_parse or lw_edit_commit gives has */
  LW_STATUS_BAD_ARGUMENT       /* a null pointer where one is needed; lw_open: a section that holds no file;
                           lw_emit: a form that is not one */
} lw_status;

/* A run of bytes in the document's pool. */
typedef struct lw_span {
  uint32_t at;
  uint32_t len;
} lw_span;

/* Four characters held in a word, the first in the high byte: LVIN is 0x4C56494E. */
typedef uint32_t lw_fourcc;

/* The bits of an IEEE single, which C reads by copying them into a float. */
typedef uint32_t lw_float_bits;

/* A type code: the key of a row of LW_T_TYPE_CODE. */
typedef uint8_t lw_type_code_key;

/* A class code: with its heap, the key of a row of LW_T_CLASS. */
typedef uint16_t lw_class_code_key;

/* ---- Reading --------------------------------------------------------------------------- */

/* Parses a file: an RSRC image, or a PNG that carries one. The document holds no reference to
 * `bytes` after the call returns; `bytes` may be null when `len` is 0, which is LW_STATUS_NOT_RSRC. A
 * section that cannot be decoded does not fail the parse: it becomes a row of LW_T_OPAQUE. When the
 * library has no reading for its tag (its row of LW_T_TAG says LW_T_OPAQUE, or there is none), or
 * the section of a tag that holds files (LW_T_FILE) holds no RSRC image, there is no other row for
 * it; when a reading was tried and failed, the reason is a row of LW_T_FAULT. */
LW_API lw_status lw_parse(const uint8_t *bytes, size_t len, lw_doc **doc);

/* The rows of one table and how many there are (`count` may be null). The pointer stays valid
 * while the caller holds the document. Cast it to the table's row type. A catalog table is the same for every
 * document and is given whatever `doc` is, null included.
 * A derived table is computed by the first call that asks for it. A table with no rows is a null
 * pointer and a count of 0. When the memory a derived table needs cannot be had, lw_rows, and
 * lw_find and lw_pool where they need it, end the process with a message on standard error: they
 * never return a partial table, nor an empty one in its place. */
LW_API const void *lw_rows(const lw_doc *doc, lw_table table, uint32_t *count);

/* The byte pool that every lw_span of this document points into, and its length (`len` may be
 * null). With a null document, the pool the spans of catalog rows point into, which, like the catalog rows, is valid for the life of
 * the process. Asking for a derived table may lengthen a document's
 * pool: the bytes already there keep their offsets and every pointer handed out stays valid until
 * the document is released, but a span of a derived row may lie past the length an earlier call
 * gave, so call lw_pool again after lw_rows. */
LW_API const uint8_t *lw_pool(const lw_doc *doc, size_t *len);

/* The row of `table` whose key equals `key`, or LW_NONE. The fields that make the key are part of
 * the table's description (lw_field.is_key): an object's id, a section's tag and id, a class's
 * heap and code. A catalog table is searched whatever `doc` is, null included. A table that is not one of this
 * library's, a table without a key, and a document table with a null document find nothing:
 * lw_describe tells them apart before the call. */
LW_API uint32_t lw_find(const lw_doc *doc, lw_table table, uint64_t key);

/* The document inside a section that holds a whole file (an Express VI instance, a library
 * member): a section whose body_table is LW_T_FILE. `section` is a row of LW_T_SECTION; any other
 * section is LW_STATUS_BAD_ARGUMENT. A section of a VI that holds a file is unnamed, and the libraries of
 * the summary of the document it holds are those of the VI's, then the VI's name, then "Instance". The
 * inner document is owned by the outer one and needs no release of its own; a caller that
 * wants it to outlive the outer one retains it and releases it like any other. (The Zig module's
 * Doc.open differs: the document it gives is held by the caller, who releases it.) */
LW_API lw_status lw_open(const lw_doc *doc, uint32_t section, lw_doc **inner);

LW_API void lw_retain(const lw_doc *doc);
LW_API void lw_release(const lw_doc *doc);

/* ---- Writing --------------------------------------------------------------------------- */

typedef enum lw_emit_form : int32_t {
  LW_EMIT_FORM_STORED,   /* compressed sections are compressed again; this is a file LabVIEW reads, whose bytes may
                       differ from the parsed file's */
  LW_EMIT_FORM_INFLATED  /* compressed sections, of the document and of every document nested in it, are written
                       inflated; the form the round trip and LW_T_EXTENT are stated in */
} lw_emit_form;

/* Writes the file the document's stored tables describe. Sets *len to its size; `len` may be
 * null. If `cap` is smaller, writes nothing and returns LW_STATUS_BUFFER_TOO_SMALL, so a first call with
 * cap 0 sizes the buffer. A `form` that is not a value of lw_emit_form, or a null `out` where
 * `cap` suffices, is LW_STATUS_BAD_ARGUMENT. */
LW_API lw_status lw_emit(const lw_doc *doc, lw_emit_form form, uint8_t *out, size_t cap, size_t *len);

/* ---- Editing --------------------------------------------------------------------------- */

/* The rules of the format that deviations and refusals name: keys of LW_T_RULE_INFO, whose rows say what
 * each one is. */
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

/* Why lw_edit_commit refused. */
typedef struct lw_refusal {
  lw_table table;  /* the table that holds the offending row */
  uint16_t field_index;  /* its field, as an index into lw_table_info.fields */
  uint32_t row;
  lw_rule rule;
  uint16_t reserved; /* zero */
} lw_refusal;

/* In every function of an edit, a null pointer where one is needed is LW_STATUS_BAD_ARGUMENT: the edit,
 * the base, the place for a result, or the bytes or rows when their length or count is not 0. */
LW_API lw_status lw_edit_begin(const lw_doc *base, lw_edit **edit);

/* Adds bytes to the pool of the document being made and sets *at to where they are. */
LW_API lw_status lw_edit_bytes(lw_edit *edit, const uint8_t *bytes, size_t len, lw_span *at);

/* Replaces one stored table. The rows are copied. Tables not replaced are shared with `base`. */
LW_API lw_status lw_edit_table(lw_edit *edit, lw_table table, const void *rows, uint32_t count);

/* Checks the new tables against each other (every reference in range, every count consistent,
 * every rule of the format that the stored tables must satisfy) and makes the document.
 * Ends the edit whether it succeeds or not. `base` is untouched either way. */
LW_API lw_status lw_edit_commit(lw_edit *edit, lw_doc **doc, lw_refusal *refusal);

LW_API void lw_edit_abort(lw_edit *edit);

/* ---- Describing ------------------------------------------------------------------------ */

typedef enum lw_layer : uint8_t { LW_LAYER_STORED, LW_LAYER_DERIVED, LW_LAYER_CATALOG } lw_layer;

typedef enum lw_field_type : uint8_t {
  LW_FIELD_TYPE_U8, LW_FIELD_TYPE_U16, LW_FIELD_TYPE_U32, LW_FIELD_TYPE_U64, LW_FIELD_TYPE_I16, LW_FIELD_TYPE_I32, LW_FIELD_TYPE_I64, LW_FIELD_TYPE_F32, LW_FIELD_TYPE_F64,
  LW_FIELD_TYPE_FOURCC, /* lw_fourcc: four characters, the first in the high byte; with lw_field.refers, a key of
                that catalog table */
  LW_FIELD_TYPE_TABLE,  /* uint16_t naming a table: the selector of the fields that hold a row of it */
  LW_FIELD_TYPE_TABLE_ID, /* uint16_t naming a table */
  LW_FIELD_TYPE_SPAN,   /* lw_span of bytes whose meaning the field's doc states */
  LW_FIELD_TYPE_UNDECODED, /* lw_span of bytes the library stores and writes back but does not understand */
  LW_FIELD_TYPE_TEXT,   /* lw_span of text. With lw_field.refers, the bytes as the file holds them, in the code page
                lw_summary.text_encoding names, and the row of that table found by lw_find with the span as
                key holds them in UTF-8, read as Windows-1252 where they are not valid in that code page; a
                text with no such row is ASCII. Without, UTF-8 */
  LW_FIELD_TYPE_ROW,    /* uint32_t row of the table in lw_field.refers, or LW_NONE where the field is marked
                LW_FIELD_FLAG_NULLABLE */
  LW_FIELD_TYPE_ROWS,   /* uint32_t first row and uint32_t count in the table in lw_field.refers: the two
                members x_first and x_count of a row are one field named x */
  LW_FIELD_TYPE_CODE,   /* an unsigned integer of lw_field.size bytes whose values are keys of the catalog table in
                lw_field.refers, which need not hold them all */
  LW_FIELD_TYPE_CLASSED, /* lw_span of bytes the library stores and writes back and whose kind the field's doc states,
                but which it does not interpret */
  LW_FIELD_TYPE_BOOL    /* an unsigned integer of lw_field.size bytes that holds 0, false, or 1, true: a bool when it is one
                byte, a uint16_t or uint32_t when it is two or four */
} lw_field_type;

/* Bits of lw_field.flags. */
typedef enum lw_field_flags : uint16_t {
  LW_FIELD_FLAG_NULLABLE = 1, /* an integer field that holds all ones (LW_NONE, LW_NO_TABLE, LW_NO_FIELD) when it
                            has no value, a row field that can name no row among them */
  LW_FIELD_FLAG_OPEN = 2,     /* the enumeration in lw_field.values names some of the values the field holds */
  LW_FIELD_FLAG_SORTED = 4,   /* the rows are in non-decreasing order of this field, so the rows that hold one value
                            of it are found by bisection */
  LW_FIELD_FLAG_ROLE_UNKNOWN = 8 /* a field of a stored table whose bytes the library reads and writes back but whose
                            role is not known; lw_coverage does not count it undecoded */
} lw_field_flags;

/* One meaning of a field whose meaning depends on its selector: it holds when the selector's
 * value, masked, equals `value`. A case of type LW_FIELD_TYPE_ROWS or LW_FIELD_TYPE_SPAN reads this field and the
 * field after it as one: first and count, or at and len. */
typedef struct lw_case {
  uint32_t value;
  uint32_t mask;
  lw_field_type type;
  uint8_t reserved;
  lw_table refers;  /* as lw_field.refers, for that type */
} lw_case;

/* Every pointer the description gives (names, docs, fields, cases) is static: valid for the life
 * of the process. A member that is an array is described as one field per element, as the comment
 * rules at the top of this header say: lw_object.bounds as bounds_left, bounds_top, bounds_right
 * and bounds_bottom. */
typedef struct lw_field {
  const char *name;
  const char *doc;
  uint16_t offset;  /* in bytes from the start of the row */
  uint16_t size;    /* in bytes */
  lw_field_type type;
  uint8_t is_key;   /* 0, or this field's part of the key lw_find matches: the key is the parts joined, part 1
                       in the lowest bits and each next part above those before it, at their sizes. An integer
                       is its bits as stored; an lw_span is at << 32 | len */
  lw_table refers;  /* a table, for LW_FIELD_TYPE_ROW, LW_FIELD_TYPE_ROWS, LW_FIELD_TYPE_CODE, LW_FIELD_TYPE_FOURCC and LW_FIELD_TYPE_TEXT as their types say;
                       otherwise LW_NO_TABLE */
  const char *values; /* the name of the enumeration whose values an integer field holds, as rows of
                         LW_T_ENUM_VALUE give them; null when it holds none */
  lw_field_flags flags;
  uint16_t case_count;
  const char *selector; /* the name of the field of the same row this one's meaning depends on, or null. The
                           first of `cases` that holds gives this field's type and refers. When none holds: on
                           an LW_FIELD_TYPE_ROW of refers LW_NO_TABLE, the selector is the LW_FIELD_TYPE_TABLE that names its table;
                           on an LW_FIELD_TYPE_CODE, the selector holds the next part of the key it names; otherwise the
                           field holds nothing, which is 0 or all ones */
  const lw_case *cases;
} lw_field;

typedef struct lw_table_info {
  const char *table;      /* the table, as its LW_T_ constant spells it in lower case: "derived_word" */
  const char *name;       /* its row type: "lw_word" */
  const char *doc;
  const lw_field *fields;
  uint16_t field_count;
  uint16_t row_size;
  lw_layer layer;
  uint8_t placed_fields; /* 1 when LW_T_EXTENT may place single fields of this table's rows, 0 when it
                            places only whole rows: see lw_extent */
} lw_table_info;

/* Every table, with every field of its row. Together with the catalog table LW_T_ENUM_VALUE, a binding
 * for another language can be generated from the library alone, or built at run time. Null when
 * `table` is not a table of this library. */
LW_API const lw_table_info *lw_describe(lw_table table);

LW_API uint16_t lw_table_count(void);

/* ======================================================================================== */
/* Tables                                                                                     */
/* ======================================================================================== */

/* Every row type is a struct without padding, laid out the same on every platform, whatever the
 * table's layer.
 *
 * How the tables hang together:
 *
 *   LW_T_FILE ── LW_T_SECTION ──(body_table, body)──> one head row per section, of the table
 *   that fits its content: LW_T_HEAP, LW_T_TYPE_POOL, LW_T_TYPE_MAP, LW_T_LINK_LIST, ... or
 *   LW_T_OPAQUE. A head row owns runs of rows in other tables (LW_FIELD_TYPE_ROWS fields): a heap owns its
 *   records, a type pool its types. Rows of one owner are contiguous and in file order.
 *
 * LW_T_TAG gives the table the sections of a tag usually hold their head row in, and
 * lw_section.body_table the table a section's head row is in.
 */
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
  LW_T_REFNUM_KIND,   /* lw_named_code: what the library knows of each kind of refnum type */
  LW_T_MEASURE_FLAVOR, /* lw_named_code: what the library knows of each flavor of measurement type */
  LW_T_PRIMITIVE,     /* lw_primitive */
  LW_T_PRIMITIVE_TERMINAL, /* lw_primitive_terminal */
  LW_T_RULE_INFO,          /* lw_rule_info */
  LW_T_ENUM_VALUE,          /* lw_enum_value */

  LW_T_COUNT_
} lw_table;

/* A row of one table, by the table it is a row of: a field of type lw_frame_row holds a row of
 * LW_T_FRAME, or LW_NONE. Each is an enumeration of one value, LW_NONE, so that it indexes the
 * table's rows as an integer does while a compiler can tell the rows of two tables apart: clang
 * and GCC warn when one is assigned, passed or compared where the other is expected
 * (-Wimplicit-enum-enum-cast and -Wenum-compare in clang by default, -Wenum-conversion and
 * -Wenum-compare in GCC with -Wall -Wextra). There is one for each table some field refers to.
 * The first of a run of rows (`x_first` beside `x_count`) has the type of a row of that run's
 * table. */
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

/* ---- STORED: the container ------------------------------------------------------------- */

typedef enum lw_wrapper : uint16_t { LW_WRAPPER_NONE, LW_WRAPPER_PNG } lw_wrapper;

/* The file as a whole; one row. Offsets, sizes, the second copy of the header and all padding are
 * not here: lw_emit works them out. */
typedef struct lw_file {
  lw_fourcc kind;         /* LVIN a VI, LVCC a control, LVAR a library, LMNU a menu */
  lw_fourcc creator;      /* the program that wrote the file */
  uint16_t format;        /* the format version word of the header */
  lw_wrapper wrapper;     /* what the RSRC image was found inside. lw_emit writes the image alone. */
  uint32_t image_at;      /* where the RSRC image starts in the bytes lw_parse was given: 0 when unwrapped, the
                             data of the PNG's niVI chunk when wrapped, whose type is the four bytes at
                             image_at - 4 and whose length, the image's, the big-endian u32 at image_at - 8;
                             0 for a document lw_open gives, whose bytes are the section's inflated body */
} lw_file;

/* One section. The rows are in the order the file lists the sections, block by block. Key: tag and
 * id together, as (tag << 32) | (uint32_t)id. */
typedef struct lw_section {
  lw_fourcc tag;          /* the tag of the block the section belongs to */
  int32_t id;             /* the section's id within its block */
  lw_span name;           /* text: its name; empty when the section has none */
  uint32_t data_order;    /* its place among the sections in the data area, counted from 0 */
  uint32_t name_order;    /* its place among the named sections in the name table, counted from 0; LW_NONE when
                             unnamed */
  uint16_t compressed;    /* 1 when stored as a big-endian u32, the length of the body inflated, and a zlib
                             stream (RFC 1950) */
  lw_table body_table;    /* the table that holds this section's head row; LW_T_FILE: see lw_open */
  uint32_t body;          /* that row; for LW_T_FILE, the section's place among the sections of this document
                             that hold a file, in section order */
} lw_section;

/* The body of a section the library carries without reading. */
typedef struct lw_opaque {
  lw_span bytes;          /* undecoded: the body of the section */
} lw_opaque;

/* A place where the file does not hold what the format's rules imply. lw_emit applies every
 * rule except where a row here says otherwise, so a file that follows the rules has no rows. */
typedef struct lw_deviation {
  lw_rule rule;           /* the rule the file breaks */
  lw_table table;         /* the table of the row the rule applies to */
  uint32_t row;           /* that row */
  lw_span bytes;          /* what the file holds in place of what the rule implies */
} lw_deviation;

/* The row of LW_T_WORD and of LW_T_DERIVED_WORD, which share it. */
typedef struct lw_word {
  uint32_t value;         /* a number of a list a row owns */
} lw_word;

/* The row of LW_T_TEXT and of LW_T_DERIVED_TEXT, which share it. */
typedef struct lw_text {
  lw_span text;           /* text: one text of a list a row owns */
} lw_text;

/* ---- STORED: the heaps ----------------------------------------------------------------- */

/* One heap: the records of a block diagram or a front panel, as lw_record describes them. */
typedef struct lw_heap {
  lw_section_row section;
  lw_record_row records_first; /* its records in file order */
  uint32_t records_count;
  lw_span rest;           /* undecoded: what follows the last record the library could frame */
} lw_heap;

typedef enum lw_record_shape : uint8_t {
  LW_RECORD_SHAPE_OBJECT,       /* opens an object. value: its oid. extent: its class code */
  LW_RECORD_SHAPE_LIST,         /* opens a list scope. value: first row of LW_T_ITEM. extent: item count */
  LW_RECORD_SHAPE_NUMBER,       /* an attribute. value: the number. extent: bytes it took, 0 to 4 */
  LW_RECORD_SHAPE_BYTES,        /* an attribute. value: offset in the pool. extent: length */
  LW_RECORD_SHAPE_REFERENCE,    /* names another object. value: its oid. extent: 0 */
  LW_RECORD_SHAPE_TOKEN         /* two bytes that open nothing. value: the first of them */
} lw_record_shape;

/* Bits of lw_record.flags. All are clear in a record of lw_heap written the usual way. */
typedef enum lw_record_flags : uint8_t {
  LW_RECORD_FLAG_LONG_LENGTH = 1,  /* a length is written in the next wider of its three forms than it needs */
  LW_RECORD_FLAG_WIDE_OID = 2,     /* the oid of an object or reference fits two bytes and is written in six */
  LW_RECORD_FLAG_UNCLOSED = 4,     /* the scope this record opens is never closed */
  LW_RECORD_FLAG_OPCODE = 8,       /* LW_RECORD_SHAPE_BYTES whose id is an opcode, not an attribute id */
  LW_RECORD_FLAG_ONE = 16,    /* LW_RECORD_SHAPE_NUMBER of no bytes that stands for 1, not 0 */
  LW_RECORD_FLAG_SHORT_LIST = 32,  /* LW_RECORD_SHAPE_LIST whose items share one tag byte */
  LW_RECORD_FLAG_BARE_OID = 64,    /* an object or reference of lw_c_heap whose tag 0xfd has no oid after it; value: 0 */
  LW_RECORD_FLAG_VOID_OID = 128    /* an object or reference of lw_c_heap with the tag 0xf8 in place of 0xfd and no oid
                             * after it; value: 0 */
} lw_record_flags;

/* One record of a heap; the rows are every record of every heap, in file order. A heap is a stream
 * of records; some open a scope that later records sit inside, which makes the stream a tree. The
 * record that closes a scope is not a row: it follows from the one that opened it.
 *
 * In an lw_heap's body, after its big-endian u32 length, a record begins with a lead byte and an
 * id byte, and its id is the lead's low two bits (the page) above the id byte. A lead of 0x04 to
 * 0x06 is an LW_RECORD_SHAPE_NUMBER of no value bytes. A lead above 0x1f whose low nibble is 4 to 6 is
 * an attribute: of high nibble 0xc an LW_RECORD_SHAPE_BYTES, whose third byte is its length, or 0xff and
 * a big-endian u16, or 0xfe and a big-endian u32, and then its bytes; of any other an
 * LW_RECORD_SHAPE_NUMBER, followed by its value, big-endian, in as many bytes as the high nibble says
 * (2: one, 4: two, 6: three, 8: four; 0 and 0xe none, 0xe being LW_RECORD_FLAG_ONE). A lead of 0x10
 * to 0x13 whose fourth byte is an item tag opens a scope: an LW_RECORD_SHAPE_OBJECT when its third byte
 * is 2 and the items are 0xfe and the class code (big-endian u16), then 0xfd and the oid; else an
 * LW_RECORD_SHAPE_LIST of as many items as its third byte says, big-endian u16 numbers after one 0xfb, or
 * each a tag and a value (0xfd an oid; 0xfe, or 0xfa, a big-endian u16). A lead of 0x14 to 0x17
 * whose third byte is 1 and fourth 0xfd is an LW_RECORD_SHAPE_REFERENCE, the oid after it. An oid is a
 * big-endian u16 below 0x8000, else 0x80 0x00 and a big-endian u32. A lead of 0x08 to 0x0b closes
 * the open scope of that page and id byte and is no row; any other lead up to 0x1f is an
 * LW_RECORD_SHAPE_TOKEN of those two bytes. An lw_c_heap differs where lw_record_flags says. */
typedef struct lw_record {
  uint32_t end;           /* one past the last row inside this record's scope; own row + 1 if it opens none */
  uint16_t id;            /* which attribute, reference, list or object slot this is: a 10-bit id, its page in bits
                             8 and 9. Its row of LW_T_ATTRIBUTE, if any, has the key (space << 16) | id, the space
                             being the lw_id_space of its shape and form; an LW_RECORD_SHAPE_OBJECT's id is in none of
                             them */
  lw_record_shape shape;
  lw_record_flags flags;
  uint32_t value;         /* by shape. The bytes of an LW_RECORD_SHAPE_BYTES record are undecoded when its id has no
                             row of LW_T_ATTRIBUTE or one of value kind LW_VALUE_KIND_UNKNOWN or LW_VALUE_KIND_NUMBER, and
                             those of a defaultData record (0x25a) as lw_coverage.undecoded says */
  uint32_t extent;        /* by shape */
} lw_record;

typedef enum lw_item_kind : uint32_t {
  LW_ITEM_KIND_NUMBER,
  LW_ITEM_KIND_OID,            /* written in two bytes */
  LW_ITEM_KIND_WIDE_OID,       /* written in six */
  LW_ITEM_KIND_NUMBER_FA       /* a number under the item tag 0xfa, whose difference from LW_ITEM_KIND_NUMBER is not known */
} lw_item_kind;

/* One item of a record that is a list. */
typedef struct lw_item {
  uint32_t value;         /* a number or an oid */
  lw_item_kind kind;
} lw_item;

/* ---- STORED: types ------------------------------------------------------------------------ */

typedef enum lw_type_grammar : uint32_t {
  LW_TYPE_GRAMMAR_POOL,        /* LabVIEW 8.6 and later: one pool per file, in VCTP */
  LW_TYPE_GRAMMAR_INLINE,      /* earlier: each section that needs types carries its own */
  LW_TYPE_GRAMMAR_VARIANT      /* a flattened variant's own: a numeric type carries its property byte and an enumeration none;
                             the top-level list's count and indices are packed words */
} lw_type_grammar;

/* One pool of type descriptors. */
typedef struct lw_type_pool {
  lw_section_row section;
  lw_type_row types_first; /* the pool, in pool order. A type index i of this pool, counted from 0, is row
                             types_first + i. */
  uint32_t types_count;
  uint32_t nested_count;  /* the rows after those: base types nested inside typedefs */
  lw_word_row top_types_first;  /* the top-level list, each a type index of this pool */
  uint32_t top_types_count;
  lw_type_grammar grammar;
} lw_type_pool;

typedef enum lw_type_shape : uint8_t {
  LW_TYPE_SHAPE_EMPTY,          /* nothing more */
  LW_TYPE_SHAPE_NUMERIC,        /* a: the property byte (pool grammar only) */
  LW_TYPE_SHAPE_ENUM,           /* a: the property byte. texts: the items */
  LW_TYPE_SHAPE_STRING,         /* a: the maximum length, LW_NONE when unbounded */
  LW_TYPE_SHAPE_ARRAY,          /* a: type index of the element. words: one size per dimension */
  LW_TYPE_SHAPE_CLUSTER,        /* words: type index of each member */
  LW_TYPE_SHAPE_FUNCTION,       /* words: type index of each parameter. a: the trailer's flag half-word. b: the connector
                             pattern word: the pattern is 4800 + (b >> 3), as the manual numbers them from 4800 to
                             4835, and no function type of the corpus holds one above; b & 7 turns it, 1 a quarter
                             turn clockwise and 2 a half turn, as the terminals of call sites lie; 3 and 6 are
                             observed on function types no pane names, and what they stand for is not established.
                             c: the bytes of each parameter's flag word, 4 or 2; 0 when the trailer is not read, and
                             rest holds it. extra: each parameter's flag word (lw_parameter_flags), then one word per
                             byte of the counted list that ends the trailer, whose role is not known */
  LW_TYPE_SHAPE_MEASURE,        /* a: the flavor, key of LW_T_MEASURE_FLAVOR */
  LW_TYPE_SHAPE_REFNUM,         /* a: the kind, key of LW_T_REFNUM_KIND. b: 1 when a client list is present. words: type
                             index of each client. texts: the qualified name of the class, for a class instance; the
                             parts of the item's name, for a control; the type name, for a dot_net refnum; the name
                             and, but for visa, the library name, for a tag refnum, one of kind visa, ivi,
                             user_defined, user_defined_tag or user_defined_tag_flattened. extra, by kind, when what
                             follows is read: a control's flag half-word and item half-word, then, when the item
                             half-word is not 0, the four characters that name the item; the byte after a class
                             instance's name or a data value reference's client list; an event registration's
                             half-word before its count, then per event a half-word, a word and a half-word; the word
                             before a dot_net refnum's counted type name; an auto_ref refnum's lead byte, then the
                             big-endian words after its count byte, five per entry and two more; a tag refnum's
                             counted half-words, then the version of the LabVIEW that saved the document, as
                             lw_save_record.version. rest: what follows when it is not read, and what follows a tag
                             refnum's version */
  LW_TYPE_SHAPE_POINTER,        /* a: type index of the target */
  LW_TYPE_SHAPE_TYPEDEF,        /* a: the flag word. b: row of LW_T_TYPE holding the base. texts: the parts of its name. A
                             typedef row carries no label: the label shown is its base's.
                             A pool may hold a second typedef of the same name whose base is the plain integer
                             of an enum's width, with no labels; it is read as stored */
  LW_TYPE_SHAPE_POLY,           /* a: the id */
  LW_TYPE_SHAPE_TAG,            /* a: the kind. b: the four bytes before it, whose meaning is not known. extra: the
                             big-endian word after the kind, when the body holds one: the version of the LabVIEW that
                             saved the document, as lw_save_record.version. rest: what follows it */
  LW_TYPE_SHAPE_OTHER,          /* rest: the whole body. Of a fixed-point type (code 0x5f), 56 bytes: a flag byte, of which
                             what bit 0x08 stands for is not established; a byte whose bit 0x40 is set for a signed
                             type; a big-endian u16, the word length in bits; an i32, the integer word length; then
                             its minimum, its maximum and its delta, each a big-endian u16 that is 0 or 1 and 1 for
                             every negative value, a u16 word length, an i32 integer word length and an i64 mantissa,
                             whose value is the mantissa times 2 to the power of the integer word length less the
                             word length; in every such type of the corpus they are the range and step its lengths
                             and sign give */
  LW_TYPE_SHAPE_BLOCK,          /* a: the size of its value in bytes, as the data-space walk reads it */
  LW_TYPE_SHAPE_BLOCK_OF,       /* a: type index of the type it holds. b: the word before that index, which the data-space
                             walk reads as the size in bytes of an aligned block's value and as the number of
                             elements of a repeated block's */
  LW_TYPE_SHAPE_HOLDER,         /* a: type index of the type it holds */
  LW_TYPE_SHAPE_MAP,            /* words: type index of each type it holds */
  LW_TYPE_SHAPE_UNIT            /* a: the property byte (not in the inline grammar). words: two half-words per unit, as
                             stored, whose roles are not established */
} lw_type_shape;

/* One type descriptor. */
typedef struct lw_type {
  lw_type_code_key code;  /* the type code */
  uint8_t flags;          /* the flag byte without the has-label bit, which is has_label */
  lw_type_shape shape;    /* follows from code */
  bool has_label;         /* 1 when the type carries a label, which may be empty: its flags byte says so apart
                             from the label's length */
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
  lw_span rest;           /* undecoded: the part of the body the library does not read */
} lw_type;

typedef enum lw_type_map_form : uint32_t { LW_TYPE_MAP_FORM_INDEXED, LW_TYPE_MAP_FORM_INLINE } lw_type_map_form;

/* Which top-level types have a default value in the data space, and how it is stored. */
typedef struct lw_type_map {
  lw_section_row section;
  lw_type_map_form form;
  lw_type_pool_row pool;  /* the pool its entries index: the file's pool, or in the inline form this section's own;
                             LW_NONE in the indexed form when the document holds no VCTP pool */
  uint32_t first_position; /* indexed form: the top-level position its first entry describes, counted from 1 */
  lw_type_map_entry_row entries_first; /* its entries */
  uint32_t entries_count;
} lw_type_map;

/* Bits of lw_type_map_entry.flags whose role is named; the others are carried as they are. */
typedef enum lw_type_map_flags : uint32_t {
  LW_TYPE_MAP_FLAG_WHOLE_VALUE = 0x0001,        /* the entry's whole value is stored */
  LW_TYPE_MAP_FLAG_PANEL_OPERATION = 0x0004, /* a cluster entry of which one member is stored: member 2,
                                                     counted from 0, before LabVIEW 10.0, member 1 from 10.0 */
  LW_TYPE_MAP_FLAG_BIT3 = 0x0008,            /* no value is stored */
  LW_TYPE_MAP_FLAG_CHART_HISTORY = 0x0010,        /* a cluster entry of which members 1 to 3, counted from 0, are stored */
  LW_TYPE_MAP_FLAG_MEMBER3_STORED = 0x0020,       /* read as a cluster entry of which member 3, counted from 0, is stored; set in no
                                                     entry of the corpus */
  LW_TYPE_MAP_FLAG_MEMBER2_STORED = 0x0040,       /* read as a cluster entry of which member 2, counted from 0, is stored; set in no
                                                     entry of the corpus */
  LW_TYPE_MAP_FLAG_FIRST_MEMBER_SKIPPED = 0x0200, /* read as leaving out the first of the members a cluster entry
                                                     stores; set in no entry of the corpus */
  LW_TYPE_MAP_FLAG_BIT10 = 0x0400,           /* no value is stored */
  LW_TYPE_MAP_FLAG_BIT11 = 0x0800,           /* no value is stored; before LabVIEW 10.0, the value of the
                                                     constant that names the entry is the default value of its
                                                     type */
  LW_TYPE_MAP_FLAG_HAS_SAVE_DATA = 0x2000         /* the entry's whole value is stored, unless it has
                                                     LW_TYPE_MAP_FLAG_BIT3, LW_TYPE_MAP_FLAG_BIT10 or
                                                     LW_TYPE_MAP_FLAG_BIT11 */
} lw_type_map_flags;

/* One entry of a type map. */
typedef struct lw_type_map_entry {
  uint32_t type_index;    /* indexed form: position in the pool's top-level list, counted from 1, which is the map's
                             `first_position` plus this entry's place in the map; inline form: type index, counted from 0 */
  lw_type_map_flags flags;
} lw_type_map_entry;

typedef enum lw_heap_type_list_form : uint32_t {
  LW_HEAP_TYPE_LIST_FORM_COMPACT,  /* a: how many types the heaps use. b: top-level position of the first, counted from 1 */
  LW_HEAP_TYPE_LIST_FORM_WORD,     /* a: one word whose role is not known */
  LW_HEAP_TYPE_LIST_FORM_INLINE,   /* pool: this section's own pool. words: one type index per heap type; an object's
                             typeDescIndex (attribute 0x13a) is a position in words, counted from 1 */
  LW_HEAP_TYPE_LIST_FORM_OTHER     /* rest: the whole body */
} lw_heap_type_list_form;

/* Where the types that heap objects name begin. */
typedef struct lw_heap_type_list {
  lw_section_row section;
  lw_heap_type_list_form form;
  uint32_t a;             /* by form */
  uint32_t b;             /* by form */
  lw_type_pool_row pool;  /* the section's own pool, or LW_NONE */
  lw_word_row words_first; /* by form */
  uint32_t words_count;
  lw_span rest;           /* undecoded: the part of the body the library does not read */
} lw_heap_type_list;

/* The default values of a data space. */
typedef struct lw_data_space {
  lw_section_row section;
  lw_data_slot_row slots_first; /* its default values */
  uint32_t slots_count;
  lw_span rest;           /* undecoded: what follows the last value the library could measure */
} lw_data_space;

/* One default value, flattened by its type. A type-map entry has none when it has LW_TYPE_MAP_FLAG_BIT3,
 * LW_TYPE_MAP_FLAG_BIT10 or LW_TYPE_MAP_FLAG_BIT11; else, with LW_TYPE_MAP_FLAG_HAS_SAVE_DATA or
 * LW_TYPE_MAP_FLAG_WHOLE_VALUE, its whole value, read by the entry's type; else, for a cluster entry, some of
 * its members end to end: with LW_TYPE_MAP_FLAG_PANEL_OPERATION member 2, counted from 0, in a file saved before
 * LabVIEW 10.0 and member 1 from 10.0, with LW_TYPE_MAP_FLAG_CHART_HISTORY members 1 to 3, counted from 0. Before 10.0
 * every control and every diagram constant names its entry by its tdOffset attribute (0x127); from 10.0
 * none does, most entries are blocks of the compiled data space, and which control or constant an entry
 * belongs to is not yet decoded. */
typedef struct lw_data_slot {
  lw_type_map_entry_row entry; /* the entry it is the value of */
  lw_span rest;         /* undecoded: bytes between the previous value and this one */
  lw_span value;          /* the flattened value; for a cluster entry that stores only some of its members,
                             those members flattened end to end */
} lw_data_slot;

/* ---- STORED: link info ----------------------------------------------------------------- */

/* One list of the file's dependencies. The links of a list are consecutive rows, and the lists
 * cover LW_T_LINK in order. */
typedef struct lw_link_list {
  lw_section_row section;
  uint16_t version;       /* the list's version word */
  uint16_t has_library;   /* 1 when qualified_name and the words below are present in the file */
  lw_fourcc root;         /* the four characters at the root of the list */
  lw_span qualified_name; /* text: the file's own qualified name: the libraries that own it, outermost first,
                             then its name, joined by ':' */
  lw_word_row words_first; /* numbers whose role is not known */
  uint32_t words_count;
  lw_link_row links_first; /* its dependencies */
  uint32_t links_count;
  lw_span rest;           /* undecoded: what follows the last link the library could read */
} lw_link_list;

/* One thing the file depends on. The links of a list are consecutive rows, and the lists cover the
 * table in order. */
typedef struct lw_link {
  lw_fourcc kind;         /* the link's kind */
  lw_link_part_row parts_first; /* its whole body in file order */
  uint32_t parts_count;
} lw_link;

typedef enum lw_link_part_kind : uint16_t {
  LW_LINK_PART_KIND_NAME,           /* a qualified name. value: first row of LW_T_TEXT. extent: count */
  LW_LINK_PART_KIND_PATH,           /* value: the path's four-character form. bytes: its body */
  LW_LINK_PART_KIND_TEXT,           /* bytes: text */
  LW_LINK_PART_KIND_NUMBER,         /* value: a number. extent: bytes it took */
  LW_LINK_PART_KIND_WORDS,          /* value: first row of LW_T_WORD. extent: count */
  LW_LINK_PART_KIND_SKIP            /* skipped: bytes the grammar steps over; of slot LW_LINK_SLOT_API_CACHE_DATA, the bytes after a
                             big-endian u32 that counts them */
} lw_link_part_kind;

/* Which piece of its kind's grammar a link part is. */
typedef enum lw_link_slot : uint16_t {
  LW_LINK_SLOT_BASIC_NAME, /* the target's qualified name: the libraries that own it, outermost first, then its name */
  LW_LINK_SLOT_BASIC_PATH, /* the path of the target file: a link's first path */
  LW_LINK_SLOT_PATH_EMPTY_TAIL, /* the four bytes after a path of no bytes; role not established */
  LW_LINK_SLOT_BASIC_TAIL, /* the bytes after the basic path in files of LabVIEW 8.5 and later; role not established */
  LW_LINK_SLOT_TWO_WORD, /* a number of two bytes, or four when its top bit is set; role not established */
  LW_LINK_SLOT_VI_REFERENCE_FLAG, /* from LabVIEW 14, a byte; unless it is 0xff, no LW_LINK_SLOT_VI_REFERENCE follows */
  LW_LINK_SLOT_VI_REFERENCE, /* twelve bytes of a typed link; role not established */
  LW_LINK_SLOT_TYPED_TAIL, /* four bytes ending a typed link from LabVIEW 12; role not established */
  LW_LINK_SLOT_OFFSETS, /* words: oids of objects of the linking file that use the target */
  LW_LINK_SLOT_LEGACY_OFFSETS, /* words of files before LabVIEW 8.6, read as LW_LINK_SLOT_OFFSETS */
  LW_LINK_SLOT_HEAP_PATH, /* the path of the file of the library that owns the target; empty when none is recorded */
  LW_LINK_SLOT_SUB_VI_NAME, /* a name an IUVI link holds after its paths; role not established */
  LW_LINK_SLOT_FLAG, /* a byte; of a VIVI link, not 0 when a GUID follows */
  LW_LINK_SLOT_FIXED_SKIP, /* bytes of a fixed length whose role is not established */
  LW_LINK_SLOT_NAME, /* a qualified name of a list of names and paths */
  LW_LINK_SLOT_PATH, /* the path that follows a LW_LINK_SLOT_NAME */
  LW_LINK_SLOT_BOOLEAN, /* a boolean of one or two bytes; role not established */
  LW_LINK_SLOT_STRING, /* a text with a four-byte length; role by kind */
  LW_LINK_SLOT_COUNT, /* the number of entries of the list that follows */
  LW_LINK_SLOT_API_CACHE_HEAD, /* the head of an API cache; role not established */
  LW_LINK_SLOT_API_CACHE, /* numbers of an API cache; role not established */
  LW_LINK_SLOT_HEAP_API_OFFSETS, /* LW_LINK_SLOT_OFFSETS of a link of kind DyOM, PNOM or one whose kind ends in PI */
  LW_LINK_SLOT_FILE_TAIL, /* four bytes before the offsets of a link to a file; role not established */
  LW_LINK_SLOT_ASSEMBLY_PATH, /* the path of a .NET assembly, from LabVIEW 10 */
  LW_LINK_SLOT_ASSEMBLY_NAME, /* one of the four names of a .NET assembly, before LabVIEW 8.5 */
  LW_LINK_SLOT_FUNCTION_NAME, /* the name of the function a shared-library link calls */
  LW_LINK_SLOT_TYPE_DESCRIPTOR, /* a type descriptor, stepped over unread */
  LW_LINK_SLOT_TOP_INDEX, /* a top-level type index after the type descriptors; role not established */
  LW_LINK_SLOT_MEMBER_OWNERS, /* the owners of a member, outermost first */
  LW_LINK_SLOT_MEMBER_LENGTH, /* the length byte of a member's name record */
  LW_LINK_SLOT_MEMBER_TAG, /* the tag byte of a member's name record; role not established */
  LW_LINK_SLOT_MEMBER_NAME, /* the member's name */
  LW_LINK_SLOT_GUID, /* the GUID of a VIVI link, as 36 characters */
  LW_LINK_SLOT_API_CACHE_DATA /* the counted bytes of an API cache, held as LW_LINK_PART_KIND_SKIP; role not established */
} lw_link_slot;

/* One piece of a dependency's body; the pieces of a link are in file order. */
typedef struct lw_link_part {
  lw_link_part_kind kind;
  lw_link_slot slot;      /* which piece of the kind's grammar this is */
  uint32_t value;         /* by kind */
  uint32_t extent;        /* by kind */
  lw_span bytes;          /* by kind: a path's body, or a text */
  lw_span rest;        /* undecoded: bytes the grammar steps over */
} lw_link_part;

/* ==== STORED: declared sections ========================================================== */

/* Every row below is the head row of one section, or a child of one. Signatures, counts, lengths,
 * checksums and words that repeat another field are not stored: lw_emit writes them. */

typedef enum lw_text_form : uint32_t {
  LW_TEXT_FORM_PASCAL,         /* text: one Pascal string */
  LW_TEXT_FORM_COUNTED,        /* text: a u32 length and the text. slack: zero bytes after it */
  LW_TEXT_FORM_PATH,           /* a PTH0 path. value: its path type. texts: its components */
  LW_TEXT_FORM_LIST,           /* a u32 count and one Pascal string per text */
  LW_TEXT_FORM_SYMBOLS,        /* a u32 count, then that many names and that many values, each a u32
                             length and text. texts: the names, then the values */
  LW_TEXT_FORM_BOOKMARKS,      /* two counted tables of entries, each a u32 length and text, the first
                             table's entries led by two words and the second's by one. value: the
                             first table's entry count. words: the leading words in file order.
                             texts: the entries' texts in file order */
  LW_TEXT_FORM_SLOTS,          /* a u32 count and one 256-byte slot per text, holding a Pascal string
                             and zero fill */
  LW_TEXT_FORM_PATHS,          /* a u32 count and that many PTH0 paths, each the magic, a u32 length of what follows it,
                             a u16 path type and a u16-counted list of Pascal strings. words: per path, its type
                             and its component count. texts: the components in file order */
  LW_TEXT_FORM_COUNTED_LIST,   /* texts: each a u32 length and the text, to the end of the section */
  LW_TEXT_FORM_SHORT_LIST      /* a u16 count and one Pascal string per text */
} lw_text_form;

/* A section made of texts. */
typedef struct lw_text_block {
  lw_section_row section;
  lw_text_form form;
  uint32_t value;         /* by form */
  lw_span text;           /* text: by form */
  lw_text_row texts_first; /* by form */
  uint32_t texts_count;
  lw_word_row words_first; /* by form */
  uint32_t words_count;
  uint32_t slack;         /* how many zero bytes follow the text */
  lw_span rest;           /* undecoded: what follows the structure the form describes */
} lw_text_block;

typedef enum lw_number_form : uint32_t {
  LW_NUMBER_FORM_WORDS,       /* words: big-endian u32 words from the start of the body; rest follows them */
  LW_NUMBER_FORM_COUNTED,     /* a big-endian u32 count, then words: that many big-endian u32 words */
  LW_NUMBER_FORM_HALVES,      /* words: big-endian u16 words that fill the body */
  LW_NUMBER_FORM_LITTLE_COUNTED, /* a little-endian u16 count, then words: that many little-endian u16 words */
  LW_NUMBER_FORM_RECORDS,     /* a big-endian u32 count, then records: that many lw_number_record of two big-endian u32
                             words and a byte */
  LW_NUMBER_FORM_SCOPES,      /* a big-endian u32 count, then records: that many lw_number_record of a lead byte
                             (lw_number_scope) and, unless the lead closes a scope, a big-endian u32 word */
  LW_NUMBER_FORM_ZEROS,       /* value: how many zero bytes lead the body; rest follows them */
  LW_NUMBER_FORM_BYTES,       /* words: the bytes that fill the body */
  LW_NUMBER_FORM_LITTLE_WORDS /* words: little-endian u32 words from the start of the body; rest follows them */
} lw_number_form;

/* A section made of numbers: tables of object ids, small fixed records, counted lists. */
typedef struct lw_number_block {
  lw_section_row section;
  lw_number_form form;
  uint32_t value;         /* by form */
  lw_word_row words_first; /* the numbers */
  uint32_t words_count;
  lw_number_record_row records_first; /* by form */
  uint32_t records_count;
  lw_span rest;           /* undecoded: what follows the numbers the form describes */
} lw_number_block;

/* The lead byte of a record of form LW_NUMBER_FORM_SCOPES. The records that open and close scopes nest as
 * brackets. */
typedef enum lw_number_scope : uint8_t {
  LW_NUMBER_SCOPE_NONE,          /* no record leads with it */
  LW_NUMBER_SCOPE_ITEM,          /* a word follows */
  LW_NUMBER_SCOPE_OPEN,          /* a word follows; opens a scope */
  LW_NUMBER_SCOPE_CLOSE          /* no word follows; closes the scope opened last */
} lw_number_scope;

/* One record of a number block of form LW_NUMBER_FORM_RECORDS or LW_NUMBER_FORM_SCOPES. */
typedef struct lw_number_record {
  uint32_t word;          /* the first word. LW_NUMBER_FORM_RECORDS: never less than the previous record's.
                             LW_NUMBER_FORM_SCOPES: the word after the lead, zero after LW_NUMBER_SCOPE_CLOSE */
  uint32_t unknown_4;        /* LW_NUMBER_FORM_RECORDS: the second word, whose role is not known. LW_NUMBER_FORM_SCOPES: zero */
  uint8_t unknown_8;           /* LW_NUMBER_FORM_RECORDS: the byte after the two words, whose role is not known.
                             LW_NUMBER_FORM_SCOPES: zero */
  lw_number_scope scope;  /* LW_NUMBER_FORM_SCOPES: the lead. LW_NUMBER_FORM_RECORDS: LW_NUMBER_SCOPE_NONE */
  uint16_t reserved;      /* zero */
} lw_number_record;

typedef enum lw_digest_form : uint32_t {
  LW_DIGEST_FORM_PLAIN,        /* the digests alone */
  LW_DIGEST_FORM_VERSIONED     /* a little-endian u32 version, then the digests */
} lw_digest_form;

/* A section of 16-byte digests whose inputs are not known. */
typedef struct lw_digest {
  lw_section_row section;
  lw_digest_form form;
  uint32_t version;       /* LW_DIGEST_FORM_VERSIONED: the version word */
  lw_span digest;         /* classed: the first 16-byte digest, whose input is not known */
  lw_span second;         /* classed: the second 16-byte digest; empty when the section holds one */
  lw_span third;          /* classed: the third 16-byte digest; empty when the section holds fewer */
  lw_span rest;           /* undecoded: what follows the third digest */
} lw_digest;

/* A version record. */
typedef struct lw_version {
  lw_section_row section;
  uint32_t version;       /* the version word: major as a BCD byte, minor and patch as nibbles, stage byte, build
                             byte */
  uint16_t region;        /* the region code */
  uint16_t reserved;      /* zero */
  lw_span version_text;   /* text: the version as text */
  lw_span info_text;      /* text: the record's second text, after the version text */
  lw_span rest;           /* undecoded: what follows the two texts */
} lw_version;

/* Bits of lw_save_record.status_flags: settings of the VI, the broken status recorded at save, and the saving edition. Names follow the community reading of the record. */
typedef enum lw_vi_status_flags : uint32_t {
  LW_VI_STATUS_FLAG_BAD_SIGNAL = 0x1,
  LW_VI_STATUS_FLAG_BAD_NODE = 0x2,
  LW_VI_STATUS_FLAG_BAD_SUB_VI_LINK = 0x4,
  LW_VI_STATUS_FLAG_BAD_SUB_VI = 0x8,
  LW_VI_STATUS_FLAG_NOT_RESERVABLE = 0x10,
  LW_VI_STATUS_FLAG_REENTRANT = 0x20, /* several instances of the VI may run in parallel */
  LW_VI_STATUS_FLAG_CLOSE_AFTER_CALL = 0x40, /* close the front panel after the VI runs, if it was closed before the call */
  LW_VI_STATUS_FLAG_POOLED_REENTRANCY = 0x80,
  LW_VI_STATUS_FLAG_LOAD_PANEL = 0x100,
  LW_VI_STATUS_FLAG_NO_DIAGRAM = 0x200, /* the block diagram is not available; not observed set in any file */
  LW_VI_STATUS_FLAG_SHOW_PANEL_ON_LOAD = 0x400, /* show the front panel when the VI is loaded */
  LW_VI_STATUS_FLAG_DYNAMIC_DISPATCH = 0x800, /* a dynamic-dispatch VI; not observed set in any file */
  LW_VI_STATUS_FLAG_BREAKPOINT_SET = 0x1000, /* suspend when called */
  LW_VI_STATUS_FLAG_LIBRARY_PROTECTED = 0x2000, /* set in every file whose BDPW section's first digest is not the MD5 of no
                                         bytes, and in some others; not every file it is set in has an owning
                                         library, and what it means is not established */
  LW_VI_STATUS_FLAG_RUN_ON_OPEN = 0x4000, /* run the VI when it opens */
  LW_VI_STATUS_FLAG_SHOW_PANEL_ON_CALL = 0x8000, /* show the front panel when the VI is called */
  LW_VI_STATUS_FLAG_BAD_COMPILE = 0x10000,
  LW_VI_STATUS_FLAG_SUBROUTINE = 0x20000, /* a subroutine-priority VI; priority is then LW_VI_PRIORITY_SUBROUTINE */
  LW_VI_STATUS_FLAG_RECORD_DATA_SPACE = 0x40000,
  LW_VI_STATUS_FLAG_COMPILER_BUG = 0x80000,
  LW_VI_STATUS_FLAG_TYPEDEF = 0x100000, /* a typedef control */
  LW_VI_STATUS_FLAG_STRICT_TYPEDEF = 0x200000, /* a strict-typedef control */
  LW_VI_STATUS_FLAG_BAD_DATA_DISPLAY_OBJECT = 0x400000,
  LW_VI_STATUS_FLAG_CONTROL_EDIT_CHANGED = 0x800000,
  LW_VI_STATUS_FLAG_SAVE_PARALLEL = 0x1000000,
  LW_VI_STATUS_FLAG_LIBRARY_ISSUES_NO_RUN = 0x2000000, /* the owning library has a problem that stops the VI running */
  LW_VI_STATUS_FLAG_ALLOW_AUTO_PREALLOCATION = 0x4000000,
  LW_VI_STATUS_FLAG_EVALUATION = 0x8000000, /* saved by an evaluation copy: its pictures carry a watermark */
  LW_VI_STATUS_FLAG_STUDENT = 0x10000000, /* saved by a student copy: its pictures carry a watermark */
  LW_VI_STATUS_FLAG_HAS_INSANE_ITEMS = 0x20000000,
  LW_VI_STATUS_FLAG_PROPERTY_TYPE_ISSUES = 0x40000000,
  LW_VI_STATUS_FLAG_BROKEN_POLYMORPHIC_VI = 0x80000000
} lw_vi_status_flags;

/* Bits of lw_save_record.option_flags. Names follow the community reading of the record. */
typedef enum lw_vi_option_flags : uint32_t {
  LW_VI_OPTION_FLAG_TAGGED_AND_NOT_EDITED = 0x1,
  LW_VI_OPTION_FLAG_HIDE_INSTANCE_VI_CAPTION = 0x2,
  LW_VI_OPTION_FLAG_SYSTEM_VI = 0x4, /* hidden from the hierarchy window and the unopened-sub-VI lists */
  LW_VI_OPTION_FLAG_VISIBLE_VI = 0x8,
  LW_VI_OPTION_FLAG_DEBUG_WINDOW_VI = 0x10,
  LW_VI_OPTION_FLAG_TEMPLATE_MASK = 0x20,
  LW_VI_OPTION_FLAG_SUPPRESS_TRANSACTION = 0x40, /* transactions are disabled: the VI is a template */
  LW_VI_OPTION_FLAG_ALWAYS_CALLS_PARENT = 0x80, /* a dynamic-dispatch VI that always calls its parent */
  LW_VI_OPTION_FLAG_UNDO_REDO_CHANGED_NO_TYPES = 0x100,
  LW_VI_OPTION_FLAG_INLINABLE_DIAGRAM = 0x200, /* the diagram is safe to inline */
  LW_VI_OPTION_FLAG_SOURCE_ONLY = 0x400, /* the compiled code is saved in a separate file */
  LW_VI_OPTION_FLAG_INLINE_IF_POSSIBLE = 0x800, /* inline into static callers when the diagram allows */
  LW_VI_OPTION_FLAG_TRANSACTION_FAILING = 0x1000,
  LW_VI_OPTION_FLAG_SSE_OPTIMIZATION_OFF = 0x2000, /* SSE optimization disabled */
  LW_VI_OPTION_FLAG_STUDENT_ONLY = 0x4000,
  LW_VI_OPTION_FLAG_EVALUATION_ONLY = 0x8000,
  LW_VI_OPTION_FLAG_ALLOW_POLYMORPHIC_TYPE_ADAPT = 0x10000, /* a polymorphic VI that adapts to the wired type */
  LW_VI_OPTION_FLAG_SHOULD_INLINE = 0x20000, /* inlined into static callers */
  LW_VI_OPTION_FLAG_RECALCULATE_PANEL_DATA_SPACE = 0x40000,
  LW_VI_OPTION_FLAG_POLYMORPHIC_VI = 0x80000, /* not set in the corpus, whose polymorphic VIs are of kind LW_VI_KIND_POLYMORPHIC instead */
  LW_VI_OPTION_FLAG_CAN_PASS_CLASS_TO_DLL = 0x100000,
  LW_VI_OPTION_FLAG_UNDO_REDO_IN_PROGRESS = 0x200000,
  LW_VI_OPTION_FLAG_DRAW_INSTANCE_ICON = 0x400000, /* draw the instance icon rather than the polymorphic VI's */
  LW_VI_OPTION_FLAG_SHOW_POLYMORPHIC_SELECTOR = 0x800000, /* show the polymorphic selector when the VI is dropped on a diagram */
  LW_VI_OPTION_FLAG_CLEAR_INDICATORS_ON_CALL = 0x1000000, /* clear charts and other indicators when called */
  LW_VI_OPTION_FLAG_DEFAULT_GROWN_VIEW = 0x2000000,
  LW_VI_OPTION_FLAG_DO_NOT_CLONE = 0x4000000,
  LW_VI_OPTION_FLAG_PRIVATE_DATA_FOR_CLASS = 0x8000000,
  LW_VI_OPTION_FLAG_INSTANCE_VI = 0x10000000, /* an instance VI of an Express VI */
  LW_VI_OPTION_FLAG_DEFAULT_ERROR_HANDLING = 0x20000000, /* automatic error handling */
  LW_VI_OPTION_FLAG_REMOTE_PANEL = 0x40000000,
  LW_VI_OPTION_FLAG_SUPPRESS_INSTANCE_HALO = 0x80000000
} lw_vi_option_flags;

/* Bits of lw_save_record.window_flags whose name is known. */
typedef enum lw_vi_window_flags : uint16_t {
  LW_VI_WINDOW_FLAG_FLOATING = 0x2, /* floating, or hidden when LabVIEW is not the active application; bit 9 repeats it */
  LW_VI_WINDOW_FLAG_CAN_CLOSE = 0x8, /* the user may close the window */
  LW_VI_WINDOW_FLAG_CAN_RESIZE = 0x10, /* the user may resize the window */
  LW_VI_WINDOW_FLAG_CAN_MINIMIZE = 0x20, /* the user may minimize the window */
  LW_VI_WINDOW_FLAG_TRANSPARENT = 0x40, /* the window runs transparently */
  LW_VI_WINDOW_FLAG_BIT9 = 0x200
} lw_vi_window_flags;

/* Bits of lw_save_record.hidden_button_flags, the toolbar buttons hidden while the VI runs, whose name is known. */
typedef enum lw_vi_hidden_button_flags : uint16_t {
  LW_VI_HIDDEN_BUTTON_FLAG_RUN = 0x1,
  LW_VI_HIDDEN_BUTTON_FLAG_RUN_CONTINUOUSLY = 0x20,
  LW_VI_HIDDEN_BUTTON_FLAG_ABORT = 0x80
} lw_vi_hidden_button_flags;

/* Bits of lw_save_record.panel_flags whose name is known. */
typedef enum lw_vi_panel_flags : uint16_t {
  LW_VI_PANEL_FLAG_VERTICAL_SCROLL_BAR = 0x1,
  LW_VI_PANEL_FLAG_HORIZONTAL_SCROLL_BAR = 0x2,
  LW_VI_PANEL_FLAG_TITLE_BAR = 0x4,
  LW_VI_PANEL_FLAG_TOOLBAR = 0x8, /* show the toolbar while the VI runs */
  LW_VI_PANEL_FLAG_MENU_BAR = 0x10, /* show the menu bar while the VI runs */
  LW_VI_PANEL_FLAG_AUTO_CENTER = 0x20, /* center the window when the VI runs */
  LW_VI_PANEL_FLAG_SIZE_TO_SCREEN = 0x40, /* maximize the window when the VI runs */
  LW_VI_PANEL_FLAG_NO_RUNTIME_POPUP = 0x80, /* no default run-time shortcut menus on front-panel objects */
  LW_VI_PANEL_FLAG_MARK_RETURN_BUTTON = 0x100, /* highlight the Boolean control whose shortcut key is Enter */
  LW_VI_PANEL_FLAG_SCALE_PROPORTIONALLY = 0x400 /* keep the window's proportions across monitor resolutions */
} lw_vi_panel_flags;

/* Bits of lw_save_record.state_flags whose name is known. */
typedef enum lw_vi_state_flags : uint32_t {
  LW_VI_STATE_FLAG_DEBUG_CAPABLE = 0x200, /* breakpoints, probes, highlighting and single-stepping are allowed */
  LW_VI_STATE_FLAG_PRINT_AFTER_EXECUTION = 0x8000 /* print the front panel every time the VI completes */
} lw_vi_state_flags;

/* The values of lw_save_record.priority that have a name; the file may hold others. */
typedef enum lw_vi_priority : uint16_t {
  LW_VI_PRIORITY_BACKGROUND = 0,
  LW_VI_PRIORITY_NORMAL = 1,
  LW_VI_PRIORITY_ABOVE_NORMAL = 2,
  LW_VI_PRIORITY_HIGH = 3,
  LW_VI_PRIORITY_TIME_CRITICAL = 4,
  LW_VI_PRIORITY_SUBROUTINE = 5 /* set together with LW_VI_STATUS_FLAG_SUBROUTINE */
} lw_vi_priority;

/* The values of lw_save_record.kind that have a name; the file may hold others. */
typedef enum lw_vi_kind : uint16_t {
  LW_VI_KIND_DIALOG = 0, /* a dialog-box VI */
  LW_VI_KIND_PROBE = 1, /* a custom-probe VI */
  LW_VI_KIND_STANDARD = 2, /* a VI with a front panel and block diagram */
  LW_VI_KIND_CLIPBOARD = 3, /* a clipboard VI */
  LW_VI_KIND_GLOBAL = 4, /* the VI behind a global variable */
  LW_VI_KIND_HIERARCHY = 5, /* a hierarchy VI */
  LW_VI_KIND_CONTROL = 6, /* a custom control or indicator */
  LW_VI_KIND_CONFIG = 7, /* a configuration VI */
  LW_VI_KIND_PROXY_CALLER = 8, /* a proxy-caller VI */
  LW_VI_KIND_PROXY_CALLEE = 9, /* a proxy-callee VI */
  LW_VI_KIND_SUBSYSTEM = 10, /* a simulation subsystem */
  LW_VI_KIND_POLYMORPHIC = 11, /* a polymorphic VI, whose instances are the files of its VIVI links; its CPST
                                  section holds one menu text per instance, not the instances' names */
  LW_VI_KIND_FACADE = 12, /* an XControl facade */
  LW_VI_KIND_METHOD = 13 /* an XControl method */
} lw_vi_kind;

/* The values of lw_save_record.execution_system that have a name; the file may hold others. */
typedef enum lw_vi_execution_system : int32_t {
  LW_VI_EXECUTION_SYSTEM_SAME_AS_CALLER = -1,
  LW_VI_EXECUTION_SYSTEM_USER_INTERFACE = 0,
  LW_VI_EXECUTION_SYSTEM_STANDARD = 1,
  LW_VI_EXECUTION_SYSTEM_INSTRUMENT_IO = 2,
  LW_VI_EXECUTION_SYSTEM_DATA_ACQUISITION = 3,
  LW_VI_EXECUTION_SYSTEM_OTHER1 = 4,
  LW_VI_EXECUTION_SYSTEM_OTHER2 = 5
} lw_vi_execution_system;

/* The values of lw_save_record.control_style that have a name; the file may hold others. */
typedef enum lw_vi_control_style : uint16_t {
  LW_VI_CONTROL_STYLE_MODERN = 0,
  LW_VI_CONTROL_STYLE_CLASSIC = 1,
  LW_VI_CONTROL_STYLE_SYSTEM = 2,
  LW_VI_CONTROL_STYLE_SILVER = 3,
  LW_VI_CONTROL_STYLE_NXG = 4
} lw_vi_control_style;

/* What follows the digest at offset 96 of a save record. */
typedef enum lw_save_tail_form : uint32_t {
  LW_SAVE_TAIL_FORM_NONE,       /* nothing follows digest_96 */
  LW_SAVE_TAIL_FORM_WORDS,      /* unknown_112 and unknown_116 */
  LW_SAVE_TAIL_FORM_GUID,       /* those words, then unknown_120 */
  LW_SAVE_TAIL_FORM_GUID_BYTE,  /* those, then unknown_136 as one byte */
  LW_SAVE_TAIL_FORM_GUID_WORDS, /* those words and unknown_120, then unknown_136 and unknown_140 */
  LW_SAVE_TAIL_FORM_DIGEST,     /* those, then digest_144 */
  LW_SAVE_TAIL_FORM_OTHER       /* rest: what follows digest_96 takes none of these forms */
} lw_save_tail_form;

/* The save record: a version word, the VI's kind, its settings and its status bits. */
typedef struct lw_save_record {
  lw_section_row section;
  uint32_t version;       /* a version word laid out as lw_version.version, whose patch digit is 0 in every
                             document of the corpus; not the full version of the LabVIEW that saved the file,
                             which the row lw_summary.version_row names holds */
  lw_vi_status_flags status_flags;
  lw_vi_option_flags option_flags;
  uint32_t flags_12;       /* further option bits */
  lw_vi_state_flags state_flags; /* with bits whose meaning is not known */
  uint32_t unknown_28;     /* a word whose role is not known */
  lw_vi_execution_system execution_system; /* the execution system */
  uint32_t panel_grid; /* the front panel's grid size */
  uint32_t diagram_grid; /* the block diagram's grid size */
  uint16_t unknown_16;     /* a word whose role is not known */
  lw_vi_window_flags window_flags; /* with bits whose meaning is not known */
  lw_vi_hidden_button_flags hidden_button_flags; /* the toolbar buttons hidden, and bits whose meaning is not known */
  lw_vi_panel_flags panel_flags; /* with bits whose meaning is not known */
  lw_vi_priority priority; /* the execution priority */
  lw_vi_kind kind;     /* the kind of VI */
  uint16_t region;        /* the region code of the saving LabVIEW, as the version section of id 4 gives it */
  lw_vi_control_style control_style; /* the style of new controls */
  uint32_t unknown_40;     /* a word whose role is not known: zero or four characters */
  uint32_t unknown_44;     /* the same word again */
  uint32_t unknown_48;     /* a word whose role is not known */
  lw_span unknown_52;      /* 16 bytes whose role is not known: a version-4 GUID, in Microsoft's byte order or in
                             the big-endian order, or 16 zero bytes, in all but a few records */
  lw_span unknown_80;      /* 16 bytes like unknown_52 */
  lw_span digest_96;       /* classed: the 16-byte digest at offset 96, whose input is not known; empty when the
                             record ends there */
  lw_save_tail_form tail_form; /* which of the fields below follow digest_96 */
  uint32_t unknown_112;    /* the big-endian word at offset 112, whose role is not known */
  uint32_t unknown_116;    /* the big-endian word at offset 116, whose role is not known */
  uint32_t unknown_136;    /* LW_SAVE_TAIL_FORM_GUID_BYTE: the byte at offset 136; LW_SAVE_TAIL_FORM_GUID_WORDS and
                             LW_SAVE_TAIL_FORM_DIGEST: the big-endian word there; its role is not known */
  uint32_t unknown_140;    /* the big-endian word at offset 140, whose role is not known */
  lw_span unknown_120;     /* the 16 bytes at offset 120, like unknown_52 */
  lw_span digest_144;      /* classed: LW_SAVE_TAIL_FORM_DIGEST, the 16 bytes at offset 144: the MD5 digest of no bytes,
                             16 zero bytes or another digest whose input is not known */
  lw_span rest;           /* undecoded: LW_SAVE_TAIL_FORM_OTHER, what follows digest_96 */
} lw_save_record;


/* The revision history record. */
typedef struct lw_history {
  lw_section_row section;
  uint32_t format_version; /* the record's format */
  uint32_t flags;         /* history bits */
  uint32_t revision;      /* the revision number */
  uint32_t zero_12;    /* a word that is zero in the usual record */
  uint32_t zero_28;    /* a word that is zero in the usual record */
  uint32_t zero_32;    /* a word that is zero in the usual record */
  int16_t unknown_rect_top;            /* the top of a rectangle whose role is not known */
  int16_t unknown_rect_left;           /* the left of that rectangle */
  int16_t unknown_rect_bottom;         /* the bottom of that rectangle */
  int16_t unknown_rect_right;          /* the right of that rectangle */
  uint32_t unknown_16;     /* a word whose role is not known */
  uint32_t unknown_36;     /* a word whose role is not known */
} lw_history;

/* The font table the heaps' text runs name fonts from. */
typedef struct lw_font_table {
  lw_section_row section;
  uint16_t version;       /* the table's format */
  uint16_t platform;      /* the saving platform */
  uint16_t predefined_slots; /* how many leading fonts are predefined slots */
  uint16_t reserved;      /* zero */
  lw_font_row fonts_first; /* its fonts */
  uint32_t fonts_count;
  lw_span rest;           /* undecoded: what follows the names */
} lw_font_table;

/* One font of a font table. Its name follows the records as a Pascal string, the names packed in
 * the order of the fonts that have one. */
typedef struct lw_font {
  uint32_t name_offset;   /* where its name lies from the start of the body; 0 when it has none */
  uint16_t size;          /* the point size */
  uint8_t unknown_6;          /* bits whose roles are not known */
  uint8_t style;          /* style bits */
  uint16_t weight;        /* the weight */
  uint16_t resolved_size; /* the pixel size it renders at */
  uint16_t unknown_12;      /* a metric whose role is not known */
  uint16_t unknown_14;      /* a metric whose role is not known */
  lw_span name;           /* text: the font's name; empty when it has none */
} lw_font;

typedef enum lw_type_ref_form : uint32_t {
  LW_TYPE_REF_FORM_INDEX,      /* index: a big-endian u16, the position in the top-level list of the
                             document's one VCTP pool, counted from 1 */
  LW_TYPE_REF_FORM_POOL,       /* pool: the section's own type pool, whose one top-level type is the type */
  LW_TYPE_REF_FORM_PREFIXED    /* a big-endian u16 equal to the body's length, then rest */
} lw_type_ref_form;

/* A section that names one type: the connector pane's (CONP, CPC2, CPD2) or the front panel's
 * datalog type (FPTD). Of a control, a global or a polymorphic VI (lw_save_record.kind), CONP
 * names a type that is not a function wherever the document has a VCTP section to resolve it in;
 * it is lw_summary.connector. */
typedef struct lw_type_ref {
  lw_section_row section;
  lw_type_ref_form form;
  uint32_t index;         /* LW_TYPE_REF_FORM_INDEX: the position in the top-level list of the document's one
                             VCTP pool, counted from 1 */
  lw_type_pool_row pool;  /* LW_TYPE_REF_FORM_POOL: the section's own pool; otherwise LW_NONE */
  lw_span rest;           /* undecoded: LW_TYPE_REF_FORM_PREFIXED, the bytes after the length */
} lw_type_ref;

/* A 32 by 32 icon of palette indices, rows top to bottom. */
typedef struct lw_icon {
  lw_section_row section;
  uint32_t depth;         /* bits per pixel: 8, 4 or 1 */
  lw_span pixels;         /* the pixels: 32 * 32 * depth / 8 bytes. At 8 bits each byte is an index into the classic
                             Macintosh 256-color system palette; at 1 bit the pixels are packed most significant
                             bit first, 1 black and 0 white; at 4 bits each nibble is an index into a palette not
                             yet verified */
} lw_icon;

typedef enum lw_image_form : uint32_t {
  LW_IMAGE_FORM_HEADER,        /* the geometry alone */
  LW_IMAGE_FORM_PNG,           /* the head and six more bytes, then a PNG */
  LW_IMAGE_FORM_PADDED_PNG,    /* the head and eight more bytes, then a PNG */
  LW_IMAGE_FORM_RASTER         /* the head and six more bytes, then pixels */
} lw_image_form;

/* A data-space image. The head repeats the geometry and holds zero words; lw_emit writes those. */
typedef struct lw_image {
  lw_section_row section;
  lw_image_form form;
  uint16_t width;         /* the width the head records */
  uint16_t height;        /* the height the head records */
  uint16_t depth;         /* bits per pixel */
  uint16_t unknown_16;     /* not LW_IMAGE_FORM_HEADER: the half-word at offset 16, whose role is not known */
  int32_t pixel_bytes;    /* the raster's size in bytes; another value before a PNG */
  lw_picture_row picture; /* the PNG forms: the PNG; otherwise LW_NONE */
  uint32_t length_12;      /* not LW_IMAGE_FORM_HEADER: the word at offset 12, the number of bytes after it */
  uint32_t length_18;      /* not LW_IMAGE_FORM_HEADER: the word at offset 18, the number of bytes after it */
  uint32_t unknown_40;     /* not LW_IMAGE_FORM_HEADER: the word at offset 40, whose role is not known */
  uint16_t unknown_44;     /* not LW_IMAGE_FORM_HEADER: the half-word at offset 44, whose role is not known */
  uint16_t unknown_46;     /* LW_IMAGE_FORM_PADDED_PNG: the half-word at offset 46, whose role is not known */
  lw_span head;           /* undecoded: LW_IMAGE_FORM_HEADER, the 6 bytes after the geometry */
  lw_span pixels;         /* classed: LW_IMAGE_FORM_RASTER, width * height * depth / 8 bytes of pixels, whose channel
                             order and row padding are not known */
  lw_span rest;        /* undecoded: what follows the PNG or the pixels */
} lw_image;

typedef enum lw_picture_form : uint32_t { LW_PICTURE_FORM_PNG, LW_PICTURE_FORM_MNG } lw_picture_form;

/* A PNG or MNG stream. Its signature, chunk lengths and checksums are not stored. */
typedef struct lw_picture {
  lw_section_row section;
  lw_picture_form form;
  uint32_t width;         /* the image's or frame's width */
  uint32_t height;        /* the image's or frame's height */
  uint32_t ticks_per_second; /* MNG */
  uint32_t layer_count;   /* MNG */
  uint32_t frame_count;   /* MNG */
  uint32_t play_time;     /* MNG */
  uint32_t simplicity_profile; /* MNG */
  uint16_t bit_depth;     /* PNG */
  uint16_t color_type;   /* PNG */
  uint16_t compression;   /* PNG */
  uint16_t filter;        /* PNG */
  uint16_t interlace;     /* PNG */
  uint16_t reserved;      /* zero */
  lw_picture_chunk_row chunks_first; /* its chunks, the end chunk last */
  uint32_t chunks_count;
  lw_span rest;           /* undecoded: what follows the end chunk */
} lw_picture;

/* One chunk of a picture after its header. */
typedef struct lw_picture_chunk {
  lw_fourcc type;         /* the chunk type */
  lw_span data;           /* the chunk's data, whose checksum the file holds */
} lw_picture_chunk;

typedef enum lw_code_form : uint32_t {
  LW_CODE_FORM_IMAGE,          /* image: what follows the header, not read */
  LW_CODE_FORM_REGIONS,        /* regions, a fixup table and a trailer, framed as lw_code describes */
  LW_CODE_FORM_LISTS           /* one region, a list of entries, a list of pages and a trailer, framed as lw_code describes */
} lw_code_form;

/* Compiled code for one architecture. Integers are little-endian in the file but architecture, and so are
 * those of its imports and fixups.
 *
 * The header is five words, unknown_0, architecture, table_at, unknown_12 and unknown_16, and the
 * characters "code". In LW_CODE_FORM_IMAGE, image holds what follows. LW_CODE_FORM_REGIONS is read for the
 * architectures i386 and m386, whose address words are 4 bytes, and wx64, mx64 and AM64, whose
 * address words are 8; what follows the header is:
 *   unknown_24, unknown_28, an address word of zero, and the offset of the trailer as an address word;
 *   fill zero bytes, then the regions back to back up to table_at;
 *   the fixup table: the word 0xBADEEBAD, the number of imports, the number of regions, two zero
 *   words and each region's offset; each import as its two half-words, a count and that many
 *   fixups; and each region's offset again, a count and that many fixups;
 *   the trailer: the characters "CODE", trailer_unknown_4, two address words of zero, the trailer's
 *   offset again, a count of texts, and each text as a word of its length and its bytes, padded
 *   with zero bytes to a multiple of four.
 * LW_CODE_FORM_LISTS is read for the same architectures; what follows the header is:
 *   unknown_24 and unknown_28 when unknown_12 has bit 0x100, an address word of zero, and the offset of
 *   the trailer as an address word;
 *   one region, up to table_at;
 *   entries: eight bytes an entry, an offset word that lies in the region and two half-words, up to
 *   and including the first entry whose offset word is 1;
 *   an address word of zero;
 *   pages: a half-word count of 64 KiB pages and, for each page in turn, a half-word count and that
 *   many half-word offsets within the page, each the place in the region of an address word whose
 *   value is an offset into the region;
 *   fill zero bytes up to the trailer;
 *   the trailer: the characters "CODE", trailer_unknown_4, trailer_fill zero bytes, the trailer's
 *   offset again as an address word, and, when counted is 1, a count of texts and the texts as in
 *   LW_CODE_FORM_REGIONS.
 * Offsets are from the start of the section. The library frames every count, offset and word of
 * those layouts; it classes the bytes of the regions as machine code and data for the architecture
 * and does not interpret them. */
typedef struct lw_code {
  lw_section_row section;
  lw_code_form form;
  lw_fourcc architecture; /* the target */
  uint32_t unknown_0;      /* the word at offset 0, whose role is not known; in LW_CODE_FORM_REGIONS, an offset that
                             lies in a region */
  uint32_t table_at;      /* the word at offset 8: the offset where the regions end, and where the fixup table
                             begins in LW_CODE_FORM_REGIONS and the entries in LW_CODE_FORM_LISTS */
  uint32_t unknown_12;     /* the word at offset 12, whose role is not known */
  uint32_t unknown_16;     /* the word at offset 16, whose role is not known */
  uint32_t unknown_24;     /* LW_CODE_FORM_REGIONS, and LW_CODE_FORM_LISTS when unknown_12 has bit 0x100: the word at
                             offset 24, whose role is not known */
  uint32_t unknown_28;     /* LW_CODE_FORM_REGIONS, and LW_CODE_FORM_LISTS when unknown_12 has bit 0x100: the word at offset
                             28, whose role is not known */
  uint32_t fill;          /* LW_CODE_FORM_REGIONS: how many zero bytes lie between the header and the first region;
                             LW_CODE_FORM_LISTS: how many lie between the pages and the trailer */
  uint32_t trailer_unknown_4; /* LW_CODE_FORM_REGIONS and LW_CODE_FORM_LISTS: the word after "CODE", whose role is not known */
  uint32_t trailer_fill;  /* LW_CODE_FORM_LISTS: how many zero bytes lie between trailer_unknown_4 and the trailer's
                             offset, a multiple of four */
  uint32_t counted;       /* LW_CODE_FORM_LISTS: 1 when the trailer ends with a count of texts, 0 when it ends with
                             the trailer's offset */
  lw_code_region_row regions_first; /* its regions, in file order */
  uint32_t regions_count;
  lw_code_import_row imports_first; /* the imports of its fixup table, in file order */
  uint32_t imports_count;
  lw_text_row texts_first; /* the trailer's texts, printable ASCII, whose role is not known */
  uint32_t texts_count;
  lw_span entries;        /* LW_CODE_FORM_LISTS: the list at table_at, eight bytes an entry: an offset word into the
                             region and two half-words whose roles are not known; the entry whose offset word is 1
                             closes it and is the last */
  lw_span pages;          /* LW_CODE_FORM_LISTS: a half-word count of 64 KiB pages, then for each page a half-word count
                             and that many half-word offsets in it, each the place of an address word in the region
                             whose value is an offset into the region */
  lw_span rest;          /* undecoded: LW_CODE_FORM_IMAGE, what follows the header */
} lw_code;

/* One region of a code section of form LW_CODE_FORM_REGIONS, or the one region of a code section of form
 * LW_CODE_FORM_LISTS, which lists no fixups. */
typedef struct lw_code_region {
  uint32_t offset;        /* where it begins in the section */
  lw_span bytes;          /* classed: machine code and data for the section's architecture */
  lw_code_fixup_row fixups_first; /* those the table lists after this region's offset, whose
                             unknown_8 words, added to that offset, do not pass the fixup table */
  uint32_t fixups_count;
} lw_code_region;

/* One import of a code section's fixup table: two half-words that are framed but whose roles are
 * not known, and the fixups listed after them. */
typedef struct lw_code_import {
  uint16_t unknown_0;            /* the first half-word, whose role is not known */
  uint16_t unknown_2;         /* the second half-word, whose role is not known */
  lw_code_fixup_row fixups_first; /* its fixups */
  uint32_t fixups_count;
} lw_code_import;

/* One fixup of an import or a region of a code section: a place in a region and the words the
 * table gives it. */
typedef struct lw_code_fixup {
  uint16_t unknown_0;          /* the first half-word, whose role is not known; in i386 sections a fixup whose
                             unknown_0 is 2 follows a byte 0xE8 */
  uint16_t region;        /* the region the place lies in, its place among the section's regions, counted
                             from 0 */
  uint32_t offset;        /* where the place lies, from the start of that region */
  uint32_t unknown_8;        /* the third word, whose role is not known but for the bound lw_code_region.fixups states */
} lw_code_fixup;


typedef enum lw_tag_store_form : uint32_t {
  LW_TAG_STORE_FORM_VI,             /* entries: the VI's tags */
  LW_TAG_STORE_FORM_DIAGRAM         /* BDTS and FPTS. objects: an oid and a tag count per object. entries: their tags in turn */
} lw_tag_store_form;

typedef enum lw_tag_value_framing : uint32_t {
  LW_TAG_VALUE_FRAMING_BARE,      /* the flattened variant alone */
  LW_TAG_VALUE_FRAMING_LENGTH,    /* a big-endian u32 length, then the flattened variant */
  LW_TAG_VALUE_FRAMING_SELF_LENGTH /* a big-endian u32 length that counts its own four bytes, then the value */
} lw_tag_value_framing;

/* A store of (name, value) tags. */
typedef struct lw_tag_store {
  lw_section_row section;
  lw_tag_store_form form;
  lw_tag_value_framing value_framing;
  lw_word_row objects_first; /* LW_TAG_STORE_FORM_DIAGRAM: an oid and a tag count per object, two words each */
  uint32_t objects_count;
  lw_tag_entry_row entries_first; /* its tags */
  uint32_t entries_count;
  lw_span rest;           /* undecoded: what follows the last entry */
} lw_tag_store;

/* One tag: a name and a flattened variant. */
typedef struct lw_tag_entry {
  lw_span name;           /* text: the tag's name */
  lw_variant_row variant;  /* the value, when the library frames it; LW_NONE otherwise */
  lw_span value;          /* undecoded: the value, framed as its store says, when the library does not frame it */
} lw_tag_entry;

/* A flattened variant: the version word of the LabVIEW that flattened it, its own types, the value of its
 * top-level type flattened by that type, and its attributes, each a u32-counted name and a variant. */
typedef struct lw_variant {
  lw_section_row section;
  uint32_t version;       /* the version word, as lw_version.version */
  lw_type_pool_row pool;  /* its types and top-level list, a pool of grammar LW_TYPE_GRAMMAR_VARIANT */
  lw_span name;           /* text: an attribute's name; empty for a variant that is no attribute */
  lw_span data;           /* the value of the one top-level type, flattened by it; empty when the list is empty */
  lw_span classed;        /* classed: when the top-level type's code is 0x30, a string, and one of its bytes is
                             below 0x20 but tab, line feed and carriage return, the string's bytes after its length
                             word, which data then holds alone, unless an icon edit frames them; empty otherwise */
  lw_icon_edit_row icon_edit; /* the icon edit that frames the string's bytes after its length word, for a
                             value of the tag NI_IconEditor the library frames; LW_NONE otherwise */
  lw_variant_row attributes_first; /* its attributes, none of which has attributes of its own */
  uint32_t attributes_count;
} lw_variant;

/* The document of the icon editor, as a VI keeps it in its tag NI_IconEditor: the bytes of a string variant after
 * its length word, in the one form the library frames. The bytes are the version text, a
 * carriage return and a zero byte, then a flattened object of one class level:
 *   the u32 1, the count of levels; the qualified name of its class as a byte that counts the bytes after it to the
 *   end of the name, each part as a Pascal string, and a zero byte; zero bytes up to a multiple of four from the
 *   count; the class version as four u16; the u32 length of the object's data;
 *   that data: data_unknown_0 and data_unknown_2 as u16; a path, the characters "PTH0", the u32 length of what follows, the u16
 *   path type, a u16 count and the components as Pascal strings; the composite picture, u32-counted; a u32 count
 *   of layers and the layers, each a flattened object of the same shape whose data lw_icon_layer describes; four
 *   u32-counted texts; four u32 words; the font name, u32-counted; five bytes. */
typedef struct lw_icon_edit {
  lw_span version;        /* text: the version, in ASCII, before the carriage return */
  lw_text_row class_name_parts_first; /* the parts of the qualified name of its class */
  uint32_t class_name_parts_count;
  uint16_t class_major;   /* the major part of the class version */
  uint16_t class_minor;   /* the minor part of the class version */
  uint16_t class_fix;     /* the fix part of the class version */
  uint16_t class_build;   /* the build part of the class version */
  uint16_t data_unknown_0;      /* the first half-word of the object's data, whose role is not known */
  uint16_t data_unknown_2;      /* the second half-word of the object's data, whose role is not known */
  uint32_t path_type;     /* the path's type half-word */
  lw_text_row path_components_first; /* the path's components */
  uint32_t path_components_count;
  lw_span composite;      /* classed: the picture after the path, LabVIEW picture drawing instructions */
  lw_icon_layer_row layers_first; /* its layers, in file order */
  uint32_t layers_count;
  lw_text_row texts_first; /* the four texts after the layers, whose roles are not known */
  uint32_t texts_count;
  lw_word_row words_first; /* the four words after the texts, whose roles are not known */
  uint32_t words_count;
  lw_span font;           /* text: the font name */
  lw_word_row end_bytes_first; /* the five bytes after the font name, one per row, whose roles are not
                             known */
  uint32_t end_bytes_count;
} lw_icon_edit;

typedef enum lw_icon_picture_form : uint32_t {
  LW_ICON_PICTURE_FORM_OTHER,  /* picture: the whole picture, not read */
  LW_ICON_PICTURE_FORM_PIXMAP, /* one drawing instruction of opcode 0x1d: the pixel head and pixels */
  LW_ICON_PICTURE_FORM_MASKED  /* one drawing instruction of opcode 0x28: the pixel head, pixels and mask */
} lw_icon_picture_form;

/* One layer of an icon edit. Its data is unknown_0 and unknown_4 as i32, its picture, u32-counted, its name,
 * u32-counted, end_unknown_0, end_unknown_1 and end_unknown_2 as u16. A picture of form LW_ICON_PICTURE_FORM_PIXMAP or
 * LW_ICON_PICTURE_FORM_MASKED is one drawing instruction: the u16 opcode, the u32 length of what follows, the u32 length
 * of the pixels, rect_top, rect_left, rect_bottom and rect_right as i16, depth as u16, picture_unknown_20 and
 * picture_unknown_24 as u32, picture_unknown_28 as
 * u16, the pixels and, for 0x28, the mask. */
typedef struct lw_icon_layer {
  lw_text_row class_name_parts_first; /* the parts of the qualified name of its class */
  uint32_t class_name_parts_count;
  uint16_t class_major;   /* the major part of the class version */
  uint16_t class_minor;   /* the minor part of the class version */
  uint16_t class_fix;     /* the fix part of the class version */
  uint16_t class_build;   /* the build part of the class version */
  int32_t unknown_0;       /* the first signed word of its data, whose role is not known */
  int32_t unknown_4;       /* the second signed word of its data, whose role is not known */
  lw_span name;           /* text: the layer's name */
  uint8_t end_unknown_0;   /* the first byte after the name, whose role is not known */
  uint8_t end_unknown_1;   /* the second byte after the name, whose role is not known */
  uint16_t end_unknown_2;  /* the half-word after those two bytes, whose role is not known */
  lw_icon_picture_form picture_form;
  int16_t rect_top;            /* the top of the rectangle the pixels fill */
  int16_t rect_left;           /* the left of the rectangle the pixels fill */
  int16_t rect_bottom;         /* the bottom of the rectangle the pixels fill */
  int16_t rect_right;          /* the right of the rectangle the pixels fill */
  uint16_t depth;         /* bits per pixel */
  uint16_t picture_unknown_28;     /* the half-word at offset 28 of the instruction, whose role is not known */
  uint32_t picture_unknown_20;     /* the word at offset 20 of the instruction, whose role is not known */
  uint32_t picture_unknown_24;     /* the word at offset 24 of the instruction, whose role is not known */
  lw_span pixels;         /* classed: the pixels, whose row layout is not established */
  lw_span mask;           /* classed: LW_ICON_PICTURE_FORM_MASKED, what follows the pixels */
  lw_span picture;        /* classed: LW_ICON_PICTURE_FORM_OTHER, the whole picture */
} lw_icon_layer;

/* Print settings. Integers and floats are little-endian in the file. 28 zero bytes follow unknown_44,
 * and 8 follow unknown_116. */
typedef struct lw_print {
  lw_section_row section;
  uint32_t zero_0;         /* a word that is zero in the usual record */
  uint32_t unknown_4;      /* a word whose role is not known: 1, or 0x01000000 in some records */
  uint32_t zero_16;        /* a word that is zero in the usual record */
  uint32_t zero_24;        /* a word that is zero in the usual record */
  lw_float_bits pixels_per_point; /* how many pixels make a point */
  lw_float_bits margin_top; /* the top margin */
  lw_float_bits margin_left; /* the left margin */
  lw_float_bits margin_bottom; /* the bottom margin */
  lw_float_bits margin_right; /* the right margin */
  lw_float_bits unknown_116; /* a float that is one half in the usual record */
  uint16_t printable_height_pixels; /* the printable area's height in pixels */
  uint16_t printable_width_pixels; /* the printable area's width in pixels */
  uint16_t printable_height_points; /* the printable area's height in points */
  uint16_t printable_width_points; /* the printable area's width in points */
  uint16_t printable_height_points_again; /* the printable area's height in points, a second time */
  uint16_t printable_width_points_again; /* the printable area's width in points, a second time */
  uint32_t unknown_8;      /* a word whose role is not known */
  uint32_t unknown_12;     /* a word whose role is not known */
  uint32_t unknown_36;     /* a word whose role is not known */
  uint32_t unknown_40;     /* a word whose role is not known; big-endian in the file */
  uint32_t unknown_44;     /* a word whose role is not known; big-endian in the file */
  uint32_t unknown_76;     /* a word whose role is not known */
  uint32_t unknown_80;     /* a word whose role is not known */
  uint32_t unknown_84;     /* a word whose role is not known */
  uint32_t unknown_88;     /* a word whose role is not known */
  uint32_t unknown_108;    /* a word whose role is not known */
  lw_word_row extra_words_first; /* big-endian u32 words after the record */
  uint32_t extra_words_count;
} lw_print;

/* A Windows enhanced metafile. Integers are little-endian in the file. */
typedef struct lw_metafile {
  lw_section_row section;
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
  uint32_t header_record_count;  /* the record count the header states */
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

/* One record of a metafile after its header. A record of type 76 (EMR_BITBLT) or 81 (EMR_STRETCHDIBITS)
 * of the open specification [MS-EMF] is read, when its offsets place its bitmap right after its fixed
 * fields, as those fields (23 or 18 little-endian words, in the specification's order), the bitmap's
 * header and color table (bitmap_info), and its pixels (bits). A record of type 70 (EMR_COMMENT) whose
 * data is a public comment holding a Windows metafile (identifier GDIC, comment type 0x80000001) is read,
 * when its sizes agree, as seven little-endian words (the data size, the identifier, the comment type,
 * three words not interpreted and the metafile's size), the metafile (windows_metafile), and the bytes
 * that pad the record (parameters). A record of type 9, 10 or 11 (EMR_SETWINDOWEXTEX, EMR_SETWINDOWORGEX,
 * EMR_SETVIEWPORTEXTEX) of two words, 17 to 20, 24, 25, 37 or 48 (EMR_SETMAPMODE, EMR_SETBKMODE,
 * EMR_SETPOLYFILLMODE, EMR_SETROP2, EMR_SETTEXTCOLOR, EMR_SETBKCOLOR, EMR_SELECTOBJECT, EMR_SELECTPALETTE)
 * of one, or 38 (EMR_CREATEPEN) of five, is read as those little-endian words. So, when its sizes agree,
 * is a record of type 49 (EMR_CREATEPALETTE): a handle, the palette's version 0x300 and entry count as the
 * low and high halves of one word, and each entry; of type 14 (EMR_EOF): the entry count, the offset 16,
 * each palette entry and the record's size; and of type 75 (EMR_EXTSELECTCLIPRGN): the region's size, the
 * mode and the region, a 32-byte header and its rectangles, as words. Other records keep their
 * parameters. */
typedef struct lw_metafile_record {
  uint32_t type;          /* the record type */
  lw_span rest;     /* undecoded: what of the record's parameters is not read */
  lw_word_row words_first; /* the fixed fields of a bitmap record or a public comment record,
                             or all of a record read as words */
  uint32_t words_count;
  lw_span bitmap_info;    /* classed: a bitmap record, the DIB header and color table its words place; empty when
                             none */
  lw_span bits;           /* classed: a bitmap record, the DIB pixels its words place; empty when none */
  lw_span windows_metafile; /* classed: a public comment record, the Windows metafile its words place; empty when
                               none */
} lw_metafile_record;

/* A text record. */
typedef struct lw_text_record {
  lw_section_row section;
  uint32_t unknown_8;      /* a word whose role is not known */
  uint32_t background;    /* the background color as 0x00RRGGBB */
  uint32_t zero_36;        /* a word that is zero in the usual record */
  int16_t rect_top;            /* the top of a rectangle */
  int16_t rect_left;           /* the left of that rectangle */
  int16_t rect_bottom;         /* the bottom of that rectangle */
  int16_t rect_right;          /* the right of that rectangle */
  uint32_t unknown_0;      /* the word at offset 0, whose role is not known */
  uint32_t unknown_4;      /* the word at offset 4, whose role is not known */
  uint32_t unknown_20;     /* the word at offset 20, whose role is not known */
  uint32_t unknown_24;     /* the word at offset 24, whose role is not known */
  uint32_t unknown_28;     /* the word at offset 28, whose role is not known */
  uint32_t unknown_32;     /* the word at offset 32, whose role is not known */
  uint32_t unknown_44;     /* the word at offset 44, whose role is not known */
  uint32_t unknown_48;     /* the word at offset 48, whose role is not known */
  uint32_t unknown_52;     /* the word at offset 52, whose role is not known */
  uint32_t unknown_56;     /* the word at offset 56, whose role is not known */
  uint32_t unknown_60;     /* the word at offset 60, whose role is not known */
  uint32_t unknown_64;     /* the word at offset 64, whose role is not known */
  uint32_t unknown_68;     /* the word at offset 68, whose role is not known */
  lw_text_row runs_first; /* the runs, each a u32 length and text */
  uint32_t runs_count;
} lw_text_record;

/* A heap in the c encoding, a BDHc or FPHc section: a big-endian u32 counting the bytes after it,
 * a stream of records, a table of big-endian u16 values, and a big-endian u32 giving the table's
 * length in bytes. The stream is read by the rules of lw_heap's records, except that an object or
 * reference holds no oid (LW_RECORD_FLAG_BARE_OID, LW_RECORD_FLAG_VOID_OID). */
typedef struct lw_c_heap {
  lw_section_row section;
  lw_record_row records_first; /* the records of the stream */
  uint32_t records_count;
  lw_span rest;           /* undecoded: what follows the last record of the stream the library could frame */
  lw_word_row values_first; /* the values of the table, in order */
  uint32_t values_count;
} lw_c_heap;

/* A library's directory, an ADir section: big-endian u32 words, the second the characters adir,
 * then a big-endian u32 count and that many entries. */
typedef struct lw_directory {
  lw_section_row section;
  uint32_t unknown_0;      /* the word at offset 0, whose role is not known */
  uint32_t version;       /* the word after adir: the directory's format */
  uint32_t unknown_12;     /* the word at offset 12, whose role is not known */
  uint32_t unknown_16;     /* the word at offset 16, whose role is not known */
  lw_directory_entry_row entries_first; /* its entries */
  uint32_t entries_count;
} lw_directory;

/* One entry of a directory: eight big-endian u32 words and a Pascal string, then zero bytes to a
 * multiple of four bytes from the start of the section. */
typedef struct lw_directory_entry {
  uint32_t id;            /* the id of the UCRF section that holds the member it names */
  lw_fourcc kind;         /* the member's kind, as lw_file.kind gives it for a member that is a file */
  uint32_t version;       /* the member's lw_save_record.version, where the member has one */
  uint32_t unknown_12;     /* the word at offset 12, whose role is not known */
  uint32_t unknown_16;     /* the word at offset 16, whose role is not known */
  uint32_t unknown_20;     /* the word at offset 20, whose role is not known */
  uint32_t unknown_24;     /* the word at offset 24, whose role is not known */
  uint32_t unknown_28;     /* the word at offset 28, whose role is not known */
  lw_span name;           /* text: the member's name, as its UCRF section is named */
} lw_directory_entry;

/* ==== end of STORED: declared sections =================================================== */

/* ---- DERIVED --------------------------------------------------------------------------- */

/* Why a section was not decoded, or decoded only in part. Where a reason says nothing of `at`, the
 * fault concerns the whole section and lw_fault.at is 0. */
typedef enum lw_fault_reason : uint32_t {
  LW_FAULT_REASON_HEAP_TOO_SHORT,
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
  LW_FAULT_REASON_NESTED_FILE_REFUSED,
  LW_FAULT_REASON_TYPES_UNDECODED,
  LW_FAULT_REASON_REENCODE_DIFFERS,         /* lw_fault.at is the first byte where the re-encoded rows differ from the body */
  LW_FAULT_REASON_TYPE_MAP_UNDECODED,
  LW_FAULT_REASON_HEAP_TYPE_LIST_UNDECODED,
  LW_FAULT_REASON_LINK_UNDECODED,
  LW_FAULT_REASON_LINK_STOPPED,             /* the walk of the links stopped at lw_fault.at */
  LW_FAULT_REASON_DATA_SPACE_NO_CONTEXT,
  LW_FAULT_REASON_DATA_SPACE_UNDECODED,
  LW_FAULT_REASON_DATA_SPACE_STOPPED,       /* the walk of the default values stopped at lw_fault.at */
  LW_FAULT_REASON_DECLARED_UNDECODED,
  LW_FAULT_REASON_HEAP_LENGTH_WIDTH,        /* framing of the heap stopped at lw_fault.at */
  LW_FAULT_REASON_OLDER_FORM_NOT_DERIVED    /* a heap in the BDHc/FPHc or BDHP/FPHP form, which the derived tables do not
                                        read: no object is derived from it */
} lw_fault_reason;

/* Where decoding stopped, and why. A heap of LW_T_C_HEAP (BDHc, FPHc) is framed into records and a
 * BDHP or FPHP heap is held opaque, but no object, node, wire or control is derived from either: each
 * such section has a fault of reason LW_FAULT_REASON_OLDER_FORM_NOT_DERIVED. */
typedef struct lw_fault {
  lw_section_row section; /* the section that could not be decoded */
  uint32_t at;            /* offset in the section's inflated body: as lw_fault_reason says, else 0 */
  lw_fault_reason reason;
} lw_fault;

typedef enum lw_carries_basis : uint8_t {
  LW_CARRIES_BASIS_UNKNOWN,     /* nothing says; `carries` is 0 */
  LW_CARRIES_BASIS_TYPE,        /* from its type */
  LW_CARRIES_BASIS_EVIDENCE,    /* it has no type; from the records it holds: a format string, a path, items, a symbol */
  LW_CARRIES_BASIS_CATALOG    /* nothing in the file says; from what the library knows of the built-in function that
                             produces it */
} lw_carries_basis;

typedef enum lw_class_role : uint8_t {
  LW_CLASS_ROLE_UNKNOWN, LW_CLASS_ROLE_ROOT, LW_CLASS_ROLE_STRUCTURE, LW_CLASS_ROLE_FRAME, LW_CLASS_ROLE_NODE, LW_CLASS_ROLE_TERMINAL,
  LW_CLASS_ROLE_TERMINAL_CLUSTER, LW_CLASS_ROLE_WIRE, LW_CLASS_ROLE_DECORATION, LW_CLASS_ROLE_PANE, LW_CLASS_ROLE_CONTAINER,
  LW_CLASS_ROLE_CONTROL, LW_CLASS_ROLE_PART
} lw_class_role;

typedef enum lw_heap_kind : uint8_t {
  LW_HEAP_KIND_DIAGRAM,        /* the block diagram: the heap of a BDHb section, or of a BDHc section */
  LW_HEAP_KIND_PANEL           /* the front panel: the heap of an FPHb section, or of an FPHc section */
} lw_heap_kind;

/* Bits of lw_object.flags and lw_terminal.part_flags whose meaning is known. A bit means what
 * its name says only on the kind of object the name speaks of. */
typedef enum lw_object_flags : uint32_t {
  LW_OBJECT_FLAG_INDICATOR = 0x1,              /* a control that shows a value and does not take one. In the
                                             part that draws a terminal (lw_terminal.part_flags): observed set
                                             where the terminal gives its wire's value, as on the terminals
                                             named "error out", and clear where it takes it */
  LW_OBJECT_FLAG_LABEL_HIDDEN = 0x8,
  LW_OBJECT_FLAG_LABEL_NO_BACKING = 0x800,
  LW_OBJECT_FLAG_INPUT = 0x4000,               /* a terminal that takes its wire's value, unless the part that draws
                                             it has bit 0x1 (lw_terminal.part_flags): the 85 of the 5,402
                                             terminals with this bit that have it, all unwired, give theirs */
  LW_OBJECT_FLAG_SINK = 0x8000,                /* a terminal that takes its wire's value */
  LW_OBJECT_FLAG_CONCATENATE = 0x10000,        /* on Build Array: inputs are joined; on a loop condition: stop if true;
                                             on a Bundle or Unbundle By Name node (class 0x63), set on Unbundle By
                                             Name, as the directions of its terminals show: one sink where set, one
                                             source and the rest sinks where clear, in 10,598 of 10,618 where set and 5,425 of 5,516 where clear */
  LW_OBJECT_FLAG_BIT20 = 0x100000,        /* on a tunnel, together with LW_OBJECT_FLAG_BIT21: it is drawn with a
                                             center dot (LW_DRAW_FLAG_CENTER_DOT); alone, not established */
  LW_OBJECT_FLAG_BIT21 = 0x200000,        /* on a tunnel, together with LW_OBJECT_FLAG_BIT20: it is drawn with a
                                             center dot; alone, not established */
  LW_OBJECT_FLAG_CONVERT_LEGACY = 0x400000,
  LW_OBJECT_FLAG_GLYPH_HIDDEN = 0x800000,      /* a terminal drawn without its glyph */
  LW_OBJECT_FLAG_TUNNEL_HOLLOW = 0x1000000,    /* on a tunnel: it is drawn hollow (LW_DRAW_FLAG_HOLLOW) */
  LW_OBJECT_FLAG_CASE_INSENSITIVE = 0x1000000, /* the same bit on a case structure: read as the manual's Case Insensitive
                                             Match of string selector values; observed set also on case structures
                                             whose selector values are all numbers, and on some with none */
  LW_OBJECT_FLAG_READ_LINES = 0x4000000
} lw_object_flags;

/* One object of a diagram or panel: a node, a wire, a terminal, a control, a label. Rows are in
 * the order the heaps hold them, so an object's descendants are the rows after it up to `end`,
 * and its children are found by starting at the row after it and stepping to each one's `end`;
 * the rows of one heap ascend by `record`, so the object a record opens is found by bisection.
 * Key: oid, which is unique across both heaps of a file. */
typedef struct lw_object {
  uint32_t oid;           /* the object id */
  lw_record_row record;   /* the record that opens it */
  lw_object_row parent;   /* its parent, or LW_NONE at the root */
  uint32_t end;           /* one past its last descendant */
  lw_class_code_key class_code; /* its class code, which with `heap` is the key of its row of LW_T_CLASS */
  lw_heap_kind heap;
  lw_class_role role;     /* that of its class, after the rules that promote an unknown class */
  lw_object_flags flags;  /* its objFlags attribute, 0 when it has none; lw_object_flags names the bits whose
                             meaning is known */
  int32_t bounds[4];      /* left, top, right, bottom: in the coordinates of its diagram or panel: the bounds the
                             file records for it added to those of its bounded ancestors, a label's to its owner's
                             and a flat sequence's frame holder's to the sequence's. On a panel, the outermost
                             panes, whose parent is the panel root frame (class 0x4c), the child of the panel's
                             root (lw_summary.panel) that holds them, lie at 0, 0, the position they record not
                             applied, so that panel coordinates are those of the window's content; an object of a
                             pane's member list (list 0x14e) lies at the pane's top left, plus the bounds it
                             records, plus the pane's origin (attribute 0xd0: top, then left; 0, 0 when absent),
                             plus, in the pane of a cluster, the tops and lefts the pane and its ancestors record,
                             summed up to the first that records none. A free label (class 0xa) of a member list
                             keeps that place, and the chrome (class 0x9) and free labels of the member list of an
                             outermost pane have that pane's recorded top left added too. Most members so placed
                             lie inside their pane; the placement of the others is not yet decoded. On a diagram,
                             the bounded objects of a pane's member list (list 0x14e) but its decorations (class
                             0x9) are moved together, with what they hold, so that the least of their tops and the
                             least of their lefts are the pane's; decorations are not moved. Members of panes of 32
                             by 32 or 16 by 10, observed to be panes of clusters shown as icons, often lie outside
                             them, and the flag that says so is not yet decoded. Nothing under a member that lies
                             outside its diagram pane has an lw_draw row. In files saved before LabVIEW 8.6, a
                             diagram structure's children share its space: its bounds are not added to theirs. An
                             attachment arrow (diagram class 0x177) records bounds relative to the top left of the
                             label whose attachment reference (0x28a) names it, which these do not apply; it has no
                             lw_draw row of its own, the label's LW_DRAW_PART_ARROW row draws it. Document bounds
                             (opcode 0x5f) are not applied */
  uint16_t has_bounds;    /* 1 when the file records bounds for it; they may be empty, as a wire's are */
  lw_type_code_key carries; /* key of LW_T_TYPE_CODE: the kind of data it holds or shows, when carries_basis is
                             not LW_CARRIES_BASIS_UNKNOWN; else 0 */
  lw_carries_basis carries_basis; /* how `carries` is known */
  uint32_t depth;         /* how many objects enclose it */
  lw_span label;          /* text as the file holds it, in the code page of the machine that saved it: the text
                             of its own text record (opcode 0x22), as a label object holds, else, for a label
                             that instead names a TRec section by its number attribute 0x12d (LabVIEW 8.5 and
                             earlier), that section's one run, else, for a node, its label child's; empty when
                             none, and when the TRec section holds no run or more than one. A control's label
                             is lw_control.label_row. A label the file packs in a number (attribute 0x22, up to
                             four characters, the first in the highest byte) is held as the span of those
                             characters, which the library writes to the pool past its stored bytes */
  lw_type_row type;       /* its type: its own, else that of the object it stands for; LW_NONE when none */
  uint32_t colors[4];     /* background, foreground, content, chrome: 0x00RRGGBB; LW_NONE when absent or
                             transparent. Foreground is the fgColor attribute (0x6f), not the color of a label's
                             text, which is lw_text_run.color */
} lw_object;

/* One reference from one object to another. */
typedef struct lw_reference {
  lw_object_row owner;    /* the object that refers */
  lw_record_row record;   /* the record that refers */
  uint32_t target_oid;    /* the oid it names */
  lw_object_row target;   /* the object with that oid, or LW_NONE when no object has it */
  uint32_t record_id;          /* the record's id: see LW_T_ATTRIBUTE */
} lw_reference;

/* Where one stored row lies in the file lw_emit writes in the LW_EMIT_FORM_INFLATED form, and where
 * single fields of it lie. Rows are in file order, a row before its fields. Every stored row of
 * the document has at least one extent of its own (field LW_NO_FIELD), which covers all that is
 * written for it, the length words and padding of its parts included; a row that writes nothing, as a
 * code region or a number block of no bytes, has an extent of length 0.
 *
 * A field extent covers the field's own bytes and nothing else: a text without the length before
 * it, the bytes of an LW_RECORD_SHAPE_BYTES record (its `value` field) without the record's head, which
 * lw_coverage counts undecoded when the record's id has no row of LW_T_ATTRIBUTE or one of value
 * kind LW_VALUE_KIND_UNKNOWN or LW_VALUE_KIND_NUMBER, or for a defaultData record (0x25a) as lw_coverage.undecoded
 * says. A field that has no bytes of its own, or none at all, has no extent. Two fields with bytes have none
 * either: lw_font.name, whose bytes follow the font entries of their table, outside the font's row
 * extent, and the value of an LW_RECORD_SHAPE_NUMBER record, which is the last `extent` bytes of the
 * record's row extent, big-endian. A field extent lies inside its
 * row's extent, but for the fields of LW_T_SECTION, which lie in the info area: its tag in the
 * entry of its block, which the block's sections share, its id in its descriptor and its name in
 * the name table. Only the tables whose
 * lw_table_info.placed_fields is 1 have field extents, and not for every field; in a table whose
 * placed_fields is 0, a row's extent is where its fields lie, together. Extents of the same range
 * are in the order of how deep their table lies under the stored tables that hold its rows, through
 * runs or through row fields other than a section's, the shallowest first, so that a row comes before
 * the rows it holds; then of their tables, then of their rows.
 *
 * The container's own framing has no extent of its own: the extent of an LW_T_SECTION row covers
 * its length word and its body; the padding after a section, the info area, block list,
 * descriptors and name table lie in the extent of the LW_T_FILE row alone, but where a row of
 * LW_T_DEVIATION (one of rule LW_RULE_SECTION_GAP among them) stands for some of them, which has its own extent.
 * The rows of a document nested in a section (LW_T_FILE) are not here: the inner document's
 * own LW_T_EXTENT places them in its own emission, which is the section's body inflated.
 *
 * A consumer that holds the bytes given to lw_parse maps each section to its stored bytes so: the
 * image starts at lw_file.image_at; the first section starts at offset 32 of the image, plus the
 * length of the bytes of the deviation of rule LW_RULE_DATA_LEAD when there is one; the sections follow in
 * data_order, each a big-endian u32 length and that many stored bytes, then as many bytes as the
 * section's deviation of rule LW_RULE_SECTION_GAP holds when it has one, else zeros up to the next offset of the
 * image that is a multiple of 4; the info area starts where the last section's padding ends. When
 * lw_section.compressed is 0 the stored bytes are the body. When it is 1 they are a big-endian u32,
 * the length of the body inflated, then a zlib stream (RFC 1950) that inflates to the body; that
 * word, the stream and the padding after them are not in the LW_EMIT_FORM_INFLATED form. Byte k of a
 * section's body is byte `at` + 4 + k of the emission, `at` that of the section's row extent; a byte
 * of a compressed section has no stored position of its own. Which of the
 * two a section is, lw_section.compressed says: the stored bytes are not to be sniffed. A document
 * lw_open gives was parsed from its section's inflated body. */
typedef struct lw_extent {
  lw_table table;         /* the table of the stored row */
  uint16_t field_index;         /* index into lw_describe(table)->fields, or LW_NO_FIELD for the row as a whole */
  uint32_t row;           /* the stored row */
  uint32_t at;            /* where it starts in the inflated emission */
  uint32_t len;           /* how many bytes it takes */
} lw_extent;

typedef enum lw_node_kind : uint32_t {
  LW_NODE_KIND_OTHER,            /* what it is, is said by its object's class, the row of LW_T_CLASS */
  LW_NODE_KIND_PRIMITIVE,      /* a built-in function. what: key of LW_T_PRIMITIVE. variant: the word that selects which
                             of its forms is drawn, 0 when it has one form */
  LW_NODE_KIND_SUB_VI,         /* a call of another file. what: row of LW_T_LINK naming it, or LW_NONE. The link is
                             one of the LIbd section whose offsets words (parts of slot LW_LINK_SLOT_OFFSETS,
                             LW_LINK_SLOT_LEGACY_OFFSETS or LW_LINK_SLOT_HEAP_API_OFFSETS) list the oid of the
                             call, else of the first of its descendants that a link of a kind it calls lists:
                             of those, the one of kind PUPV for a polymorphic VI call, SVVI for a strictly typed
                             static VI reference and DyOM for a class method call, else of kind IUVI. A strictly
                             typed static VI reference labeled with the file's own name, bare or qualified by its
                             owning libraries, names no link */
  LW_NODE_KIND_STRUCTURE,      /* what: row of LW_T_STRUCTURE */
  LW_NODE_KIND_CONSTANT,       /* what: row of LW_T_CONSTANT */
  LW_NODE_KIND_FOREIGN_CALL,   /* a call into a shared library: see `text` and `path` */
  LW_NODE_KIND_PANEL_TERMINAL, /* stands for a control of the panel. what: row of LW_T_CONTROL, or LW_NONE. Its
                             object holds no label text: its caption is that control's label */
  LW_NODE_KIND_BORDER,         /* sits on the border of an in-place element structure and stands for one of its
                             terminals. what: that row of LW_T_TERMINAL, or LW_NONE when it stands for none;
                             only an array element or cluster member border node is given one. border:
                             which data it works on */
  LW_NODE_KIND_XNODE,          /* an XNode, drawn as an image the file holds for it. what: row of LW_T_IMAGE of
                             that image, or LW_NONE */
  LW_NODE_KIND_VARIABLE        /* a local or global variable (class 0x32): one terminal that reads or writes the
                             value of a control. what: row of LW_T_LINK, of kind IUVI, of the global VI whose
                             control it is, chosen as for LW_NODE_KIND_SUB_VI; LW_NONE for one with no link, which is
                             labeled with a VI's name, mostly the file's own. Which control it names is not yet
                             decoded */
} lw_node_kind;

/* Which data an in-place element border node works on. */
typedef enum lw_border_kind : uint32_t {
  LW_BORDER_KIND_OTHER, LW_BORDER_KIND_ARRAY_ELEMENT, LW_BORDER_KIND_CLUSTER_MEMBER
} lw_border_kind;

typedef enum lw_path_base : uint32_t {
  LW_PATH_BASE_ABSOLUTE, LW_PATH_BASE_RELATIVE, LW_PATH_BASE_NOT_A_PATH, LW_PATH_BASE_UNC,
  LW_PATH_BASE_OTHER,            /* a form the library does not read: see the link part's bytes */
  LW_PATH_BASE_NONE              /* no path: the row has none, or its part is a PTH0 of no bytes */
} lw_path_base;

/* One thing on a diagram that data flows through. */
typedef struct lw_node {
  lw_object_row object;     /* the object */
  lw_node_kind kind;
  uint32_t what;            /* by kind: a primResID, or a row of LW_T_LINK, LW_T_STRUCTURE, LW_T_CONSTANT,
                               LW_T_CONTROL, LW_T_TERMINAL or LW_T_IMAGE; LW_NONE when none */
  uint32_t variant;         /* LW_NODE_KIND_PRIMITIVE: the word that selects which of its forms is drawn, 0 when it has
                               one form; 0 for other kinds */
  lw_border_kind border;    /* LW_NODE_KIND_BORDER: which data it works on; LW_BORDER_KIND_OTHER for other kinds */
  lw_frame_row frame;       /* the frame that most closely encloses it; for a node with `inside`, it may
                               be a frame of that node's inner diagram */
  lw_node_row inside;       /* the node whose own inner diagram it is part of; LW_NONE for a node of the
                               diagram proper. Being inside one does not hide a node */
  lw_terminal_row terminals_first; /* its terminals, in the order it holds them */
  uint32_t terminals_count;
  lw_span text;             /* foreign call: the symbol called */
  lw_span path;             /* foreign call: the library, as a path body */
  lw_path_base path_base;   /* how `path` is rooted */
  lw_derived_text_row path_components_first; /* the components of `path`, outermost first */
  uint32_t path_components_count;
  lw_object_row diagram;    /* the root of the heap it is in */
} lw_node;

typedef enum lw_direction : uint8_t { LW_DIRECTION_UNKNOWN, LW_DIRECTION_SOURCE, LW_DIRECTION_SINK } lw_direction;

typedef enum lw_terminal_role : uint8_t {
  LW_TERMINAL_ROLE_PLAIN,
  LW_TERMINAL_ROLE_TUNNEL,
  LW_TERMINAL_ROLE_SHIFT_LEFT,       /* the side of a shift register that gives the previous iteration's value */
  LW_TERMINAL_ROLE_SHIFT_RIGHT,      /* the side that takes this iteration's */
  LW_TERMINAL_ROLE_ITERATION,
  LW_TERMINAL_ROLE_COUNT,
  LW_TERMINAL_ROLE_LOOP_CONDITION,   /* stops or continues a loop */
  LW_TERMINAL_ROLE_TUNNEL_CONDITION, /* decides whether a conditional tunnel takes this iteration's value */
  LW_TERMINAL_ROLE_SELECTOR,
  LW_TERMINAL_ROLE_SEQUENCE_TUNNEL,  /* on the border of a stacked sequence */
  LW_TERMINAL_ROLE_FRAME_TUNNEL,     /* on the border between frames of a flat sequence */
  LW_TERMINAL_ROLE_IN_PLACE_ARRAY,   /* border nodes of an in-place element structure */
  LW_TERMINAL_ROLE_IN_PLACE_INDEX,
  LW_TERMINAL_ROLE_IN_PLACE_ELEMENT
} lw_terminal_role;

/* Bits of lw_terminal.flags. */
typedef enum lw_terminal_flags : uint8_t {
  LW_TERMINAL_FLAG_AUTO_INDEX = 1,   /* a tunnel that indexes an array per iteration */
  LW_TERMINAL_FLAG_HAS_ATTACH = 2,
  LW_TERMINAL_FLAG_HAS_RECT = 4,
  LW_TERMINAL_FLAG_INVERTED = 8      /* a condition that acts when false */
} lw_terminal_flags;

/* One place a wire can attach. */
typedef struct lw_terminal {
  lw_object_row object;     /* the terminal's object: the one wire ends name */
  lw_node_row node;         /* the node that owns it */
  uint32_t index;           /* its place among the node's terminals, counted from 0; of a sub-VI call, the slot of the callee's
                               connector pane it stands for. Where the callee's slot is unused, the terminal
                               mostly has an empty name and the void type */
  lw_wire_row wire;         /* the wire attached to it, or LW_NONE */
  lw_object_row stands_for; /* the object its dcoRef names, or LW_NONE */
  lw_type_row type;         /* its object's type, else that of the part that draws it (its first child); LW_NONE
                               when neither records one. Of a call's terminal of a class, the class on the
                               caller's wire, which may differ from the class the callee's pane slot declares */
  lw_direction direction;   /* whether it produces or consumes the wire's value: a sink when it stands for an
                               indicator or its objFlags hold LW_OBJECT_FLAG_SINK; else a source when it stands for
                               a control or has bit LW_OBJECT_FLAG_INDICATOR of part_flags; else a sink when its
                               objFlags hold LW_OBJECT_FLAG_INPUT; else a source when it is a constant's; else a sink
                               when part_flags is not 0; else a source when it is the one end of its wire that
                               is not a sink; else LW_DIRECTION_UNKNOWN. The reading of part_flags is what the
                               corpus shows, not what the file states */
  lw_terminal_role role;
  lw_terminal_flags flags;
  uint8_t reserved;         /* zero */
  lw_terminal_row pair;     /* the terminal it works with: the other side of a shift register or in-place
                               pair, the tunnel a condition decides; LW_NONE when none */
  lw_frame_row frame;       /* the frame it faces: for a terminal on a structure's border, the frame its
                               inner side is in; otherwise its node's frame */
  lw_object_row border;     /* the tunnel, shift register or other border object of a
                               structure that this terminal is one side of; LW_NONE when it is not on a border */
  lw_object_flags part_flags; /* the objFlags of the part that draws it, 0 when it has none */
  uint32_t glyph;           /* the code of the picture drawn for it (its termBMPs attribute, else that of the
                               part that draws it, else that of its `border` object); LW_NONE when none */
  lw_span name;             /* text: the name of the cluster member or parameter it carries; empty when none */
  int32_t attach[2];        /* x, y: in diagram coordinates, when LW_TERMINAL_FLAG_HAS_ATTACH: the center of `rect` (a
                               shift register's moved 4 toward the inside of its loop), else, for a terminal of a
                               built-in function with no rect, the point LW_T_PRIMITIVE_TERMINAL gives on its icon.
                               It need not be where a wire is drawn to: that is the drawn end of the wire's
                               lw_wire_end */
  int32_t rect[4];          /* left, top, right, bottom: the terminal itself, when LW_TERMINAL_FLAG_HAS_RECT */
} lw_terminal;

/* Bits of lw_wire.net_flags. */
typedef enum lw_net_flags : uint32_t {
  LW_NET_FLAG_ERROR = 1          /* some end of the net is an error cluster */
} lw_net_flags;

/* Bits of lw_wire.flags. */
typedef enum lw_wire_flags : uint8_t {
  LW_WIRE_FLAG_HAS_TYPE_CODE = 1,
  LW_WIRE_FLAG_HAS_DIMENSIONS = 2,
  LW_WIRE_FLAG_ENDS_DISAGREE = 4 /* its ends have types that name different classes or different shapes, so
                               `type` is one reading among several */
} lw_wire_flags;

/* How the route in the file was placed. A placed route that lies wholly under drawn nodes keeps its
 * fidelity, and its segments are then only the stub legs that show beside those nodes, or none. */
typedef enum lw_route_fidelity : uint8_t {
  LW_ROUTE_FIDELITY_NONE,            /* no segments: only the ends are known, whether the file holds no route or one the
                               library did not place. The geometry of the terminals of files saved by LabVIEW
                               8.0 to 8.5 is not yet decoded */
  LW_ROUTE_FIDELITY_WALKED,          /* placed from one end; the far end was not checked */
  LW_ROUTE_FIDELITY_CLOSED,          /* placed, and it arrives at the far end */
  LW_ROUTE_FIDELITY_STUB             /* the file gives no usable route; the segments are short legs drawn at the ends */
} lw_route_fidelity;

/* One wire net. */
typedef struct lw_wire {
  lw_object_row object;     /* the signal */
  lw_type_code_key type_code; /* key of LW_T_TYPE_CODE: what flows, as the wire itself records it; for a scalar code,
                               with `dimensions`, the whole type, all there is when type and net_type are LW_NONE */
  uint8_t dimensions;       /* array dimensions around that type */
  lw_route_fidelity route_fidelity;
  lw_wire_flags flags;      /* which of type_code and dimensions the wire records */
  uint8_t type_depth;            /* the depth the wire records beside its type code, from which `dimensions` follows */
  uint8_t reserved_1;       /* zero */
  uint16_t reserved_2;      /* zero */
  lw_type_row type;         /* what flows, taken from its ends, the source first, each end's object typed as
                               lw_terminal.type is; LW_NONE when no end has a type that fits the wire */
  lw_frame_row frame;       /* the frame that most closely encloses it */
  lw_node_row inside;       /* the node whose own inner diagram it is part of, or LW_NONE */
  uint32_t net;             /* a number shared by the wires that carry one value: wires joined through tunnels
                               and wires that meet at a point or on a terminal, but not through a terminal with
                               LW_TERMINAL_FLAG_AUTO_INDEX, nor at a point on one */
  lw_type_row net_type;     /* what flows through the net, taken from any wire of it that says,
                               else from the end that drives one of its wires, else from any end; LW_NONE when
                               nothing says */
  lw_type_code_key net_carries; /* key of LW_T_TYPE_CODE: the kind of data in the net when no type row says, as
                               lw_object.carries of the terminal that drives it; 0 when unknown, which is also the
                               key of the void type code */
  uint8_t reserved_3;       /* zero */
  uint16_t reserved_4;      /* zero */
  lw_net_flags net_flags;
  lw_wire_end_row source;   /* the wire end that drives it: its one end that is not a sink, else its one end
                               that is a source; LW_NONE when it has neither */
  lw_wire_end_row ends_first; /* its ends, in record order */
  uint32_t ends_count;
  lw_wire_segment_row segments_first; /* its straight runs */
  uint32_t segments_count;
} lw_wire;

/* How the drawn end of a wire at one of its ends was placed. A viewer that draws its own
 * picture inside `anchor` uses this to carry the end on to that picture's edge. */
typedef enum lw_end_placement : uint32_t {
  LW_END_PLACEMENT_NONE,              /* the wire has no segment at this end */
  LW_END_PLACEMENT_ROUTE,             /* where the route in the file puts it */
  LW_END_PLACEMENT_FACE,              /* on a face of `anchor`, or of a part inside it, that the wire meets: put there,
                               not where the route in the file ends */
  LW_END_PLACEMENT_CENTER,            /* at the middle of `anchor`: the head of a wire that leaves an icon */
  LW_END_PLACEMENT_CLOSING,           /* one step past the route's own end, in the direction that closes it onto `anchor` */
  LW_END_PLACEMENT_STUB_STRAIGHT,     /* the end of a straight stub */
  LW_END_PLACEMENT_STUB_BENT          /* the end of a stub with a bend */
} lw_end_placement;

/* Bits of lw_wire_end.flags. */
typedef enum lw_wire_end_flags : uint32_t {
  LW_WIRE_END_FLAG_HAS_ANCHOR = 1,
  LW_WIRE_END_FLAG_HAS_MEETS = 2,
  LW_WIRE_END_FLAG_BEHIND = 4    /* the face of `anchor` the wire heads for lies behind its last turn: a viewer whose
                               picture of the thing is smaller than `anchor` drops the last run if its picture's
                               face is behind too */
} lw_wire_end_flags;

/* One end of a wire. */
typedef struct lw_wire_end {
  lw_wire_row wire;         /* the wire it is an end of */
  lw_terminal_row terminal; /* the terminal it names, or LW_NONE when it names none */
  lw_object_row object;     /* the object the end names, or LW_NONE when no object has that oid */
  uint32_t object_oid;             /* the oid it names */
  lw_type_row type;         /* what this end says flows, read as lw_wire.type is; LW_NONE when
                               it says nothing that fits the wire */
  lw_wire_end_flags flags;      /* which of anchor and meets are known, and whether the face the wire heads for lies
                               behind its last turn */
  int32_t anchor[4];        /* left, top, right, bottom: the thing the end is on: the node's icon, the structure's
                               border piece, the constant */
  int32_t meets[4];         /* left, top, right, bottom: the small box on it where the wire arrives */
  lw_wire_segment_row segment; /* the wire segment whose point is this end's drawn end, or LW_NONE */
  uint32_t segment_point;   /* 0 when that point is the segment's `from`, 1 when it is its `to` */
  lw_end_placement placement;  /* how the wire's drawn end at this end was placed */
  int32_t heading[2];       /* x, y: steps of -1, 0 or 1, the direction the wire travels as it arrives here */
} lw_wire_end;

/* How a wire forks at a point; LW_JUNCTION_NONE where it only turns or ends. */
typedef enum lw_junction : uint16_t {
  LW_JUNCTION_NONE, LW_JUNCTION_CROSS, LW_JUNCTION_DOWN_RIGHT, LW_JUNCTION_UP_RIGHT, LW_JUNCTION_UP_DOWN,
  LW_JUNCTION_ORIGIN        /* several runs leave the wire's first point */
} lw_junction;

/* One straight run of a wire, in diagram coordinates, as a viewer draws it: the route the file
 * holds, moved and trimmed to meet what its ends are on. A route that is a single point is one
 * segment whose ends are equal. */
typedef struct lw_wire_segment {
  int32_t from[2];          /* x, y: in diagram coordinates */
  int32_t to[2];            /* x, y: in diagram coordinates */
  lw_junction from_junction; /* at `from` */
  lw_junction to_junction;  /* at `to` */
} lw_wire_segment;

typedef enum lw_structure_kind : uint32_t {
  LW_STRUCTURE_KIND_OTHER, LW_STRUCTURE_KIND_FOR, LW_STRUCTURE_KIND_WHILE, LW_STRUCTURE_KIND_CASE,
  LW_STRUCTURE_KIND_STACKED_SEQUENCE, LW_STRUCTURE_KIND_FLAT_SEQUENCE, LW_STRUCTURE_KIND_DISABLE,
  LW_STRUCTURE_KIND_EVENT, LW_STRUCTURE_KIND_TIMED_LOOP, LW_STRUCTURE_KIND_IN_PLACE, LW_STRUCTURE_KIND_MATH_SCRIPT
} lw_structure_kind;

/* One structure of a diagram: a loop, a case structure, a sequence and the like. */
typedef struct lw_structure {
  lw_object_row object;     /* the object */
  lw_structure_kind kind;
  lw_frame_row frames_first; /* its frames, in order */
  uint32_t frames_count;
  lw_frame_row shown;       /* the frame the diagram shows, or LW_NONE; a flat sequence shows all its frames,
                               whatever this names. Whether an object is drawn, its lw_draw rows alone say */
  lw_frame_row default_frame; /* the frame taken when no case matches, or LW_NONE */
  lw_span label;            /* text: what its selector label shows; empty when it has none. The case frames of
                               files saved by LabVIEW 8 and 9 hold no selector values in the form the library
                               reads; for them this label, the shown frame's selector, is all that is decoded */
} lw_structure;

/* Bits of lw_frame.flags. */
typedef enum lw_frame_flags : uint32_t {
  LW_FRAME_FLAG_DISABLED = 1     /* the frame of a disable structure whose code does not run */
} lw_frame_flags;

/* One frame of a structure. A frame's object has no bounds. A frame of a flat sequence lies at the
 * bounds of its object's parent, the sequence frame that holds it. */
typedef struct lw_frame {
  lw_object_row object;       /* the object */
  lw_structure_row structure; /* the structure it is a frame of; LW_NONE for the top frame of a diagram, which
                                 every diagram has */
  uint32_t index;           /* its place among the structure's frames, counted from 0 */
  lw_case_range_row ranges_first; /* the selector values that choose it */
  uint32_t ranges_count;
  lw_frame_flags flags;
} lw_frame;

typedef enum lw_case_text_form : uint16_t {
  LW_CASE_TEXT_FORM_NUMBER,           /* the selector is a number: low and high */
  LW_CASE_TEXT_FORM_TEXT,             /* the selector is a string: `text` */
  LW_CASE_TEXT_FORM_PACKED_TEXT       /* the selector is a string of up to four characters packed in `low`; `text` holds
                               them, as lw_object.label */
} lw_case_text_form;

typedef enum lw_bound : uint8_t { LW_BOUND_SINGLE, LW_BOUND_INCLUSIVE, LW_BOUND_OPEN } lw_bound;

/* One selector value, or range of values, that chooses a frame. */
typedef struct lw_case_range {
  int32_t low;              /* low end */
  int32_t high;             /* high end */
  lw_bound low_bound;
  lw_bound high_bound;
  lw_case_text_form text_form;
  lw_span text;             /* the string, or the low end of a range of strings */
  lw_span high_text;        /* the high end of a range of strings; empty for a single string */
  uint32_t order;           /* its place in the structure's list of ranges as the file holds it, counted from 0 */
} lw_case_range;

typedef enum lw_constant_kind : uint8_t {
  LW_CONSTANT_KIND_UNDECODED,    /* only `raw`: the value, which the library does not read by its type; empty where the
                               file holds it as a number, and where the library finds no value for it, which no
                               diagram constant of the corpus is */
  LW_CONSTANT_KIND_INTEGER,      /* integer */
  LW_CONSTANT_KIND_FLOAT,        /* number */
  LW_CONSTANT_KIND_BOOLEAN,      /* integer: 0 or 1 */
  LW_CONSTANT_KIND_TEXT,         /* text */
  LW_CONSTANT_KIND_PATH,         /* text: a path body. path_components: its components. path_base */
  LW_CONSTANT_KIND_ARRAY,        /* integer: its element count. dimensions: its dimensions. elements: one row of LW_T_CONSTANT
                               per element, except none for more than LW_CONSTANT_ELEMENT_ROWS_MAX elements of a
                               fixed-size type (a number or a boolean), and none for an array within a control's
                               default value (lw_control.default_value); raw then holds them after the dimensions,
                               read by the element type */
  LW_CONSTANT_KIND_CLUSTER,      /* elements: one row of LW_T_CONSTANT per member, in member order */
  LW_CONSTANT_KIND_REFNUM,       /* integer: the refnum the file holds */
  LW_CONSTANT_KIND_TIMESTAMP,    /* integer: whole seconds since 1904-01-01 00:00 UTC. fraction: the part of a second */
  LW_CONSTANT_KIND_TYPE_DEFAULT, /* the default value of its type. A constant of a file saved before LabVIEW 10.0 with no
                               constValue attribute (0x26c) whose tdOffset attribute (0x127) names a type-map entry
                               with LW_TYPE_MAP_FLAG_BIT11 and no data slot; raw is empty */
  LW_CONSTANT_KIND_COMPLEX       /* elements: two rows of LW_T_CONSTANT of kind LW_CONSTANT_KIND_FLOAT and type LW_NONE, the
                               real part, then the imaginary part */
} lw_constant_kind;

/* The most elements of a fixed-size type an array constant is given rows of LW_T_CONSTANT for. */
#define LW_CONSTANT_ELEMENT_ROWS_MAX 4096

/* One constant. The constants of the diagrams, read by their types, come first, then the default
 * values of the controls (lw_control.default_value), then the elements and members of both. */
typedef struct lw_constant {
  lw_object_row object;     /* the constant node's object, which has no bounds, while exactly one of its children
                               has; for the k-th member of a cluster with an object, the object that the k-th
                               reference of the member list (0x55) of its first cluster display (class 0x53)
                               names; for the default value of a control, the control's data container (its
                               lw_control.object); LW_NONE for an element of an array and for a member of a
                               cluster that has no object */
  lw_type_row type;         /* its type, or LW_NONE when it has none */
  lw_constant_kind kind;
  uint8_t reserved_1;         /* zero */
  uint16_t reserved_2;       /* zero */
  uint32_t first_shown;     /* for an array: the index of the element its display starts at, counted from 0, the arrayElementValue
                               attribute in the array index group of its array object; 0 when none */
  int64_t integer;          /* an integer or boolean value */
  double number;            /* a floating-point value; for an extended-precision value (type code 0x0b), the
                               nearest double, raw being exact */
  lw_span text;             /* text: a text, or a path body */
  lw_span raw;              /* the flattened value as the file holds it; empty when the file holds it as a number.
                               The file holds one byte 0x00 more after a value whose every byte is zero, for a
                               reason not known; raw leaves that byte out of a value read by its type.
                               A constant with no constValue attribute (0x26c), as files of LabVIEW 8.0 to 9.0
                               hold them, holds the value of the default data its tdOffset attribute (0x127) names, a
                               place among the entries of the file's one type map, counted from 0; empty when that entry
                               has no data slot, and the kind is then LW_CONSTANT_KIND_TYPE_DEFAULT where the entry has
                               LW_TYPE_MAP_FLAG_BIT11 */
  lw_span label;            /* text: the label shown beside it; empty when none */
  lw_span format;           /* text: how it is shown, the characters its formatStyle attribute (0x74) packs in a
                               number, as lw_object.label; empty when none. A format string, when it has one,
                               is a row of LW_T_OBJECT_TEXT. */
  lw_constant_row elements_first; /* the elements of an array, the members of a cluster or the parts of a complex
                                     number, in the order the file holds them */
  uint32_t elements_count;
  lw_derived_word_row dimensions_first; /* the size of each dimension of an array */
  uint32_t dimensions_count;
  lw_derived_text_row path_components_first; /* for a path: its components, outermost first */
  uint32_t path_components_count;
  lw_path_base path_base;   /* for a path: how it is rooted */
  uint32_t reserved_3;       /* zero */
  uint64_t fraction;        /* for a timestamp: the part of a second, in units of 2^-64 s */
} lw_constant;

/* Bits of lw_control.flags. */
typedef enum lw_control_flags : uint8_t { LW_CONTROL_FLAG_HAS_MINIMUM = 1, LW_CONTROL_FLAG_HAS_MAXIMUM = 2 } lw_control_flags;

/* One control or indicator of a panel: one row per data container. The members of a cluster and the
 * elements of an array have none; read their lw_object.type and carries, the lw_label rows they own
 * and their rows of LW_T_OBJECT_TEXT. A control file (LVCC) is observed to have at most one. Its
 * connector (lw_summary.connector) is observed to be a typedef whose base is the control's type
 * where its save record has LW_VI_STATUS_FLAG_TYPEDEF, and the control's own type row where it has neither
 * LW_VI_STATUS_FLAG_TYPEDEF nor LW_VI_STATUS_FLAG_STRICT_TYPEDEF. */
typedef struct lw_control {
  lw_object_row object;     /* its data container */
  lw_object_row display;    /* the object that draws it, or LW_NONE. Its description and tip strip
                               (LW_OBJECT_TEXT_KIND_HELP, LW_OBJECT_TEXT_KIND_TIP) are rows of this object, never of `object` */
  lw_type_row type;         /* its type, or LW_NONE */
  uint32_t pane_index;      /* its slot on the connector pane: the index, counted from 0, of its member among the members of the view
                               of lw_summary.connector, the one its conNum attribute (0x044) numbers; 0 when it has no
                               conNum and is the panel's one such control; LW_NONE when its conNum is 255, numbers no
                               member or is shared with another control, when it has no typeDesc attribute (0x13a),
                               and when the connector is no function */
  bool indicator;           /* 1 for an indicator, 0 for a control */
  lw_control_flags flags;           /* which of minimum and maximum it has */
  uint16_t reserved;        /* zero */
  lw_derived_text_row items_first; /* the items of an enum or ring; of a boolean, the texts of its button (1, 2 or 4
                               of them). The values of a ring's items are its list 0x1ea (ring_values), one record
                               per item in item order: a number, or for a ring of type DBL (code 0x0a) eight bytes
                               holding the double; a ring without that list has its item indices as values, and an
                               enum never has one */
  uint32_t items_count;
  lw_node_row terminal_node; /* the node that stands for it on the diagram, or LW_NONE */
  double minimum;           /* the minimum, when range has LW_CONTROL_FLAG_HAS_MINIMUM */
  double maximum;           /* the maximum, when range has LW_CONTROL_FLAG_HAS_MAXIMUM */
  lw_label_row label_row;       /* the label of `display` whose partRole attribute is 16, else that
                               of a child of `object`; LW_NONE when none. Its text is that of its object:
                               lw_object.label */
  lw_constant_row default_value; /* its default value: a row of LW_T_CONSTANT whose object
                               is `object`, read by `type`, from its defaultData attribute (0x25a) on `object`, a
                               number or the flattened value; in a file saved before LabVIEW 10.0 without one, from
                               the data slot of the type-map entry its tdOffset attribute (0x127) names, a place
                               among the entries of the file's one type map, counted from 0. An array within it has no
                               element rows: its elements are in its raw. LW_NONE when the file stores none: its
                               value is then the default value of its type */
} lw_control;

/* Bits of lw_draw.flags. */
typedef enum lw_draw_flags : uint32_t {
  LW_DRAW_FLAG_DISABLED = 1,     /* inside a disabled frame */
  LW_DRAW_FLAG_ERROR_CASE = 2,   /* a case frame chosen by an error */
  LW_DRAW_FLAG_HOLLOW = 4,       /* a tunnel drawn hollow */
  LW_DRAW_FLAG_CENTER_DOT = 8,   /* a tunnel drawn with a center dot */
  LW_DRAW_FLAG_WIRE_TERMINAL = 16, /* a border terminal drawn as the square a visible wire attaches to */
  LW_DRAW_FLAG_GLYPH = 32,       /* a terminal drawn as a glyph on a structure's border */
  LW_DRAW_FLAG_SHELL_WRAP = 64,  /* one of the rectangles an array shell wraps its elements in; `rect` is that rectangle.
                               The object of an array's element is drawn once, on one cell: cell k lies k element
                               sizes on from it inside the shell; which cell it is, is not yet decoded */
  LW_DRAW_FLAG_LABEL = 128       /* a label of a panel, drawn by a row of LW_DRAW_PART_WHOLE; a diagram label's text is a
                               row of LW_DRAW_PART_TEXT */
} lw_draw_flags;

/* What one dependency is called: its first qualified name. One row per link, in link order, so row i
 * names link i. */
typedef struct lw_link_name {
  lw_text_row texts_first;  /* the name, outermost first; none when the link has no name. Of a link of kind DyOM,
                               the name of the class, whose last part is the last component of the link's path,
                               a name that ends in .lvclass; that component names the class where the link has
                               no name. The method's name is the LW_LINK_PART_KIND_TEXT part of slot
                               LW_LINK_SLOT_MEMBER_NAME, which equals the label of the node that calls it */
  uint32_t texts_count;
} lw_link_name;

/* Where a file of one dependency is. One row per path a link holds, in part order: the first, of slot
 * LW_LINK_SLOT_BASIC_PATH, is the target file; one of slot LW_LINK_SLOT_HEAP_PATH is the file of the
 * library that owns the target, empty when none is recorded. In a relative
 * path each leading empty component goes up one level from the file that holds the link, the first
 * to that file's folder, and the components after them go down from there; a path is observed to
 * continue past a .lvclass or .llb file to a member inside it. A relative path whose first
 * component is not empty names no folder: of a link of kind IUVI or VIVI, that component is the
 * summary name of a document nested in the linking one; of a link of kind NEXF, DSEF, DNDA or DNVA,
 * it is the path's one component, a bare library or assembly name, as kernel32.dll or mscorlib. A
 * relative path in a document nested in another is observed to resolve against the outer file's path
 * followed by the instance, as a folder, and some one level higher. */
typedef struct lw_link_path {
  lw_link_row link;         /* the link it is a path of */
  lw_link_part_row link_part;    /* the link part that holds the path */
  lw_path_base path_base;
  lw_derived_text_row components_first; /* its components, outermost first */
  uint32_t components_count;
  uint32_t in_vi_lib;       /* 1 when it lies under LabVIEW's own library folder */
} lw_link_path;

/* Bits of lw_type_view.flags. */
typedef enum lw_type_view_flags : uint32_t {
  LW_TYPE_VIEW_FLAG_ERROR_CLUSTER = 1u << 0 /* a cluster of a boolean, a 32-bit integer and a string: an error */
} lw_type_view_flags;

/* What one type comes to once the rows it points at are followed. One row per row of LW_T_TYPE. */
typedef struct lw_type_view {
  lw_type_row resolved;     /* this type with every type definition around it removed;
                               its own row when it is none */
  lw_type_row element;      /* for an array (after `resolved`): its element; else LW_NONE */
  lw_type_member_row members_first; /* for a cluster or a connector pane (after `resolved`): its members or
                                       parameters, in order */
  uint32_t members_count;
  lw_type_view_flags flags;
  lw_type_pool_row pool;    /* the type pool that holds the type, or LW_NONE: a type index i of that pool,
                               less than its types_count, is row types_first + i of LW_T_TYPE */
} lw_type_view;

/* Bits of a function parameter's flag word (lw_type_member.flags). */
typedef enum lw_parameter_flags : uint32_t {
  LW_PARAMETER_FLAG_OUTPUT = 0x100,      /* an output: the control on its slot is an indicator */
  LW_PARAMETER_FLAG_BIT9 = 0x200,        /* observed; what it stands for is not established */
  LW_PARAMETER_FLAG_BIT10 = 0x400,       /* observed only on outputs; the low byte of the word then names the slot of an
                                       input, mostly of the same type; what it stands for is not established */
  LW_PARAMETER_FLAG_RECOMMENDED = 0x800, /* recommended */
  LW_PARAMETER_FLAG_REQUIRED = 0x1000,   /* required; a parameter with neither this nor LW_PARAMETER_FLAG_RECOMMENDED is observed, and
                                       whether it reads as optional is not established */
  LW_PARAMETER_FLAG_BIT15 = 0x8000,      /* observed only on parameters of a class type; what it stands for is not
                                       established */
  LW_PARAMETER_FLAG_BIT16 = 0x10000,     /* observed; what it stands for is not established */
  LW_PARAMETER_FLAG_BIT17 = 0x20000      /* observed; what it stands for is not established */
} lw_parameter_flags;

/* One member of a cluster or one parameter of a function, in order. The members of the view of
 * lw_summary.connector, when that is a function, are the slots of the connector pane. */
typedef struct lw_type_member {
  lw_type_row type;         /* its type, or LW_NONE when the index the file holds names no type */
  lw_parameter_flags flags; /* for a parameter of a function, its flag word as the trailer holds it; 0 for a member
                               of a cluster and where the trailer is not read */
} lw_type_member;

/* The code page of a document's texts. A file stores its texts as bytes in the code page of the
 * machine that saved it and names that code page nowhere; these say which one the library takes it
 * to be and why. */
typedef enum lw_text_encoding : uint32_t {
  LW_TEXT_ENCODING_WINDOWS_1252, /* code page 1252 */
  LW_TEXT_ENCODING_SHIFT_JIS,    /* code page 932 */
  LW_TEXT_ENCODING_GBK,          /* code page 936 */
  LW_TEXT_ENCODING_BIG5,         /* code page 950 */
  LW_TEXT_ENCODING_EUC_KR,       /* code page 949 */
  LW_TEXT_ENCODING_UTF_8
} lw_text_encoding;

typedef enum lw_text_encoding_basis : uint32_t {
  LW_TEXT_ENCODING_BASIS_ASCII,    /* no text holds a byte of 0x80 or more; the encoding is Windows-1252 */
  LW_TEXT_ENCODING_BASIS_REGION,   /* lw_save_record.region names a locale */
  LW_TEXT_ENCODING_BASIS_PLATFORM, /* the platform of the font table is one whose texts are UTF-8 */
  LW_TEXT_ENCODING_BASIS_FONT,     /* a font of the font table has a name that belongs to one locale */
  LW_TEXT_ENCODING_BASIS_DETECTED  /* the bytes of its texts: a guess */
} lw_text_encoding_basis;

/* The file at a glance; one row. */
typedef struct lw_summary {
  lw_span name;             /* text: the file's name as it records it; empty for a library (LVAR) */
  lw_span title;            /* text: its window title; empty when it has none, and for a library */
  lw_version_row version_row;   /* the LabVIEW that saved it, or LW_NONE */
  lw_derived_text_row libraries_first; /* the libraries that own it, outermost first */
  uint32_t libraries_count;
  lw_object_row diagram;    /* the root of its main block diagram, or LW_NONE */
  lw_object_row panel;      /* the root of its main front panel, or LW_NONE */
  lw_text_encoding text_encoding; /* the code page its texts are taken to be in */
  lw_text_encoding_basis text_encoding_basis; /* why */
  lw_type_row connector;    /* the type its CONP section names: for a VI, a function whose parameters, the members of
                               its view, are the slots of the connector pane in order; in a control, a global or a
                               polymorphic VI it is not a function. LW_NONE when it has no CONP section that names a
                               type, and for a library (LVAR) */
} lw_summary;

/* One text of the document that holds a byte of 0x80 or more, read in the document's code page; a
 * text that is not valid in it is read as Windows-1252. One row per distinct span, ascending by
 * `source.at`, then `source.len`. Key: `source`. A text with no row is ASCII and is its own UTF-8. */
typedef struct lw_utf8_text {
  lw_span source;           /* the text as the file holds it */
  lw_span utf8;             /* text: the same in UTF-8 */
} lw_utf8_text;

/* How much of one section the library understands. One row per section, in section order. */
typedef struct lw_coverage {
  lw_section_row section;
  uint32_t inflated_len;           /* the length of its body, inflated; for a section that holds a file, the length
                               of that file's LW_EMIT_FORM_INFLATED emission */
  uint32_t undecoded;       /* how many of those the library stores without understanding: fields of type
                               LW_FIELD_TYPE_UNDECODED, and the bytes of LW_RECORD_SHAPE_BYTES records whose id has no row of
                               LW_T_ATTRIBUTE or a row of value kind LW_VALUE_KIND_UNKNOWN or LW_VALUE_KIND_NUMBER, and of each
                               defaultData record (attribute 0x25a) from which no control's default value of a kind
                               other than LW_CONSTANT_KIND_UNDECODED was read. A value is read only when the walk of its
                               type consumes all of its bytes, the one 0x00 after an all-zero value included; one
                               that reads only in part, as a cluster with a member the library cannot read, is
                               LW_CONSTANT_KIND_UNDECODED and all its bytes count. A data slot's value is framed by the
                               data-space walk by its entry's type and does not count. For a section that holds a
                               file, the sum of the inner document's rows, at most `inflated_len` */
  uint32_t stored_at;       /* where its stored bytes start in the bytes lw_parse was given (counting
                               lw_file.image_at; for a document lw_open gives, in its section's inflated
                               body), after the section's length word; 0 for a document an edit made */
  uint32_t stored_len;      /* how many stored bytes it has, as lw_extent says: its body, or for a compressed
                               section the inflated length word and the zlib stream; 0 for a document an
                               edit made */
} lw_coverage;

typedef enum lw_object_text_kind : uint32_t {
  LW_OBJECT_TEXT_KIND_HELP,             /* its description: the first 0x19 slot of the tip strip object (class 0xc1)
                                      under it, empty slots counted. That this slot is the description is
                                      inferred from the texts (long, with <B> tags) and the manual's account
                                      of a description; the file does not name it */
  LW_OBJECT_TEXT_KIND_TIP,              /* its tip strip: the second 0x19 slot of that tip strip object. That it is
                                      the tip strip is inferred from the texts (short, without tags) and the
                                      manual's account of a tip strip */
  LW_OBJECT_TEXT_KIND_FORMAT,           /* a format string for its value */
  LW_OBJECT_TEXT_KIND_PLOT_NAME,
  LW_OBJECT_TEXT_KIND_SYMBOL,           /* the function a foreign call names */
  LW_OBJECT_TEXT_KIND_METHOD,
  LW_OBJECT_TEXT_KIND_ITEM_LABEL,
  LW_OBJECT_TEXT_KIND_ITEM,      /* one item of an enum or ring, in order; one row per item */
  LW_OBJECT_TEXT_KIND_LISTED,    /* a 0x19 text inside a list of an object other than a tip strip: names of the
                               frames of some structures, rows of a listbox, entries of a graph legend; its
                               role is not yet decoded */
  LW_OBJECT_TEXT_KIND_PROPERTY_ITEM /* the name of a property item (class 0x110) of a diagram: its propItemName
                               attribute (0x231), as App.UserName */
} lw_object_text_kind;

/* One text an object carries besides its label. Rows of one object are contiguous and in the
 * order the file holds them. */
typedef struct lw_object_text {
  lw_object_row object;     /* the object the text belongs to, after the rules that hand a text to the
                               object it describes */
  lw_object_text_kind kind;
  lw_span text;             /* text: the text, of the kind `kind` names */
} lw_object_text;

/* Bits of lw_label.flags. */
typedef enum lw_label_flags : uint32_t {
  LW_LABEL_FLAG_HIDDEN = 1,
  LW_LABEL_FLAG_CENTERED = 2,
  LW_LABEL_FLAG_INSET = 4,
  LW_LABEL_FLAG_NO_BACKING = 8,
  LW_LABEL_FLAG_BOLD = 16
} lw_label_flags;

/* How one label is set. One row per label object. */
typedef struct lw_label {
  lw_object_row object;     /* the label */
  lw_object_row owner;      /* the object it labels: the label object's parent, never LW_NONE */
  lw_label_flags flags;
  lw_font_row font;         /* the font of its first run, or LW_NONE */
  lw_text_run_row runs_first; /* its font runs */
  uint32_t runs_count;
  uint32_t part_role;            /* its partRole attribute (0x0df), LW_NONE when it has none: 16 for its owner's label,
                               82 for its caption, which comes first where an owner has both; LW_NONE mostly on
                               free labels, those a diagram frame or a pane holds. Other values, 11 the commonest,
                               are not yet established */
} lw_label;

/* One font run of a label. */
typedef struct lw_text_run {
  uint32_t start;           /* the character the run begins at, counted from 0 */
  lw_font_row font;         /* its font, or LW_NONE when the run names a font the table lacks */
  uint32_t color;           /* its textColor attribute (0x29): 0x00RRGGBB; a value whose high byte is 0x01 is not
                               yet decoded; LW_NONE when absent */
} lw_text_run;

/* The part of an object a row of LW_T_DRAW paints. */
typedef enum lw_draw_part : uint32_t {
  LW_DRAW_PART_WHOLE,            /* everything of the object not drawn by another row of it */
  LW_DRAW_PART_BACKING,          /* the filled box behind a label's text */
  LW_DRAW_PART_TEXT,             /* a label's or caption's text. A diagram label with no text of its own under a
                               constant (an ancestor with a row of LW_T_CONSTANT) shows the nearest such
                               constant's value */
  LW_DRAW_PART_ARROW,            /* the arrow from a label to what it is attached to, the only row that draws the
                               attachment arrow object (diagram class 0x177) */
  LW_DRAW_PART_STRIP             /* the strip of a case selector, without its text */
} lw_draw_part;

/* What a viewer shows, in the order to paint it, for each diagram and each panel. An object is one
 * row unless its parts are painted at different times; then it has one row per part, each at its
 * place in the order. An object with no row is not drawn: the parts of a pane's part list (0xe1),
 * its scroll bars among them, have no row, and some lie outside the pane. A viewer that paints the
 * rows in order needs no ordering of its own. The signal object of a wire has a row with an empty
 * `rect` at the place in the order its wire is painted; the wire objects (class 0x1d) that hold
 * the parts of a wire have none. Every tab page has rows; which page a tab control shows is not
 * yet decoded. */
typedef struct lw_draw {
  lw_object_row object;     /* the object drawn */
  lw_draw_flags flags;
  lw_draw_part part;
  int32_t rect[4];          /* left, top, right, bottom: what is drawn: the object's bounds, except where the flags
                               say the row draws something else of the object, and for an object under a constant
                               whose shown label lies inside its bounds, the frame or parts beside that label */
  lw_wire_row wire;         /* for a wire-terminal square: the wire whose color it takes; for a wire's signal:
                               that wire; else LW_NONE */
  uint32_t glyph;           /* for a glyph: the code of the picture drawn, as lw_terminal.glyph; else LW_NONE */
  lw_object_row target;     /* for an arrow: the object it points at; else LW_NONE */
  int32_t target_rect[4];   /* left, top, right, bottom: for an arrow, what it points at */
} lw_draw;

/* ---- CATALOG ------------------------------------------------------------------------- */

/* How sure the library is of a name it gives. */
typedef enum lw_standing : uint16_t { LW_STANDING_UNNAMED, LW_STANDING_SHAPE_ONLY, LW_STANDING_INFERRED, LW_STANDING_CONFIRMED } lw_standing;

/* What the library knows of one section tag. In catalog rows a span points into the catalog pool:
 * lw_pool with a null document, never a document's pool. */
typedef struct lw_tag {
  lw_fourcc tag;          /* the section tag */
  lw_table body_table;    /* the table that usually holds the head row of a section with this tag;
                             lw_section.body_table is what does */
  uint16_t reserved;      /* zero */
  lw_span name;
  lw_span doc;
} lw_tag;

/* What the library knows of one object class of one heap. */
typedef struct lw_class {
  lw_class_code_key code; /* the class code; with `heap` above it, (heap << 16) | code, the key */
  lw_heap_kind heap;
  lw_class_role role;
  lw_standing standing;
  uint16_t reserved;      /* zero */
  lw_span name;       /* as a person reads it: "case structure" */
  lw_span key;        /* as a program names it, lower case with underscores, unique within the heap and
                             unchanged between versions of the library: "case_structure" */
} lw_class;

typedef enum lw_id_space : uint16_t {
  LW_ID_SPACE_ATTRIBUTE,       /* LW_RECORD_SHAPE_NUMBER, and LW_RECORD_SHAPE_BYTES without LW_RECORD_FLAG_OPCODE */
  LW_ID_SPACE_OPCODE,          /* LW_RECORD_SHAPE_BYTES with LW_RECORD_FLAG_OPCODE */
  LW_ID_SPACE_REFERENCE,       /* LW_RECORD_SHAPE_REFERENCE */
  LW_ID_SPACE_LIST,            /* LW_RECORD_SHAPE_LIST */
  LW_ID_SPACE_TOKEN            /* LW_RECORD_SHAPE_TOKEN */
} lw_id_space;

/* How a record's value is read. The bytes of an LW_RECORD_SHAPE_BYTES record whose attribute is of kind
 * LW_VALUE_KIND_UNKNOWN or LW_VALUE_KIND_NUMBER are read by nothing in the library. */
typedef enum lw_value_kind : uint16_t {
  LW_VALUE_KIND_UNKNOWN, LW_VALUE_KIND_NUMBER, LW_VALUE_KIND_FLAG, LW_VALUE_KIND_COLOR, LW_VALUE_KIND_ENUM, LW_VALUE_KIND_ORDINAL,
  LW_VALUE_KIND_COORDINATE, LW_VALUE_KIND_SIZE, LW_VALUE_KIND_POINT, LW_VALUE_KIND_PACKED_TEXT, LW_VALUE_KIND_RECT,
  LW_VALUE_KIND_F64, LW_VALUE_KIND_OID, LW_VALUE_KIND_TEXT, LW_VALUE_KIND_STRING_TABLE, LW_VALUE_KIND_PATH, LW_VALUE_KIND_FLATTENED,
  LW_VALUE_KIND_WIRE_TABLE     /* a number, or bytes: the compressed table of a wire's segments, which the wire derivation reads */
} lw_value_kind;

/* What the library knows of one record id, by the id space of the record's shape. */
typedef struct lw_attribute {
  uint16_t id;            /* the record id; with `space` above it, (space << 16) | id, the key */
  lw_id_space id_space;
  lw_value_kind value_kind;    /* how to read the record's value */
  lw_standing standing;
  lw_span name;
} lw_attribute;

/* What kind of data a type code stands for, as a viewer or a code generator sorts them. */
typedef enum lw_type_family : uint8_t {
  LW_TYPE_FAMILY_OTHER,
  LW_TYPE_FAMILY_VOID,
  LW_TYPE_FAMILY_INTEGER,      /* signed and unsigned integers of every width */
  LW_TYPE_FAMILY_FLOAT,        /* real floating point numbers of every width */
  LW_TYPE_FAMILY_COMPLEX,
  LW_TYPE_FAMILY_FIXED_POINT,
  LW_TYPE_FAMILY_ENUM,         /* an integer with named values */
  LW_TYPE_FAMILY_BOOLEAN,
  LW_TYPE_FAMILY_STRING,
  LW_TYPE_FAMILY_PATH,
  LW_TYPE_FAMILY_PICTURE,
  LW_TYPE_FAMILY_TIMESTAMP,
  LW_TYPE_FAMILY_ARRAY,
  LW_TYPE_FAMILY_CLUSTER,
  LW_TYPE_FAMILY_VARIANT,
  LW_TYPE_FAMILY_WAVEFORM,     /* waveforms and digital data */
  LW_TYPE_FAMILY_REFNUM,
  LW_TYPE_FAMILY_CLASS,        /* an object of a LabVIEW class */
  LW_TYPE_FAMILY_FUNCTION,     /* a connector pane */
  LW_TYPE_FAMILY_TYPEDEF,
  LW_TYPE_FAMILY_TAG           /* names of channels, tasks, resources and the like */
} lw_type_family;

/* What kind of number a type code's values are. */
typedef enum lw_numeric_kind : uint8_t {
  LW_NUMERIC_KIND_NONE,        /* not a number: a boolean, or a code whose values have no fixed width */
  LW_NUMERIC_KIND_SIGNED,      /* a two's-complement integer */
  LW_NUMERIC_KIND_UNSIGNED,    /* an unsigned integer, the value of an enum among them */
  LW_NUMERIC_KIND_FLOAT,       /* a binary floating-point number; of 16 bytes, extended precision */
  LW_NUMERIC_KIND_COMPLEX      /* two floating-point numbers of half the width each, the real part, then the imaginary part */
} lw_numeric_kind;

/* What the library knows of one type code. */
typedef struct lw_type_code {
  lw_type_code_key code;  /* the type code */
  uint8_t width;          /* the bytes of one flattened value of the code, big-endian; 0 where the code fixes none */
  lw_numeric_kind numeric_kind; /* what kind of number its values are */
  lw_type_family family;
  lw_span name;
} lw_type_code;

/* A number the format uses as a code, and its name: the row of LW_T_REFNUM_KIND and of
 * LW_T_MEASURE_FLAVOR, which share it. */
typedef struct lw_named_code {
  uint32_t code;          /* the code */
  lw_span name;
} lw_named_code;

/* How the name of a built-in function is known. */
typedef enum lw_name_basis : uint32_t {
  LW_NAME_BASIS_NONE,           /* the id has no name */
  LW_NAME_BASIS_CORPUS_LABEL,   /* a label the corpus attaches to nodes with the id */
  LW_NAME_BASIS_ADJACENCY,      /* the position of the id among neighboring ids whose names are known */
  LW_NAME_BASIS_REVIEW,         /* an icon review */
  LW_NAME_BASIS_TERMINAL_NAMES  /* the names the files give the id's terminals, matched to the terminal list of one documented function */
} lw_name_basis;

/* What the library knows of one built-in function. */
typedef struct lw_primitive {
  uint32_t id;              /* the primResID attribute, which is the key */
  lw_span name;
  lw_name_basis name_basis;      /* how the name is known */
} lw_primitive;

/* An axis of lw_primitive_terminal.offset that was not measured. */
#define LW_NOT_MEASURED INT16_MIN

/* Where a wire meets a terminal of a node drawn at one size. Not in any file: measured.
 * An axis that was not measured is LW_NOT_MEASURED. Rows ascend by id, then by_class, terminal_index,
 * width and height, so the rows of one id are found by bisection. */
typedef struct lw_primitive_terminal {
  uint32_t id;              /* a key of LW_T_PRIMITIVE; or, when by_class is 1, the class code of a diagram node */
  uint16_t terminal_index; /* the lw_terminal.index of the terminal, counted from 0 */
  uint16_t by_class;        /* 1 when id is a class code */
  int16_t size[2];          /* width, height: of the icon */
  int16_t offset[2];        /* x, y: from the icon's left top; LW_NOT_MEASURED on an axis that was not measured */
} lw_primitive_terminal;

/* One value of one enumeration of this header: of every enumeration but lw_table and the row types
 * (lw_section_row and the like), and, as the enumeration lw_sentinel, LW_NONE, LW_NO_TABLE and
 * LW_NO_FIELD. Rows of one enumeration are contiguous and in declaration order, and the
 * enumerations are in the order the header declares them. */
typedef struct lw_enum_value {
  lw_span type;       /* the enumeration, as lw_field.values names it: "lw_record_shape" */
  lw_span name;       /* the value's name after its enumeration's prefix, in lower case: "object" for
                         LW_RECORD_SHAPE_OBJECT; of lw_sentinel, after LW_: "none" */
  lw_span doc;        /* the header's comment for the value, or empty */
  uint32_t value;         /* the value; a negative one as its bits */
  uint32_t is_flag;       /* 1 when the enumeration's values are bits to be combined */
} lw_enum_value;

/* What the library knows of one rule that deviations and refusals name. */
typedef struct lw_rule_info {
  lw_rule rule;           /* the rule */
  lw_table table;         /* the table whose rows it applies to; LW_NO_TABLE for a rule every table's rows obey */
  uint32_t reserved;      /* zero */
  lw_span name;
  lw_span doc;
} lw_rule_info;

#ifdef __cplusplus
}
#endif

#endif
