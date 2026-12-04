#ifndef LABWRIGHT_RSRC_H
#define LABWRIGHT_RSRC_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* labwright_rsrc reads, understands and writes LabVIEW RSRC files (VIs, controls, libraries).
 *
 * A parsed file is a DOCUMENT: an immutable set of TABLES. A table is an array of fixed-size
 * rows; each kind of thing in the format has one row type, declared below as a plain C struct.
 * A row names another row by its number in that row's table, and names bytes by a span into the
 * document's one byte pool. Nothing else is needed to read a document: get a table, index it.
 *
 * Tables come in three layers. The layer of a table is part of its description.
 *
 *   STORED     what the file says and cannot be worked out from anything else. These tables are
 *              complete: lw_emit writes the file from them alone, and for every file lw_parse
 *              accepts, lw_emit(lw_parse(x)) equals x once compressed sections are inflated.
 *              Bytes the library does not yet understand are still stored: a section it cannot
 *              read at all is one row of LW_T_OPAQUE, and a part of a structure it cannot read
 *              is a field of type LW_UNDECODED in that structure's row.
 *   DERIVED    what the stored tables mean: the object tree, positions on the diagram, wires and
 *              their ends, resolved types. Computed by the library when first asked for; never
 *              read by lw_emit.
 *   CATALOGUE  what the library knows without a file: class names, attribute names, primitives.
 *              Read with a null document.
 *
 * A document never changes. An edit makes a new document from an old one by replacing whole
 * stored tables; every table that was not replaced is shared between the two, so keeping old
 * documents for undo costs only what changed.
 *
 * Every function is safe to call from any thread. A document may be read from many threads.
 */

#define LW_ABI 3u
#define LW_NONE UINT32_MAX
#define LW_NO_TABLE UINT16_MAX

typedef struct lw_doc lw_doc;
typedef struct lw_edit lw_edit;

typedef enum lw_status {
  LW_OK = 0,
  LW_NOT_RSRC,          /* the bytes are not an RSRC file, nor a PNG that carries one */
  LW_TOO_LARGE,         /* a size in the file exceeds what the library will allocate */
  LW_OUT_OF_MEMORY,
  LW_BUFFER_TOO_SMALL,  /* lw_emit: *len holds the size needed */
  LW_INVALID_EDIT       /* lw_edit_commit: the new tables do not describe a file; see lw_refusal */
} lw_status;

/* A run of bytes in the document's pool. */
typedef struct lw_span {
  uint32_t at;
  uint32_t len;
} lw_span;

/* ---- Reading --------------------------------------------------------------------------- */

/* Parses a file: an RSRC image, or a PNG that carries one. The document holds no reference to
 * `bytes` after the call returns. A section that cannot be decoded does not fail the parse: it
 * becomes a row of LW_T_OPAQUE and the reason is a row of LW_T_FAULT. */
lw_status lw_parse(const uint8_t *bytes, size_t len, lw_doc **doc);

/* The rows of one table and how many there are. The pointer stays valid while the caller holds
 * the document. Cast it to the table's row type. With a null document, a catalogue table. */
const void *lw_rows(const lw_doc *doc, uint16_t table, uint32_t *count);

/* The byte pool that every lw_span of this document points into. */
const uint8_t *lw_pool(const lw_doc *doc, size_t *len);

/* The row of `table` whose key field equals `key`, or LW_NONE. Which field is the key is part of
 * the table's description: an object's id, a section's tag and id, a class's code. */
uint32_t lw_find(const lw_doc *doc, uint16_t table, uint64_t key);

/* The document inside a section that holds a whole file (an Express VI instance, a library
 * member): a section whose body_table is LW_T_FILE. `section` is a row of LW_T_SECTION. The
 * inner document is owned by the outer one and needs no release of its own. */
lw_status lw_open(const lw_doc *doc, uint32_t section, lw_doc **inner);

void lw_retain(const lw_doc *doc);
void lw_release(const lw_doc *doc);

/* ---- Writing --------------------------------------------------------------------------- */

typedef enum lw_emit_form {
  LW_EMIT_STORED,   /* compressed sections are compressed again; this is a file LabVIEW reads */
  LW_EMIT_INFLATED  /* compressed sections are written inflated; the form the round trip is stated in */
} lw_emit_form;

/* Writes the file the document's stored tables describe. Sets *len to its size. If `cap` is
 * smaller, writes nothing and returns LW_BUFFER_TOO_SMALL, so a first call with cap 0 sizes
 * the buffer. */
lw_status lw_emit(const lw_doc *doc, lw_emit_form form, uint8_t *out, size_t cap, size_t *len);

/* ---- Editing --------------------------------------------------------------------------- */

/* Why lw_edit_commit refused. */
typedef struct lw_refusal {
  uint16_t table;  /* the table that holds the offending row */
  uint16_t field;  /* its field, as an index into lw_table_info.fields */
  uint32_t row;
  uint32_t rule;   /* lw_rule */
} lw_refusal;

lw_status lw_edit_begin(const lw_doc *base, lw_edit **edit);

/* Adds bytes to the pool of the document being made and returns where they are. */
lw_span lw_edit_bytes(lw_edit *edit, const uint8_t *bytes, size_t len);

/* Replaces one stored table. The rows are copied. Tables not replaced are shared with `base`. */
lw_status lw_edit_table(lw_edit *edit, uint16_t table, const void *rows, uint32_t count);

/* Checks the new tables against each other (every reference in range, every count consistent,
 * every rule of the format that the stored tables must satisfy) and makes the document.
 * Ends the edit whether it succeeds or not. `base` is untouched either way. */
lw_status lw_edit_commit(lw_edit *edit, lw_doc **doc, lw_refusal *refusal);

void lw_edit_abort(lw_edit *edit);

/* ---- Describing ------------------------------------------------------------------------ */

typedef enum lw_layer { LW_STORED, LW_DERIVED, LW_CATALOGUE } lw_layer;

typedef enum lw_field_type {
  LW_U8, LW_U16, LW_U32, LW_U64, LW_I16, LW_I32, LW_F64,
  LW_FOURCC, /* uint32_t holding four characters, the first in the high byte */
  LW_TABLE,  /* uint16_t naming a table; the uint32_t field after it is a row of that table */
  LW_SPAN,   /* lw_span of bytes whose meaning the field's doc states */
  LW_UNDECODED, /* lw_span of bytes the library stores and writes back but does not understand */
  LW_TEXT,   /* lw_span of text in the encoding the field's doc states */
  LW_ROW,    /* uint32_t row of the table in lw_field.refers, or LW_NONE */
  LW_ROWS,   /* uint32_t first row and uint32_t count in the table in lw_field.refers: the two
                members x_first and x_count of a row are one field named x */
  LW_CODE,   /* an integer whose values are the keys of the catalogue table in lw_field.refers */
  LW_CSTR    /* const char *, in catalogue rows only */
} lw_field_type;

typedef struct lw_field {
  const char *name;
  const char *doc;
  uint16_t offset;  /* in bytes from the start of the row */
  uint16_t size;    /* in bytes */
  uint8_t type;     /* lw_field_type */
  uint8_t is_key;   /* this field is what lw_find matches */
  uint16_t refers;  /* a table, for LW_ROW, LW_ROWS and LW_CODE; otherwise LW_NO_TABLE */
} lw_field;

typedef struct lw_table_info {
  const char *name;
  const char *doc;
  const lw_field *fields;
  uint16_t field_count;
  uint16_t row_size;
  uint8_t layer;    /* lw_layer */
} lw_table_info;

/* Every table, with every field of its row. A binding for another language can be generated
 * from this alone, or built at run time. Null when `table` is not a table of this library. */
const lw_table_info *lw_describe(uint16_t table);

uint16_t lw_table_count(void);
uint32_t lw_abi(void);

/* ======================================================================================== */
/* Tables                                                                                     */
/* ======================================================================================== */

/* Every row type is a struct without padding. Stored and derived rows are laid out the same on
 * every platform; catalogue rows hold C strings and so follow the platform's pointer size.
 * Integers are in the machine's byte order whatever the file's.
 *
 * How the tables hang together:
 *
 *   LW_T_FILE ── LW_T_SECTION ──(body_table, body)──> one head row per section, of the table
 *   that fits its content: LW_T_HEAP, LW_T_TYPE_POOL, LW_T_TYPE_MAP, LW_T_LINK_LIST, ... or
 *   LW_T_OPAQUE. A head row owns runs of rows in other tables (LW_ROWS fields): a heap owns its
 *   records, a type pool its types. Rows of one owner are contiguous and in file order.
 */
enum {
  /* STORED: the container */
  LW_T_FILE,          /* lw_file          one row */
  LW_T_SECTION,       /* lw_section       in the order the file lists them, block by block */
  LW_T_OPAQUE,        /* lw_opaque        the body of a section the library does not read */
  LW_T_DEVIATION,     /* lw_deviation     where the file breaks a rule lw_emit would apply */
  LW_T_WORD,          /* lw_word          lists of numbers owned by rows of other tables */
  LW_T_TEXT,          /* lw_text          lists of texts owned by rows of other tables */

  /* STORED: the heaps (block diagram and front panel) */
  LW_T_HEAP,          /* lw_heap          one per BDHb or FPHb section */
  LW_T_RECORD,        /* lw_record        every record of every heap, in file order */
  LW_T_ITEM,          /* lw_item          the items of records that are lists */

  /* STORED: types and data */
  LW_T_TYPE_POOL,     /* lw_type_pool     one per VCTP section, and per inline pool before 8.6 */
  LW_T_TYPE,          /* lw_type          one per type descriptor */
  LW_T_TYPE_MAP,      /* lw_type_map      one per TM80 section */
  LW_T_TYPE_MAP_ENTRY,/* lw_type_map_entry */
  LW_T_HEAP_TYPES,    /* lw_heap_types    one per DTHP section */
  LW_T_DATA_SPACE,    /* lw_data_space    one per DFDS section */
  LW_T_DATA_SLOT,     /* lw_data_slot     one default value */

  /* STORED: link info */
  LW_T_LINK_LIST,     /* lw_link_list     one per LIvi, LIbd, LIfp or LIds section */
  LW_T_LINK,          /* lw_link          one dependency */
  LW_T_LINK_PART,     /* lw_link_part     the pieces of a dependency's body, in file order */

  /* DERIVED */
  LW_T_FAULT,         /* lw_fault         what could not be decoded, and why */
  LW_T_OBJECT,        /* lw_object        the objects the heap records describe, as a tree */
  LW_T_REFERENCE,     /* lw_reference     every reference from one object to another */
  LW_T_EXTENT,        /* lw_extent        where each stored row lies in the emitted file */

  /* CATALOGUE */
  LW_T_TAG,           /* lw_tag           what the library knows of each section tag */
  LW_T_CLASS,         /* lw_class         ... of each object class */
  LW_T_ATTRIBUTE,     /* lw_attribute     ... of each record id, by record shape */
  LW_T_TYPE_CODE,     /* lw_type_code     ... of each type code */
  LW_T_LINK_KIND,     /* lw_link_kind     ... of each link kind */
  LW_T_RULE,          /* lw_rule_info     the rules deviations and refusals name */

  LW_T_COUNT_
};

/* ---- STORED: the container ------------------------------------------------------------- */

/* The file as a whole. Offsets, sizes, the second copy of the header and all padding are not
 * here: lw_emit works them out. */
typedef struct lw_file {
  uint32_t kind;          /* fourcc: LVIN a VI, LVCC a control, LVAR a library, LMNU a menu */
  uint32_t creator;       /* fourcc */
  uint16_t format;
  uint16_t wrapper;       /* lw_wrapper: what the RSRC image was found inside. lw_emit writes the image alone. */
} lw_file;

typedef enum lw_wrapper { LW_WRAPPER_NONE, LW_WRAPPER_PNG } lw_wrapper;

/* One section. Key: tag and id together, as (tag << 32) | (uint32_t)id. */
typedef struct lw_section {
  uint32_t tag;           /* fourcc */
  int32_t id;
  lw_span name;           /* text; empty when the section has none */
  uint32_t data_order;    /* its place among the sections in the data area */
  uint32_t name_order;    /* its place among the named sections in the name table; LW_NONE when unnamed */
  uint16_t compressed;    /* 1 when stored as a zlib stream */
  uint16_t body_table;    /* the table that holds this section's head row; LW_T_FILE: see lw_open */
  uint32_t body;          /* that row */
} lw_section;

/* The body of a section the library carries without reading. */
typedef struct lw_opaque {
  lw_span bytes;          /* undecoded */
} lw_opaque;

/* A place where the file does not hold what the format's rules imply. lw_emit applies every
 * rule except where a row here says otherwise, so a file that follows the rules has no rows. */
typedef struct lw_deviation {
  uint16_t rule;          /* key of LW_T_RULE */
  uint16_t table;         /* the row the rule was applied to */
  uint32_t row;
  lw_span bytes;          /* what the file holds in place of what the rule implies */
} lw_deviation;

typedef struct lw_word {
  uint32_t value;
} lw_word;

typedef struct lw_text {
  lw_span text;
} lw_text;

/* ---- STORED: the heaps ----------------------------------------------------------------- */

typedef struct lw_heap {
  uint32_t section;       /* row of LW_T_SECTION */
  uint32_t records_first; /* rows of LW_T_RECORD */
  uint32_t records_count;
  lw_span tail;           /* undecoded: what follows the last record the library could frame */
} lw_heap;

typedef enum lw_record_shape {
  LW_RECORD_OBJECT,       /* opens an object.      value: its oid.            extent: its class code */
  LW_RECORD_LIST,         /* opens a list scope.   value: first row of LW_T_ITEM. extent: item count */
  LW_RECORD_NUMBER,       /* an attribute.         value: the number.         extent: bytes it took, 0 to 4 */
  LW_RECORD_BYTES,        /* an attribute.         value: offset in the pool. extent: length */
  LW_RECORD_REFERENCE,    /* names another object. value: its oid. extent: 0 */
  LW_RECORD_TOKEN         /* two bytes that open nothing. value: the first of them */
} lw_record_shape;

/* Bits of lw_record.form. All are clear in a record written the usual way. */
typedef enum lw_record_form {
  LW_FORM_LONG_LENGTH = 1,  /* a length that fits one byte is written in three */
  LW_FORM_WIDE_OID = 2,     /* the oid of an object or reference fits two bytes and is written in six */
  LW_FORM_UNCLOSED = 4,     /* the scope this record opens is never closed */
  LW_FORM_OPCODE = 8,       /* LW_RECORD_BYTES whose id is an opcode, not an attribute id */
  LW_FORM_FLAG_SET = 16,    /* LW_RECORD_NUMBER of no bytes that stands for 1, not 0 */
  LW_FORM_SHORT_LIST = 32   /* LW_RECORD_LIST whose items share one tag byte */
} lw_record_form;

/* One record of a heap. A heap is a stream of records; some open a scope that later records sit
 * inside, which makes the stream a tree. The record that closes a scope is not a row: it follows
 * from the one that opened it. */
typedef struct lw_record {
  uint32_t end;           /* one past the last row inside this record's scope; own row + 1 if it opens none */
  uint16_t id;            /* which attribute, reference, list or object slot this is: see LW_T_ATTRIBUTE */
  uint8_t shape;          /* lw_record_shape */
  uint8_t form;           /* lw_record_form */
  uint32_t value;         /* by shape */
  uint32_t extent;        /* by shape */
} lw_record;

typedef enum lw_item_kind {
  LW_ITEM_NUMBER,
  LW_ITEM_OID,            /* written in two bytes */
  LW_ITEM_WIDE_OID,       /* written in six */
  LW_ITEM_NUMBER_FA       /* a number under the item tag 0xfa, whose difference from LW_ITEM_NUMBER is not known */
} lw_item_kind;

typedef struct lw_item {
  uint32_t value;
  uint32_t kind;          /* lw_item_kind */
} lw_item;

/* ---- STORED: types ------------------------------------------------------------------------ */

typedef enum lw_type_grammar {
  LW_GRAMMAR_POOL,        /* LabVIEW 8.6 and later: one pool per file, in VCTP */
  LW_GRAMMAR_INLINE       /* earlier: each section that needs types carries its own */
} lw_type_grammar;

typedef struct lw_type_pool {
  uint32_t section;       /* row of LW_T_SECTION */
  uint32_t types_first;   /* rows of LW_T_TYPE: the pool, in pool order. A type index i of this pool is row types_first + i. */
  uint32_t types_count;
  uint32_t nested_count;  /* the rows after those: base types nested inside typedefs */
  uint32_t top_first;     /* rows of LW_T_WORD: the top-level list, each a type index of this pool */
  uint32_t top_count;
  uint32_t grammar;       /* lw_type_grammar */
} lw_type_pool;

typedef enum lw_type_shape {
  LW_TYPE_EMPTY,          /* nothing more */
  LW_TYPE_NUMERIC,        /* a: the property byte (pool grammar only) */
  LW_TYPE_ENUM,           /* a: the property byte. texts: the items */
  LW_TYPE_STRING,         /* a: the maximum length, UINT32_MAX when unbounded */
  LW_TYPE_ARRAY,          /* a: type index of the element. words: one size per dimension */
  LW_TYPE_CLUSTER,        /* words: type index of each member */
  LW_TYPE_FUNCTION,       /* words: type index of each parameter. rest: its trailer */
  LW_TYPE_MEASURE,        /* a: the flavour */
  LW_TYPE_REFNUM,         /* a: the kind. b: 1 when a client list is present. words: type index of each client. rest */
  LW_TYPE_POINTER,        /* a: type index of the target */
  LW_TYPE_TYPEDEF,        /* a: the flag word. b: row of LW_T_TYPE holding the base. texts: the parts of its name */
  LW_TYPE_POLY,           /* a: the id */
  LW_TYPE_TAG,            /* a: the kind. b: the four bytes before it, whose meaning is not known. rest */
  LW_TYPE_OTHER           /* rest: the whole body */
} lw_type_shape;

/* One type descriptor. */
typedef struct lw_type {
  uint8_t code;           /* key of LW_T_TYPE_CODE */
  uint8_t flags;          /* the flag byte without the has-label bit, which follows from `label` */
  uint8_t shape;          /* lw_type_shape; follows from code */
  uint8_t has_label;
  lw_span label;          /* text */
  uint32_t a;             /* by shape */
  uint32_t b;             /* by shape */
  uint32_t words_first;   /* rows of LW_T_WORD, by shape */
  uint32_t words_count;
  uint32_t texts_first;   /* rows of LW_T_TEXT, by shape */
  uint32_t texts_count;
  lw_span rest;           /* undecoded: the part of the body the library does not read */
} lw_type;

typedef enum lw_type_map_form { LW_TYPE_MAP_INDEXED, LW_TYPE_MAP_INLINE } lw_type_map_form;

/* Which top-level types have a default value in the data space, and how it is stored. */
typedef struct lw_type_map {
  uint32_t section;       /* row of LW_T_SECTION */
  uint32_t form;          /* lw_type_map_form */
  uint32_t pool;          /* row of LW_T_TYPE_POOL: the file's pool, or this section's own in the inline form */
  uint32_t first;         /* indexed form: the 1-based top-level position its first entry describes */
  uint32_t entries_first; /* rows of LW_T_TYPE_MAP_ENTRY */
  uint32_t entries_count;
} lw_type_map;

typedef struct lw_type_map_entry {
  uint32_t type;          /* indexed form: 1-based position in the pool's top-level list, which is the map's
                             `first` plus this entry's place in the map; inline form: type index */
  uint32_t flags;         /* lw_type_map_flags */
} lw_type_map_entry;

typedef enum lw_heap_types_form {
  LW_HEAP_TYPES_COMPACT,  /* a: how many types the heaps use. b: 1-based top-level position of the first */
  LW_HEAP_TYPES_WORD,     /* a: one word whose role is not known */
  LW_HEAP_TYPES_INLINE,   /* pool: this section's own pool. words: one type index per heap type */
  LW_HEAP_TYPES_OTHER     /* rest: the whole body */
} lw_heap_types_form;

/* Where the types that heap objects name begin. */
typedef struct lw_heap_types {
  uint32_t section;       /* row of LW_T_SECTION */
  uint32_t form;          /* lw_heap_types_form */
  uint32_t a;
  uint32_t b;
  uint32_t pool;          /* row of LW_T_TYPE_POOL, or LW_NONE */
  uint32_t words_first;   /* rows of LW_T_WORD */
  uint32_t words_count;
  lw_span rest;           /* undecoded */
} lw_heap_types;

typedef struct lw_data_space {
  uint32_t section;       /* row of LW_T_SECTION */
  uint32_t slots_first;   /* rows of LW_T_DATA_SLOT */
  uint32_t slots_count;
  lw_span rest;           /* undecoded: what follows the last value the library could measure */
} lw_data_space;

/* One default value, flattened by its type. */
typedef struct lw_data_slot {
  uint32_t entry;         /* row of LW_T_TYPE_MAP_ENTRY it is the value of */
  lw_span before;         /* undecoded: bytes between the previous value and this one */
  lw_span value;          /* the flattened value */
} lw_data_slot;

/* ---- STORED: link info ----------------------------------------------------------------- */

typedef struct lw_link_list {
  uint32_t section;       /* row of LW_T_SECTION */
  uint16_t version;
  uint16_t has_library;   /* 1 when the library name and words below are present in the file */
  uint32_t root;          /* fourcc */
  lw_span library;        /* text: the qualified name of the owning library */
  uint32_t words_first;   /* rows of LW_T_WORD whose role is not known */
  uint32_t words_count;
  uint32_t links_first;   /* rows of LW_T_LINK */
  uint32_t links_count;
  lw_span rest;           /* undecoded: what follows the last link the library could read */
} lw_link_list;

/* One thing the file depends on. */
typedef struct lw_link {
  uint32_t kind;          /* fourcc; key of LW_T_LINK_KIND */
  uint32_t name_first;    /* rows of LW_T_TEXT: its first qualified name, outermost first */
  uint32_t name_count;
  uint32_t path;          /* row of LW_T_LINK_PART holding its path, or LW_NONE */
  uint32_t parts_first;   /* rows of LW_T_LINK_PART: its whole body in file order */
  uint32_t parts_count;
} lw_link;

typedef enum lw_link_part_kind {
  LW_LINK_NAME,           /* a qualified name. value: first row of LW_T_TEXT. extent: count */
  LW_LINK_PATH,           /* value: the path's four-character form. bytes: its body */
  LW_LINK_TEXT,           /* bytes: text */
  LW_LINK_NUMBER,         /* value: a number. extent: bytes it took */
  LW_LINK_WORDS,          /* value: first row of LW_T_WORD. extent: count */
  LW_LINK_SKIP            /* skipped: bytes the grammar steps over */
} lw_link_part_kind;

typedef struct lw_link_part {
  uint16_t kind;          /* lw_link_part_kind */
  uint16_t slot;          /* which piece of the kind's grammar this is: lw_link_slot */
  uint32_t value;
  uint32_t extent;
  lw_span bytes;
  lw_span skipped;        /* undecoded */
} lw_link_part;

/* ---- DERIVED --------------------------------------------------------------------------- */

typedef struct lw_fault {
  uint32_t section;       /* row of LW_T_SECTION */
  uint32_t at;            /* offset in the section's inflated body where decoding stopped */
  uint32_t reason;        /* lw_fault_reason */
} lw_fault;

/* One object of a diagram or panel: a node, a wire, a terminal, a control, a label. Rows are in
 * the order the heaps hold them, so an object's descendants are the rows after it up to `end`,
 * and its children are found by starting at the row after it and stepping to each one's `end`.
 * Key: oid, which is unique across both heaps of a file. */
typedef struct lw_object {
  uint32_t oid;
  uint32_t record;        /* row of LW_T_RECORD that opens it */
  uint32_t parent;        /* row of LW_T_OBJECT, or LW_NONE at the root */
  uint32_t end;           /* one past its last descendant */
  uint16_t class_code;    /* key of LW_T_CLASS, with `heap` */
  uint8_t heap;           /* lw_heap_kind */
  uint8_t role;           /* lw_class_role of its class, after the rules that promote an unknown class */
  uint32_t flags;         /* its objFlags attribute, 0 when it has none */
  int16_t bounds[4];      /* left, top, right, bottom in the coordinates of its diagram or panel */
  uint16_t has_bounds;
  uint16_t depth;         /* how many objects enclose it */
  lw_span label;          /* text: its caption, else its short text, else its label child's; empty when none */
  uint32_t type;          /* row of LW_T_TYPE: its own, else that of the object it stands for; LW_NONE when none */
  uint32_t colors[4];     /* background, foreground, content, chrome as 0x00RRGGBB; LW_NONE when absent or transparent */
} lw_object;

typedef enum lw_class_role {
  LW_ROLE_UNKNOWN, LW_ROLE_ROOT, LW_ROLE_STRUCTURE, LW_ROLE_FRAME, LW_ROLE_NODE, LW_ROLE_TERMINAL,
  LW_ROLE_TERMINAL_CLUSTER, LW_ROLE_WIRE, LW_ROLE_DECORATION, LW_ROLE_PANE, LW_ROLE_CONTAINER,
  LW_ROLE_CONTROL, LW_ROLE_PART
} lw_class_role;

typedef enum lw_heap_kind { LW_HEAP_DIAGRAM, LW_HEAP_PANEL } lw_heap_kind;

typedef struct lw_reference {
  uint32_t owner;         /* row of LW_T_OBJECT */
  uint32_t record;        /* row of LW_T_RECORD */
  uint32_t target_oid;
  uint32_t target;        /* row of LW_T_OBJECT, or LW_NONE when no object has that oid */
  uint32_t kind;          /* the record's id: see LW_T_ATTRIBUTE */
} lw_reference;

/* Where one stored row lies in the file lw_emit writes in the inflated form. Rows are in file
 * order. */
typedef struct lw_extent {
  uint16_t table;
  uint16_t reserved;
  uint32_t row;
  uint32_t at;
  uint32_t len;
} lw_extent;

/* ---- CATALOGUE ------------------------------------------------------------------------- */

/* How sure the library is of a name it gives. */
typedef enum lw_standing { LW_UNNAMED, LW_SHAPE_ONLY, LW_INFERRED, LW_CONFIRMED } lw_standing;

/* In catalogue rows a text is a C string, not a span. */
typedef struct lw_tag {
  uint32_t tag;           /* key; fourcc */
  uint16_t body_table;    /* the table that holds the head row of a section with this tag */
  uint16_t reserved;
  const char *name;
  const char *doc;
} lw_tag;

typedef struct lw_class {
  uint16_t code;          /* key, as (heap << 16) | code */
  uint16_t heap;          /* lw_heap_kind */
  uint16_t role;          /* lw_class_role */
  uint16_t standing;      /* lw_standing */
  const char *name;
} lw_class;

typedef enum lw_id_space {
  LW_IDS_ATTRIBUTE,       /* LW_RECORD_NUMBER, and LW_RECORD_BYTES without LW_FORM_OPCODE */
  LW_IDS_OPCODE,          /* LW_RECORD_BYTES with LW_FORM_OPCODE */
  LW_IDS_REFERENCE,       /* LW_RECORD_REFERENCE */
  LW_IDS_LIST,            /* LW_RECORD_LIST */
  LW_IDS_TOKEN            /* LW_RECORD_TOKEN, and LW_RECORD_LIST that is a property list */
} lw_id_space;

typedef enum lw_value_kind {
  LW_VALUE_UNKNOWN, LW_VALUE_NUMBER, LW_VALUE_FLAG, LW_VALUE_COLOR, LW_VALUE_ENUM, LW_VALUE_ORDINAL,
  LW_VALUE_COORDINATE, LW_VALUE_SIZE, LW_VALUE_POINT, LW_VALUE_PACKED_TEXT, LW_VALUE_RECT,
  LW_VALUE_F64, LW_VALUE_TEXT, LW_VALUE_STRING_TABLE, LW_VALUE_PATH, LW_VALUE_FLATTENED
} lw_value_kind;

typedef struct lw_attribute {
  uint16_t id;            /* key, as (space << 16) | id */
  uint16_t space;         /* lw_id_space */
  uint16_t value;         /* lw_value_kind: how to read the record's value */
  uint16_t standing;      /* lw_standing */
  const char *name;
} lw_attribute;

typedef struct lw_type_code {
  uint8_t code;           /* key */
  uint8_t shape;          /* lw_type_shape */
  uint16_t standing;      /* lw_standing */
  uint32_t reserved;
  const char *name;
} lw_type_code;

typedef struct lw_link_kind {
  uint32_t kind;          /* key; fourcc */
  uint32_t standing;      /* lw_standing */
  const char *name;
} lw_link_kind;

typedef struct lw_rule_info {
  uint16_t rule;          /* key; lw_rule */
  uint16_t table;         /* the table whose rows it applies to */
  uint32_t reserved;
  const char *name;
  const char *doc;
} lw_rule_info;

#ifdef __cplusplus
}
#endif

#endif
