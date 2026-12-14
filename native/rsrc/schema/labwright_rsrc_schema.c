#include <stddef.h>
#include <stdint.h>

#include "labwright_rsrc.h"

#define SZ(S, m) sizeof(((S *)0)->m)

#define VALUES(e) &#e[0 * sizeof(enum e)]
#define CASES(c) COUNT(c), c
#define NO_CASES 0, NULL
#define EVERY_BIT UINT32_MAX
#define COUNT(a) ((uint16_t)(sizeof(a) / sizeof((a)[0])))

#define ROW_TYPES(X, x)                                                                                    \
  X(x, section, SECTION) X(x, word, WORD) X(x, text, TEXT) X(x, record, RECORD) X(x, type_pool, TYPE_POOL)   \
  X(x, type, TYPE) X(x, type_map_entry, TYPE_MAP_ENTRY) X(x, data_slot, DATA_SLOT) X(x, link, LINK)          \
  X(x, link_part, LINK_PART) X(x, number_record, NUMBER_RECORD) X(x, version, VERSION) X(x, font, FONT)      \
  X(x, picture, PICTURE) X(x, picture_chunk, PICTURE_CHUNK) X(x, code_region, CODE_REGION)                  \
  X(x, code_import, CODE_IMPORT) X(x, code_fixup, CODE_FIXUP) X(x, tag_entry, TAG_ENTRY)                    \
  X(x, variant, VARIANT) X(x, icon_edit, ICON_EDIT) X(x, icon_layer, ICON_LAYER)                            \
  X(x, metafile_record, METAFILE_RECORD) X(x, directory_entry, DIRECTORY_ENTRY) X(x, object, OBJECT)        \
  X(x, node, NODE) X(x, terminal, TERMINAL) X(x, wire, WIRE) X(x, wire_end, WIRE_END)                       \
  X(x, wire_segment, WIRE_SEGMENT) X(x, structure, STRUCTURE) X(x, frame, FRAME)                            \
  X(x, case_range, CASE_RANGE) X(x, constant, CONSTANT) X(x, control, CONTROL)                              \
  X(x, derived_word, DERIVED_WORD) X(x, derived_text, DERIVED_TEXT) X(x, type_member, TYPE_MEMBER)          \
  X(x, label, LABEL) X(x, text_run, TEXT_RUN) X(x, item, ITEM) X(x, image, IMAGE)
#define CODED_TYPES(X, x)                                                                                  \
  X(x, lw_rule) X(x, lw_wrapper) X(x, lw_record_shape) X(x, lw_record_form) X(x, lw_item_kind)              \
  X(x, lw_type_grammar) X(x, lw_type_shape) X(x, lw_type_map_form) X(x, lw_type_map_flags)                  \
  X(x, lw_heap_types_form) X(x, lw_link_part_kind) X(x, lw_link_slot) X(x, lw_text_form)                    \
  X(x, lw_number_form) X(x, lw_number_scope) X(x, lw_digest_form) X(x, lw_save_status) X(x, lw_vi_options) X(x, lw_vi_window)     \
  X(x, lw_vi_buttons) X(x, lw_vi_panel) X(x, lw_vi_state) X(x, lw_vi_priority) X(x, lw_vi_kind)             \
  X(x, lw_vi_system) X(x, lw_vi_style) X(x, lw_save_tail) X(x, lw_type_ref_form) X(x, lw_image_form)        \
  X(x, lw_picture_form) X(x, lw_code_form) X(x, lw_tag_store_form) X(x, lw_tag_value_framing)               \
  X(x, lw_icon_picture_form) X(x, lw_fault_reason) X(x, lw_carries_basis) X(x, lw_class_role)               \
  X(x, lw_heap_kind) X(x, lw_object_flags) X(x, lw_node_kind) X(x, lw_border_kind) X(x, lw_path_base) X(x, lw_direction)         \
  X(x, lw_terminal_role) X(x, lw_terminal_flags) X(x, lw_net_flags) X(x, lw_wire_known)                     \
  X(x, lw_route_fidelity) X(x, lw_end_placement) X(x, lw_wire_end_has) X(x, lw_junction)                    \
  X(x, lw_structure_kind) X(x, lw_frame_flags) X(x, lw_case_text) X(x, lw_bound) X(x, lw_constant_kind)     \
  X(x, lw_range) X(x, lw_draw_flags) X(x, lw_type_view_flags) X(x, lw_parameter_flags) X(x, lw_text_encoding)                        \
  X(x, lw_text_encoding_basis) X(x, lw_object_text_kind) X(x, lw_label_flags) X(x, lw_draw_part)            \
  X(x, lw_standing) X(x, lw_id_space) X(x, lw_value_kind) X(x, lw_type_family) X(x, lw_numeric_kind) X(x, lw_name_basis)
#define OPEN_TYPES(X, x) X(x, lw_vi_system) X(x, lw_vi_priority) X(x, lw_vi_kind) X(x, lw_vi_style)

#define AS_REFERS(x, t, T) lw_##t##_row: LW_T_##T,
#define AS_NAME(x, e) e: #e,
#define AS_ONE(x, e) e: 1,
#define AS_OPEN(x, e) e: LW_FIELD_OPEN,
#define COUNT_ROW(x, t, T) +_Generic((x), lw_##t##_row: 1, default: 0)
#define COUNT_CODED(x, e) +_Generic((x), e: 1, default: 0)

#define MEMBER(S, m) (((S *)0)->m)
#define MUST(c) (0 * sizeof(char[(c) ? 1 : -1]))
#define REFERS(x) _Generic((x), ROW_TYPES(AS_REFERS, x) default: LW_NO_TABLE)
#define CODED(x) _Generic((x), CODED_TYPES(AS_ONE, x) default: 0)
#define VALUES_OF(x) _Generic((x), CODED_TYPES(AS_NAME, x) default: NULL)
#define OPENNESS(x) _Generic((x), OPEN_TYPES(AS_OPEN, x) default: 0)
#define PLAIN(x) ((0 ROW_TYPES(COUNT_ROW, x) CODED_TYPES(COUNT_CODED, x)) != 1 || _Generic((x), int32_t: 1, default: 0))
#define AT(S, m, c) (uint16_t)(offsetof(S, m) + MUST(c))

#define FIELD(S, m, T, key, ref, d) {#m, d, AT(S, m, PLAIN(MEMBER(S, m))), (uint16_t)SZ(S, m), T, key, ref, NULL, 0, 0, NULL, NULL},
#define NAMED(S, m, n, T, key, ref, d) {n, d, AT(S, m, PLAIN(MEMBER(S, m))), (uint16_t)SZ(S, m), T, key, ref, NULL, 0, 0, NULL, NULL},
#define ROWS(S, m, d) {#m, d, AT(S, m##_first, PLAIN(MEMBER(S, m##_count))), (uint16_t)(SZ(S, m##_first) + SZ(S, m##_count)), LW_ROWS, 0, REFERS(MEMBER(S, m##_first)), NULL, 0, 0, NULL, NULL},
#define ENUM(S, m, T, key, ref, d) {#m, d, AT(S, m, CODED(MEMBER(S, m))), (uint16_t)SZ(S, m), T, key, ref, VALUES_OF(MEMBER(S, m)), OPENNESS(MEMBER(S, m)), 0, NULL, NULL},
#define SORTED (LW_FIELD_SORTED << 8)
#define ROW(S, m, key, d) {#m, d, AT(S, m, REFERS(MEMBER(S, m)) != LW_NO_TABLE), (uint16_t)SZ(S, m), LW_ROW, (uint8_t)((key) & 0xff), REFERS(MEMBER(S, m)), NULL, (uint16_t)((key) >> 8), 0, NULL, NULL},
#define EXTRA(...) EXTRA_(__VA_ARGS__)
#define EXTRA_(S, m, n, T, key, ref, v, flags, sel, nc, cs, d) {n, d, AT(S, m, PLAIN(MEMBER(S, m))), (uint16_t)SZ(S, m), T, key, ref, v, flags, nc, sel, cs},

#define FIELD_SIZE(S, m, T, key, ref, d) +SZ(S, m)
#define NAMED_SIZE(S, m, n, T, key, ref, d) +SZ(S, m)
#define ROWS_SIZE(S, m, d) +SZ(S, m##_first) + SZ(S, m##_count)
#define ENUM_SIZE(S, m, T, key, ref, d) +SZ(S, m)
#define ROW_SIZE(S, m, key, d) +SZ(S, m)
#define EXTRA_SIZE(S, m, ...) +SZ(S, m)

#define TABLE(name, S, SIZE)                                                                              \
  static const lw_field name##_fields[] = {name##_FIELDS(FIELD, NAMED, ROWS, ENUM, ROW, EXTRA)};          \
  _Static_assert(0 name##_FIELDS(FIELD_SIZE, NAMED_SIZE, ROWS_SIZE, ENUM_SIZE, ROW_SIZE, EXTRA_SIZE) == sizeof(S), \
                 #S " has padding or a field the description leaves out");                               \
  _Static_assert(sizeof(S) == (SIZE), #S " is not the size the description expects");

static const lw_case section_body_cases[] = {{LW_T_FILE, EVERY_BIT, LW_U32, 0, LW_NO_TABLE}};
static const lw_case carries_cases[] = {
    {LW_CARRIES_TYPE, EVERY_BIT, LW_CODE, 0, LW_T_TYPE_CODE}, {LW_CARRIES_EVIDENCE, EVERY_BIT, LW_CODE, 0, LW_T_TYPE_CODE},
    {LW_CARRIES_CATALOG, EVERY_BIT, LW_CODE, 0, LW_T_TYPE_CODE}};
static const lw_case record_value_cases[] = {
    {LW_RECORD_OBJECT, EVERY_BIT, LW_U32, 0, LW_NO_TABLE},  {LW_RECORD_LIST, EVERY_BIT, LW_ROWS, 0, LW_T_ITEM},
    {LW_RECORD_NUMBER, EVERY_BIT, LW_U32, 0, LW_NO_TABLE},  {LW_RECORD_BYTES, EVERY_BIT, LW_SPAN, 0, LW_NO_TABLE},
    {LW_RECORD_REFERENCE, EVERY_BIT, LW_U32, 0, LW_NO_TABLE}, {LW_RECORD_TOKEN, EVERY_BIT, LW_U32, 0, LW_NO_TABLE}};
static const lw_case type_a_cases[] = {
    {LW_TYPE_NUMERIC, EVERY_BIT, LW_U32, 0, LW_NO_TABLE},  {LW_TYPE_ENUM, EVERY_BIT, LW_U32, 0, LW_NO_TABLE},
    {LW_TYPE_STRING, EVERY_BIT, LW_U32, 0, LW_NO_TABLE},   {LW_TYPE_ARRAY, EVERY_BIT, LW_U32, 0, LW_NO_TABLE},
    {LW_TYPE_FUNCTION, EVERY_BIT, LW_U32, 0, LW_NO_TABLE}, {LW_TYPE_MEASURE, EVERY_BIT, LW_CODE, 0, LW_T_MEASURE_FLAVOR},
    {LW_TYPE_REFNUM, EVERY_BIT, LW_CODE, 0, LW_T_REFNUM_KIND}, {LW_TYPE_POINTER, EVERY_BIT, LW_U32, 0, LW_NO_TABLE},
    {LW_TYPE_TYPEDEF, EVERY_BIT, LW_U32, 0, LW_NO_TABLE},  {LW_TYPE_POLY, EVERY_BIT, LW_U32, 0, LW_NO_TABLE},
    {LW_TYPE_TAG, EVERY_BIT, LW_U32, 0, LW_NO_TABLE},      {LW_TYPE_BLOCK, EVERY_BIT, LW_U32, 0, LW_NO_TABLE},
    {LW_TYPE_BLOCK_OF, EVERY_BIT, LW_U32, 0, LW_NO_TABLE}, {LW_TYPE_HOLDER, EVERY_BIT, LW_U32, 0, LW_NO_TABLE},
    {LW_TYPE_UNIT, EVERY_BIT, LW_U32, 0, LW_NO_TABLE}};
static const lw_case type_b_cases[] = {
    {LW_TYPE_FUNCTION, EVERY_BIT, LW_U32, 0, LW_NO_TABLE}, {LW_TYPE_REFNUM, EVERY_BIT, LW_U32, 0, LW_NO_TABLE},
    {LW_TYPE_TYPEDEF, EVERY_BIT, LW_ROW, 0, LW_T_TYPE},    {LW_TYPE_TAG, EVERY_BIT, LW_U32, 0, LW_NO_TABLE},
    {LW_TYPE_BLOCK_OF, EVERY_BIT, LW_U32, 0, LW_NO_TABLE}};
static const lw_case type_c_cases[] = {{LW_TYPE_FUNCTION, EVERY_BIT, LW_U32, 0, LW_NO_TABLE}};
static const lw_case link_part_value_cases[] = {
    {LW_LINK_NAME, EVERY_BIT, LW_ROWS, 0, LW_T_TEXT},     {LW_LINK_PATH, EVERY_BIT, LW_FOURCC, 0, LW_NO_TABLE},
    {LW_LINK_NUMBER, EVERY_BIT, LW_U32, 0, LW_NO_TABLE},  {LW_LINK_WORDS, EVERY_BIT, LW_ROWS, 0, LW_T_WORD}};
static const lw_case link_part_bytes_cases[] = {
    {LW_LINK_PATH, EVERY_BIT, LW_SPAN, 0, LW_NO_TABLE}, {LW_LINK_TEXT, EVERY_BIT, LW_TEXT, 0, LW_T_UTF8_TEXT}};
static const lw_case text_block_value_cases[] = {
    {LW_TEXT_PATH, EVERY_BIT, LW_U32, 0, LW_NO_TABLE}, {LW_TEXT_BOOKMARKS, EVERY_BIT, LW_U32, 0, LW_NO_TABLE}};
static const lw_case number_block_value_cases[] = {{LW_NUMBERS_ZEROS, EVERY_BIT, LW_U32, 0, LW_NO_TABLE}};
static const lw_case node_what_cases[] = {
    {LW_NODE_PRIMITIVE, EVERY_BIT, LW_CODE, 0, LW_T_PRIMITIVE},   {LW_NODE_SUB_VI, EVERY_BIT, LW_ROW, 0, LW_T_LINK},
    {LW_NODE_STRUCTURE, EVERY_BIT, LW_ROW, 0, LW_T_STRUCTURE},    {LW_NODE_CONSTANT, EVERY_BIT, LW_ROW, 0, LW_T_CONSTANT},
    {LW_NODE_PANEL_TERMINAL, EVERY_BIT, LW_ROW, 0, LW_T_CONTROL}, {LW_NODE_BORDER, EVERY_BIT, LW_ROW, 0, LW_T_TERMINAL},
    {LW_NODE_XNODE, EVERY_BIT, LW_ROW, 0, LW_T_IMAGE},            {LW_NODE_VARIABLE, EVERY_BIT, LW_ROW, 0, LW_T_LINK}};
static const lw_case wire_type_code_cases[] = {{LW_WIRE_TYPE, LW_WIRE_TYPE, LW_CODE, 0, LW_T_TYPE_CODE}};
static const lw_case wire_dimensions_cases[] = {{LW_WIRE_DIMENSIONS, LW_WIRE_DIMENSIONS, LW_U8, 0, LW_NO_TABLE}};
static const lw_case primitive_terminal_id_cases[] = {
    {0, EVERY_BIT, LW_CODE, 0, LW_T_PRIMITIVE}, {1, EVERY_BIT, LW_U32, 0, LW_NO_TABLE}};

#define file_FIELDS(F, N, R, E, P, X)                                                                  \
  F(lw_file, kind, LW_FOURCC, 0, LW_NO_TABLE, "LVIN a VI, LVCC a control, LVAR a library, LMNU a menu") \
  F(lw_file, creator, LW_FOURCC, 0, LW_NO_TABLE, "the program that wrote the file")           \
  F(lw_file, format, LW_U16, 0, LW_NO_TABLE, "the format version word of the header")        \
  E(lw_file, wrapper, LW_U16, 0, LW_NO_TABLE, "lw_wrapper: what the RSRC image was found inside") \
  F(lw_file, image_at, LW_U32, 0, LW_NO_TABLE, "where the RSRC image starts in the bytes lw_parse was given: 0 unwrapped, the niVI chunk's data in a PNG (its length the big-endian u32 at image_at - 8), 0 for a nested document")

#define section_FIELDS(F, N, R, E, P, X)                                                               \
  F(lw_section, tag, LW_FOURCC, 2, LW_T_TAG, "the block the section belongs to")          \
  F(lw_section, id, LW_I32, 1, LW_NO_TABLE, "the section id within its block")               \
  F(lw_section, name, LW_TEXT, 0, LW_T_UTF8_TEXT, "empty when the section has none") \
  F(lw_section, data_order, LW_U32, 0, LW_NO_TABLE, "its place among the sections in the data area") \
  X(lw_section, name_order, "name_order", LW_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_NULLABLE, NULL, NO_CASES, "its place in the name table; LW_NONE when unnamed") \
  F(lw_section, compressed, LW_BOOL, 0, LW_NO_TABLE, "1 when stored as a big-endian u32, the inflated length, and a zlib stream")        \
  F(lw_section, body_table, LW_TABLE, 0, LW_NO_TABLE, "the table that holds the head row")  \
  X(lw_section, body, "body", LW_ROW, 0, LW_NO_TABLE, NULL, 0, "body_table", CASES(section_body_cases), "the head row; for LW_T_FILE the section's place among the sections of the document that hold a file")

#define opaque_FIELDS(F, N, R, E, P, X) \
  F(lw_opaque, bytes, LW_UNDECODED, 0, LW_NO_TABLE, "the body of the section")

#define deviation_FIELDS(F, N, R, E, P, X)                                                             \
  E(lw_deviation, rule, LW_CODE, 0, LW_T_RULE, "the rule the file breaks")                   \
  F(lw_deviation, table, LW_TABLE, 0, LW_NO_TABLE, "the table of the row the rule applies to") \
  X(lw_deviation, row, "row", LW_ROW, 0, LW_NO_TABLE, NULL, 0, "table", NO_CASES, "that row")                                    \
  F(lw_deviation, bytes, LW_SPAN, 0, LW_NO_TABLE, "what the file holds in place of what the rule implies")

#define word_FIELDS(F, N, R, E, P, X) F(lw_word, value, LW_U32, 0, LW_NO_TABLE, "a number")

#define text_FIELDS(F, N, R, E, P, X) F(lw_text, text, LW_TEXT, 0, LW_T_UTF8_TEXT, "one text of a list a stored row owns")

#define heap_FIELDS(F, N, R, E, P, X)                                                                  \
  P(lw_heap, section, 0, "the BDHb or FPHb section")                   \
  R(lw_heap, records, "its records in file order")                              \
  F(lw_heap, tail, LW_UNDECODED, 0, LW_NO_TABLE, "what follows the last record that could be framed")

#define record_FIELDS(F, N, R, E, P, X)                                                                \
  F(lw_record, end, LW_U32, 0, LW_NO_TABLE, "one past the last row inside its scope")        \
  F(lw_record, id, LW_U16, 0, LW_NO_TABLE, "the 10-bit id: page in bits 8-9. Its row of LW_T_ATTRIBUTE, if any, has the key (space << 16) | id, the space being the lw_id_space of its shape and form; an LW_RECORD_OBJECT's id is in none of them")                \
  E(lw_record, shape, LW_U8, 0, LW_NO_TABLE, "lw_record_shape")                              \
  E(lw_record, form, LW_U8, 0, LW_NO_TABLE, "lw_record_form bits")                           \
  X(lw_record, value, "value", LW_U32, 0, LW_NO_TABLE, NULL, 0, "shape", CASES(record_value_cases), "by shape. The bytes of an LW_RECORD_BYTES record are undecoded when its id has no row of LW_T_ATTRIBUTE or one of value kind LW_VALUE_UNKNOWN or LW_VALUE_NUMBER, and those of a defaultData record (0x25a) as lw_coverage.undecoded says")                                    \
  F(lw_record, extent, LW_U32, 0, LW_NO_TABLE, "by shape")

#define item_FIELDS(F, N, R, E, P, X)                                                                  \
  F(lw_item, value, LW_U32, 0, LW_NO_TABLE, "a number or an oid")                            \
  E(lw_item, kind, LW_U32, 0, LW_NO_TABLE, "lw_item_kind")

#define type_pool_FIELDS(F, N, R, E, P, X)                                                             \
  P(lw_type_pool, section, 0, "the section that holds the pool")      \
  R(lw_type_pool, types, "the pool in pool order")                                \
  F(lw_type_pool, nested_count, LW_U32, 0, LW_NO_TABLE, "base types nested inside typedefs after the pool") \
  R(lw_type_pool, top, "the top-level list, each a type index")                   \
  E(lw_type_pool, grammar, LW_U32, 0, LW_NO_TABLE, "lw_type_grammar")

#define type_FIELDS(F, N, R, E, P, X)                                                                  \
  F(lw_type, code, LW_CODE, 0, LW_T_TYPE_CODE, "the type code")                              \
  F(lw_type, flags, LW_U8, 0, LW_NO_TABLE, "the flag byte without the has-label bit")        \
  E(lw_type, shape, LW_U8, 0, LW_NO_TABLE, "lw_type_shape")                                  \
  F(lw_type, has_label, LW_BOOL, 0, LW_NO_TABLE, "1 when the type carries a label, which may be empty: its flags byte says so apart from the label's length")            \
  F(lw_type, label, LW_TEXT, 0, LW_T_UTF8_TEXT, "the label the type carries; empty when it has none")                           \
  X(lw_type, a, "a", LW_U32, 0, LW_NO_TABLE, NULL, 0, "shape", CASES(type_a_cases), "by shape")                                          \
  X(lw_type, b, "b", LW_U32, 0, LW_NO_TABLE, NULL, 0, "shape", CASES(type_b_cases), "by shape")                                          \
  X(lw_type, c, "c", LW_U32, 0, LW_NO_TABLE, NULL, 0, "shape", CASES(type_c_cases), "by shape")                                          \
  R(lw_type, words, "by shape")                                                   \
  R(lw_type, texts, "by shape")                                                   \
  R(lw_type, extra, "by shape")                                                   \
  F(lw_type, rest, LW_UNDECODED, 0, LW_NO_TABLE, "the part of the body not read")

#define type_map_FIELDS(F, N, R, E, P, X)                                                              \
  P(lw_type_map, section, 0, "the TM80 section")                       \
  E(lw_type_map, form, LW_U32, 0, LW_NO_TABLE, "lw_type_map_form")                           \
  P(lw_type_map, pool, 0, "the pool its entries index")              \
  F(lw_type_map, first, LW_U32, 0, LW_NO_TABLE, "indexed form: the top-level position of its first entry") \
  R(lw_type_map, entries, "its entries")

#define type_map_entry_FIELDS(F, N, R, E, P, X)                                                        \
  F(lw_type_map_entry, type, LW_U32, 0, LW_NO_TABLE, "top-level position or type index, by form") \
  E(lw_type_map_entry, flags, LW_U32, 0, LW_NO_TABLE, "lw_type_map_flags")

#define heap_types_FIELDS(F, N, R, E, P, X)                                                            \
  P(lw_heap_types, section, 0, "the DTHP section")                     \
  E(lw_heap_types, form, LW_U32, 0, LW_NO_TABLE, "lw_heap_types_form")                       \
  F(lw_heap_types, a, LW_U32, 0, LW_NO_TABLE, "by form")                                     \
  F(lw_heap_types, b, LW_U32, 0, LW_NO_TABLE, "by form")                                     \
  P(lw_heap_types, pool, 0, "the section's own pool, or LW_NONE")    \
  R(lw_heap_types, words, "by form")                                              \
  F(lw_heap_types, rest, LW_UNDECODED, 0, LW_NO_TABLE, "the part of the body not read")

#define data_space_FIELDS(F, N, R, E, P, X)                                                            \
  P(lw_data_space, section, 0, "the DFDS section")                     \
  R(lw_data_space, slots, "its default values")                              \
  F(lw_data_space, rest, LW_UNDECODED, 0, LW_NO_TABLE, "what follows the last value measured")

#define data_slot_FIELDS(F, N, R, E, P, X)                                                             \
  P(lw_data_slot, entry, 0, "the entry it is the value of")     \
  F(lw_data_slot, before, LW_UNDECODED, 0, LW_NO_TABLE, "bytes between the previous value and this one") \
  F(lw_data_slot, value, LW_SPAN, 0, LW_NO_TABLE, "the flattened value; for a cluster entry that stores only some of its members, those members flattened end to end")

#define link_list_FIELDS(F, N, R, E, P, X)                                                             \
  P(lw_link_list, section, 0, "the LIvi, LIbd, LIfp or LIds section")  \
  F(lw_link_list, version, LW_U16, 0, LW_NO_TABLE, "the list's version word")                \
  F(lw_link_list, has_library, LW_BOOL, 0, LW_NO_TABLE, "1 when qualified_name and words are present") \
  F(lw_link_list, root, LW_FOURCC, 0, LW_NO_TABLE, "the root four characters")               \
  F(lw_link_list, qualified_name, LW_TEXT, 0, LW_T_UTF8_TEXT, "the file's own qualified name: the libraries that own it, outermost first, then its name, joined by ':'") \
  R(lw_link_list, words, "numbers whose role is not known")                        \
  R(lw_link_list, links, "its dependencies")                                      \
  F(lw_link_list, rest, LW_UNDECODED, 0, LW_NO_TABLE, "what follows the last link read")

#define link_FIELDS(F, N, R, E, P, X)                                                                  \
  F(lw_link, kind, LW_FOURCC, 0, LW_NO_TABLE, "the link kind")                            \
  R(lw_link, parts, "its whole body in file order")

#define link_part_FIELDS(F, N, R, E, P, X)                                                             \
  E(lw_link_part, kind, LW_U16, 0, LW_NO_TABLE, "lw_link_part_kind")                         \
  E(lw_link_part, slot, LW_U16, 0, LW_NO_TABLE, "lw_link_slot")                              \
  X(lw_link_part, value, "value", LW_U32, 0, LW_NO_TABLE, NULL, 0, "kind", CASES(link_part_value_cases), "by kind")                                  \
  F(lw_link_part, extent, LW_U32, 0, LW_NO_TABLE, "by kind")                                 \
  X(lw_link_part, bytes, "bytes", LW_SPAN, 0, LW_NO_TABLE, NULL, 0, "kind", CASES(link_part_bytes_cases), "by kind: a path's body, or a text") \
  F(lw_link_part, skipped, LW_UNDECODED, 0, LW_NO_TABLE, "bytes the grammar steps over")

#define fault_FIELDS(F, N, R, E, P, X)                                                                 \
  P(lw_fault, section, 0, "the section that could not be decoded")     \
  F(lw_fault, at, LW_U32, 0, LW_NO_TABLE, "offset in the section's inflated body: as lw_fault_reason says, else 0") \
  E(lw_fault, reason, LW_U32, 0, LW_NO_TABLE, "lw_fault_reason")

#define object_FIELDS(F, N, R, E, P, X)                                                                \
  F(lw_object, oid, LW_U32, 1, LW_NO_TABLE, "the object id")                                 \
  P(lw_object, record, 0, "the record that opens it")                   \
  P(lw_object, parent, 0, "its parent, or LW_NONE at the root")         \
  F(lw_object, end, LW_U32, 0, LW_NO_TABLE, "one past its last descendant")                  \
  X(lw_object, class_code, "class_code", LW_CODE, 0, LW_T_CLASS, NULL, 0, "heap", NO_CASES, "its class")                              \
  E(lw_object, heap, LW_U8, 0, LW_NO_TABLE, "lw_heap_kind")                                  \
  E(lw_object, role, LW_U8, 0, LW_NO_TABLE, "lw_class_role")                                 \
  E(lw_object, flags, LW_U32, 0, LW_NO_TABLE, "its objFlags attribute; lw_object_flags names the bits whose meaning is known")                      \
  N(lw_object, bounds[0], "left", LW_I32, 0, LW_NO_TABLE, "left edge")                       \
  N(lw_object, bounds[1], "top", LW_I32, 0, LW_NO_TABLE, "top edge")                         \
  N(lw_object, bounds[2], "right", LW_I32, 0, LW_NO_TABLE, "right edge")                     \
  N(lw_object, bounds[3], "bottom", LW_I32, 0, LW_NO_TABLE, "bottom edge")                   \
  F(lw_object, has_bounds, LW_BOOL, 0, LW_NO_TABLE, "1 when the file records bounds for it; they may be empty, as a wire's are")            \
  X(lw_object, carries, "carries", LW_U8, 0, LW_NO_TABLE, NULL, 0, "carries_basis", CASES(carries_cases), "the kind of data it holds or shows: a key of LW_T_TYPE_CODE when carries_basis says how it is known, else 0") \
  E(lw_object, carries_basis, LW_U8, 0, LW_NO_TABLE, "lw_carries_basis: how `carries` is known") \
  F(lw_object, depth, LW_U32, 0, LW_NO_TABLE, "how many objects enclose it") \
  F(lw_object, label, LW_TEXT, 0, LW_T_UTF8_TEXT, "text as the file holds it, in the code page of the machine that saved it: the text of its own text record (opcode 0x22), as a label object holds, else, for a label that instead names a TRec section by its number attribute 0x12d (LabVIEW 8.5 and earlier), that section's one run, else, for a node, its label child's; empty when none, and when the TRec section holds no run or more than one") \
  P(lw_object, type, 0, "its type, or LW_NONE")                           \
  X(lw_object, colors[0], "background", LW_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_NULLABLE, NULL, NO_CASES, "0x00RRGGBB or LW_NONE")     \
  X(lw_object, colors[1], "foreground", LW_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_NULLABLE, NULL, NO_CASES, "0x00RRGGBB or LW_NONE: the fgColor attribute (0x6f), not the color of a label's text, which is lw_text_run.color")     \
  X(lw_object, colors[2], "content", LW_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_NULLABLE, NULL, NO_CASES, "0x00RRGGBB or LW_NONE")        \
  X(lw_object, colors[3], "chrome", LW_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_NULLABLE, NULL, NO_CASES, "0x00RRGGBB or LW_NONE")

#define reference_FIELDS(F, N, R, E, P, X)                                                             \
  P(lw_reference, owner, 0, "the object that refers")                   \
  P(lw_reference, record, 0, "the record that refers")                  \
  F(lw_reference, target_oid, LW_U32, 0, LW_NO_TABLE, "the oid it names")                    \
  P(lw_reference, target, 0, "the object with that oid, or LW_NONE")    \
  F(lw_reference, kind, LW_U32, 0, LW_NO_TABLE, "the record's id")

#define extent_FIELDS(F, N, R, E, P, X)                                                                \
  F(lw_extent, table, LW_TABLE, 0, LW_NO_TABLE, "the table of the stored row")               \
  X(lw_extent, field, "field", LW_U16, 0, LW_NO_TABLE, NULL, LW_FIELD_NULLABLE, NULL, NO_CASES, "index into lw_describe(table)->fields, or LW_NO_FIELD for the row as a whole")                                     \
  X(lw_extent, row, "row", LW_ROW, 0, LW_NO_TABLE, NULL, 0, "table", NO_CASES, "the stored row")                                \
  F(lw_extent, at, LW_U32, 0, LW_NO_TABLE, "where it starts in the inflated emission")       \
  F(lw_extent, len, LW_U32, 0, LW_NO_TABLE, "how many bytes it takes")

#define node_FIELDS(F, N, R, E, P, X) \
  P(lw_node, object, SORTED, "the object") \
  E(lw_node, kind, LW_U32, 0, LW_NO_TABLE, "lw_node_kind") \
  X(lw_node, what, "what", LW_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_NULLABLE, "kind", CASES(node_what_cases), "by kind: a primResID, or a row of LW_T_LINK, LW_T_STRUCTURE, LW_T_CONSTANT, LW_T_CONTROL, LW_T_TERMINAL or LW_T_IMAGE; LW_NONE when none") \
  F(lw_node, variant, LW_U32, 0, LW_NO_TABLE, "for a primitive, the word that selects which of its forms is drawn, 0 when it has one form; 0 for other kinds") \
  E(lw_node, border, LW_U32, 0, LW_NO_TABLE, "for a border node, which data it works on; LW_BORDER_OTHER for other kinds") \
  P(lw_node, frame, 0, "the frame that most closely encloses it; for a node with `inside`, it may be a frame of that node's inner diagram") \
  P(lw_node, inside, 0, "the node whose own inner diagram it is part of, or LW_NONE. Being inside one does not hide a node") \
  R(lw_node, terminals, "its terminals, in the order it holds them") \
  F(lw_node, text, LW_TEXT, 0, LW_T_UTF8_TEXT, "foreign call: the symbol called") \
  F(lw_node, path, LW_SPAN, 0, LW_NO_TABLE, "foreign call: the library, as a path body") \
  E(lw_node, path_base, LW_U32, 0, LW_NO_TABLE, "lw_path_base of path") \
  R(lw_node, path_parts, "the components of path, outermost first") \
  P(lw_node, diagram, 0, "the root of the heap it is in")

#define terminal_FIELDS(F, N, R, E, P, X) \
  P(lw_terminal, object, 0, "the terminal's object: the one wire ends name") \
  P(lw_terminal, node, SORTED, "the node that owns it") \
  F(lw_terminal, index, LW_U32, 0, LW_NO_TABLE, "its place among the node's terminals; of a sub-VI call, the slot of the callee's connector pane it stands for. Where the callee's slot is unused, the terminal mostly has an empty name and the void type") \
  P(lw_terminal, wire, 0, "the wire attached to it, or LW_NONE") \
  P(lw_terminal, stands_for, 0, "the object its dcoRef names, or LW_NONE") \
  P(lw_terminal, type, 0, "its object's type, else that of the part that draws it (its first child); LW_NONE when neither records one. Of a call's terminal of a class, the class on the caller's wire, which may differ from the class the callee's pane slot declares") \
  E(lw_terminal, direction, LW_U8, 0, LW_NO_TABLE, "lw_direction: a sink for an indicator or by LW_OBJECT_SINK; a source for a control or by bit 0x1 of part_flags; a sink by LW_OBJECT_INPUT; a source for a constant; a sink when part_flags is not 0; a source when the one end of its wire not a sink; else unknown") \
  E(lw_terminal, role, LW_U8, 0, LW_NO_TABLE, "lw_terminal_role") \
  E(lw_terminal, flags, LW_U8, 0, LW_NO_TABLE, "lw_terminal_flags") \
  F(lw_terminal, reserved, LW_U8, 0, LW_NO_TABLE, "zero") \
  P(lw_terminal, pair, 0, "the terminal it works with, or LW_NONE") \
  P(lw_terminal, frame, 0, "the frame it faces: the inner side's frame on a structure's border, else its node's frame") \
  P(lw_terminal, border, 0, "the border object of a structure it is one side of, or LW_NONE") \
  E(lw_terminal, part_flags, LW_U32, 0, LW_NO_TABLE, "the objFlags of the part that draws it, 0 when it has none") \
  X(lw_terminal, glyph, "glyph", LW_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_NULLABLE, NULL, NO_CASES, "the code of the picture drawn for it (its termBMPs attribute, else its part's, else its border object's); LW_NONE when none") \
  F(lw_terminal, name, LW_TEXT, 0, LW_T_UTF8_TEXT, "the name of the cluster member or parameter it carries; empty when none") \
  N(lw_terminal, attach[0], "attach_x", LW_I32, 0, LW_NO_TABLE, "diagram coordinates: the center of the rect (a shift register's moved 4 toward the inside of its loop), else for a built-in function's terminal the catalog point on its icon; it need not be where a wire is drawn to") \
  N(lw_terminal, attach[1], "attach_y", LW_I32, 0, LW_NO_TABLE, "diagram coordinates: as attach_x") \
  N(lw_terminal, rect[0], "left", LW_I32, 0, LW_NO_TABLE, "left edge of the terminal") \
  N(lw_terminal, rect[1], "top", LW_I32, 0, LW_NO_TABLE, "top edge of the terminal") \
  N(lw_terminal, rect[2], "right", LW_I32, 0, LW_NO_TABLE, "right edge of the terminal") \
  N(lw_terminal, rect[3], "bottom", LW_I32, 0, LW_NO_TABLE, "bottom edge of the terminal")

#define wire_FIELDS(F, N, R, E, P, X) \
  P(lw_wire, object, SORTED, "the signal") \
  X(lw_wire, type_code, "type_code", LW_CODE, 0, LW_T_TYPE_CODE, NULL, 0, "known", CASES(wire_type_code_cases), "what flows, as the wire records it; for a scalar code, with dimensions, the whole type, all there is when type and net_type are LW_NONE") \
  X(lw_wire, dimensions, "dimensions", LW_U8, 0, LW_NO_TABLE, NULL, 0, "known", CASES(wire_dimensions_cases), "array dimensions around that type") \
  E(lw_wire, fidelity, LW_U8, 0, LW_NO_TABLE, "lw_route_fidelity") \
  E(lw_wire, known, LW_U8, 0, LW_NO_TABLE, "lw_wire_known") \
  F(lw_wire, depth, LW_U8, 0, LW_NO_TABLE, "the depth the wire records beside its type code") \
  N(lw_wire, reserved[0], "reserved0", LW_U8, 0, LW_NO_TABLE, "zero") \
  N(lw_wire, reserved[1], "reserved1", LW_U8, 0, LW_NO_TABLE, "zero") \
  N(lw_wire, reserved[2], "reserved2", LW_U8, 0, LW_NO_TABLE, "zero") \
  P(lw_wire, type, 0, "what flows, taken from its ends, the source first, each end's object typed as lw_terminal.type is; LW_NONE when no end has a type that fits the wire") \
  P(lw_wire, frame, 0, "the frame that most closely encloses it") \
  P(lw_wire, inside, 0, "the node whose own inner diagram it is part of, or LW_NONE") \
  F(lw_wire, net, LW_U32, 0, LW_NO_TABLE, "a number shared by the wires that carry one value: wires joined through tunnels and wires that meet at a point or on a terminal, but not through a terminal with LW_TERMINAL_AUTO_INDEX, nor at a point on one") \
  P(lw_wire, net_type, 0, "what flows through the net, taken from any wire of it that says, else from the end that drives one of its wires, else from any end; LW_NONE when nothing says") \
  F(lw_wire, net_carries, LW_CODE, 0, LW_T_TYPE_CODE, "the kind of data in the net when no type row says, as lw_object.carries of the terminal that drives it; 0 when unknown") \
  N(lw_wire, net_reserved[0], "net_reserved0", LW_U8, 0, LW_NO_TABLE, "zero") \
  N(lw_wire, net_reserved[1], "net_reserved1", LW_U8, 0, LW_NO_TABLE, "zero") \
  N(lw_wire, net_reserved[2], "net_reserved2", LW_U8, 0, LW_NO_TABLE, "zero") \
  E(lw_wire, net_flags, LW_U32, 0, LW_NO_TABLE, "lw_net_flags") \
  P(lw_wire, source, 0, "the end that drives it: its one end not a sink, else its one source end; LW_NONE when neither") \
  R(lw_wire, ends, "its ends in record order") \
  R(lw_wire, segments, "its straight runs")

#define wire_end_FIELDS(F, N, R, E, P, X) \
  P(lw_wire_end, wire, 0, "the wire") \
  P(lw_wire_end, terminal, 0, "the terminal it names, or LW_NONE") \
  P(lw_wire_end, object, 0, "the object it names, or LW_NONE") \
  F(lw_wire_end, oid, LW_U32, 0, LW_NO_TABLE, "the oid it names") \
  P(lw_wire_end, type, 0, "what this end says flows, read as the wire's type is; LW_NONE when it says nothing that fits the wire") \
  E(lw_wire_end, has, LW_U32, 0, LW_NO_TABLE, "which of anchor and meets are known") \
  N(lw_wire_end, anchor[0], "anchor_left", LW_I32, 0, LW_NO_TABLE, "left edge of the thing the end is on: the node's icon, the structure's border piece, the constant") \
  N(lw_wire_end, anchor[1], "anchor_top", LW_I32, 0, LW_NO_TABLE, "top edge of the thing the end is on") \
  N(lw_wire_end, anchor[2], "anchor_right", LW_I32, 0, LW_NO_TABLE, "right edge of the thing the end is on") \
  N(lw_wire_end, anchor[3], "anchor_bottom", LW_I32, 0, LW_NO_TABLE, "bottom edge of the thing the end is on") \
  N(lw_wire_end, meets[0], "meets_left", LW_I32, 0, LW_NO_TABLE, "left edge of the small box on it where the wire arrives") \
  N(lw_wire_end, meets[1], "meets_top", LW_I32, 0, LW_NO_TABLE, "top edge of the small box where the wire arrives") \
  N(lw_wire_end, meets[2], "meets_right", LW_I32, 0, LW_NO_TABLE, "right edge of the small box where the wire arrives") \
  N(lw_wire_end, meets[3], "meets_bottom", LW_I32, 0, LW_NO_TABLE, "bottom edge of the small box where the wire arrives") \
  P(lw_wire_end, segment, 0, "the segment whose point is this end's drawn end, or LW_NONE") \
  F(lw_wire_end, segment_point, LW_U32, 0, LW_NO_TABLE, "0 when that point is the segment's `from`, 1 when it is its `to`") \
  E(lw_wire_end, placed, LW_U32, 0, LW_NO_TABLE, "lw_end_placement: how the wire's drawn end at this end was placed") \
  N(lw_wire_end, heading[0], "heading_x", LW_I32, 0, LW_NO_TABLE, "x step of -1, 0 or 1 of the direction the wire travels as it arrives here") \
  N(lw_wire_end, heading[1], "heading_y", LW_I32, 0, LW_NO_TABLE, "y step of -1, 0 or 1 of the direction the wire travels as it arrives here")

#define wire_segment_FIELDS(F, N, R, E, P, X) \
  N(lw_wire_segment, from[0], "from_x", LW_I32, 0, LW_NO_TABLE, "diagram coordinates") \
  N(lw_wire_segment, from[1], "from_y", LW_I32, 0, LW_NO_TABLE, "diagram coordinates") \
  N(lw_wire_segment, to[0], "to_x", LW_I32, 0, LW_NO_TABLE, "diagram coordinates") \
  N(lw_wire_segment, to[1], "to_y", LW_I32, 0, LW_NO_TABLE, "diagram coordinates") \
  E(lw_wire_segment, from_junction, LW_U16, 0, LW_NO_TABLE, "lw_junction at from") \
  E(lw_wire_segment, to_junction, LW_U16, 0, LW_NO_TABLE, "lw_junction at to")

#define structure_FIELDS(F, N, R, E, P, X) \
  P(lw_structure, object, SORTED, "the object") \
  E(lw_structure, kind, LW_U32, 0, LW_NO_TABLE, "lw_structure_kind") \
  R(lw_structure, frames, "its frames in order") \
  P(lw_structure, shown, 0, "the frame the diagram shows, or LW_NONE; a flat sequence shows all its frames, whatever this names. Whether an object is drawn, its lw_draw rows alone say") \
  P(lw_structure, default_frame, 0, "the frame taken when no case matches, or LW_NONE") \
  F(lw_structure, label, LW_TEXT, 0, LW_T_UTF8_TEXT, "what its selector label shows; empty when it has none. The case frames of files saved by LabVIEW 8 and 9 hold no selector values in the form the library reads; for them this label, the shown frame's selector, is all that is decoded")

#define frame_FIELDS(F, N, R, E, P, X) \
  P(lw_frame, object, 0, "the object") \
  P(lw_frame, structure, SORTED, "the structure; LW_NONE for the top frame of a diagram") \
  F(lw_frame, index, LW_U32, 0, LW_NO_TABLE, "its place among the structure's frames") \
  R(lw_frame, ranges, "the selector values that choose it") \
  E(lw_frame, flags, LW_U32, 0, LW_NO_TABLE, "lw_frame_flags")

#define case_range_FIELDS(F, N, R, E, P, X) \
  F(lw_case_range, low, LW_I32, 0, LW_NO_TABLE, "low end") \
  F(lw_case_range, high, LW_I32, 0, LW_NO_TABLE, "high end") \
  E(lw_case_range, low_bound, LW_U8, 0, LW_NO_TABLE, "lw_bound") \
  E(lw_case_range, high_bound, LW_U8, 0, LW_NO_TABLE, "lw_bound") \
  E(lw_case_range, text_form, LW_U16, 0, LW_NO_TABLE, "lw_case_text") \
  F(lw_case_range, text, LW_TEXT, 0, LW_T_UTF8_TEXT, "the string, or the low end of a range of strings") \
  F(lw_case_range, high_text, LW_TEXT, 0, LW_T_UTF8_TEXT, "the high end of a range of strings; empty for a single string") \
  F(lw_case_range, order, LW_U32, 0, LW_NO_TABLE, "its place in the structure's list of ranges as the file holds it")

#define constant_FIELDS(F, N, R, E, P, X) \
  P(lw_constant, object, 0, "the constant node's object, which has no bounds while exactly one of its children has; for the k-th member of a cluster with an object, the object that the k-th reference of the member list (0x55) of its first cluster display (class 0x53) names; for the default value of a control, the control's data container (its lw_control.object); LW_NONE for an element of an array and for a member of a cluster that has no object") \
  P(lw_constant, type, 0, "its type, or LW_NONE") \
  E(lw_constant, kind, LW_U8, 0, LW_NO_TABLE, "lw_constant_kind") \
  F(lw_constant, reserved, LW_U8, 0, LW_NO_TABLE, "zero") \
  F(lw_constant, reserved2, LW_U16, 0, LW_NO_TABLE, "zero") \
  F(lw_constant, first_shown, LW_U32, 0, LW_NO_TABLE, "for an array: the index of the element its display starts at, the arrayElementValue attribute in the array index group of its array object; 0 when none") \
  F(lw_constant, integer, LW_I64, 0, LW_NO_TABLE, "an integer or boolean value") \
  F(lw_constant, number, LW_F64, 0, LW_NO_TABLE, "a floating-point value; for an extended-precision value (type code 0x0b), the nearest double; raw is exact") \
  F(lw_constant, text, LW_TEXT, 0, LW_T_UTF8_TEXT, "a text or path body") \
  F(lw_constant, raw, LW_SPAN, 0, LW_NO_TABLE, "the flattened value as the file holds it; empty when the file holds it as a number. The file holds one byte 0x00 more after a value whose every byte is zero, for a reason not known; raw leaves that byte out of a value read by its type. A constant with no constValue attribute (0x26c), as files of LabVIEW 8.0 to 9.0 hold them, holds the value of the default data its tdOffset attribute (0x127) names, a 0-based place among the entries of the file's one type map; empty when that entry has no data slot, and the kind is then LW_CONSTANT_TYPE_DEFAULT where the entry has UNSTORED11 (0x800)") \
  F(lw_constant, label, LW_TEXT, 0, LW_T_UTF8_TEXT, "the label shown beside it; empty when none") \
  F(lw_constant, format, LW_TEXT, 0, LW_T_UTF8_TEXT, "how it is shown: the characters its formatStyle attribute packs in a number; empty when none") \
  R(lw_constant, elements, "the elements of an array, or the members of a cluster") \
  R(lw_constant, dims, "the size of each dimension of an array") \
  R(lw_constant, parts, "for a path: its components, outermost first") \
  E(lw_constant, path_base, LW_U32, 0, LW_NO_TABLE, "for a path: lw_path_base") \
  F(lw_constant, reserved3, LW_U32, 0, LW_NO_TABLE, "zero") \
  F(lw_constant, fraction, LW_U64, 0, LW_NO_TABLE, "for a timestamp: the part of a second, in units of 2^-64 s")

#define control_FIELDS(F, N, R, E, P, X) \
  P(lw_control, object, SORTED, "its data container") \
  P(lw_control, display, 0, "the object that draws it, or LW_NONE; its description and tip strip are object texts of it, never of `object`") \
  P(lw_control, type, 0, "its type, or LW_NONE") \
  X(lw_control, pane_index, "pane_index", LW_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_NULLABLE, NULL, NO_CASES, "its slot on the connector pane: the index of its member among the members of the view of lw_summary.connector, the one its conNum attribute (0x044) numbers; 0 when it has no conNum and is the panel's one such control; LW_NONE when its conNum is 255, numbers no member or is shared with another control, when it has no typeDesc attribute (0x13a), and when the connector is no function") \
  F(lw_control, indicator, LW_BOOL, 0, LW_NO_TABLE, "1 for an indicator") \
  E(lw_control, range, LW_U8, 0, LW_NO_TABLE, "lw_range: which of minimum and maximum it has") \
  F(lw_control, reserved, LW_U16, 0, LW_NO_TABLE, "zero") \
  R(lw_control, items, "the items of an enum or ring; of a boolean, the texts of its button (1, 2 or 4 of them). The values of a ring's items are its list 0x1ea (ring_values), one record per item in item order: a number, or for a ring of type DBL (code 0x0a) eight bytes holding the double; a ring without that list has its item indices as values, and an enum never has one") \
  P(lw_control, diagram_terminal, 0, "the node that stands for it on the diagram, or LW_NONE") \
  F(lw_control, minimum, LW_F64, 0, LW_NO_TABLE, "numeric range") \
  F(lw_control, maximum, LW_F64, 0, LW_NO_TABLE, "numeric range") \
  P(lw_control, label, 0, "its label: the label of `display` whose partRole is 16, else that of a child of `object`; LW_NONE when none") \
  P(lw_control, default_value, 0, "its default value: a row of LW_T_CONSTANT whose object is `object`, read by `type`, from its defaultData attribute (0x25a) on `object`, a number or the flattened value; in a file saved before LabVIEW 10.0 without one, from the data slot of the type-map entry its tdOffset attribute (0x127) names, a 0-based place among the entries of the file's one type map. An array within it has no element rows: its elements are in its raw. LW_NONE when the file stores none: its value is then the default value of its type")

#define draw_FIELDS(F, N, R, E, P, X) \
  P(lw_draw, object, 0, "the object drawn") \
  E(lw_draw, flags, LW_U32, 0, LW_NO_TABLE, "lw_draw_flags") \
  E(lw_draw, part, LW_U32, 0, LW_NO_TABLE, "lw_draw_part") \
  N(lw_draw, rect[0], "left", LW_I32, 0, LW_NO_TABLE, "left edge of what is drawn: the object's bounds, except where the flags say the row draws something else of the object") \
  N(lw_draw, rect[1], "top", LW_I32, 0, LW_NO_TABLE, "top edge of what is drawn") \
  N(lw_draw, rect[2], "right", LW_I32, 0, LW_NO_TABLE, "right edge of what is drawn") \
  N(lw_draw, rect[3], "bottom", LW_I32, 0, LW_NO_TABLE, "bottom edge of what is drawn") \
  P(lw_draw, wire, 0, "for a wire-terminal square: the wire whose color it takes; for a wire's signal: that wire; else LW_NONE") \
  X(lw_draw, glyph, "glyph", LW_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_NULLABLE, NULL, NO_CASES, "for a glyph: the code of the picture drawn, as lw_terminal.glyph; else LW_NONE") \
  P(lw_draw, target, 0, "for an arrow: the object it points at; else LW_NONE") \
  N(lw_draw, target_rect[0], "target_left", LW_I32, 0, LW_NO_TABLE, "for an arrow: left edge of what it points at") \
  N(lw_draw, target_rect[1], "target_top", LW_I32, 0, LW_NO_TABLE, "for an arrow: top edge of what it points at") \
  N(lw_draw, target_rect[2], "target_right", LW_I32, 0, LW_NO_TABLE, "for an arrow: right edge of what it points at") \
  N(lw_draw, target_rect[3], "target_bottom", LW_I32, 0, LW_NO_TABLE, "for an arrow: bottom edge of what it points at")

#define link_name_FIELDS(F, N, R, E, P, X) \
  R(lw_link_name, texts, "the name, outermost first; none when the link has no name. Of a link of kind DyOM, the name of the class, whose last part is the last component of the link's path, a name that ends in .lvclass; that component names the class where the link has no name. The method's name is the LW_LINK_TEXT part of slot LW_LINK_SLOT_MEMBER_NAME, which equals the label of the node that calls it")

#define link_path_FIELDS(F, N, R, E, P, X) \
  P(lw_link_path, link, SORTED, "the link") \
  P(lw_link_path, part, 0, "the part that holds the path") \
  E(lw_link_path, base, LW_U32, 0, LW_NO_TABLE, "lw_path_base") \
  R(lw_link_path, parts, "its components, outermost first") \
  F(lw_link_path, in_vi_lib, LW_BOOL, 0, LW_NO_TABLE, "1 when it lies under LabVIEW's own library folder")

#define type_view_FIELDS(F, N, R, E, P, X) \
  P(lw_type_view, resolved, 0, "this type with every type definition around it removed; its own row when it is none") \
  P(lw_type_view, element, 0, "for an array (after resolved): its element; else LW_NONE") \
  R(lw_type_view, members, "for a cluster or a connector pane (after resolved): its members or parameters, in order") \
  E(lw_type_view, flags, LW_U32, 0, LW_NO_TABLE, "lw_type_view_flags") \
  P(lw_type_view, pool, 0, "the pool that holds the type, or LW_NONE: a type index i of that pool, less than its types_count, is row types_first + i of LW_T_TYPE")

#define type_member_FIELDS(F, N, R, E, P, X) \
  P(lw_type_member, type, 0, "its type, or LW_NONE when the index the file holds names no type") \
  E(lw_type_member, flags, LW_U32, 0, LW_NO_TABLE, "lw_parameter_flags: for a parameter of a function, its flag word as the trailer holds it; 0 for a member of a cluster and where the trailer is not read")


#define summary_FIELDS(F, N, R, E, P, X) \
  F(lw_summary, name, LW_TEXT, 0, LW_T_UTF8_TEXT, "the file's name as it records it; empty for a library (LVAR)") \
  F(lw_summary, title, LW_TEXT, 0, LW_T_UTF8_TEXT, "its window title; empty when it has none, and for a library") \
  P(lw_summary, version, 0, "the LabVIEW that saved it, or LW_NONE") \
  R(lw_summary, libraries, "the libraries that own it, outermost first") \
  P(lw_summary, diagram, 0, "the root of its main block diagram, or LW_NONE") \
  P(lw_summary, panel, 0, "the root of its main front panel, or LW_NONE") \
  E(lw_summary, text_encoding, LW_U32, 0, LW_NO_TABLE, "lw_text_encoding: the code page its texts are taken to be in") \
  E(lw_summary, text_encoding_basis, LW_U32, 0, LW_NO_TABLE, "lw_text_encoding_basis: why") \
  P(lw_summary, connector, 0, "the type its CONP section names: for a VI, a function whose parameters, the members of its view, are the slots of the connector pane in order; in a control, a global or a polymorphic VI it is not a function. LW_NONE when it has no CONP section that names a type, and for a library (LVAR)")

#define utf8_text_FIELDS(F, N, R, E, P, X) \
  X(lw_utf8_text, source, "source", LW_SPAN, 1, LW_NO_TABLE, NULL, LW_FIELD_SORTED, NULL, NO_CASES, "the text as the file holds it") \
  F(lw_utf8_text, utf8, LW_TEXT, 0, LW_NO_TABLE, "the same in UTF-8")

#define coverage_FIELDS(F, N, R, E, P, X) \
  P(lw_coverage, section, SORTED, "the section") \
  F(lw_coverage, bytes, LW_U32, 0, LW_NO_TABLE, "the length of its body, inflated; for a section that holds a file, the length of that file's LW_EMIT_INFLATED emission") \
  F(lw_coverage, undecoded, LW_U32, 0, LW_NO_TABLE, "how many of those the library stores without understanding: fields of type LW_UNDECODED, and the bytes of LW_RECORD_BYTES records whose id has no row of LW_T_ATTRIBUTE or a row of value kind LW_VALUE_UNKNOWN or LW_VALUE_NUMBER, and of each defaultData record (attribute 0x25a) from which no control's default value of a kind other than LW_CONSTANT_UNDECODED was read. A value is read only when the walk of its type consumes all of its bytes, the one 0x00 after an all-zero value included; one that reads only in part, as a cluster with a member the library cannot read, is LW_CONSTANT_UNDECODED and all its bytes count. A data slot's value is framed by the data-space walk by its entry's type and does not count. For a section that holds a file, the sum of the inner document's rows, at most `bytes`") \
  F(lw_coverage, stored_at, LW_U32, 0, LW_NO_TABLE, "where its stored bytes start in the bytes lw_parse was given, after the length word; 0 for a document an edit made") \
  F(lw_coverage, stored_len, LW_U32, 0, LW_NO_TABLE, "how many stored bytes it has; 0 for a document an edit made")

#define object_text_FIELDS(F, N, R, E, P, X) \
  P(lw_object_text, object, SORTED, "the object the text belongs to, after the rules that hand a text to the object it describes") \
  E(lw_object_text, kind, LW_U32, 0, LW_NO_TABLE, "lw_object_text_kind") \
  F(lw_object_text, text, LW_TEXT, 0, LW_T_UTF8_TEXT, "the text, of the kind `kind` names")

#define label_FIELDS(F, N, R, E, P, X) \
  P(lw_label, object, SORTED, "the label") \
  P(lw_label, owner, 0, "the object it labels: the label object's parent, never LW_NONE") \
  E(lw_label, flags, LW_U32, 0, LW_NO_TABLE, "lw_label_flags") \
  P(lw_label, font, 0, "the font of its first run, or LW_NONE") \
  R(lw_label, runs, "its font runs") \
  X(lw_label, role, "role", LW_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_NULLABLE, NULL, NO_CASES, "its partRole attribute (0x0df), LW_NONE when it has none: 16 for its owner's label, 82 for its caption, which comes first where an owner has both; LW_NONE mostly on free labels, those a diagram frame or a pane holds. Other values, 11 the commonest, are not yet established")

#define text_run_FIELDS(F, N, R, E, P, X) \
  F(lw_text_run, start, LW_U32, 0, LW_NO_TABLE, "the character the run begins at") \
  P(lw_text_run, font, 0, "its font, or LW_NONE when the run names a font the table lacks") \
  X(lw_text_run, color, "color", LW_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_NULLABLE, NULL, NO_CASES, "its textColor attribute (0x29): 0x00RRGGBB; a value whose high byte is 0x01 is not yet decoded; LW_NONE when absent")

#define named_code_FIELDS(F, N, R, E, P, X) \
  F(lw_named_code, code, LW_U32, 1, LW_NO_TABLE, "the code") \
  F(lw_named_code, name, LW_TEXT, 0, LW_NO_TABLE, "in the catalog pool")

#define primitive_FIELDS(F, N, R, E, P, X) \
  F(lw_primitive, id, LW_U32, 1, LW_NO_TABLE, "the primResID attribute") \
  F(lw_primitive, name, LW_TEXT, 0, LW_NO_TABLE, "in the catalog pool") \
  E(lw_primitive, basis, LW_U32, 0, LW_NO_TABLE, "lw_name_basis: how the name is known")

#define primitive_terminal_FIELDS(F, N, R, E, P, X) \
  X(lw_primitive_terminal, id, "id", LW_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_SORTED, "by_class", CASES(primitive_terminal_id_cases), "a key of LW_T_PRIMITIVE, or a diagram class code when by_class is 1") \
  F(lw_primitive_terminal, terminal, LW_U16, 0, LW_NO_TABLE, "lw_terminal.index") \
  F(lw_primitive_terminal, by_class, LW_BOOL, 0, LW_NO_TABLE, "1 when id is a class code") \
  N(lw_primitive_terminal, size[0], "width", LW_I16, 0, LW_NO_TABLE, "width of the icon") \
  N(lw_primitive_terminal, size[1], "height", LW_I16, 0, LW_NO_TABLE, "height of the icon") \
  N(lw_primitive_terminal, offset[0], "dx", LW_I16, 0, LW_NO_TABLE, "x from the icon's left; INT16_MIN when not measured") \
  N(lw_primitive_terminal, offset[1], "dy", LW_I16, 0, LW_NO_TABLE, "y from the icon's top; INT16_MIN when not measured")

#define tag_FIELDS(F, N, R, E, P, X)                                                                   \
  F(lw_tag, tag, LW_FOURCC, 1, LW_NO_TABLE, "the section tag")                               \
  F(lw_tag, body_table, LW_TABLE_ID, 0, LW_NO_TABLE, "the table that usually holds the head row of a section of this tag; lw_section.body_table is what does") \
  F(lw_tag, reserved, LW_U16, 0, LW_NO_TABLE, "zero")                                        \
  F(lw_tag, name, LW_TEXT, 0, LW_NO_TABLE, "in the catalog pool")                                       \
  F(lw_tag, doc, LW_TEXT, 0, LW_NO_TABLE, "in the catalog pool")

#define class_FIELDS(F, N, R, E, P, X)                                                                 \
  F(lw_class, code, LW_U16, 1, LW_NO_TABLE, "the class code")                                \
  E(lw_class, heap, LW_U8, 2, LW_NO_TABLE, "lw_heap_kind")                                  \
  E(lw_class, role, LW_U8, 0, LW_NO_TABLE, "lw_class_role")                                 \
  E(lw_class, standing, LW_U16, 0, LW_NO_TABLE, "lw_standing")                               \
  F(lw_class, reserved, LW_U16, 0, LW_NO_TABLE, "zero")                               \
  F(lw_class, name, LW_TEXT, 0, LW_NO_TABLE, "as a person reads it") \
  F(lw_class, key, LW_TEXT, 0, LW_NO_TABLE, "as a program names it, lower case with underscores, unique within the heap and unchanged between versions of the library")

#define attribute_FIELDS(F, N, R, E, P, X)                                                             \
  F(lw_attribute, id, LW_U16, 1, LW_NO_TABLE, "the record id")                               \
  E(lw_attribute, space, LW_U16, 2, LW_NO_TABLE, "lw_id_space")                              \
  E(lw_attribute, value, LW_U16, 0, LW_NO_TABLE, "lw_value_kind")                            \
  E(lw_attribute, standing, LW_U16, 0, LW_NO_TABLE, "lw_standing")                           \
  F(lw_attribute, name, LW_TEXT, 0, LW_NO_TABLE, "in the catalog pool")

#define type_code_FIELDS(F, N, R, E, P, X)                                                             \
  F(lw_type_code, code, LW_U8, 1, LW_NO_TABLE, "the type code")                              \
  F(lw_type_code, width, LW_U8, 0, LW_NO_TABLE, "the bytes of one flattened value of the code, big-endian; 0 where the code fixes none") \
  E(lw_type_code, numeric, LW_U8, 0, LW_NO_TABLE, "lw_numeric_kind: what kind of number its values are") \
  E(lw_type_code, family, LW_U8, 0, LW_NO_TABLE, "lw_type_family")                       \
  F(lw_type_code, name, LW_TEXT, 0, LW_NO_TABLE, "in the catalog pool")

#define rule_info_FIELDS(F, N, R, E, P, X)                                                             \
  E(lw_rule_info, rule, LW_U16, 1, LW_NO_TABLE, "lw_rule")                                   \
  X(lw_rule_info, table, "table", LW_TABLE_ID, 0, LW_NO_TABLE, NULL, LW_FIELD_NULLABLE, NULL, NO_CASES, "the table whose rows it applies to; LW_NO_TABLE for a rule every table's rows obey")       \
  F(lw_rule_info, reserved, LW_U32, 0, LW_NO_TABLE, "zero")                                  \
  F(lw_rule_info, name, LW_TEXT, 0, LW_NO_TABLE, "in the catalog pool")                                 \
  F(lw_rule_info, doc, LW_TEXT, 0, LW_NO_TABLE, "in the catalog pool")

#define enum_value_FIELDS(F, N, R, E, P, X)                                                      \
  F(lw_enum_value, type, LW_TEXT, 0, LW_NO_TABLE, "the enumeration, as lw_field.values names it") \
  F(lw_enum_value, name, LW_TEXT, 0, LW_NO_TABLE, "the value without the LW_ prefix, in lower case") \
  F(lw_enum_value, doc, LW_TEXT, 0, LW_NO_TABLE, "the header's comment for the value, or empty") \
  F(lw_enum_value, value, LW_U32, 0, LW_NO_TABLE, "the value; a negative one as its bits") \
  F(lw_enum_value, is_flag, LW_BOOL, 0, LW_NO_TABLE, "1 when the enumeration's values are bits to be combined")

#define text_block_FIELDS(F, N, R, E, P, X) \
  P(lw_text_block, section, 0, "the section") \
  E(lw_text_block, form, LW_U32, 0, LW_NO_TABLE, "lw_text_form") \
  X(lw_text_block, value, "value", LW_U32, 0, LW_NO_TABLE, NULL, 0, "form", CASES(text_block_value_cases), "by form") \
  F(lw_text_block, text, LW_TEXT, 0, LW_T_UTF8_TEXT, "by form") \
  R(lw_text_block, texts, "by form") \
  R(lw_text_block, words, "by form") \
  F(lw_text_block, slack, LW_U32, 0, LW_NO_TABLE, "zero bytes after the text") \
  F(lw_text_block, rest, LW_UNDECODED, 0, LW_NO_TABLE, "what follows")

#define number_block_FIELDS(F, N, R, E, P, X) \
  P(lw_number_block, section, 0, "the section") \
  E(lw_number_block, form, LW_U32, 0, LW_NO_TABLE, "lw_number_form") \
  X(lw_number_block, value, "value", LW_U32, 0, LW_NO_TABLE, NULL, 0, "form", CASES(number_block_value_cases), "by form") \
  R(lw_number_block, words, "the numbers") \
  R(lw_number_block, records, "by form") \
  F(lw_number_block, rest, LW_UNDECODED, 0, LW_NO_TABLE, "by form")

#define number_record_FIELDS(F, N, R, E, P, X) \
  F(lw_number_record, word, LW_U32, 0, LW_NO_TABLE, "the first word: by form") \
  X(lw_number_record, second, "second", LW_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "by form: the second word, role not known, or zero") \
  X(lw_number_record, byte, "byte", LW_U8, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "by form: the byte after the two words, role not known, or zero") \
  E(lw_number_record, scope, LW_U8, 0, LW_NO_TABLE, "by form: the lead, or LW_SCOPE_NONE") \
  F(lw_number_record, reserved, LW_U16, 0, LW_NO_TABLE, "zero")

#define digest_FIELDS(F, N, R, E, P, X) \
  P(lw_digest, section, 0, "the section") \
  E(lw_digest, form, LW_U32, 0, LW_NO_TABLE, "lw_digest_form") \
  F(lw_digest, version, LW_U32, 0, LW_NO_TABLE, "the version word") \
  F(lw_digest, digest, LW_CLASSED, 0, LW_NO_TABLE, "the first 16-byte digest, whose input is not known") \
  F(lw_digest, second, LW_CLASSED, 0, LW_NO_TABLE, "the second 16-byte digest; empty when the section holds one") \
  F(lw_digest, third, LW_CLASSED, 0, LW_NO_TABLE, "the third 16-byte digest; empty when the section holds fewer") \
  F(lw_digest, rest, LW_UNDECODED, 0, LW_NO_TABLE, "what follows the third digest")

#define version_FIELDS(F, N, R, E, P, X) \
  P(lw_version, section, 0, "the section") \
  F(lw_version, version, LW_U32, 0, LW_NO_TABLE, "the version word") \
  F(lw_version, region, LW_U16, 0, LW_NO_TABLE, "the region code") \
  F(lw_version, reserved, LW_U16, 0, LW_NO_TABLE, "zero") \
  F(lw_version, version_text, LW_TEXT, 0, LW_T_UTF8_TEXT, "the version as text") \
  F(lw_version, info_text, LW_TEXT, 0, LW_T_UTF8_TEXT, "the record's second text, after the version text") \
  F(lw_version, rest, LW_UNDECODED, 0, LW_NO_TABLE, "what follows")

#define save_record_FIELDS(F, N, R, E, P, X) \
  P(lw_save_record, section, 0, "the section") \
  F(lw_save_record, version, LW_U32, 0, LW_NO_TABLE, "a version word laid out as lw_version.version, whose patch digit is 0 in every document of the corpus; not the full version of the LabVIEW that saved the file, which is lw_summary.version") \
  E(lw_save_record, status_flags, LW_U32, 0, LW_NO_TABLE, "lw_save_status") \
  E(lw_save_record, option_flags, LW_U32, 0, LW_NO_TABLE, "lw_vi_options") \
  F(lw_save_record, flags12, LW_U32, 0, LW_NO_TABLE, "further option bits") \
  E(lw_save_record, state_flags, LW_U32, 0, LW_NO_TABLE, "lw_vi_state, and bits whose meaning is not known") \
  X(lw_save_record, unknown28, "unknown28", LW_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "role not known") \
  E(lw_save_record, execution_system, LW_I32, 0, LW_NO_TABLE, "lw_vi_system: the execution system") \
  F(lw_save_record, front_panel_grid, LW_U32, 0, LW_NO_TABLE, "grid size") \
  F(lw_save_record, block_diagram_grid, LW_U32, 0, LW_NO_TABLE, "grid size") \
  X(lw_save_record, unknown16, "unknown16", LW_U16, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "role not known") \
  E(lw_save_record, window_flags, LW_U16, 0, LW_NO_TABLE, "lw_vi_window, and bits whose meaning is not known") \
  E(lw_save_record, hidden_buttons, LW_U16, 0, LW_NO_TABLE, "lw_vi_buttons: the toolbar buttons hidden, and bits whose meaning is not known") \
  E(lw_save_record, front_panel_flags, LW_U16, 0, LW_NO_TABLE, "lw_vi_panel, and bits whose meaning is not known") \
  E(lw_save_record, priority, LW_U16, 0, LW_NO_TABLE, "lw_vi_priority: the execution priority") \
  E(lw_save_record, vi_type, LW_U16, 0, LW_NO_TABLE, "lw_vi_kind: the kind of VI") \
  F(lw_save_record, region, LW_U16, 0, LW_NO_TABLE, "the region code of the saving LabVIEW, as the version section of id 4 gives it") \
  E(lw_save_record, control_style, LW_U16, 0, LW_NO_TABLE, "lw_vi_style: the style of new controls") \
  X(lw_save_record, unknown40, "unknown40", LW_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "role not known: zero or four characters") \
  X(lw_save_record, unknown44, "unknown44", LW_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "the same word again") \
  X(lw_save_record, unknown48, "unknown48", LW_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "role not known") \
  X(lw_save_record, unknown52, "unknown52", LW_SPAN, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "16 bytes, role not known: a version-4 GUID or zeros in all but a few records") \
  X(lw_save_record, unknown80, "unknown80", LW_SPAN, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "16 bytes like unknown52") \
  F(lw_save_record, digest96, LW_CLASSED, 0, LW_NO_TABLE, "the 16-byte digest at offset 96, whose input is not known; empty when the record ends there") \
  E(lw_save_record, tail_form, LW_U32, 0, LW_NO_TABLE, "lw_save_tail") \
  X(lw_save_record, unknown112, "unknown112", LW_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "the word at offset 112, role not known") \
  X(lw_save_record, unknown116, "unknown116", LW_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "the word at offset 116, role not known") \
  X(lw_save_record, unknown136, "unknown136", LW_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "the byte or word at offset 136, role not known") \
  X(lw_save_record, unknown140, "unknown140", LW_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "the word at offset 140, role not known") \
  X(lw_save_record, unknown120, "unknown120", LW_SPAN, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "16 bytes like unknown52") \
  F(lw_save_record, digest144, LW_CLASSED, 0, LW_NO_TABLE, "the 16 bytes at offset 144: a digest whose input is not known, or zeros") \
  F(lw_save_record, tail, LW_UNDECODED, 0, LW_NO_TABLE, "what follows that digest, when it takes none of the tail forms")

#define history_FIELDS(F, N, R, E, P, X) \
  P(lw_history, section, 0, "the section") \
  F(lw_history, format_version, LW_U32, 0, LW_NO_TABLE, "the format") \
  F(lw_history, flags, LW_U32, 0, LW_NO_TABLE, "history bits") \
  F(lw_history, revision, LW_U32, 0, LW_NO_TABLE, "revision number") \
  X(lw_history, reserved12, "reserved12", LW_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "zero in the usual record") \
  X(lw_history, reserved28, "reserved28", LW_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "zero in the usual record") \
  X(lw_history, reserved32, "reserved32", LW_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "zero in the usual record") \
  X(lw_history, top, "top", LW_I16, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "rectangle") \
  X(lw_history, left, "left", LW_I16, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "rectangle") \
  X(lw_history, bottom, "bottom", LW_I16, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "rectangle") \
  X(lw_history, right, "right", LW_I16, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "rectangle") \
  X(lw_history, unknown16, "unknown16", LW_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "role not known") \
  X(lw_history, unknown36, "unknown36", LW_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "role not known")

#define font_table_FIELDS(F, N, R, E, P, X) \
  P(lw_font_table, section, 0, "the section") \
  F(lw_font_table, version, LW_U16, 0, LW_NO_TABLE, "the format") \
  F(lw_font_table, platform, LW_U16, 0, LW_NO_TABLE, "the saving platform") \
  F(lw_font_table, predefined_slots, LW_U16, 0, LW_NO_TABLE, "leading predefined slots") \
  F(lw_font_table, reserved, LW_U16, 0, LW_NO_TABLE, "zero") \
  R(lw_font_table, fonts, "its fonts") \
  F(lw_font_table, rest, LW_UNDECODED, 0, LW_NO_TABLE, "what follows the names")

#define font_FIELDS(F, N, R, E, P, X) \
  F(lw_font, name_offset, LW_U32, 0, LW_NO_TABLE, "where its name lies") \
  F(lw_font, size, LW_U16, 0, LW_NO_TABLE, "point size") \
  X(lw_font, flags, "flags", LW_U8, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "bits") \
  F(lw_font, style, LW_U8, 0, LW_NO_TABLE, "style bits") \
  F(lw_font, weight, LW_U16, 0, LW_NO_TABLE, "weight") \
  F(lw_font, resolved_size, LW_U16, 0, LW_NO_TABLE, "pixel size") \
  X(lw_font, metric_a, "metric_a", LW_U16, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "role not known") \
  X(lw_font, metric_b, "metric_b", LW_U16, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "role not known") \
  F(lw_font, name, LW_TEXT, 0, LW_T_UTF8_TEXT, "the font's name; empty when it has none")

#define type_ref_FIELDS(F, N, R, E, P, X) \
  P(lw_type_ref, section, 0, "the section") \
  E(lw_type_ref, form, LW_U32, 0, LW_NO_TABLE, "lw_type_ref_form") \
  F(lw_type_ref, index, LW_U32, 0, LW_NO_TABLE, "1-based top-level position") \
  P(lw_type_ref, pool, 0, "its own pool") \
  F(lw_type_ref, rest, LW_UNDECODED, 0, LW_NO_TABLE, "by form")

#define icon_FIELDS(F, N, R, E, P, X) \
  P(lw_icon, section, 0, "the section") \
  F(lw_icon, depth, LW_U32, 0, LW_NO_TABLE, "bits per pixel: 8, 4 or 1") \
  F(lw_icon, pixels, LW_SPAN, 0, LW_NO_TABLE, "the pixels: 32 * 32 * depth / 8 bytes. At 8 bits each byte is an index into the classic Macintosh 256-color system palette; at 1 bit the pixels are packed most significant bit first, 1 black and 0 white; at 4 bits each nibble is an index into a palette not yet verified")

#define image_FIELDS(F, N, R, E, P, X) \
  P(lw_image, section, 0, "the section") \
  E(lw_image, form, LW_U32, 0, LW_NO_TABLE, "lw_image_form") \
  F(lw_image, width, LW_U16, 0, LW_NO_TABLE, "width") \
  F(lw_image, height, LW_U16, 0, LW_NO_TABLE, "height") \
  F(lw_image, depth, LW_U16, 0, LW_NO_TABLE, "bits per pixel") \
  X(lw_image, unknown16, "unknown16", LW_U16, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "the half-word at offset 16, role not known") \
  F(lw_image, pixel_bytes, LW_I32, 0, LW_NO_TABLE, "raster size") \
  P(lw_image, picture, 0, "its PNG") \
  F(lw_image, length12, LW_U32, 0, LW_NO_TABLE, "the number of bytes after offset 16") \
  F(lw_image, length18, LW_U32, 0, LW_NO_TABLE, "the number of bytes after offset 22") \
  X(lw_image, unknown40, "unknown40", LW_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "the word at offset 40, role not known") \
  X(lw_image, unknown44, "unknown44", LW_U16, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "the half-word at offset 44, role not known") \
  X(lw_image, unknown46, "unknown46", LW_U16, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "the half-word at offset 46 of a padded PNG form, role not known") \
  F(lw_image, head, LW_UNDECODED, 0, LW_NO_TABLE, "the bytes after the geometry of the header form") \
  F(lw_image, pixels, LW_CLASSED, 0, LW_NO_TABLE, "raster pixels, whose channel order and row padding are not known") \
  F(lw_image, trailer, LW_UNDECODED, 0, LW_NO_TABLE, "what follows")

#define picture_FIELDS(F, N, R, E, P, X) \
  P(lw_picture, section, 0, "the section") \
  E(lw_picture, form, LW_U32, 0, LW_NO_TABLE, "lw_picture_form") \
  F(lw_picture, width, LW_U32, 0, LW_NO_TABLE, "width") \
  F(lw_picture, height, LW_U32, 0, LW_NO_TABLE, "height") \
  F(lw_picture, ticks_per_second, LW_U32, 0, LW_NO_TABLE, "MNG") \
  F(lw_picture, layer_count, LW_U32, 0, LW_NO_TABLE, "MNG") \
  F(lw_picture, frame_count, LW_U32, 0, LW_NO_TABLE, "MNG") \
  F(lw_picture, play_time, LW_U32, 0, LW_NO_TABLE, "MNG") \
  F(lw_picture, simplicity_profile, LW_U32, 0, LW_NO_TABLE, "MNG") \
  F(lw_picture, bit_depth, LW_U16, 0, LW_NO_TABLE, "PNG") \
  F(lw_picture, color_type, LW_U16, 0, LW_NO_TABLE, "PNG") \
  F(lw_picture, compression, LW_U16, 0, LW_NO_TABLE, "PNG") \
  F(lw_picture, filter, LW_U16, 0, LW_NO_TABLE, "PNG") \
  F(lw_picture, interlace, LW_U16, 0, LW_NO_TABLE, "PNG") \
  F(lw_picture, reserved, LW_U16, 0, LW_NO_TABLE, "zero") \
  R(lw_picture, chunks, "its chunks") \
  F(lw_picture, rest, LW_UNDECODED, 0, LW_NO_TABLE, "after the end chunk")

#define picture_chunk_FIELDS(F, N, R, E, P, X) \
  F(lw_picture_chunk, type, LW_FOURCC, 0, LW_NO_TABLE, "chunk type") \
  F(lw_picture_chunk, data, LW_SPAN, 0, LW_NO_TABLE, "chunk data")

#define code_FIELDS(F, N, R, E, P, X) \
  P(lw_code, section, 0, "the section") \
  E(lw_code, form, LW_U32, 0, LW_NO_TABLE, "lw_code_form") \
  F(lw_code, architecture, LW_FOURCC, 0, LW_NO_TABLE, "the target") \
  X(lw_code, unknown0, "unknown0", LW_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "the word at offset 0, role not known; in the regions form an offset in a region") \
  F(lw_code, table_at, LW_U32, 0, LW_NO_TABLE, "the word at offset 8: the offset where the regions end, and where the fixup table begins in the regions form and the entries in the lists form") \
  X(lw_code, unknown12, "unknown12", LW_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "the word at offset 12, role not known") \
  X(lw_code, unknown16, "unknown16", LW_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "the word at offset 16, role not known") \
  X(lw_code, unknown24, "unknown24", LW_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "regions form, and lists form when unknown12 has bit 0x100: the word at offset 24, role not known") \
  X(lw_code, unknown28, "unknown28", LW_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "regions form, and lists form when unknown12 has bit 0x100: the word at offset 28, role not known") \
  F(lw_code, fill, LW_U32, 0, LW_NO_TABLE, "regions form: zero bytes before the first region; lists form: zero bytes between the pages and the trailer") \
  X(lw_code, trailer_unknown4, "trailer_unknown4", LW_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "regions and lists forms: the word after CODE, role not known") \
  F(lw_code, trailer_fill, LW_U32, 0, LW_NO_TABLE, "lists form: zero bytes between trailer_unknown4 and the trailer's offset, a multiple of four") \
  F(lw_code, counted, LW_U32, 0, LW_NO_TABLE, "lists form: 1 when the trailer ends with a count of texts, 0 when it ends with the trailer's offset") \
  R(lw_code, regions, "its regions") \
  R(lw_code, imports, "the imports of its fixup table") \
  R(lw_code, texts, "the trailer's texts, role not known") \
  X(lw_code, entries, "entries", LW_SPAN, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "lists form: the list at table_at, eight bytes an entry: an offset word into the region and two half-words, role not known; the entry whose offset word is 1 closes it and is the last") \
  F(lw_code, pages, LW_SPAN, 0, LW_NO_TABLE, "lists form: a half-word count of 64 KiB pages, then for each page a half-word count and that many half-word offsets in it, each the place of an address word in the region whose value is an offset into the region") \
  F(lw_code, image, LW_UNDECODED, 0, LW_NO_TABLE, "image form: after the header")

#define code_region_FIELDS(F, N, R, E, P, X) \
  F(lw_code_region, offset, LW_U32, 0, LW_NO_TABLE, "where it begins in the section") \
  F(lw_code_region, bytes, LW_CLASSED, 0, LW_NO_TABLE, "machine code and data for the section's architecture") \
  R(lw_code_region, fixups, "the fixups listed after its offset, whose addends added to it do not pass the fixup table")

#define code_import_FIELDS(F, N, R, E, P, X) \
  X(lw_code_import, id, "id", LW_U16, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "the first half-word, role not known") \
  X(lw_code_import, group, "group", LW_U16, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "the second half-word, role not known") \
  R(lw_code_import, fixups, "its fixups")

#define code_fixup_FIELDS(F, N, R, E, P, X) \
  X(lw_code_fixup, kind, "kind", LW_U16, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "the first half-word, role not known") \
  F(lw_code_fixup, region, LW_U16, 0, LW_NO_TABLE, "the region its place lies in") \
  F(lw_code_fixup, offset, LW_U32, 0, LW_NO_TABLE, "its place, from the start of that region") \
  X(lw_code_fixup, addend, "addend", LW_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "the third word, role not known")


#define tag_store_FIELDS(F, N, R, E, P, X) \
  P(lw_tag_store, section, 0, "the section") \
  E(lw_tag_store, form, LW_U32, 0, LW_NO_TABLE, "lw_tag_store_form") \
  E(lw_tag_store, framing, LW_U32, 0, LW_NO_TABLE, "lw_tag_value_framing") \
  R(lw_tag_store, objects, "oid and tag count per object") \
  R(lw_tag_store, entries, "its tags") \
  F(lw_tag_store, rest, LW_UNDECODED, 0, LW_NO_TABLE, "what follows")

#define tag_entry_FIELDS(F, N, R, E, P, X) \
  F(lw_tag_entry, name, LW_TEXT, 0, LW_T_UTF8_TEXT, "the tag's name") \
  R(lw_tag_entry, variant, "the value, one row, when framed") \
  F(lw_tag_entry, value, LW_UNDECODED, 0, LW_NO_TABLE, "the framed value, when the library does not frame it")

#define variant_FIELDS(F, N, R, E, P, X) \
  P(lw_variant, section, 0, "the section") \
  F(lw_variant, version, LW_U32, 0, LW_NO_TABLE, "the version word, as lw_version.version") \
  R(lw_variant, pool, "its types and top-level list, one row") \
  F(lw_variant, name, LW_TEXT, 0, LW_T_UTF8_TEXT, "an attribute's name") \
  F(lw_variant, data, LW_SPAN, 0, LW_NO_TABLE, "the value of the top-level type, flattened by it") \
  F(lw_variant, classed, LW_CLASSED, 0, LW_NO_TABLE, "a string with a byte below 0x20 but tab, line feed and carriage return: its bytes after the length word, which data then holds alone") \
  R(lw_variant, edits, "the icon edit that frames the string's bytes, for a value of the tag NI_IconEditor") \
  R(lw_variant, attributes, "its attributes")

#define icon_edit_FIELDS(F, N, R, E, P, X) \
  F(lw_icon_edit, version, LW_TEXT, 0, LW_T_UTF8_TEXT, "ASCII: the version before the carriage return") \
  R(lw_icon_edit, class, "the parts of the qualified name of its class") \
  F(lw_icon_edit, class_major, LW_U16, 0, LW_NO_TABLE, "the class version") \
  F(lw_icon_edit, class_minor, LW_U16, 0, LW_NO_TABLE, "the class version") \
  F(lw_icon_edit, class_fix, LW_U16, 0, LW_NO_TABLE, "the class version") \
  F(lw_icon_edit, class_build, LW_U16, 0, LW_NO_TABLE, "the class version") \
  X(lw_icon_edit, unknown0, "unknown0", LW_U16, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "the first half-word of the object's data, role not known") \
  X(lw_icon_edit, unknown2, "unknown2", LW_U16, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "the second half-word of the object's data, role not known") \
  F(lw_icon_edit, path_type, LW_U32, 0, LW_NO_TABLE, "the path's type half-word") \
  R(lw_icon_edit, path, "the path's components") \
  F(lw_icon_edit, composite, LW_CLASSED, 0, LW_NO_TABLE, "the picture after the path: LabVIEW picture drawing instructions, not read") \
  R(lw_icon_edit, layers, "its layers, in file order") \
  R(lw_icon_edit, texts, "the four texts after the layers, roles not known") \
  R(lw_icon_edit, words, "the four words after the texts, roles not known") \
  F(lw_icon_edit, font, LW_TEXT, 0, LW_T_UTF8_TEXT, "the font name") \
  R(lw_icon_edit, bytes, "the five bytes after the font name, one per row, roles not known")

#define icon_layer_FIELDS(F, N, R, E, P, X) \
  R(lw_icon_layer, class, "the parts of the qualified name of its class") \
  F(lw_icon_layer, class_major, LW_U16, 0, LW_NO_TABLE, "the class version") \
  F(lw_icon_layer, class_minor, LW_U16, 0, LW_NO_TABLE, "the class version") \
  F(lw_icon_layer, class_fix, LW_U16, 0, LW_NO_TABLE, "the class version") \
  F(lw_icon_layer, class_build, LW_U16, 0, LW_NO_TABLE, "the class version") \
  X(lw_icon_layer, unknown0, "unknown0", LW_I32, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "the first signed word of its data, role not known") \
  X(lw_icon_layer, unknown4, "unknown4", LW_I32, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "the second signed word of its data, role not known") \
  F(lw_icon_layer, name, LW_TEXT, 0, LW_T_UTF8_TEXT, "the layer's name") \
  X(lw_icon_layer, unknown_end0, "unknown_end0", LW_U8, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "the first byte after the name, role not known") \
  X(lw_icon_layer, unknown_end1, "unknown_end1", LW_U8, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "the second byte after the name, role not known") \
  X(lw_icon_layer, unknown_end2, "unknown_end2", LW_U16, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "the half-word after those, role not known") \
  E(lw_icon_layer, form, LW_U32, 0, LW_NO_TABLE, "lw_icon_picture_form") \
  F(lw_icon_layer, top, LW_I16, 0, LW_NO_TABLE, "the rectangle the pixels fill") \
  F(lw_icon_layer, left, LW_I16, 0, LW_NO_TABLE, "the rectangle the pixels fill") \
  F(lw_icon_layer, bottom, LW_I16, 0, LW_NO_TABLE, "the rectangle the pixels fill") \
  F(lw_icon_layer, right, LW_I16, 0, LW_NO_TABLE, "the rectangle the pixels fill") \
  F(lw_icon_layer, depth, LW_U16, 0, LW_NO_TABLE, "bits per pixel") \
  X(lw_icon_layer, unknown28, "unknown28", LW_U16, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "the half-word at offset 28 of the instruction, role not known") \
  X(lw_icon_layer, unknown20, "unknown20", LW_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "the word at offset 20 of the instruction, role not known") \
  X(lw_icon_layer, unknown24, "unknown24", LW_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "the word at offset 24 of the instruction, role not known") \
  F(lw_icon_layer, pixels, LW_CLASSED, 0, LW_NO_TABLE, "the pixels, whose row layout is not established") \
  F(lw_icon_layer, mask, LW_CLASSED, 0, LW_NO_TABLE, "LW_ICON_PICTURE_MASKED: what follows the pixels, not read") \
  F(lw_icon_layer, picture, LW_CLASSED, 0, LW_NO_TABLE, "LW_ICON_PICTURE_OTHER: the whole picture, not read")

#define print_FIELDS(F, N, R, E, P, X) \
  P(lw_print, section, 0, "the section") \
  F(lw_print, zero0, LW_U32, 0, LW_NO_TABLE, "zero in the usual record") \
  X(lw_print, unknown4, "unknown4", LW_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "role not known: 1, or 0x01000000 in some records") \
  F(lw_print, zero16, LW_U32, 0, LW_NO_TABLE, "zero in the usual record") \
  F(lw_print, zero24, LW_U32, 0, LW_NO_TABLE, "zero in the usual record") \
  F(lw_print, pixels_per_point, LW_F32, 0, LW_NO_TABLE, "a float, as the field holds its bits") \
  F(lw_print, margin_top, LW_F32, 0, LW_NO_TABLE, "a float, as the field holds its bits") \
  F(lw_print, margin_left, LW_F32, 0, LW_NO_TABLE, "a float, as the field holds its bits") \
  F(lw_print, margin_bottom, LW_F32, 0, LW_NO_TABLE, "a float, as the field holds its bits") \
  F(lw_print, margin_right, LW_F32, 0, LW_NO_TABLE, "a float, as the field holds its bits") \
  F(lw_print, half116, LW_F32, 0, LW_NO_TABLE, "a float, as the field holds its bits") \
  F(lw_print, printable_height_pixels, LW_U16, 0, LW_NO_TABLE, "printable area") \
  F(lw_print, printable_width_pixels, LW_U16, 0, LW_NO_TABLE, "printable area") \
  F(lw_print, printable_height_points, LW_U16, 0, LW_NO_TABLE, "printable area") \
  F(lw_print, printable_width_points, LW_U16, 0, LW_NO_TABLE, "printable area") \
  F(lw_print, printable_height_points_again, LW_U16, 0, LW_NO_TABLE, "printable area") \
  F(lw_print, printable_width_points_again, LW_U16, 0, LW_NO_TABLE, "printable area") \
  X(lw_print, unknown8, "unknown8", LW_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "role not known") \
  X(lw_print, unknown12, "unknown12", LW_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "role not known") \
  X(lw_print, unknown36, "unknown36", LW_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "role not known") \
  X(lw_print, unknown40, "unknown40", LW_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "role not known; big-endian in the file") \
  X(lw_print, unknown44, "unknown44", LW_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "role not known; big-endian in the file") \
  X(lw_print, unknown76, "unknown76", LW_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "role not known") \
  X(lw_print, unknown80, "unknown80", LW_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "role not known") \
  X(lw_print, unknown84, "unknown84", LW_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "role not known") \
  X(lw_print, unknown88, "unknown88", LW_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "role not known") \
  X(lw_print, unknown108, "unknown108", LW_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "role not known") \
  R(lw_print, extra, "words after the record")

#define metafile_FIELDS(F, N, R, E, P, X) \
  P(lw_metafile, section, 0, "the section") \
  F(lw_metafile, bounds_left, LW_I32, 0, LW_NO_TABLE, "device units") \
  F(lw_metafile, bounds_top, LW_I32, 0, LW_NO_TABLE, "device units") \
  F(lw_metafile, bounds_right, LW_I32, 0, LW_NO_TABLE, "device units") \
  F(lw_metafile, bounds_bottom, LW_I32, 0, LW_NO_TABLE, "device units") \
  F(lw_metafile, frame_left, LW_I32, 0, LW_NO_TABLE, "0.01 mm") \
  F(lw_metafile, frame_top, LW_I32, 0, LW_NO_TABLE, "0.01 mm") \
  F(lw_metafile, frame_right, LW_I32, 0, LW_NO_TABLE, "0.01 mm") \
  F(lw_metafile, frame_bottom, LW_I32, 0, LW_NO_TABLE, "0.01 mm") \
  F(lw_metafile, version, LW_U32, 0, LW_NO_TABLE, "version") \
  F(lw_metafile, file_bytes, LW_U32, 0, LW_NO_TABLE, "stated size") \
  F(lw_metafile, record_count, LW_U32, 0, LW_NO_TABLE, "stated record count") \
  F(lw_metafile, handle_count, LW_U16, 0, LW_NO_TABLE, "handles") \
  F(lw_metafile, reserved, LW_U16, 0, LW_NO_TABLE, "zero") \
  F(lw_metafile, description_length, LW_U32, 0, LW_NO_TABLE, "description length") \
  F(lw_metafile, description_offset, LW_U32, 0, LW_NO_TABLE, "description offset") \
  F(lw_metafile, palette_entries, LW_U32, 0, LW_NO_TABLE, "palette entries") \
  F(lw_metafile, device_width, LW_U32, 0, LW_NO_TABLE, "device width") \
  F(lw_metafile, device_height, LW_U32, 0, LW_NO_TABLE, "device height") \
  F(lw_metafile, device_width_mm, LW_U32, 0, LW_NO_TABLE, "device width in mm") \
  F(lw_metafile, device_height_mm, LW_U32, 0, LW_NO_TABLE, "device height in mm") \
  F(lw_metafile, header_rest, LW_UNDECODED, 0, LW_NO_TABLE, "rest of the header") \
  R(lw_metafile, records, "its records") \
  F(lw_metafile, rest, LW_UNDECODED, 0, LW_NO_TABLE, "what follows the end record")

#define metafile_record_FIELDS(F, N, R, E, P, X) \
  F(lw_metafile_record, type, LW_U32, 0, LW_NO_TABLE, "record type") \
  F(lw_metafile_record, parameters, LW_UNDECODED, 0, LW_NO_TABLE, "the parameters not read") \
  R(lw_metafile_record, words, "the fixed fields of a bitmap record or a public comment record, or all of a record read as words") \
  F(lw_metafile_record, bitmap_info, LW_CLASSED, 0, LW_NO_TABLE, "the DIB header and color table of a bitmap record, not read") \
  F(lw_metafile_record, bits, LW_CLASSED, 0, LW_NO_TABLE, "the DIB pixels of a bitmap record, not read") \
  F(lw_metafile_record, windows_metafile, LW_CLASSED, 0, LW_NO_TABLE, "the Windows metafile of a public comment record, not read")

#define text_record_FIELDS(F, N, R, E, P, X) \
  P(lw_text_record, section, 0, "the section") \
  X(lw_text_record, unknown8, "unknown8", LW_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "role not known") \
  F(lw_text_record, background, LW_U32, 0, LW_NO_TABLE, "0x00RRGGBB") \
  F(lw_text_record, zero36, LW_U32, 0, LW_NO_TABLE, "zero in the usual record") \
  F(lw_text_record, top, LW_I16, 0, LW_NO_TABLE, "rectangle") \
  F(lw_text_record, left, LW_I16, 0, LW_NO_TABLE, "rectangle") \
  F(lw_text_record, bottom, LW_I16, 0, LW_NO_TABLE, "rectangle") \
  F(lw_text_record, right, LW_I16, 0, LW_NO_TABLE, "rectangle") \
  X(lw_text_record, unknown0, "unknown0", LW_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "the word at offset 0, role not known") \
  X(lw_text_record, unknown4, "unknown4", LW_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "the word at offset 4, role not known") \
  X(lw_text_record, unknown20, "unknown20", LW_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "the word at offset 20, role not known") \
  X(lw_text_record, unknown24, "unknown24", LW_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "the word at offset 24, role not known") \
  X(lw_text_record, unknown28, "unknown28", LW_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "the word at offset 28, role not known") \
  X(lw_text_record, unknown32, "unknown32", LW_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "the word at offset 32, role not known") \
  X(lw_text_record, unknown44, "unknown44", LW_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "the word at offset 44, role not known") \
  X(lw_text_record, unknown48, "unknown48", LW_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "the word at offset 48, role not known") \
  X(lw_text_record, unknown52, "unknown52", LW_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "the word at offset 52, role not known") \
  X(lw_text_record, unknown56, "unknown56", LW_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "the word at offset 56, role not known") \
  X(lw_text_record, unknown60, "unknown60", LW_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "the word at offset 60, role not known") \
  X(lw_text_record, unknown64, "unknown64", LW_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "the word at offset 64, role not known") \
  X(lw_text_record, unknown68, "unknown68", LW_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "the word at offset 68, role not known") \
  R(lw_text_record, runs, "its runs")

#define c_heap_FIELDS(F, N, R, E, P, X) \
  P(lw_c_heap, section, 0, "the section") \
  R(lw_c_heap, records, "the records of the stream") \
  F(lw_c_heap, tail, LW_UNDECODED, 0, LW_NO_TABLE, "what follows the last record of the stream that could be framed") \
  R(lw_c_heap, values, "the values of the table, in order")

#define directory_FIELDS(F, N, R, E, P, X) \
  P(lw_directory, section, 0, "the section") \
  X(lw_directory, unknown0, "unknown0", LW_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "the word at offset 0, role not known") \
  F(lw_directory, version, LW_U32, 0, LW_NO_TABLE, "the format") \
  X(lw_directory, unknown12, "unknown12", LW_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "the word at offset 12, role not known") \
  X(lw_directory, unknown16, "unknown16", LW_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "the word at offset 16, role not known") \
  R(lw_directory, entries, "its entries")

#define directory_entry_FIELDS(F, N, R, E, P, X) \
  F(lw_directory_entry, id, LW_U32, 0, LW_NO_TABLE, "the id of the UCRF section of the member") \
  F(lw_directory_entry, kind, LW_FOURCC, 0, LW_NO_TABLE, "the member's kind") \
  F(lw_directory_entry, version, LW_U32, 0, LW_NO_TABLE, "the member's lw_save_record.version, where the member has one") \
  X(lw_directory_entry, unknown12, "unknown12", LW_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "the word at offset 12, role not known") \
  X(lw_directory_entry, unknown16, "unknown16", LW_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "the word at offset 16, role not known") \
  X(lw_directory_entry, unknown20, "unknown20", LW_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "the word at offset 20, role not known") \
  X(lw_directory_entry, unknown24, "unknown24", LW_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "the word at offset 24, role not known") \
  X(lw_directory_entry, unknown28, "unknown28", LW_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_ROLE_UNKNOWN, NULL, NO_CASES, "the word at offset 28, role not known") \
  F(lw_directory_entry, name, LW_TEXT, 0, LW_T_UTF8_TEXT, "the member's name")

TABLE(file, lw_file, 16)
TABLE(section, lw_section, 32)
TABLE(opaque, lw_opaque, 8)
TABLE(deviation, lw_deviation, 16)
TABLE(word, lw_word, 4)
TABLE(text, lw_text, 8)
TABLE(heap, lw_heap, 20)
TABLE(record, lw_record, 16)
TABLE(item, lw_item, 8)
TABLE(type_pool, lw_type_pool, 28)
TABLE(type, lw_type, 56)
TABLE(type_map, lw_type_map, 24)
TABLE(type_map_entry, lw_type_map_entry, 8)
TABLE(heap_types, lw_heap_types, 36)
TABLE(data_space, lw_data_space, 20)
TABLE(data_slot, lw_data_slot, 20)
TABLE(link_list, lw_link_list, 44)
TABLE(link, lw_link, 12)
TABLE(link_part, lw_link_part, 28)
TABLE(text_block, lw_text_block, 48)
TABLE(number_block, lw_number_block, 36)
TABLE(number_record, lw_number_record, 12)
TABLE(digest, lw_digest, 44)
TABLE(version, lw_version, 36)
TABLE(save_record, lw_save_record, 136)
TABLE(history, lw_history, 44)
TABLE(font_table, lw_font_table, 28)
TABLE(font, lw_font, 24)
TABLE(type_ref, lw_type_ref, 24)
TABLE(icon, lw_icon, 16)
TABLE(image, lw_image, 64)
TABLE(picture, lw_picture, 64)
TABLE(picture_chunk, lw_picture_chunk, 12)
TABLE(code, lw_code, 100)
TABLE(code_region, lw_code_region, 20)
TABLE(code_import, lw_code_import, 12)
TABLE(code_fixup, lw_code_fixup, 12)
TABLE(tag_store, lw_tag_store, 36)
TABLE(tag_entry, lw_tag_entry, 24)
TABLE(variant, lw_variant, 56)
TABLE(icon_edit, lw_icon_edit, 88)
TABLE(icon_layer, lw_icon_layer, 84)
TABLE(print, lw_print, 104)
TABLE(metafile, lw_metafile, 104)
TABLE(metafile_record, lw_metafile_record, 44)
TABLE(text_record, lw_text_record, 84)
TABLE(c_heap, lw_c_heap, 28)
TABLE(directory, lw_directory, 28)
TABLE(directory_entry, lw_directory_entry, 40)
TABLE(fault, lw_fault, 12)
TABLE(object, lw_object, 76)
TABLE(reference, lw_reference, 20)
TABLE(extent, lw_extent, 16)
TABLE(node, lw_node, 68)
TABLE(terminal, lw_terminal, 80)
TABLE(wire, lw_wire, 60)
TABLE(wire_end, lw_wire_end, 76)
TABLE(wire_segment, lw_wire_segment, 20)
TABLE(structure, lw_structure, 32)
TABLE(frame, lw_frame, 24)
TABLE(case_range, lw_case_range, 32)
TABLE(constant, lw_constant, 104)
TABLE(control, lw_control, 56)
TABLE(draw, lw_draw, 56)
#define derived_word_FIELDS(F, N, R, E, P, X) F(lw_word, value, LW_U32, 0, LW_NO_TABLE, "a number")
#define derived_text_FIELDS(F, N, R, E, P, X) F(lw_text, text, LW_TEXT, 0, LW_T_UTF8_TEXT, "one text of a list a derived row owns")
TABLE(derived_word, lw_word, 4)
TABLE(derived_text, lw_text, 8)
TABLE(link_name, lw_link_name, 8)
TABLE(link_path, lw_link_path, 24)
TABLE(type_view, lw_type_view, 24)
TABLE(type_member, lw_type_member, 8)
TABLE(summary, lw_summary, 48)
TABLE(utf8_text, lw_utf8_text, 16)
TABLE(coverage, lw_coverage, 20)
TABLE(object_text, lw_object_text, 16)
TABLE(label, lw_label, 28)
TABLE(text_run, lw_text_run, 12)
TABLE(tag, lw_tag, 24)
TABLE(class, lw_class, 24)
TABLE(attribute, lw_attribute, 16)
TABLE(type_code, lw_type_code, 12)
TABLE(named_code, lw_named_code, 12)
TABLE(primitive, lw_primitive, 16)
TABLE(primitive_terminal, lw_primitive_terminal, 16)
TABLE(rule_info, lw_rule_info, 24)
TABLE(enum_value, lw_enum_value, 32)

typedef struct lw_schema_enum_value {
  const char *type;
  const char *name;
  const char *doc;
  uint32_t value;
  uint8_t is_flag;
  uint8_t size;
  uint8_t is_signed;
  uint8_t reserved;
} lw_schema_enum_value;

#define VALUE(e, c, d) {#e, #c, d, (uint32_t)(c), 0, sizeof(enum e), (enum e)-1 < (enum e)1, 0},
#define BIT(e, c, d) {#e, #c, d, (uint32_t)(c), 1, sizeof(enum e), (enum e)-1 < (enum e)1, 0},
#define SENTINEL(c, d) {"lw_sentinel", #c, d, (uint32_t)(c), 0, sizeof(uint32_t), 0, 0},

__attribute__((visibility("hidden"))) const lw_schema_enum_value lw_schema_enum_values[] = {
    VALUE(lw_status, LW_OK, "")
    VALUE(lw_status, LW_NOT_RSRC, "the bytes are not an RSRC file, nor a PNG that carries one")
    VALUE(lw_status, LW_TOO_LARGE, "a size in the file exceeds what the library will allocate")
    VALUE(lw_status, LW_OUT_OF_MEMORY, "")
    VALUE(lw_status, LW_BUFFER_TOO_SMALL, "lw_emit: *len holds the size needed")
    VALUE(lw_status, LW_INVALID_EDIT, "lw_edit_commit: the new tables do not describe a file; see lw_refusal")
    VALUE(lw_status, LW_NO_FILE_INSIDE, "the bytes are a PNG that carries no RSRC file")
    VALUE(lw_status, LW_TRUNCATED, "the bytes begin as an RSRC file, or a PNG, but end before the end it gives itself")
    VALUE(lw_status, LW_DAMAGED, "the bytes begin as an RSRC file, or a PNG that carries one, but what follows does not hold together: an offset or count that points where nothing can be, a checksum that does not match; lw_emit: stored tables that do not describe a file, which no document lw_parse or lw_edit_commit gives has")
    VALUE(lw_status, LW_BAD_ARGUMENT, "a null pointer where one is needed; lw_open: a section that holds no file; lw_emit: a form that is not one")
    VALUE(lw_emit_form, LW_EMIT_STORED, "compressed sections are compressed again; this is a file LabVIEW reads, whose bytes may differ from the parsed file's")
    VALUE(lw_emit_form, LW_EMIT_INFLATED, "compressed sections, of the document and of every document nested in it, are written inflated; the form the round trip and LW_T_EXTENT are stated in")
    VALUE(lw_layer, LW_STORED, "")
    VALUE(lw_layer, LW_DERIVED, "")
    VALUE(lw_layer, LW_CATALOG, "")
    VALUE(lw_field_type, LW_U8, "")
    VALUE(lw_field_type, LW_U16, "")
    VALUE(lw_field_type, LW_U32, "")
    VALUE(lw_field_type, LW_U64, "")
    VALUE(lw_field_type, LW_I16, "")
    VALUE(lw_field_type, LW_I32, "")
    VALUE(lw_field_type, LW_I64, "")
    VALUE(lw_field_type, LW_F32, "")
    VALUE(lw_field_type, LW_F64, "")
    VALUE(lw_field_type, LW_FOURCC, "uint32_t holding four characters, the first in the high byte; with lw_field.refers, a key of that catalog table")
    VALUE(lw_field_type, LW_TABLE, "uint16_t naming a table: the selector of the fields that hold a row of it")
    VALUE(lw_field_type, LW_TABLE_ID, "uint16_t naming a table")
    VALUE(lw_field_type, LW_SPAN, "lw_span of bytes whose meaning the field's doc states")
    VALUE(lw_field_type, LW_UNDECODED, "lw_span of bytes the library stores and writes back but does not understand")
    VALUE(lw_field_type, LW_TEXT, "lw_span of text. With lw_field.refers, the bytes as the file holds them, in the code page lw_summary.text_encoding names, and the row of that table found by lw_find with the span as key holds them in UTF-8; a text with no such row is ASCII. Without, UTF-8")
    VALUE(lw_field_type, LW_ROW, "uint32_t row of the table in lw_field.refers, or LW_NONE")
    VALUE(lw_field_type, LW_ROWS, "uint32_t first row and uint32_t count in the table in lw_field.refers: the two members x_first and x_count of a row are one field named x")
    VALUE(lw_field_type, LW_CODE, "an unsigned integer of lw_field.size bytes whose values are keys of the catalog table in lw_field.refers, which need not hold them all")
    VALUE(lw_field_type, LW_CLASSED, "lw_span of bytes the library stores and writes back and whose kind the field's doc states, but which it does not interpret")
    VALUE(lw_field_type, LW_BOOL, "an unsigned integer of lw_field.size bytes that holds 0, false, or 1, true")
    BIT(lw_field_flags, LW_FIELD_NULLABLE, "an integer field that holds all ones (LW_NONE, LW_NO_TABLE, LW_NO_FIELD) when it has no value; an LW_ROW field may always hold LW_NONE")
    BIT(lw_field_flags, LW_FIELD_OPEN, "the enumeration in lw_field.values names some of the values the field holds")
    BIT(lw_field_flags, LW_FIELD_SORTED, "the rows are in non-decreasing order of this field, so the rows that hold one value of it are found by bisection")
    BIT(lw_field_flags, LW_FIELD_ROLE_UNKNOWN, "a field of a stored table whose bytes the library reads and writes back but whose role is not known; lw_coverage does not count it undecoded")
    SENTINEL(LW_NONE, "a row, or a uint32_t that has no value")
    SENTINEL(LW_NO_TABLE, "a table, or a uint16_t that has no value")
    SENTINEL(LW_NO_FIELD, "a field index that has no value")
    VALUE(lw_wrapper, LW_WRAPPER_NONE, "")
    VALUE(lw_wrapper, LW_WRAPPER_PNG, "")
    VALUE(lw_record_shape, LW_RECORD_OBJECT, "opens an object. value: its oid. extent: its class code")
    VALUE(lw_record_shape, LW_RECORD_LIST, "opens a list scope. value: first row of LW_T_ITEM. extent: item count")
    VALUE(lw_record_shape, LW_RECORD_NUMBER, "an attribute. value: the number. extent: bytes it took, 0 to 4")
    VALUE(lw_record_shape, LW_RECORD_BYTES, "an attribute. value: offset in the pool. extent: length")
    VALUE(lw_record_shape, LW_RECORD_REFERENCE, "names another object. value: its oid. extent: 0")
    VALUE(lw_record_shape, LW_RECORD_TOKEN, "two bytes that open nothing. value: the first of them")
    BIT(lw_record_form, LW_FORM_LONG_LENGTH, "a length is written in the next wider of its three forms than it needs")
    BIT(lw_record_form, LW_FORM_WIDE_OID, "the oid of an object or reference fits two bytes and is written in six")
    BIT(lw_record_form, LW_FORM_UNCLOSED, "the scope this record opens is never closed")
    BIT(lw_record_form, LW_FORM_OPCODE, "LW_RECORD_BYTES whose id is an opcode, not an attribute id")
    BIT(lw_record_form, LW_FORM_FLAG_SET, "LW_RECORD_NUMBER of no bytes that stands for 1, not 0")
    BIT(lw_record_form, LW_FORM_SHORT_LIST, "LW_RECORD_LIST whose items share one tag byte")
    BIT(lw_record_form, LW_FORM_BARE_OID, "an object or reference of a c heap whose tag 0xfd has no oid after it; value: 0")
    BIT(lw_record_form, LW_FORM_VOID_OID, "an object or reference of a c heap with the tag 0xf8 in place of 0xfd and no oid after it; value: 0")
    VALUE(lw_item_kind, LW_ITEM_NUMBER, "")
    VALUE(lw_item_kind, LW_ITEM_OID, "written in two bytes")
    VALUE(lw_item_kind, LW_ITEM_WIDE_OID, "written in six")
    VALUE(lw_item_kind, LW_ITEM_NUMBER_FA, "a number under the item tag 0xfa, whose difference from LW_ITEM_NUMBER is not known")
    VALUE(lw_type_grammar, LW_GRAMMAR_POOL, "LabVIEW 8.6 and later: one pool per file, in VCTP")
    VALUE(lw_type_grammar, LW_GRAMMAR_INLINE, "earlier: each section that needs types carries its own")
    VALUE(lw_type_grammar, LW_GRAMMAR_VARIANT, "a flattened variant's own: a numeric type carries its property byte and an enumeration none; the top-level list's count and indices are packed words")
    VALUE(lw_type_shape, LW_TYPE_EMPTY, "nothing more")
    VALUE(lw_type_shape, LW_TYPE_NUMERIC, "a: the property byte (pool grammar only)")
    VALUE(lw_type_shape, LW_TYPE_ENUM, "a: the property byte. texts: the items")
    VALUE(lw_type_shape, LW_TYPE_STRING, "a: the maximum length, UINT32_MAX when unbounded")
    VALUE(lw_type_shape, LW_TYPE_ARRAY, "a: type index of the element. words: one size per dimension")
    VALUE(lw_type_shape, LW_TYPE_CLUSTER, "words: type index of each member")
    VALUE(lw_type_shape, LW_TYPE_FUNCTION, "words: type index of each parameter. a: the trailer's flag half-word. b: the connector pattern word: the pattern is 4800 + (b >> 3), as the manual numbers them from 4800 to 4835, and no function type of the corpus holds one above; b & 7 turns it, 1 a quarter turn clockwise and 2 a half turn, as the terminals of call sites lie; 3 and 6 are observed on function types no pane names, and what they stand for is not established. c: the bytes of each parameter's flag word, 4 or 2; 0 when the trailer is not read, and rest holds it. extra: each parameter's flag word (lw_parameter_flags), then one word per byte of the counted list that ends the trailer, whose role is not known")
    VALUE(lw_type_shape, LW_TYPE_MEASURE, "a: the flavor, key of LW_T_MEASURE_FLAVOR")
    VALUE(lw_type_shape, LW_TYPE_REFNUM, "a: the kind, key of LW_T_REFNUM_KIND. b: 1 when a client list is present. words: type index of each client. texts: the qualified name of the class, for a class instance; the parts of the item's name, for a control; the type name, for a dot_net refnum; the name and, but for visa, the library name, for a tag refnum, one of kind visa, ivi, user_defined, user_defined_tag or user_defined_tag_flattened. extra, by kind, when what follows is read: a control's flag half-word and item half-word, then, when the item half-word is not 0, the four characters that name the item; the byte after a class instance's name or a data value reference's client list; an event registration's half-word before its count, then per event a half-word, a word and a half-word; the word before a dot_net refnum's counted type name; an auto_ref refnum's lead byte, then the big-endian words after its count byte, five per entry and two more; a tag refnum's counted half-words, then the version of the LabVIEW that saved the document, as lw_save_record.version. rest: what follows when it is not read, and what follows a tag refnum's version")
    VALUE(lw_type_shape, LW_TYPE_POINTER, "a: type index of the target")
    VALUE(lw_type_shape, LW_TYPE_TYPEDEF, "a: the flag word. b: row of LW_T_TYPE holding the base. texts: the parts of its name. A typedef row carries no label: the label shown is its base's. A pool may hold a second typedef of the same name whose base is the plain integer of an enum's width, with no labels; it is read as stored")
    VALUE(lw_type_shape, LW_TYPE_POLY, "a: the id")
    VALUE(lw_type_shape, LW_TYPE_TAG, "a: the kind. b: the four bytes before it, whose meaning is not known. extra: the big-endian word after the kind, when the body holds one: the version of the LabVIEW that saved the document, as lw_save_record.version. rest: what follows it")
    VALUE(lw_type_shape, LW_TYPE_OTHER, "rest: the whole body. Of a fixed-point type (code 0x5f), 56 bytes: a flag byte, of which what bit 0x08 stands for is not established; a byte whose bit 0x40 is set for a signed type; a big-endian u16, the word length in bits; an i32, the integer word length; then its minimum, its maximum and its delta, each a big-endian u16 that is 0 or 1 and 1 for every negative value, a u16 word length, an i32 integer word length and an i64 mantissa, whose value is the mantissa times 2 to the power of the integer word length less the word length; in every such type of the corpus they are the range and step its lengths and sign give")
    VALUE(lw_type_shape, LW_TYPE_BLOCK, "a: the size of its value in bytes, as the data-space walk reads it")
    VALUE(lw_type_shape, LW_TYPE_BLOCK_OF, "a: type index of the type it holds. b: the word before that index, which the data-space walk reads as the size in bytes of an aligned block's value and as the number of elements of a repeated block's")
    VALUE(lw_type_shape, LW_TYPE_HOLDER, "a: type index of the type it holds")
    VALUE(lw_type_shape, LW_TYPE_MAP, "words: type index of each type it holds")
    VALUE(lw_type_shape, LW_TYPE_UNIT, "a: the property byte (not in the inline grammar). words: two half-words per unit, as stored, whose roles are not established")
    VALUE(lw_type_map_form, LW_TYPE_MAP_INDEXED, "")
    VALUE(lw_type_map_form, LW_TYPE_MAP_INLINE, "")
    VALUE(lw_heap_types_form, LW_HEAP_TYPES_COMPACT, "a: how many types the heaps use. b: 1-based top-level position of the first")
    VALUE(lw_heap_types_form, LW_HEAP_TYPES_WORD, "a: one word whose role is not known")
    VALUE(lw_heap_types_form, LW_HEAP_TYPES_INLINE, "pool: this section's own pool. words: one type index per heap type; an object's typeDescIndex (attribute 0x13a) is a 1-based position in words")
    VALUE(lw_heap_types_form, LW_HEAP_TYPES_OTHER, "rest: the whole body")
    VALUE(lw_link_part_kind, LW_LINK_NAME, "a qualified name. value: first row of LW_T_TEXT. extent: count")
    VALUE(lw_link_part_kind, LW_LINK_PATH, "value: the path's four-character form. bytes: its body")
    VALUE(lw_link_part_kind, LW_LINK_TEXT, "bytes: text")
    VALUE(lw_link_part_kind, LW_LINK_NUMBER, "value: a number. extent: bytes it took")
    VALUE(lw_link_part_kind, LW_LINK_WORDS, "value: first row of LW_T_WORD. extent: count")
    VALUE(lw_link_part_kind, LW_LINK_SKIP, "skipped: bytes the grammar steps over; of slot LW_LINK_SLOT_API_CACHE_DATA, the bytes after a big-endian u32 that counts them")
    VALUE(lw_text_form, LW_TEXT_PASCAL, "text: one Pascal string")
    VALUE(lw_text_form, LW_TEXT_COUNTED, "text: a u32 length and the text. slack: zero bytes after it")
    VALUE(lw_text_form, LW_TEXT_PATH, "a PTH0 path. value: its path type. texts: its components")
    VALUE(lw_text_form, LW_TEXT_LIST, "a u32 count and one Pascal string per text")
    VALUE(lw_text_form, LW_TEXT_SYMBOLS, "a u32 count, then that many names and that many values, each a u32 length and text. texts: the names, then the values")
    VALUE(lw_text_form, LW_TEXT_BOOKMARKS, "two counted tables of entries, each a u32 length and text, the first table's entries led by two words and the second's by one. value: the first table's entry count. words: the leading words in file order. texts: the entries' texts in file order")
    VALUE(lw_text_form, LW_TEXT_SLOTS, "a u32 count and one 256-byte slot per text, holding a Pascal string and zero fill")
    VALUE(lw_text_form, LW_TEXT_PATHS, "a u32 count and that many PTH0 paths, each the magic, a u32 length of what follows it, a u16 path type and a u16-counted list of Pascal strings. words: per path, its type and its component count. texts: the components in file order")
    VALUE(lw_text_form, LW_TEXT_COUNTED_LIST, "texts: each a u32 length and the text, to the end of the section")
    VALUE(lw_text_form, LW_TEXT_SHORT_LIST, "a u16 count and one Pascal string per text")
    VALUE(lw_number_form, LW_NUMBERS_WORDS, "words: big-endian u32 words from the start of the body; rest follows them")
    VALUE(lw_number_form, LW_NUMBERS_COUNTED, "a big-endian u32 count, then words: that many big-endian u32 words")
    VALUE(lw_number_form, LW_NUMBERS_HALVES, "words: big-endian u16 words that fill the body")
    VALUE(lw_number_form, LW_NUMBERS_LITTLE_COUNTED, "a little-endian u16 count, then words: that many little-endian u16 words")
    VALUE(lw_number_form, LW_NUMBERS_RECORDS, "a big-endian u32 count, then records: that many of two big-endian u32 words and a byte")
    VALUE(lw_number_form, LW_NUMBERS_SCOPES, "a big-endian u32 count, then records: that many of a lead byte and, unless the lead closes a scope, a big-endian u32 word")
    VALUE(lw_number_form, LW_NUMBERS_ZEROS, "value: how many zero bytes lead the body; rest follows them")
    VALUE(lw_number_form, LW_NUMBERS_BYTES, "words: the bytes that fill the body")
    VALUE(lw_number_form, LW_NUMBERS_LITTLE_WORDS, "words: little-endian u32 words from the start of the body; rest follows them")
    VALUE(lw_number_scope, LW_SCOPE_NONE, "no record leads with it")
    VALUE(lw_number_scope, LW_SCOPE_ITEM, "a word follows")
    VALUE(lw_number_scope, LW_SCOPE_OPEN, "a word follows; opens a scope")
    VALUE(lw_number_scope, LW_SCOPE_CLOSE, "no word follows; closes the scope opened last")
    VALUE(lw_digest_form, LW_DIGEST_PLAIN, "the digests alone")
    VALUE(lw_digest_form, LW_DIGEST_VERSIONED, "a little-endian u32 version, then the digests")
    BIT(lw_save_status, LW_SAVE_BAD_SIGNAL, "")
    BIT(lw_save_status, LW_SAVE_BAD_NODE, "")
    BIT(lw_save_status, LW_SAVE_BAD_SUB_VI_LINK, "")
    BIT(lw_save_status, LW_SAVE_BAD_SUB_VI, "")
    BIT(lw_save_status, LW_SAVE_NOT_RESERVABLE, "")
    BIT(lw_save_status, LW_SAVE_REENTRANT, "several instances of the VI may run in parallel")
    BIT(lw_save_status, LW_SAVE_CLOSE_AFTER_CALL, "close the front panel after the VI runs, if it was closed before the call")
    BIT(lw_save_status, LW_SAVE_POOLED_REENTRANCY, "")
    BIT(lw_save_status, LW_SAVE_LOAD_FRONT_PANEL, "")
    BIT(lw_save_status, LW_SAVE_NO_BLOCK_DIAGRAM, "the block diagram is not available; not observed set in any file")
    BIT(lw_save_status, LW_SAVE_SHOW_FRONT_PANEL_ON_LOAD, "show the front panel when the VI is loaded")
    BIT(lw_save_status, LW_SAVE_DYNAMIC_DISPATCH, "a dynamic-dispatch VI; not observed set in any file")
    BIT(lw_save_status, LW_SAVE_BREAKPOINT_SET, "suspend when called")
    BIT(lw_save_status, LW_SAVE_LIBRARY_PROTECTED, "set in every file whose BDPW section's first digest is not the MD5 of no bytes, and in some others; not every file it is set in has an owning library, and what it means is not established")
    BIT(lw_save_status, LW_SAVE_RUN_ON_OPEN, "run the VI when it opens")
    BIT(lw_save_status, LW_SAVE_SHOW_FRONT_PANEL_ON_CALL, "show the front panel when the VI is called")
    BIT(lw_save_status, LW_SAVE_BAD_COMPILE, "")
    BIT(lw_save_status, LW_SAVE_SUBROUTINE, "a subroutine-priority VI; priority is then LW_VI_PRIORITY_SUBROUTINE")
    BIT(lw_save_status, LW_SAVE_RECORD_DATA_SPACE, "")
    BIT(lw_save_status, LW_SAVE_COMPILER_BUG, "")
    BIT(lw_save_status, LW_SAVE_TYPEDEF, "a typedef control")
    BIT(lw_save_status, LW_SAVE_STRICT_TYPEDEF, "a strict-typedef control")
    BIT(lw_save_status, LW_SAVE_BAD_DATA_DISPLAY_OBJECT, "")
    BIT(lw_save_status, LW_SAVE_CONTROL_EDIT_CHANGED, "")
    BIT(lw_save_status, LW_SAVE_SAVE_PARALLEL, "")
    BIT(lw_save_status, LW_SAVE_LIBRARY_ISSUES_NO_RUN, "the owning library has a problem that stops the VI running")
    BIT(lw_save_status, LW_SAVE_ALLOW_AUTO_PREALLOCATION, "")
    BIT(lw_save_status, LW_SAVE_EVALUATION, "saved by an evaluation copy: its pictures carry a watermark")
    BIT(lw_save_status, LW_SAVE_STUDENT, "saved by a student copy: its pictures carry a watermark")
    BIT(lw_save_status, LW_SAVE_HAS_INSANE_ITEMS, "")
    BIT(lw_save_status, LW_SAVE_PROPERTY_TYPE_ISSUES, "")
    BIT(lw_save_status, LW_SAVE_BROKEN_POLYMORPHIC_VI, "")
    BIT(lw_vi_options, LW_VI_OPTION_TAGGED_AND_NOT_EDITED, "")
    BIT(lw_vi_options, LW_VI_OPTION_HIDE_INSTANCE_VI_CAPTION, "")
    BIT(lw_vi_options, LW_VI_OPTION_SYSTEM_VI, "hidden from the hierarchy window and the unopened-sub-VI lists")
    BIT(lw_vi_options, LW_VI_OPTION_VISIBLE_VI, "")
    BIT(lw_vi_options, LW_VI_OPTION_DEBUG_WINDOW_VI, "")
    BIT(lw_vi_options, LW_VI_OPTION_TEMPLATE_MASK, "")
    BIT(lw_vi_options, LW_VI_OPTION_SUPPRESS_TRANSACTION, "transactions are disabled: the VI is a template")
    BIT(lw_vi_options, LW_VI_OPTION_ALWAYS_CALLS_PARENT, "a dynamic-dispatch VI that always calls its parent")
    BIT(lw_vi_options, LW_VI_OPTION_UNDO_REDO_CHANGED_NO_TYPES, "")
    BIT(lw_vi_options, LW_VI_OPTION_INLINABLE_DIAGRAM, "the diagram is safe to inline")
    BIT(lw_vi_options, LW_VI_OPTION_SOURCE_ONLY, "the compiled code is saved in a separate file")
    BIT(lw_vi_options, LW_VI_OPTION_INLINE_IF_POSSIBLE, "inline into static callers when the diagram allows")
    BIT(lw_vi_options, LW_VI_OPTION_TRANSACTION_FAILING, "")
    BIT(lw_vi_options, LW_VI_OPTION_SSE_OPTIMIZATION_OFF, "SSE optimization disabled")
    BIT(lw_vi_options, LW_VI_OPTION_STUDENT_ONLY, "")
    BIT(lw_vi_options, LW_VI_OPTION_EVALUATION_ONLY, "")
    BIT(lw_vi_options, LW_VI_OPTION_ALLOW_POLYMORPHIC_TYPE_ADAPT, "a polymorphic VI that adapts to the wired type")
    BIT(lw_vi_options, LW_VI_OPTION_SHOULD_INLINE, "inlined into static callers")
    BIT(lw_vi_options, LW_VI_OPTION_RECALCULATE_FRONT_PANEL_DATA_SPACE, "")
    BIT(lw_vi_options, LW_VI_OPTION_POLYMORPHIC_VI, "not set in the corpus, whose polymorphic VIs are of kind LW_VI_KIND_POLYMORPHIC instead")
    BIT(lw_vi_options, LW_VI_OPTION_CAN_PASS_CLASS_TO_DLL, "")
    BIT(lw_vi_options, LW_VI_OPTION_UNDO_REDO_IN_PROGRESS, "")
    BIT(lw_vi_options, LW_VI_OPTION_DRAW_INSTANCE_ICON, "draw the instance icon rather than the polymorphic VI's")
    BIT(lw_vi_options, LW_VI_OPTION_SHOW_POLYMORPHIC_SELECTOR, "show the polymorphic selector when the VI is dropped on a diagram")
    BIT(lw_vi_options, LW_VI_OPTION_CLEAR_INDICATORS_ON_CALL, "clear charts and other indicators when called")
    BIT(lw_vi_options, LW_VI_OPTION_DEFAULT_GROWN_VIEW, "")
    BIT(lw_vi_options, LW_VI_OPTION_DO_NOT_CLONE, "")
    BIT(lw_vi_options, LW_VI_OPTION_PRIVATE_DATA_FOR_CLASS, "")
    BIT(lw_vi_options, LW_VI_OPTION_INSTANCE_VI, "an instance VI of an Express VI")
    BIT(lw_vi_options, LW_VI_OPTION_DEFAULT_ERROR_HANDLING, "automatic error handling")
    BIT(lw_vi_options, LW_VI_OPTION_REMOTE_PANEL, "")
    BIT(lw_vi_options, LW_VI_OPTION_SUPPRESS_INSTANCE_HALO, "")
    BIT(lw_vi_window, LW_VI_WINDOW_FLOATING, "floating, or hidden when LabVIEW is not the active application; bit 9 repeats it")
    BIT(lw_vi_window, LW_VI_WINDOW_CAN_CLOSE, "the user may close the window")
    BIT(lw_vi_window, LW_VI_WINDOW_CAN_RESIZE, "the user may resize the window")
    BIT(lw_vi_window, LW_VI_WINDOW_CAN_MINIMIZE, "the user may minimize the window")
    BIT(lw_vi_window, LW_VI_WINDOW_TRANSPARENT, "the window runs transparently")
    BIT(lw_vi_window, LW_VI_WINDOW_FLOATING9, "")
    BIT(lw_vi_buttons, LW_VI_BUTTON_RUN, "")
    BIT(lw_vi_buttons, LW_VI_BUTTON_RUN_CONTINUOUSLY, "")
    BIT(lw_vi_buttons, LW_VI_BUTTON_ABORT, "")
    BIT(lw_vi_panel, LW_VI_PANEL_VERTICAL_SCROLL_BAR, "")
    BIT(lw_vi_panel, LW_VI_PANEL_HORIZONTAL_SCROLL_BAR, "")
    BIT(lw_vi_panel, LW_VI_PANEL_TITLE_BAR, "")
    BIT(lw_vi_panel, LW_VI_PANEL_TOOLBAR, "show the toolbar while the VI runs")
    BIT(lw_vi_panel, LW_VI_PANEL_MENU_BAR, "show the menu bar while the VI runs")
    BIT(lw_vi_panel, LW_VI_PANEL_AUTO_CENTER, "center the window when the VI runs")
    BIT(lw_vi_panel, LW_VI_PANEL_SIZE_TO_SCREEN, "maximize the window when the VI runs")
    BIT(lw_vi_panel, LW_VI_PANEL_NO_RUNTIME_POPUP, "no default run-time shortcut menus on front-panel objects")
    BIT(lw_vi_panel, LW_VI_PANEL_MARK_RETURN_BUTTON, "highlight the Boolean control whose shortcut key is Enter")
    BIT(lw_vi_panel, LW_VI_PANEL_SCALE_PROPORTIONALLY, "keep the window's proportions across monitor resolutions")
    BIT(lw_vi_state, LW_VI_STATE_DEBUG_CAPABLE, "breakpoints, probes, highlighting and single-stepping are allowed")
    BIT(lw_vi_state, LW_VI_STATE_PRINT_AFTER_EXECUTION, "print the front panel every time the VI completes")
    VALUE(lw_vi_priority, LW_VI_PRIORITY_BACKGROUND, "")
    VALUE(lw_vi_priority, LW_VI_PRIORITY_NORMAL, "")
    VALUE(lw_vi_priority, LW_VI_PRIORITY_ABOVE_NORMAL, "")
    VALUE(lw_vi_priority, LW_VI_PRIORITY_HIGH, "")
    VALUE(lw_vi_priority, LW_VI_PRIORITY_TIME_CRITICAL, "")
    VALUE(lw_vi_priority, LW_VI_PRIORITY_SUBROUTINE, "set together with LW_SAVE_SUBROUTINE")
    VALUE(lw_vi_kind, LW_VI_KIND_DIALOG, "a dialog-box VI")
    VALUE(lw_vi_kind, LW_VI_KIND_PROBE, "a custom-probe VI")
    VALUE(lw_vi_kind, LW_VI_KIND_STANDARD, "a VI with a front panel and block diagram")
    VALUE(lw_vi_kind, LW_VI_KIND_CLIPBOARD, "a clipboard VI")
    VALUE(lw_vi_kind, LW_VI_KIND_GLOBAL, "the VI behind a global variable")
    VALUE(lw_vi_kind, LW_VI_KIND_HIERARCHY, "a hierarchy VI")
    VALUE(lw_vi_kind, LW_VI_KIND_CONTROL, "a custom control or indicator")
    VALUE(lw_vi_kind, LW_VI_KIND_CONFIG, "a configuration VI")
    VALUE(lw_vi_kind, LW_VI_KIND_PROXY_CALLER, "a proxy-caller VI")
    VALUE(lw_vi_kind, LW_VI_KIND_PROXY_CALLEE, "a proxy-callee VI")
    VALUE(lw_vi_kind, LW_VI_KIND_SUBSYSTEM, "a simulation subsystem")
    VALUE(lw_vi_kind, LW_VI_KIND_POLYMORPHIC, "a polymorphic VI, whose instances are the files of its VIVI links; its CPST section holds one menu text per instance, not the instances' names")
    VALUE(lw_vi_kind, LW_VI_KIND_FACADE, "an XControl facade")
    VALUE(lw_vi_kind, LW_VI_KIND_METHOD, "an XControl method")
    VALUE(lw_vi_system, LW_VI_SYSTEM_SAME_AS_CALLER, "")
    VALUE(lw_vi_system, LW_VI_SYSTEM_USER_INTERFACE, "")
    VALUE(lw_vi_system, LW_VI_SYSTEM_STANDARD, "")
    VALUE(lw_vi_system, LW_VI_SYSTEM_INSTRUMENT_IO, "")
    VALUE(lw_vi_system, LW_VI_SYSTEM_DATA_ACQUISITION, "")
    VALUE(lw_vi_system, LW_VI_SYSTEM_OTHER1, "")
    VALUE(lw_vi_system, LW_VI_SYSTEM_OTHER2, "")
    VALUE(lw_vi_style, LW_VI_STYLE_MODERN, "")
    VALUE(lw_vi_style, LW_VI_STYLE_CLASSIC, "")
    VALUE(lw_vi_style, LW_VI_STYLE_SYSTEM, "")
    VALUE(lw_vi_style, LW_VI_STYLE_SILVER, "")
    VALUE(lw_vi_style, LW_VI_STYLE_NXG, "")
    VALUE(lw_save_tail, LW_SAVE_TAIL_NONE, "nothing follows digest96")
    VALUE(lw_save_tail, LW_SAVE_TAIL_WORDS, "unknown112 and unknown116")
    VALUE(lw_save_tail, LW_SAVE_TAIL_GUID, "those words, then unknown120")
    VALUE(lw_save_tail, LW_SAVE_TAIL_GUID_BYTE, "those, then unknown136 as one byte")
    VALUE(lw_save_tail, LW_SAVE_TAIL_GUID_WORDS, "those words and unknown120, then unknown136 and unknown140")
    VALUE(lw_save_tail, LW_SAVE_TAIL_DIGEST, "those, then digest144")
    VALUE(lw_save_tail, LW_SAVE_TAIL_OTHER, "tail: what follows digest96 takes none of these forms")
    VALUE(lw_type_ref_form, LW_TYPE_REF_INDEX, "index: a big-endian u16, the 1-based position in the top-level list of the document's one VCTP pool")
    VALUE(lw_type_ref_form, LW_TYPE_REF_POOL, "pool: the section's own type pool, whose one top-level type is the type")
    VALUE(lw_type_ref_form, LW_TYPE_REF_PREFIXED, "a big-endian u16 equal to the body's length, then rest")
    VALUE(lw_image_form, LW_IMAGE_HEADER, "the geometry alone")
    VALUE(lw_image_form, LW_IMAGE_PNG, "the head and six more bytes, then a PNG")
    VALUE(lw_image_form, LW_IMAGE_PADDED_PNG, "the head and eight more bytes, then a PNG")
    VALUE(lw_image_form, LW_IMAGE_RASTER, "the head and six more bytes, then pixels")
    VALUE(lw_picture_form, LW_PICTURE_PNG, "")
    VALUE(lw_picture_form, LW_PICTURE_MNG, "")
    VALUE(lw_code_form, LW_CODE_IMAGE, "image: what follows the header, not read")
    VALUE(lw_code_form, LW_CODE_REGIONS, "regions, a fixup table and a trailer")
    VALUE(lw_code_form, LW_CODE_LISTS, "one region, a list of entries, a list of pages and a trailer")
    VALUE(lw_tag_store_form, LW_TAGS_VI, "entries: the VI's tags")
    VALUE(lw_tag_store_form, LW_TAGS_DIAGRAM, "objects: an oid and a tag count per object. entries: their tags in turn")
    VALUE(lw_icon_picture_form, LW_ICON_PICTURE_OTHER, "picture: the whole picture, not read")
    VALUE(lw_icon_picture_form, LW_ICON_PICTURE_PIXMAP, "one drawing instruction of opcode 0x1d: the pixel head and pixels")
    VALUE(lw_icon_picture_form, LW_ICON_PICTURE_MASKED, "one drawing instruction of opcode 0x28: the pixel head, pixels and mask")
    VALUE(lw_tag_value_framing, LW_TAG_VALUE_BARE, "the flattened variant alone")
    VALUE(lw_tag_value_framing, LW_TAG_VALUE_LENGTH, "a big-endian u32 length, then the flattened variant")
    VALUE(lw_tag_value_framing, LW_TAG_VALUE_SELF_LENGTH, "a big-endian u32 length that counts its own four bytes, then the value")
    VALUE(lw_class_role, LW_ROLE_UNKNOWN, "")
    VALUE(lw_class_role, LW_ROLE_ROOT, "")
    VALUE(lw_class_role, LW_ROLE_STRUCTURE, "")
    VALUE(lw_class_role, LW_ROLE_FRAME, "")
    VALUE(lw_class_role, LW_ROLE_NODE, "")
    VALUE(lw_class_role, LW_ROLE_TERMINAL, "")
    VALUE(lw_class_role, LW_ROLE_TERMINAL_CLUSTER, "")
    VALUE(lw_class_role, LW_ROLE_WIRE, "")
    VALUE(lw_class_role, LW_ROLE_DECORATION, "")
    VALUE(lw_class_role, LW_ROLE_PANE, "")
    VALUE(lw_class_role, LW_ROLE_CONTAINER, "")
    VALUE(lw_class_role, LW_ROLE_CONTROL, "")
    VALUE(lw_class_role, LW_ROLE_PART, "")
    VALUE(lw_heap_kind, LW_HEAP_DIAGRAM, "the block diagram: the heap of a BDHb section, or of a BDHc section")
    VALUE(lw_heap_kind, LW_HEAP_PANEL, "the front panel: the heap of an FPHb section, or of an FPHc section")
    VALUE(lw_carries_basis, LW_CARRIES_UNKNOWN, "nothing says; `carries` is 0")
    VALUE(lw_carries_basis, LW_CARRIES_TYPE, "from its type")
    VALUE(lw_carries_basis, LW_CARRIES_EVIDENCE, "it has no type; from the records it holds: a format string, a path, items, a symbol")
    VALUE(lw_carries_basis, LW_CARRIES_CATALOG, "nothing in the file says; from what the library knows of the built-in function that produces it")
    VALUE(lw_node_kind, LW_NODE_OTHER, "what it is, is said by its object's class, the row of LW_T_CLASS")
    VALUE(lw_node_kind, LW_NODE_PRIMITIVE, "a built-in function. what: key of LW_T_PRIMITIVE. variant: the word that selects which of its forms is drawn, 0 when it has one form")
    VALUE(lw_node_kind, LW_NODE_SUB_VI, "a call of another file. what: row of LW_T_LINK naming it, or LW_NONE. The link is one of the LIbd section whose offsets words list the oid of the call, else of the first of its descendants that a link of a kind it calls lists: the one of kind PUPV for a polymorphic VI call, SVVI for a strictly typed static VI reference and DyOM for a class method call, else IUVI. A strictly typed static VI reference labeled with the file's own name, bare or qualified by its owning libraries, names no link")
    VALUE(lw_node_kind, LW_NODE_STRUCTURE, "what: row of LW_T_STRUCTURE")
    VALUE(lw_node_kind, LW_NODE_CONSTANT, "what: row of LW_T_CONSTANT")
    VALUE(lw_node_kind, LW_NODE_FOREIGN_CALL, "a call into a shared library: see `text` and `path`")
    VALUE(lw_node_kind, LW_NODE_PANEL_TERMINAL, "stands for a control of the panel. what: row of LW_T_CONTROL, or LW_NONE. Its object holds no label text: its caption is that control's label")
    VALUE(lw_node_kind, LW_NODE_BORDER, "sits on the border of an in-place element structure and stands for one of its terminals. what: that row of LW_T_TERMINAL, or LW_NONE when it stands for none; only an array element or cluster member border node is given one. variant: lw_border_kind")
    VALUE(lw_node_kind, LW_NODE_XNODE, "an XNode, drawn as an image the file holds for it. what: row of LW_T_IMAGE of that image, or LW_NONE")
    VALUE(lw_node_kind, LW_NODE_VARIABLE, "a local or global variable (class 0x32): one terminal that reads or writes the value of a control. what: row of LW_T_LINK, of kind IUVI, of the global VI whose control it is, chosen as for LW_NODE_SUB_VI; LW_NONE for one with no link, which is labeled with a VI's name, mostly the file's own. Which control it names is not yet decoded")
    VALUE(lw_direction, LW_DIRECTION_UNKNOWN, "")
    VALUE(lw_direction, LW_SOURCE, "")
    VALUE(lw_direction, LW_SINK, "")
    VALUE(lw_terminal_role, LW_TERMINAL_PLAIN, "")
    VALUE(lw_terminal_role, LW_TERMINAL_TUNNEL, "")
    VALUE(lw_terminal_role, LW_TERMINAL_SHIFT_LEFT, "the side of a shift register that gives the previous iteration's value")
    VALUE(lw_terminal_role, LW_TERMINAL_SHIFT_RIGHT, "the side that takes this iteration's")
    VALUE(lw_terminal_role, LW_TERMINAL_ITERATION, "")
    VALUE(lw_terminal_role, LW_TERMINAL_COUNT, "")
    VALUE(lw_terminal_role, LW_TERMINAL_LOOP_CONDITION, "stops or continues a loop")
    VALUE(lw_terminal_role, LW_TERMINAL_TUNNEL_CONDITION, "decides whether a conditional tunnel takes this iteration's value")
    VALUE(lw_terminal_role, LW_TERMINAL_SELECTOR, "")
    VALUE(lw_terminal_role, LW_TERMINAL_SEQUENCE_TUNNEL, "on the border of a stacked sequence")
    VALUE(lw_terminal_role, LW_TERMINAL_FRAME_TUNNEL, "on the border between frames of a flat sequence")
    VALUE(lw_terminal_role, LW_TERMINAL_IN_PLACE_ARRAY, "border nodes of an in-place element structure")
    VALUE(lw_terminal_role, LW_TERMINAL_IN_PLACE_INDEX, "")
    VALUE(lw_terminal_role, LW_TERMINAL_IN_PLACE_ELEMENT, "")
    BIT(lw_terminal_flags, LW_TERMINAL_AUTO_INDEX, "a tunnel that indexes an array per iteration")
    BIT(lw_terminal_flags, LW_TERMINAL_HAS_ATTACH, "")
    BIT(lw_terminal_flags, LW_TERMINAL_HAS_RECT, "")
    BIT(lw_terminal_flags, LW_TERMINAL_INVERTED, "a condition that acts when false")
    BIT(lw_net_flags, LW_NET_ERROR, "some end of the net is an error cluster")
    BIT(lw_wire_known, LW_WIRE_TYPE, "")
    BIT(lw_wire_known, LW_WIRE_DIMENSIONS, "")
    BIT(lw_wire_known, LW_WIRE_ENDS_DISAGREE, "its ends have types that name different classes or different shapes, so `type` is one reading among several")
    VALUE(lw_route_fidelity, LW_ROUTE_NONE, "no segments: only the ends are known, whether the file holds no route or one the library did not place. The geometry of the terminals of files saved by LabVIEW 8.0 to 8.5 is not yet decoded")
    VALUE(lw_route_fidelity, LW_ROUTE_WALKED, "placed from one end; the far end was not checked")
    VALUE(lw_route_fidelity, LW_ROUTE_CLOSED, "placed, and it arrives at the far end")
    VALUE(lw_route_fidelity, LW_ROUTE_STUB, "the file gives no usable route; the segments are short legs drawn at the ends")
    BIT(lw_wire_end_has, LW_WIRE_END_ANCHOR, "")
    BIT(lw_wire_end_has, LW_WIRE_END_MEETS, "")
    BIT(lw_wire_end_has, LW_WIRE_END_BEHIND, "the face of `anchor` the wire heads for lies behind its last turn: a viewer whose picture of the thing is smaller than `anchor` drops the last run if its picture's face is behind too")
    VALUE(lw_end_placement, LW_END_NONE, "the wire has no segment at this end")
    VALUE(lw_end_placement, LW_END_ROUTE, "where the route in the file puts it")
    VALUE(lw_end_placement, LW_END_FACE, "on a face of `anchor`, or of a part inside it, that the wire meets: put there, not where the route in the file ends")
    VALUE(lw_end_placement, LW_END_CENTER, "at the middle of `anchor`: the head of a wire that leaves an icon")
    VALUE(lw_end_placement, LW_END_CLOSING, "one step past the route's own end, in the direction that closes it onto `anchor`")
    VALUE(lw_end_placement, LW_END_STUB_STRAIGHT, "the end of a straight stub")
    VALUE(lw_end_placement, LW_END_STUB_BENT, "the end of a stub with a bend")
    VALUE(lw_structure_kind, LW_STRUCTURE_OTHER, "")
    VALUE(lw_structure_kind, LW_STRUCTURE_FOR, "")
    VALUE(lw_structure_kind, LW_STRUCTURE_WHILE, "")
    VALUE(lw_structure_kind, LW_STRUCTURE_CASE, "")
    VALUE(lw_structure_kind, LW_STRUCTURE_STACKED_SEQUENCE, "")
    VALUE(lw_structure_kind, LW_STRUCTURE_FLAT_SEQUENCE, "")
    VALUE(lw_structure_kind, LW_STRUCTURE_DISABLE, "")
    VALUE(lw_structure_kind, LW_STRUCTURE_EVENT, "")
    VALUE(lw_structure_kind, LW_STRUCTURE_TIMED_LOOP, "")
    VALUE(lw_structure_kind, LW_STRUCTURE_IN_PLACE, "")
    VALUE(lw_structure_kind, LW_STRUCTURE_MATH_SCRIPT, "")
    BIT(lw_frame_flags, LW_FRAME_DISABLED, "the frame of a disable structure whose code does not run")
    VALUE(lw_case_text, LW_CASE_NUMBER, "the selector is a number: low and high")
    VALUE(lw_case_text, LW_CASE_TEXT, "the selector is a string: `text`")
    VALUE(lw_case_text, LW_CASE_PACKED_TEXT, "the selector is a string of up to four characters packed in `low`; `text` holds them, as lw_object.label")
    VALUE(lw_bound, LW_BOUND_SINGLE, "")
    VALUE(lw_bound, LW_BOUND_INCLUSIVE, "")
    VALUE(lw_bound, LW_BOUND_OPEN, "")
    VALUE(lw_constant_kind, LW_CONSTANT_UNDECODED, "only `raw`: the value, which the library does not read by its type; empty where the file holds it as a number, and where the library finds no value for it, which no diagram constant of the corpus is")
    VALUE(lw_constant_kind, LW_CONSTANT_INTEGER, "integer")
    VALUE(lw_constant_kind, LW_CONSTANT_FLOAT, "number")
    VALUE(lw_constant_kind, LW_CONSTANT_BOOLEAN, "integer: 0 or 1")
    VALUE(lw_constant_kind, LW_CONSTANT_TEXT, "text")
    VALUE(lw_constant_kind, LW_CONSTANT_PATH, "text: a path body. parts_*: its components. path_base")
    VALUE(lw_constant_kind, LW_CONSTANT_ARRAY, "integer: its element count. dims_*: its dimensions. elements_*: one row of LW_T_CONSTANT per element, except none for more than LW_CONSTANT_ELEMENT_ROWS_MAX elements of a fixed-size type (a number or a boolean), and none for an array within a control's default value (lw_control.default_value); raw then holds them after the dimensions, read by the element type")
    VALUE(lw_constant_kind, LW_CONSTANT_CLUSTER, "elements_*: one row of LW_T_CONSTANT per member, in member order")
    VALUE(lw_constant_kind, LW_CONSTANT_REFNUM, "integer: the refnum the file holds")
    VALUE(lw_constant_kind, LW_CONSTANT_TIMESTAMP, "integer: whole seconds since 1904-01-01 00:00 UTC. fraction: the part of a second")
    VALUE(lw_constant_kind, LW_CONSTANT_TYPE_DEFAULT, "the default value of its type. A constant of a file saved before LabVIEW 10.0 with no constValue attribute (0x26c) whose tdOffset attribute (0x127) names a type-map entry with UNSTORED11 (0x800) and no data slot; raw is empty")
    VALUE(lw_constant_kind, LW_CONSTANT_COMPLEX, "elements_*: two rows of LW_T_CONSTANT of kind LW_CONSTANT_FLOAT and type LW_NONE, the real part, then the imaginary part")
    BIT(lw_range, LW_RANGE_MINIMUM, "")
    BIT(lw_range, LW_RANGE_MAXIMUM, "")
    VALUE(lw_junction, LW_JUNCTION_NONE, "")
    VALUE(lw_junction, LW_JUNCTION_CROSS, "")
    VALUE(lw_junction, LW_JUNCTION_DOWN_RIGHT, "")
    VALUE(lw_junction, LW_JUNCTION_UP_RIGHT, "")
    VALUE(lw_junction, LW_JUNCTION_UP_DOWN, "")
    VALUE(lw_junction, LW_JUNCTION_ORIGIN, "several runs leave the wire's first point")
    BIT(lw_draw_flags, LW_DRAW_DISABLED, "inside a disabled frame")
    BIT(lw_draw_flags, LW_DRAW_ERROR_CASE, "a case frame chosen by an error")
    BIT(lw_draw_flags, LW_DRAW_HOLLOW, "a tunnel drawn hollow")
    BIT(lw_draw_flags, LW_DRAW_CENTER_DOT, "a tunnel drawn with a center dot")
    BIT(lw_draw_flags, LW_DRAW_WIRE_TERMINAL, "a border terminal drawn as the square a visible wire attaches to")
    BIT(lw_draw_flags, LW_DRAW_GLYPH, "a terminal drawn as a glyph on a structure's border")
    BIT(lw_draw_flags, LW_DRAW_SHELL_WRAP, "one of the rectangles an array shell wraps its elements in; `rect` is that rectangle. The object of an array's element is drawn once, on one cell: cell k lies k element sizes on from it inside the shell; which cell it is, is not yet decoded")
    BIT(lw_draw_flags, LW_DRAW_LABEL, "a label of a panel, drawn by a row of LW_PART_WHOLE; a diagram label's text is a row of LW_PART_TEXT")
    VALUE(lw_draw_part, LW_PART_WHOLE, "everything of the object not drawn by another row of it")
    VALUE(lw_draw_part, LW_PART_BACKING, "the filled box behind a label's text")
    VALUE(lw_draw_part, LW_PART_TEXT, "a label's or caption's text. A diagram label with no text of its own under a constant (an ancestor with a row of LW_T_CONSTANT) shows the nearest such constant's value")
    VALUE(lw_draw_part, LW_PART_ARROW, "the arrow from a label to what it is attached to, the only row that draws the attachment arrow object (diagram class 0x177)")
    VALUE(lw_draw_part, LW_PART_STRIP, "the strip of a case selector, without its text")
    BIT(lw_object_flags, LW_OBJECT_INDICATOR, "a control that shows a value and does not take one; on the part that draws a terminal, observed set where the terminal gives its wire's value")
    BIT(lw_object_flags, LW_OBJECT_LABEL_HIDDEN, "")
    BIT(lw_object_flags, LW_OBJECT_LABEL_NO_BACKING, "")
    BIT(lw_object_flags, LW_OBJECT_INPUT, "a terminal that takes its wire's value, unless the part that draws it has bit 0x1 (lw_terminal.part_flags): the 85 of the 5,402 terminals with this bit that have it, all unwired, give theirs")
    BIT(lw_object_flags, LW_OBJECT_SINK, "a terminal that takes its wire's value")
    BIT(lw_object_flags, LW_OBJECT_CONCATENATE, "on Build Array: inputs are joined; on a loop condition: stop if true; on a Bundle or Unbundle By Name node (class 0x63), set on Unbundle By Name, as the directions of its terminals show: one sink where set, one source and the rest sinks where clear, in 10,598 of 10,618 where set and 5,425 of 5,516 where clear")
    BIT(lw_object_flags, LW_OBJECT_TUNNEL_CENTER_DOT, "")
    BIT(lw_object_flags, LW_OBJECT_CONVERT_LEGACY, "")
    BIT(lw_object_flags, LW_OBJECT_GLYPH_HIDDEN, "a terminal drawn without its glyph")
    BIT(lw_object_flags, LW_OBJECT_TUNNEL_HOLLOW, "on a tunnel: it is drawn hollow (LW_DRAW_HOLLOW)")
    BIT(lw_object_flags, LW_OBJECT_CASE_INSENSITIVE, "the same bit on a case structure: read as the manual's Case Insensitive Match of string selector values; observed set also on case structures whose selector values are all numbers, and on some with none")
    BIT(lw_object_flags, LW_OBJECT_READ_LINES, "")
    VALUE(lw_object_text_kind, LW_OBJECT_TEXT_HELP, "its description: the first 0x19 slot of the tip strip object (class 0xc1) under it, empty slots counted. That this slot is the description is inferred from the texts (long, with <B> tags) and the manual's account of a description; the file does not name it")
    VALUE(lw_object_text_kind, LW_OBJECT_TEXT_TIP, "its tip strip: the second 0x19 slot of that tip strip object. That it is the tip strip is inferred from the texts (short, without tags) and the manual's account of a tip strip")
    VALUE(lw_object_text_kind, LW_OBJECT_TEXT_FORMAT, "a format string for its value")
    VALUE(lw_object_text_kind, LW_OBJECT_TEXT_PLOT_NAME, "")
    VALUE(lw_object_text_kind, LW_OBJECT_TEXT_SYMBOL, "the function a foreign call names")
    VALUE(lw_object_text_kind, LW_OBJECT_TEXT_METHOD, "")
    VALUE(lw_object_text_kind, LW_OBJECT_TEXT_ITEM_LABEL, "")
    VALUE(lw_object_text_kind, LW_OBJECT_TEXT_ITEM, "one item of an enum or ring, in order; one row per item")
    VALUE(lw_object_text_kind, LW_OBJECT_TEXT_LISTED, "a 0x19 text inside a list of an object other than a tip strip: names of the frames of some structures, rows of a listbox, entries of a graph legend; its role is not yet decoded")
    VALUE(lw_object_text_kind, LW_OBJECT_TEXT_PROPERTY_ITEM, "the name of a property item (class 0x110) of a diagram: its propItemName attribute (0x231), as App.UserName")
    BIT(lw_label_flags, LW_LABEL_HIDDEN, "")
    BIT(lw_label_flags, LW_LABEL_CENTERED, "")
    BIT(lw_label_flags, LW_LABEL_INSET, "")
    BIT(lw_label_flags, LW_LABEL_NO_BACKING, "")
    BIT(lw_label_flags, LW_LABEL_BOLD, "")
    VALUE(lw_path_base, LW_PATH_ABSOLUTE, "")
    VALUE(lw_path_base, LW_PATH_RELATIVE, "")
    VALUE(lw_path_base, LW_PATH_NOT_A_PATH, "")
    VALUE(lw_path_base, LW_PATH_UNC, "")
    VALUE(lw_path_base, LW_PATH_OTHER, "a form the library does not read: see the link part's bytes")
    VALUE(lw_path_base, LW_PATH_NONE, "no path: the row has none, or its part is a PTH0 of no bytes")
    VALUE(lw_border_kind, LW_BORDER_OTHER, "")
    VALUE(lw_border_kind, LW_BORDER_ARRAY_ELEMENT, "")
    VALUE(lw_border_kind, LW_BORDER_CLUSTER_MEMBER, "")
    VALUE(lw_text_encoding, LW_ENCODING_WINDOWS_1252, "code page 1252")
    VALUE(lw_text_encoding, LW_ENCODING_SHIFT_JIS, "code page 932")
    VALUE(lw_text_encoding, LW_ENCODING_GBK, "code page 936")
    VALUE(lw_text_encoding, LW_ENCODING_BIG5, "code page 950")
    VALUE(lw_text_encoding, LW_ENCODING_EUC_KR, "code page 949")
    VALUE(lw_text_encoding, LW_ENCODING_UTF_8, "")
    VALUE(lw_text_encoding_basis, LW_ENCODING_BASIS_ASCII, "no text holds a byte of 0x80 or more; the encoding is Windows-1252")
    VALUE(lw_text_encoding_basis, LW_ENCODING_BASIS_REGION, "lw_save_record.region names a locale")
    VALUE(lw_text_encoding_basis, LW_ENCODING_BASIS_PLATFORM, "the platform of the font table is one whose texts are UTF-8")
    VALUE(lw_text_encoding_basis, LW_ENCODING_BASIS_FONT, "a font of the font table has a name that belongs to one locale")
    VALUE(lw_text_encoding_basis, LW_ENCODING_BASIS_DETECTED, "the bytes of its texts: a guess")
    VALUE(lw_standing, LW_UNNAMED, "")
    VALUE(lw_standing, LW_SHAPE_ONLY, "")
    VALUE(lw_standing, LW_INFERRED, "")
    VALUE(lw_standing, LW_CONFIRMED, "")
    VALUE(lw_name_basis, LW_NAME_NONE, "the id has no name")
    VALUE(lw_name_basis, LW_NAME_CORPUS_LABEL, "a label the corpus attaches to nodes with the id")
    VALUE(lw_name_basis, LW_NAME_ADJACENCY, "the position of the id among neighboring ids whose names are known")
    VALUE(lw_name_basis, LW_NAME_REVIEW, "an icon review")
    VALUE(lw_name_basis, LW_NAME_TERMINAL_NAMES, "the names the files give the id's terminals, matched to the terminal list of one documented function")
    VALUE(lw_numeric_kind, LW_NUMERIC_NONE, "not a number: a boolean, or a code whose values have no fixed width")
    VALUE(lw_numeric_kind, LW_NUMERIC_SIGNED, "a two's-complement integer")
    VALUE(lw_numeric_kind, LW_NUMERIC_UNSIGNED, "an unsigned integer, the value of an enum among them")
    VALUE(lw_numeric_kind, LW_NUMERIC_FLOAT, "a binary floating-point number; of 16 bytes, extended precision")
    VALUE(lw_numeric_kind, LW_NUMERIC_COMPLEX, "two floating-point numbers of half the width each, the real part, then the imaginary part")
    VALUE(lw_type_family, LW_FAMILY_OTHER, "")
    VALUE(lw_type_family, LW_FAMILY_VOID, "")
    VALUE(lw_type_family, LW_FAMILY_INTEGER, "signed and unsigned integers of every width")
    VALUE(lw_type_family, LW_FAMILY_FLOAT, "real floating point numbers of every width")
    VALUE(lw_type_family, LW_FAMILY_COMPLEX, "")
    VALUE(lw_type_family, LW_FAMILY_FIXED_POINT, "")
    VALUE(lw_type_family, LW_FAMILY_ENUM, "an integer with named values")
    VALUE(lw_type_family, LW_FAMILY_BOOLEAN, "")
    VALUE(lw_type_family, LW_FAMILY_STRING, "")
    VALUE(lw_type_family, LW_FAMILY_PATH, "")
    VALUE(lw_type_family, LW_FAMILY_PICTURE, "")
    VALUE(lw_type_family, LW_FAMILY_TIMESTAMP, "")
    VALUE(lw_type_family, LW_FAMILY_ARRAY, "")
    VALUE(lw_type_family, LW_FAMILY_CLUSTER, "")
    VALUE(lw_type_family, LW_FAMILY_VARIANT, "")
    VALUE(lw_type_family, LW_FAMILY_WAVEFORM, "waveforms and digital data")
    VALUE(lw_type_family, LW_FAMILY_REFNUM, "")
    VALUE(lw_type_family, LW_FAMILY_CLASS, "an object of a LabVIEW class")
    VALUE(lw_type_family, LW_FAMILY_FUNCTION, "a connector pane")
    VALUE(lw_type_family, LW_FAMILY_TYPEDEF, "")
    VALUE(lw_type_family, LW_FAMILY_TAG, "names of channels, tasks, resources and the like")
    BIT(lw_type_view_flags, LW_TYPE_VIEW_ERROR_CLUSTER, "a cluster of a boolean, a 32-bit integer and a string: an error")
    BIT(lw_parameter_flags, LW_PARAMETER_OUTPUT, "an output: the control on its slot is an indicator")
    BIT(lw_parameter_flags, LW_PARAMETER_BIT9, "observed; what it stands for is not established")
    BIT(lw_parameter_flags, LW_PARAMETER_BIT10, "observed only on outputs; the low byte of the word then names the slot of an input, mostly of the same type; what it stands for is not established")
    BIT(lw_parameter_flags, LW_PARAMETER_RECOMMENDED, "recommended")
    BIT(lw_parameter_flags, LW_PARAMETER_REQUIRED, "required; a parameter with neither this nor RECOMMENDED is observed, and whether it reads as optional is not established")
    BIT(lw_parameter_flags, LW_PARAMETER_BIT15, "observed only on parameters of a class type; what it stands for is not established")
    BIT(lw_parameter_flags, LW_PARAMETER_BIT16, "observed; what it stands for is not established")
    BIT(lw_parameter_flags, LW_PARAMETER_BIT17, "observed; what it stands for is not established")
    VALUE(lw_id_space, LW_IDS_ATTRIBUTE, "LW_RECORD_NUMBER, and LW_RECORD_BYTES without LW_FORM_OPCODE")
    VALUE(lw_id_space, LW_IDS_OPCODE, "LW_RECORD_BYTES with LW_FORM_OPCODE")
    VALUE(lw_id_space, LW_IDS_REFERENCE, "LW_RECORD_REFERENCE")
    VALUE(lw_id_space, LW_IDS_LIST, "LW_RECORD_LIST")
    VALUE(lw_id_space, LW_IDS_TOKEN, "LW_RECORD_TOKEN")
    VALUE(lw_value_kind, LW_VALUE_UNKNOWN, "")
    VALUE(lw_value_kind, LW_VALUE_NUMBER, "")
    VALUE(lw_value_kind, LW_VALUE_FLAG, "")
    VALUE(lw_value_kind, LW_VALUE_COLOR, "")
    VALUE(lw_value_kind, LW_VALUE_ENUM, "")
    VALUE(lw_value_kind, LW_VALUE_ORDINAL, "")
    VALUE(lw_value_kind, LW_VALUE_COORDINATE, "")
    VALUE(lw_value_kind, LW_VALUE_SIZE, "")
    VALUE(lw_value_kind, LW_VALUE_POINT, "")
    VALUE(lw_value_kind, LW_VALUE_PACKED_TEXT, "")
    VALUE(lw_value_kind, LW_VALUE_RECT, "")
    VALUE(lw_value_kind, LW_VALUE_F64, "")
    VALUE(lw_value_kind, LW_VALUE_OID, "")
    VALUE(lw_value_kind, LW_VALUE_TEXT, "")
    VALUE(lw_value_kind, LW_VALUE_STRING_TABLE, "")
    VALUE(lw_value_kind, LW_VALUE_PATH, "")
    VALUE(lw_value_kind, LW_VALUE_FLATTENED, "")
    VALUE(lw_value_kind, LW_VALUE_WIRE_TABLE, "a number, or bytes: the compressed table of a wire's segments, which the wire derivation reads")
    VALUE(lw_rule, LW_RULE_HEADER_COPY, "the info area begins with a copy of the 32-byte file header; bytes: the copy the file holds")
    VALUE(lw_rule, LW_RULE_RESERVED_WORDS, "the three words after the header copy are 0, 0 and 32; bytes: the 12 bytes the file holds")
    VALUE(lw_rule, LW_RULE_DATA_SIZE, "the header's data size is the info offset less the data offset; bytes: the word the file holds")
    VALUE(lw_rule, LW_RULE_DATA_LEAD, "the first section of the data area starts at the data offset; bytes: what lies before it")
    VALUE(lw_rule, LW_RULE_TRAILING_BYTES, "the file ends where the info area ends; bytes: what follows it")
    VALUE(lw_rule, LW_RULE_SECTION_GAP, "a section's stored bytes are followed by zero bytes up to the next multiple of 4; bytes: what follows them up to the next section or the info area")
    VALUE(lw_rule, LW_RULE_DESCRIPTOR_WORD8, "the word at offset 8 of a section descriptor is zero; bytes: the word the file holds")
    VALUE(lw_rule, LW_RULE_DESCRIPTOR_WORD16, "the word at offset 16 of a section descriptor is zero; bytes: the word the file holds")
    VALUE(lw_rule, LW_RULE_HEAP_LENGTH, "a heap begins with its body length less 4; bytes: the word the file holds")
    VALUE(lw_rule, LW_RULE_TYPE_LENGTH, "a type descriptor begins with its own length; bytes: the word the file holds, which for a base nested in a typedef exceeds its extent")
    VALUE(lw_rule, LW_RULE_LINK_COUNT, "a link list's entry count is the number of links it holds; bytes: the count the file holds where the walk stopped early")
    VALUE(lw_rule, LW_RULE_LINK_TERMINATOR, "a link list ends with the word 3; bytes: the word the file holds")
    VALUE(lw_rule, LW_RULE_ROW_RANGE, "every row a field names lies inside its table")
    VALUE(lw_rule, LW_RULE_SPAN_RANGE, "every span lies inside the pool")
    VALUE(lw_rule, LW_RULE_TABLE_CODE, "a table field names a table that can hold the row")
    VALUE(lw_rule, LW_RULE_BOOLEAN, "every boolean field holds 0 or 1")
    VALUE(lw_rule, LW_RULE_FILE_ROW, "LW_T_FILE has exactly one row")
    VALUE(lw_rule, LW_RULE_BLOCK_ORDER, "the sections of one tag are contiguous")
    VALUE(lw_rule, LW_RULE_DATA_ORDER, "data_order numbers the sections 0 to n-1")
    VALUE(lw_rule, LW_RULE_NAME_ORDER, "name_order numbers the named sections 0 to n-1, and an unnamed section has an empty name")
    VALUE(lw_rule, LW_RULE_SECTION_BODY, "each head row belongs to exactly one section and names it back")
    VALUE(lw_rule, LW_RULE_DEVIATION_TARGET, "a deviation names a row of its rule's table, with bytes of the rule's size")
    VALUE(lw_rule, LW_RULE_HEAP_RECORDS, "the heaps, then the c heaps, own consecutive runs of records in section order")
    VALUE(lw_rule, LW_RULE_RECORD_SCOPE, "scopes nest, and only an unclosed scope's record lies open at the end of its heap")
    VALUE(lw_rule, LW_RULE_RECORD_FORM, "a record's fields can be written as one record form")
    VALUE(lw_rule, LW_RULE_ITEM_FORM, "an item's kind and value fit the list that holds it")
    VALUE(lw_rule, LW_RULE_TYPED_FORM, "the rows of a typed section can be written as its body")
    VALUE(lw_rule, LW_RULE_C_HEAP_VALUES, "a c heap holds one value per object or reference whose oid tag 0xfd stands bare, and four per number of no bytes whose id is 0x1f, 0x22, 0x23, 0x2d, 0x4a, 0x4c, 0x5f, 0x7a, 0x87, 0x8b, 0xd6, 0x10d, 0x129, 0x163 or 0x164")
    VALUE(lw_fault_reason, LW_FAULT_HEAP_TOO_SHORT, "")
    VALUE(lw_fault_reason, LW_FAULT_HEAP_TRUNCATED, "framing of the heap stopped at lw_fault.at")
    VALUE(lw_fault_reason, LW_FAULT_HEAP_UNKNOWN_LEAD, "framing of the heap stopped at lw_fault.at")
    VALUE(lw_fault_reason, LW_FAULT_HEAP_MARKER, "framing of the heap stopped at lw_fault.at")
    VALUE(lw_fault_reason, LW_FAULT_HEAP_LIST_LEAD, "framing of the heap stopped at lw_fault.at")
    VALUE(lw_fault_reason, LW_FAULT_HEAP_ITEM_TAG, "framing of the heap stopped at lw_fault.at")
    VALUE(lw_fault_reason, LW_FAULT_HEAP_WIDE_ESCAPE, "framing of the heap stopped at lw_fault.at")
    VALUE(lw_fault_reason, LW_FAULT_HEAP_REFERENCE_FORM, "framing of the heap stopped at lw_fault.at")
    VALUE(lw_fault_reason, LW_FAULT_HEAP_CLOSE_LIST, "framing of the heap stopped at lw_fault.at")
    VALUE(lw_fault_reason, LW_FAULT_HEAP_CLOSE_UNOPENED, "framing of the heap stopped at lw_fault.at")
    VALUE(lw_fault_reason, LW_FAULT_HEAP_CLOSE_MISMATCH, "framing of the heap stopped at lw_fault.at")
    VALUE(lw_fault_reason, LW_FAULT_NESTED_FILE_REFUSED, "")
    VALUE(lw_fault_reason, LW_FAULT_TYPES_UNDECODED, "")
    VALUE(lw_fault_reason, LW_FAULT_REENCODE_DIFFERS, "lw_fault.at is the first byte where the re-encoded rows differ from the body")
    VALUE(lw_fault_reason, LW_FAULT_TYPE_MAP_UNDECODED, "")
    VALUE(lw_fault_reason, LW_FAULT_HEAP_TYPES_UNDECODED, "")
    VALUE(lw_fault_reason, LW_FAULT_LINK_UNDECODED, "")
    VALUE(lw_fault_reason, LW_FAULT_LINK_STOPPED, "the walk of the links stopped at lw_fault.at")
    VALUE(lw_fault_reason, LW_FAULT_DATA_SPACE_NO_CONTEXT, "")
    VALUE(lw_fault_reason, LW_FAULT_DATA_SPACE_UNDECODED, "")
    VALUE(lw_fault_reason, LW_FAULT_DATA_SPACE_STOPPED, "the walk of the default values stopped at lw_fault.at")
    VALUE(lw_fault_reason, LW_FAULT_DECLARED_UNDECODED, "")
    VALUE(lw_fault_reason, LW_FAULT_HEAP_LENGTH_WIDTH, "framing of the heap stopped at lw_fault.at")
    VALUE(lw_fault_reason, LW_FAULT_OLDER_FORM_NOT_DERIVED, "a heap in the BDHc/FPHc or BDHP/FPHP form, which the derived tables do not read: no object is derived from it")
    VALUE(lw_link_slot, LW_LINK_SLOT_BASIC_NAME, "the target's qualified name: the libraries that own it, outermost first, then its name")
    VALUE(lw_link_slot, LW_LINK_SLOT_BASIC_PATH, "the path of the target file: a link's first path")
    VALUE(lw_link_slot, LW_LINK_SLOT_PATH_EMPTY_TAIL, "the four bytes after a path of no bytes; role not established")
    VALUE(lw_link_slot, LW_LINK_SLOT_BASIC_TAIL, "the bytes after the basic path in files of LabVIEW 8.5 and later; role not established")
    VALUE(lw_link_slot, LW_LINK_SLOT_TWO_WORD, "a number of two bytes, or four when its top bit is set; role not established")
    VALUE(lw_link_slot, LW_LINK_SLOT_VI_REFERENCE_FLAG, "from LabVIEW 14, a byte; unless it is 0xff, no LW_LINK_SLOT_VI_REFERENCE follows")
    VALUE(lw_link_slot, LW_LINK_SLOT_VI_REFERENCE, "twelve bytes of a typed link; role not established")
    VALUE(lw_link_slot, LW_LINK_SLOT_TYPED_TAIL, "four bytes ending a typed link from LabVIEW 12; role not established")
    VALUE(lw_link_slot, LW_LINK_SLOT_OFFSETS, "words: oids of objects of the linking file that use the target")
    VALUE(lw_link_slot, LW_LINK_SLOT_LEGACY_OFFSETS, "words of files before LabVIEW 8.6, read as LW_LINK_SLOT_OFFSETS")
    VALUE(lw_link_slot, LW_LINK_SLOT_HEAP_PATH, "the path of the file of the library that owns the target; empty when none is recorded")
    VALUE(lw_link_slot, LW_LINK_SLOT_SUB_VI_NAME, "a name an IUVI link holds after its paths; role not established")
    VALUE(lw_link_slot, LW_LINK_SLOT_FLAG, "a byte; of a VIVI link, not 0 when a GUID follows")
    VALUE(lw_link_slot, LW_LINK_SLOT_FIXED_SKIP, "bytes of a fixed length whose role is not established")
    VALUE(lw_link_slot, LW_LINK_SLOT_NAME, "a qualified name of a list of names and paths")
    VALUE(lw_link_slot, LW_LINK_SLOT_PATH, "the path that follows a LW_LINK_SLOT_NAME")
    VALUE(lw_link_slot, LW_LINK_SLOT_BOOLEAN, "a boolean of one or two bytes; role not established")
    VALUE(lw_link_slot, LW_LINK_SLOT_STRING, "a text with a four-byte length; role by kind")
    VALUE(lw_link_slot, LW_LINK_SLOT_COUNT, "the number of entries of the list that follows")
    VALUE(lw_link_slot, LW_LINK_SLOT_API_CACHE_HEAD, "the head of an API cache; role not established")
    VALUE(lw_link_slot, LW_LINK_SLOT_API_CACHE, "numbers of an API cache; role not established")
    VALUE(lw_link_slot, LW_LINK_SLOT_HEAP_API_OFFSETS, "LW_LINK_SLOT_OFFSETS of a link of kind DyOM, PNOM or one whose kind ends in PI")
    VALUE(lw_link_slot, LW_LINK_SLOT_FILE_TAIL, "four bytes before the offsets of a link to a file; role not established")
    VALUE(lw_link_slot, LW_LINK_SLOT_ASSEMBLY_PATH, "the path of a .NET assembly, from LabVIEW 10")
    VALUE(lw_link_slot, LW_LINK_SLOT_ASSEMBLY_NAME, "one of the four names of a .NET assembly, before LabVIEW 8.5")
    VALUE(lw_link_slot, LW_LINK_SLOT_FUNCTION_NAME, "the name of the function a shared-library link calls")
    VALUE(lw_link_slot, LW_LINK_SLOT_TYPE_DESCRIPTOR, "a type descriptor, stepped over unread")
    VALUE(lw_link_slot, LW_LINK_SLOT_TOP_INDEX, "a top-level type index after the type descriptors; role not established")
    VALUE(lw_link_slot, LW_LINK_SLOT_MEMBER_OWNERS, "the owners of a member, outermost first")
    VALUE(lw_link_slot, LW_LINK_SLOT_MEMBER_LENGTH, "the length byte of a member's name record")
    VALUE(lw_link_slot, LW_LINK_SLOT_MEMBER_TAG, "the tag byte of a member's name record; role not established")
    VALUE(lw_link_slot, LW_LINK_SLOT_MEMBER_NAME, "the member's name")
    VALUE(lw_link_slot, LW_LINK_SLOT_GUID, "the GUID of a VIVI link, as 36 characters")
    VALUE(lw_link_slot, LW_LINK_SLOT_API_CACHE_DATA, "the counted bytes of an API cache, held as LW_LINK_SKIP; role not established")
    BIT(lw_type_map_flags, LW_TYPE_MAP_FLAG_STORED_VALUE0, "the entry's whole value is stored")
    BIT(lw_type_map_flags, LW_TYPE_MAP_FLAG_FRONT_PANEL_OPERATION, "a cluster entry of which one member is stored: member 2 (0-based) before LabVIEW 10.0, member 1 from 10.0")
    BIT(lw_type_map_flags, LW_TYPE_MAP_FLAG_UNSTORED3, "no value is stored")
    BIT(lw_type_map_flags, LW_TYPE_MAP_FLAG_CHART_HISTORY, "a cluster entry of which members 1 to 3 are stored")
    BIT(lw_type_map_flags, LW_TYPE_MAP_FLAG_MEMBER3_STORED, "read as a cluster entry of which member 3 is stored; set in no entry of the corpus")
    BIT(lw_type_map_flags, LW_TYPE_MAP_FLAG_MEMBER2_STORED, "read as a cluster entry of which member 2 is stored; set in no entry of the corpus")
    BIT(lw_type_map_flags, LW_TYPE_MAP_FLAG_FIRST_MEMBER_SKIPPED, "read as leaving out the first of the members a cluster entry stores; set in no entry of the corpus")
    BIT(lw_type_map_flags, LW_TYPE_MAP_FLAG_UNSTORED10, "no value is stored")
    BIT(lw_type_map_flags, LW_TYPE_MAP_FLAG_UNSTORED11, "no value is stored; before LabVIEW 10.0, the value of the constant that names the entry is the default value of its type")
    BIT(lw_type_map_flags, LW_TYPE_MAP_FLAG_HAS_SAVE_DATA, "the entry's whole value is stored, unless it has UNSTORED3, UNSTORED10 or UNSTORED11")
};

__attribute__((visibility("hidden"))) const uint32_t lw_schema_enum_value_count = COUNT(lw_schema_enum_values);

#define PLACED(t) (1ull << (t))
#define PLACED_FIELDS                                                                                          \
  (PLACED(LW_T_FILE) | PLACED(LW_T_SECTION) | PLACED(LW_T_OPAQUE) | PLACED(LW_T_HEAP) | PLACED(LW_T_HEAP_TYPES) | PLACED(LW_T_DATA_SPACE) |      \
   PLACED(LW_T_LINK_LIST) | PLACED(LW_T_PICTURE) | PLACED(LW_T_TAG_STORE) | PLACED(LW_T_TAG_ENTRY) | PLACED(LW_T_C_HEAP) | \
   PLACED(LW_T_RECORD) | PLACED(LW_T_TYPE) | PLACED(LW_T_DATA_SLOT) | PLACED(LW_T_LINK_PART) | \
   PLACED(LW_T_TEXT_BLOCK) | PLACED(LW_T_NUMBER_BLOCK) | PLACED(LW_T_NUMBER_RECORD) | PLACED(LW_T_DIGEST) |         \
   PLACED(LW_T_VERSION) | PLACED(LW_T_SAVE_RECORD) | PLACED(LW_T_HISTORY) | PLACED(LW_T_FONT_TABLE) |              \
   PLACED(LW_T_FONT) | PLACED(LW_T_TYPE_REF) | PLACED(LW_T_ICON) | PLACED(LW_T_IMAGE) | PLACED(LW_T_PICTURE_CHUNK) | \
   PLACED(LW_T_CODE) | PLACED(LW_T_CODE_REGION) | PLACED(LW_T_CODE_IMPORT) | PLACED(LW_T_CODE_FIXUP) |            \
   PLACED(LW_T_VARIANT) | PLACED(LW_T_ICON_LAYER) | PLACED(LW_T_PRINT) | PLACED(LW_T_METAFILE) |                  \
   PLACED(LW_T_METAFILE_RECORD) | PLACED(LW_T_TEXT_RECORD) | PLACED(LW_T_DIRECTORY) | PLACED(LW_T_DIRECTORY_ENTRY))
_Static_assert(LW_T_DIRECTORY_ENTRY < 64, "a stored table passes the bits of PLACED_FIELDS");
_Static_assert(sizeof(lw_table_info) == 4 * sizeof(void *) + 8, "lw_table_info changed size");

#define INFO(tname, table, name, S, LAYER, DOC) [tname] = {table, #S, DOC, name##_fields, COUNT(name##_fields), (uint16_t)sizeof(S), LAYER, (tname) < 64 && ((PLACED_FIELDS >> ((tname) & 63)) & 1)},

static const lw_table_info tables[LW_T_COUNT_] = {
    INFO(LW_T_FILE, "file", file, lw_file, LW_STORED, "the file as a whole; one row. The file as a whole. Offsets, sizes, the second copy of the header and all padding are not here: lw_emit works them out")
    INFO(LW_T_SECTION, "section", section, lw_section, LW_STORED, "every section, block by block in the order the file lists them. One section. Key: tag and id together, as (tag << 32) | (uint32_t)id")
    INFO(LW_T_OPAQUE, "opaque", opaque, lw_opaque, LW_STORED, "the body of a section the library does not read. The body of a section the library carries without reading")
    INFO(LW_T_DEVIATION, "deviation", deviation, lw_deviation, LW_STORED, "where the file breaks a rule lw_emit would apply. A place where the file does not hold what the format's rules imply. lw_emit applies every rule except where a row here says otherwise, so a file that follows the rules has no rows")
    INFO(LW_T_WORD, "word", word, lw_word, LW_STORED, "lists of numbers owned by rows of other tables")
    INFO(LW_T_TEXT, "text", text, lw_text, LW_STORED, "lists of texts owned by rows of other tables")
    INFO(LW_T_HEAP, "heap", heap, lw_heap, LW_STORED, "one per BDHb or FPHb section")
    INFO(LW_T_RECORD, "record", record, lw_record, LW_STORED, "every record of every heap, in file order. One record of a heap. A heap is a stream of records; some open a scope that later records sit inside, which makes the stream a tree. The record that closes a scope is not a row: it follows from the one that opened it. In an lw_heap's body, after its big-endian u32 length, a record begins with a lead byte and an id byte, and its id is the lead's low two bits (the page) above the id byte. A lead of 0x04 to 0x06 is an LW_RECORD_NUMBER of no value bytes. A lead above 0x1f whose low nibble is 4 to 6 is an attribute: of high nibble 0xc an LW_RECORD_BYTES, whose third byte is its length, or 0xff and a big-endian u16, or 0xfe and a big-endian u32, and then its bytes; of any other an LW_RECORD_NUMBER, followed by its value, big-endian, in as many bytes as the high nibble says (2: one, 4: two, 6: three, 8: four; 0 and 0xe none, 0xe being LW_FORM_FLAG_SET). A lead of 0x10 to 0x13 whose fourth byte is an item tag opens a scope: an LW_RECORD_OBJECT when its third byte is 2 and the items are 0xfe and the class code (big-endian u16), then 0xfd and the oid; else an LW_RECORD_LIST of as many items as its third byte says, big-endian u16 numbers after one 0xfb, or each a tag and a value (0xfd an oid; 0xfe, or 0xfa, a big-endian u16). A lead of 0x14 to 0x17 whose third byte is 1 and fourth 0xfd is an LW_RECORD_REFERENCE, the oid after it. An oid is a big-endian u16 below 0x8000, else 0x80 0x00 and a big-endian u32. A lead of 0x08 to 0x0b closes the open scope of that page and id byte and is no row; any other lead up to 0x1f is an LW_RECORD_TOKEN of those two bytes. An lw_c_heap differs where lw_record_form says")
    INFO(LW_T_ITEM, "item", item, lw_item, LW_STORED, "the items of records that are lists")
    INFO(LW_T_TYPE_POOL, "type_pool", type_pool, lw_type_pool, LW_STORED, "one per type pool")
    INFO(LW_T_TYPE, "type", type, lw_type, LW_STORED, "one type descriptor")
    INFO(LW_T_TYPE_MAP, "type_map", type_map, lw_type_map, LW_STORED, "one per TM80 section. Which top-level types have a default value in the data space, and how it is stored")
    INFO(LW_T_TYPE_MAP_ENTRY, "type_map_entry", type_map_entry, lw_type_map_entry, LW_STORED, "one per entry of a type map")
    INFO(LW_T_HEAP_TYPES, "heap_types", heap_types, lw_heap_types, LW_STORED, "one per DTHP section. Where the types that heap objects name begin")
    INFO(LW_T_DATA_SPACE, "data_space", data_space, lw_data_space, LW_STORED, "one per DFDS section")
    INFO(LW_T_DATA_SLOT, "data_slot", data_slot, lw_data_slot, LW_STORED, "one default value, flattened by its type. A type-map entry has none when it has UNSTORED3, UNSTORED10 or UNSTORED11; else, with HAS_SAVE_DATA or STORED_VALUE0, its whole value, read by the entry's type; else, for a cluster entry, some of its members end to end: with FRONT_PANEL_OPERATION member 2 (0-based) in a file saved before LabVIEW 10.0 and member 1 from 10.0, with CHART_HISTORY members 1 to 3. Before 10.0 every control and every diagram constant names its entry by its tdOffset attribute (0x127); from 10.0 none does, most entries are blocks of the compiled data space, and which control or constant an entry belongs to is not yet decoded")
    INFO(LW_T_LINK_LIST, "link_list", link_list, lw_link_list, LW_STORED, "one per link info section. The links of a list are consecutive rows, and the lists cover LW_T_LINK in order")
    INFO(LW_T_LINK, "link", link, lw_link, LW_STORED, "one thing the file depends on. The links of a list are consecutive rows, and the lists cover the table in order")
    INFO(LW_T_LINK_PART, "link_part", link_part, lw_link_part, LW_STORED, "the pieces of a dependency's body, in file order")
    INFO(LW_T_TEXT_BLOCK, "text_block", text_block, lw_text_block, LW_STORED, "one per section that holds texts. A section made of texts")
    INFO(LW_T_NUMBER_BLOCK, "number_block", number_block, lw_number_block, LW_STORED, "one per section that holds numbers. A section made of numbers: tables of object ids, small fixed records, counted lists")
    INFO(LW_T_NUMBER_RECORD, "number_record", number_record, lw_number_record, LW_STORED, "one record of a number block of form LW_NUMBERS_RECORDS or LW_NUMBERS_SCOPES")
    INFO(LW_T_DIGEST, "digest", digest, lw_digest, LW_STORED, "one per digest section. A section of 16-byte digests whose inputs are not known")
    INFO(LW_T_VERSION, "version", version, lw_version, LW_STORED, "one per vers section. A version record")
    INFO(LW_T_SAVE_RECORD, "save_record", save_record, lw_save_record, LW_STORED, "one per LVSR section. The save record: a version word, the VI's kind, its settings and its status bits. Integers are big-endian in the file")
    INFO(LW_T_HISTORY, "history", history, lw_history, LW_STORED, "one per HIST section. The revision history record. Integers are big-endian in the file")
    INFO(LW_T_FONT_TABLE, "font_table", font_table, lw_font_table, LW_STORED, "one per FTAB section. The font table the heaps' text runs name fonts from. Integers are big-endian in the file")
    INFO(LW_T_FONT, "font", font, lw_font, LW_STORED, "one font of a font table. Its name follows the records as a Pascal string, the names packed in the order of the fonts that have one")
    INFO(LW_T_TYPE_REF, "type_ref", type_ref, lw_type_ref, LW_STORED, "A section that names one type: the connector pane's (CONP, CPC2, CPD2) or the front panel's datalog type (FPTD). Of a control, a global or a polymorphic VI (lw_save_record.vi_type), CONP names a type that is not a function wherever the document has a VCTP section to resolve it in; it is lw_summary.connector")
    INFO(LW_T_ICON, "icon", icon, lw_icon, LW_STORED, "one per icon section. A 32 by 32 icon of palette indices, rows top to bottom")
    INFO(LW_T_IMAGE, "image", image, lw_image, LW_STORED, "one per DSIM section. A data-space image. The head repeats the geometry and holds zero words; lw_emit writes those")
    INFO(LW_T_PICTURE, "picture", picture, lw_picture, LW_STORED, "A PNG or MNG stream. Its signature, chunk lengths and checksums are not stored")
    INFO(LW_T_PICTURE_CHUNK, "picture_chunk", picture_chunk, lw_picture_chunk, LW_STORED, "one chunk of a picture")
    INFO(LW_T_CODE, "code", code, lw_code, LW_STORED, "one per VICD section. Compiled code for one architecture. Integers are little-endian in the file but architecture. The header is five words, unknown0, architecture, table_at, unknown12 and unknown16, and the characters \"code\". In LW_CODE_IMAGE, image holds what follows. LW_CODE_REGIONS is read for the architectures i386 and m386, whose address words are 4 bytes, and wx64, mx64 and AM64, whose address words are 8; what follows the header is: unknown24, unknown28, an address word of zero, and the offset of the trailer as an address word; fill zero bytes, then the regions back to back up to table_at; the fixup table: the word 0xBADEEBAD, the number of imports, the number of regions, two zero words and each region's offset; each import as its two half-words, a count and that many fixups; and each region's offset again, a count and that many fixups; the trailer: the characters \"CODE\", trailer_unknown4, two address words of zero, the trailer's offset again, a count of texts, and each text as a word of its length and its bytes, padded with zero bytes to a multiple of four. LW_CODE_LISTS is read for the same architectures; what follows the header is: unknown24 and unknown28 when unknown12 has bit 0x100, an address word of zero, and the offset of the trailer as an address word; one region, up to table_at; entries: eight bytes an entry, an offset word that lies in the region and two half-words, up to and including the first entry whose offset word is 1; an address word of zero; pages: a half-word count of 64 KiB pages and, for each page in turn, a half-word count and that many half-word offsets within the page, each the place in the region of an address word whose value is an offset into the region; fill zero bytes up to the trailer; the trailer: the characters \"CODE\", trailer_unknown4, trailer_fill zero bytes, the trailer's offset again as an address word, and, when counted is 1, a count of texts and the texts as in LW_CODE_REGIONS. Offsets are from the start of the section. The library frames every count, offset and word of those layouts; it classes the bytes of the regions as machine code and data for the architecture and does not interpret them")
    INFO(LW_T_CODE_REGION, "code_region", code_region, lw_code_region, LW_STORED, "one region of a code section of form LW_CODE_REGIONS, or the one region of a code section of form LW_CODE_LISTS, which lists no fixups")
    INFO(LW_T_CODE_IMPORT, "code_import", code_import, lw_code_import, LW_STORED, "one import of a code section's fixup table: two half-words that are framed but whose roles are not known, and the fixups listed after them")
    INFO(LW_T_CODE_FIXUP, "code_fixup", code_fixup, lw_code_fixup, LW_STORED, "one fixup of a code section. One fixup: a place in a region and the words the table gives it")
    INFO(LW_T_TAG_STORE, "tag_store", tag_store, lw_tag_store, LW_STORED, "one per VITS, BDTS or FPTS section. A store of (name, value) tags")
    INFO(LW_T_TAG_ENTRY, "tag_entry", tag_entry, lw_tag_entry, LW_STORED, "one tag: a name and a flattened variant")
    INFO(LW_T_VARIANT, "variant", variant, lw_variant, LW_STORED, "one per STR  section, per flattened variant a tag holds, and per attribute. A flattened variant: the version word of the LabVIEW that flattened it, its own types, the value of its top-level type flattened by that type, and its attributes, each a u32-counted name and a variant")
    INFO(LW_T_ICON_EDIT, "icon_edit", icon_edit, lw_icon_edit, LW_STORED, "one per value of the tag NI_IconEditor the library frames. The document of the icon editor, as a VI keeps it in its tag NI_IconEditor: the bytes of a string variant after its length word, in the one form the library frames. Integers are big-endian. The bytes are the version text, a carriage return and a zero byte, then a flattened object of one class level: the u32 1, the count of levels; the qualified name of its class as a byte that counts the bytes after it to the end of the name, each part as a Pascal string, and a zero byte; zero bytes up to a multiple of four from the count; the class version as four u16; the u32 length of the object's data; that data: unknown0 and unknown2 as u16; a path, the characters \"PTH0\", the u32 length of what follows, the u16 path type, a u16 count and the components as Pascal strings; the composite picture, u32-counted; a u32 count of layers and the layers, each a flattened object of the same shape whose data lw_icon_layer describes; four u32-counted texts; four u32 words; the font name, u32-counted; five bytes")
    INFO(LW_T_ICON_LAYER, "icon_layer", icon_layer, lw_icon_layer, LW_STORED, "one layer of an icon edit. Its data is unknown0 and unknown4 as i32, its picture, u32-counted, its name, u32-counted, unknown_end0, unknown_end1 and unknown_end2 as u16. A picture of form LW_ICON_PICTURE_PIXMAP or LW_ICON_PICTURE_MASKED is one drawing instruction: the u16 opcode, the u32 length of what follows, the u32 length of the pixels, top, left, bottom and right as i16, depth as u16, unknown20 and unknown24 as u32, unknown28 as u16, the pixels and, for 0x28, the mask")
    INFO(LW_T_PRINT, "print", print, lw_print, LW_STORED, "one per PRT section. Print settings. Integers and floats are little-endian in the file; a float is held as the bits of an IEEE single")
    INFO(LW_T_METAFILE, "metafile", metafile, lw_metafile, LW_STORED, "one per WEMF section. A Windows enhanced metafile. Integers are little-endian in the file")
    INFO(LW_T_METAFILE_RECORD, "metafile_record", metafile_record, lw_metafile_record, LW_STORED, "one record of a metafile after its header. A record of type 76 (EMR_BITBLT) or 81 (EMR_STRETCHDIBITS) of the open specification [MS-EMF] is read, when its offsets place its bitmap right after its fixed fields, as those fields (23 or 18 little-endian words, in the specification's order), the bitmap's header and color table (bitmap_info), and its pixels (bits). A record of type 70 (EMR_COMMENT) whose data is a public comment holding a Windows metafile (identifier GDIC, comment type 0x80000001) is read, when its sizes agree, as seven little-endian words (the data size, the identifier, the comment type, three words not interpreted and the metafile's size), the metafile (windows_metafile), and the bytes that pad the record (parameters). A record of type 9, 10 or 11 (EMR_SETWINDOWEXTEX, EMR_SETWINDOWORGEX, EMR_SETVIEWPORTEXTEX) of two words, 17 to 20, 24, 25, 37 or 48 (EMR_SETMAPMODE, EMR_SETBKMODE, EMR_SETPOLYFILLMODE, EMR_SETROP2, EMR_SETTEXTCOLOR, EMR_SETBKCOLOR, EMR_SELECTOBJECT, EMR_SELECTPALETTE) of one, or 38 (EMR_CREATEPEN) of five, is read as those little-endian words. So, when its sizes agree, is a record of type 49 (EMR_CREATEPALETTE): a handle, the palette's version 0x300 and entry count as the low and high halves of one word, and each entry; of type 14 (EMR_EOF): the entry count, the offset 16, each palette entry and the record's size; and of type 75 (EMR_EXTSELECTCLIPRGN): the region's size, the mode and the region, a 32-byte header and its rectangles, as words. Other records keep their parameters")
    INFO(LW_T_TEXT_RECORD, "text_record", text_record, lw_text_record, LW_STORED, "one per TRec section. A text record. Integers are big-endian in the file")
    INFO(LW_T_C_HEAP, "c_heap", c_heap, lw_c_heap, LW_STORED, "A heap in the c encoding, a BDHc or FPHc section: a big-endian u32 counting the bytes after it, a stream of records, a table of big-endian u16 values, and a big-endian u32 giving the table's length in bytes. The stream is read by the rules of lw_heap's records, except that an object or reference holds no oid (LW_FORM_BARE_OID, LW_FORM_VOID_OID)")
    INFO(LW_T_DIRECTORY, "directory", directory, lw_directory, LW_STORED, "A library's directory, an ADir section: big-endian u32 words, the second the characters adir, then a big-endian u32 count and that many entries")
    INFO(LW_T_DIRECTORY_ENTRY, "directory_entry", directory_entry, lw_directory_entry, LW_STORED, "one entry of a directory: eight big-endian u32 words and a Pascal string, then zero bytes to a multiple of four bytes from the start of the section")
    INFO(LW_T_FAULT, "fault", fault, lw_fault, LW_DERIVED, "what could not be decoded, and why. Where decoding stopped, and why. A heap of LW_T_C_HEAP (BDHc, FPHc) is framed into records and a BDHP or FPHP heap is held opaque, but no object, node, wire or control is derived from either: each such section has a fault of reason LW_FAULT_OLDER_FORM_NOT_DERIVED")
    INFO(LW_T_OBJECT, "object", object, lw_object, LW_DERIVED, "the objects the heap records describe, as a tree. One object of a diagram or panel: a node, a wire, a terminal, a control, a label. Rows are in the order the heaps hold them, so an object's descendants are the rows after it up to `end`, and its children are found by starting at the row after it and stepping to each one's `end`; the rows of one heap ascend by `record`, so the object a record opens is found by bisection. Key: oid, which is unique across both heaps of a file")
    INFO(LW_T_REFERENCE, "reference", reference, lw_reference, LW_DERIVED, "every reference from one object to another")
    INFO(LW_T_EXTENT, "extent", extent, lw_extent, LW_DERIVED, "where each stored row lies in the emitted file. Where one stored row lies in the file lw_emit writes in the LW_EMIT_INFLATED form, and where single fields of it lie. Rows are in file order, a row before its fields. Every stored row of the document has at least one extent of its own (field LW_NO_FIELD), which covers all that is written for it, the length words and padding of its parts included; a row that writes nothing, as a code region or a number block of no bytes, has an extent of length 0. A field extent covers the field's own bytes and nothing else: a text without the length before it, the bytes of an LW_RECORD_BYTES record (its `value` field) without the record's head, which lw_coverage counts undecoded when the record's id has no row of LW_T_ATTRIBUTE or one of value kind LW_VALUE_UNKNOWN or LW_VALUE_NUMBER, or for a defaultData record (0x25a) as lw_coverage.undecoded says. A field that has no bytes of its own, or none at all, has no extent. Two fields with bytes have none either: lw_font.name, whose bytes follow the font entries of their table, outside the font's row extent, and the value of an LW_RECORD_NUMBER record, which is the last `extent` bytes of the record's row extent, big-endian. A field extent lies inside its row's extent, but for the fields of LW_T_SECTION, which lie in the info area: its tag in the entry of its block, which the block's sections share, its id in its descriptor and its name in the name table. Only the tables whose lw_table_info.placed_fields is 1 have field extents, and not for every field; in a table whose placed_fields is 0, a row's extent is where its fields lie, together. Extents of the same range are in the order of how deep their table lies under the tables that hold its rows through rows fields, the shallowest first, so that a row comes before the rows it holds; then of their tables, then of their rows. The container's own framing has no extent of its own: the extent of an LW_T_SECTION row covers its length word and its body; the padding after a section, the info area, block list, descriptors and name table lie in the extent of the LW_T_FILE row alone, but where a row of LW_T_DEVIATION (one of rule LW_RULE_SECTION_GAP among them) stands for some of them, which has its own extent. The rows of a document nested in a section (LW_T_FILE) are not here: the inner document's own LW_T_EXTENT places them in its own emission, which is the section's body inflated. A consumer that holds the bytes given to lw_parse maps each section to its stored bytes so: the image starts at lw_file.image_at; the first section starts at offset 32 of the image, plus the length of the bytes of the deviation of rule LW_RULE_DATA_LEAD when there is one; the sections follow in data_order, each a big-endian u32 length and that many stored bytes, then as many bytes as the section's deviation of rule LW_RULE_SECTION_GAP holds when it has one, else zeros up to the next offset of the image that is a multiple of 4; the info area starts where the last section's padding ends. When lw_section.compressed is 0 the stored bytes are the body. When it is 1 they are a big-endian u32, the length of the body inflated, then a zlib stream (RFC 1950) that inflates to the body; that word, the stream and the padding after them are not in the LW_EMIT_INFLATED form. Byte k of a section's body is byte `at` + 4 + k of the emission, `at` that of the section's row extent; a byte of a compressed section has no stored position of its own. Which of the two a section is, lw_section.compressed says: the stored bytes are not to be sniffed. A document lw_open gives was parsed from its section's inflated body")
    INFO(LW_T_NODE, "node", node, lw_node, LW_DERIVED, "what data flows through on a diagram. One thing on a diagram that data flows through")
    INFO(LW_T_TERMINAL, "terminal", terminal, lw_terminal, LW_DERIVED, "where wires attach. One place a wire can attach")
    INFO(LW_T_WIRE, "wire", wire, lw_wire, LW_DERIVED, "one wire net")
    INFO(LW_T_WIRE_END, "wire_end", wire_end, lw_wire_end, LW_DERIVED, "the ends of the wires")
    INFO(LW_T_WIRE_SEGMENT, "wire_segment", wire_segment, lw_wire_segment, LW_DERIVED, "the straight runs of the wires as a viewer draws them. One straight run of a wire, in diagram coordinates, as a viewer draws it: the route the file holds, moved and trimmed to meet what its ends are on. A route that is a single point is one segment whose ends are equal")
    INFO(LW_T_STRUCTURE, "structure", structure, lw_structure, LW_DERIVED, "loops, cases, sequences")
    INFO(LW_T_FRAME, "frame", frame, lw_frame, LW_DERIVED, "the frames of the structures. A frame's object has no bounds. A frame of a flat sequence lies at the bounds of its object's parent, the sequence frame that holds it")
    INFO(LW_T_CASE_RANGE, "case_range", case_range, lw_case_range, LW_DERIVED, "the selector values of the frames")
    INFO(LW_T_CONSTANT, "constant", constant, lw_constant, LW_DERIVED, "the constants of the diagrams, read by their types, then the default values of the controls (lw_control.default_value), then the elements and members of both")
    INFO(LW_T_CONTROL, "control", control, lw_control, LW_DERIVED, "the controls and indicators of a panel. One control or indicator of a panel: one row per data container. The members of a cluster and the elements of an array have none; read their lw_object.type and carries, the lw_label rows they own and their rows of LW_T_OBJECT_TEXT. A control file (LVCC) is observed to have at most one. Its connector (lw_summary.connector) is observed to be a typedef whose base is the control's type where its save record has LW_SAVE_TYPEDEF, and the control's own type row where it has neither LW_SAVE_TYPEDEF nor LW_SAVE_STRICT_TYPEDEF")
    INFO(LW_T_DRAW, "draw", draw, lw_draw, LW_DERIVED, "what a viewer shows, in the order to paint it, for each diagram and each panel. An object is one row unless its parts are painted at different times; then it has one row per part, each at its place in the order. The signal object of a wire has a row with an empty `rect` at the place in the order its wire is painted; the wire objects (class 0x1d) that hold the parts of a wire have none. Every tab page has rows; which page a tab control shows is not yet decoded")
    INFO(LW_T_DERIVED_WORD, "derived_word", derived_word, lw_word, LW_DERIVED, "lists of numbers owned by rows of derived tables")
    INFO(LW_T_DERIVED_TEXT, "derived_text", derived_text, lw_text, LW_DERIVED, "lists of texts owned by rows of derived tables")
    INFO(LW_T_LINK_NAME, "link_name", link_name, lw_link_name, LW_DERIVED, "what one dependency is called: its first qualified name. One row per link, in link order, so row i names link i")
    INFO(LW_T_LINK_PATH, "link_path", link_path, lw_link_path, LW_DERIVED, "where each dependency's files are, as path components. One row per path a link holds, in part order: the first, of slot LW_LINK_SLOT_BASIC_PATH, is the target file; one of slot LW_LINK_SLOT_HEAP_PATH is the file of the library that owns the target, empty when none is recorded. In a relative path each leading empty component goes up one level from the file that holds the link, the first to that file's folder, and the components after them go down from there; a path is observed to continue past a .lvclass or .llb file to a member inside it. A relative path whose first component is not empty names no folder: of a link of kind IUVI or VIVI, that component is the summary name of a document nested in the linking one; of a link of kind NEXF, DSEF, DNDA or DNVA, it is the path's one component, a bare library or assembly name, as kernel32.dll or mscorlib. A relative path in a document nested in another is observed to resolve against the outer file's path followed by the instance, as a folder, and some one level higher")
    INFO(LW_T_TYPE_VIEW, "type_view", type_view, lw_type_view, LW_DERIVED, "what each type comes to once the rows it points at are followed: resolved, element, members. One row per row of LW_T_TYPE")
    INFO(LW_T_TYPE_MEMBER, "type_member", type_member, lw_type_member, LW_DERIVED, "the members of clusters and the parameters of functions, in order. The members of the view of lw_summary.connector, when that is a function, are the slots of the connector pane")
    INFO(LW_T_SUMMARY, "summary", summary, lw_summary, LW_DERIVED, "one row: what the file is")
    INFO(LW_T_UTF8_TEXT, "utf8_text", utf8_text, lw_utf8_text, LW_DERIVED, "every text that is not plain ASCII, as UTF-8. One text of the document that holds a byte of 0x80 or more, read in the document's code page; a text that is not valid in it is read as Windows-1252. One row per distinct span, ascending by `source.at`, then `source.len`. Key: `source`. A text with no row is ASCII and is its own UTF-8")
    INFO(LW_T_COVERAGE, "coverage", coverage, lw_coverage, LW_DERIVED, "how much of one section the library understands. One row per section, in section order")
    INFO(LW_T_OBJECT_TEXT, "object_text", object_text, lw_object_text, LW_DERIVED, "the texts objects carry besides their label. One text an object carries besides its label. Rows of one object are contiguous and in the order the file holds them")
    INFO(LW_T_LABEL, "label", label, lw_label, LW_DERIVED, "how one label is set. One row per label object")
    INFO(LW_T_TEXT_RUN, "text_run", text_run, lw_text_run, LW_DERIVED, "the font runs of the labels")
    INFO(LW_T_TAG, "tag", tag, lw_tag, LW_CATALOG, "what the library knows of each section tag. In catalog rows a span points into the catalog pool: lw_pool with a null document, never a document's pool")
    INFO(LW_T_CLASS, "class", class, lw_class, LW_CATALOG, "what the library knows of each object class")
    INFO(LW_T_ATTRIBUTE, "attribute", attribute, lw_attribute, LW_CATALOG, "what the library knows of each record id")
    INFO(LW_T_TYPE_CODE, "type_code", type_code, lw_type_code, LW_CATALOG, "what the library knows of each type code")
    INFO(LW_T_REFNUM_KIND, "refnum_kind", named_code, lw_named_code, LW_CATALOG, "what the library knows of each kind of refnum type. A number the format uses as a code, and its name")
    INFO(LW_T_MEASURE_FLAVOR, "measure_flavor", named_code, lw_named_code, LW_CATALOG, "what the library knows of each flavor of measurement type. A number the format uses as a code, and its name")
    INFO(LW_T_PRIMITIVE, "primitive", primitive, lw_primitive, LW_CATALOG, "what the library knows of each built-in function")
    INFO(LW_T_PRIMITIVE_TERMINAL, "primitive_terminal", primitive_terminal, lw_primitive_terminal, LW_CATALOG, "where wires meet each built-in function, measured. Where a wire meets a terminal of a node drawn at one size. Not in any file: measured. An axis that was not measured is INT16_MIN")
    INFO(LW_T_RULE, "rule", rule_info, lw_rule_info, LW_CATALOG, "the rules deviations and refusals name")
    INFO(LW_T_ENUM, "enum", enum_value, lw_enum_value, LW_CATALOG, "every value of every enumeration of the header, and of the enumerations the header names in comments. One value of one enumeration. Rows of one enumeration are contiguous and in declaration order")
};

LW_API const lw_table_info *lw_describe(lw_table table) {
  return table < LW_T_COUNT_ ? &tables[table] : NULL;
}

LW_API uint16_t lw_table_count(void) { return LW_T_COUNT_; }
