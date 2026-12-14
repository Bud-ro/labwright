#include <stddef.h>
#include <stdint.h>

#include "labwright_rsrc.h"
#include "labwright_rsrc_docs.h"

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
  X(x, lw_rule) X(x, lw_wrapper) X(x, lw_record_shape) X(x, lw_record_flags) X(x, lw_item_kind)              \
  X(x, lw_type_grammar) X(x, lw_type_shape) X(x, lw_type_map_form) X(x, lw_type_map_flags)                  \
  X(x, lw_heap_type_list_form) X(x, lw_link_part_kind) X(x, lw_link_slot) X(x, lw_text_form)                    \
  X(x, lw_number_form) X(x, lw_number_scope) X(x, lw_digest_form) X(x, lw_vi_status_flags) X(x, lw_vi_option_flags) X(x, lw_vi_window_flags)     \
  X(x, lw_vi_hidden_button_flags) X(x, lw_vi_panel_flags) X(x, lw_vi_state_flags) X(x, lw_vi_priority) X(x, lw_vi_kind)             \
  X(x, lw_vi_execution_system) X(x, lw_vi_control_style) X(x, lw_save_tail_form) X(x, lw_type_ref_form) X(x, lw_image_form)        \
  X(x, lw_picture_form) X(x, lw_code_form) X(x, lw_tag_store_form) X(x, lw_tag_value_framing)               \
  X(x, lw_icon_picture_form) X(x, lw_fault_reason) X(x, lw_carries_basis) X(x, lw_class_role)               \
  X(x, lw_heap_kind) X(x, lw_object_flags) X(x, lw_node_kind) X(x, lw_border_kind) X(x, lw_path_base) X(x, lw_direction)         \
  X(x, lw_terminal_role) X(x, lw_terminal_flags) X(x, lw_net_flags) X(x, lw_wire_flags)                     \
  X(x, lw_route_fidelity) X(x, lw_end_placement) X(x, lw_wire_end_flags) X(x, lw_junction)                    \
  X(x, lw_structure_kind) X(x, lw_frame_flags) X(x, lw_case_text_form) X(x, lw_bound) X(x, lw_constant_kind)     \
  X(x, lw_control_flags) X(x, lw_draw_flags) X(x, lw_type_view_flags) X(x, lw_parameter_flags) X(x, lw_text_encoding)                        \
  X(x, lw_text_encoding_basis) X(x, lw_object_text_kind) X(x, lw_label_flags) X(x, lw_draw_part)            \
  X(x, lw_standing) X(x, lw_id_space) X(x, lw_value_kind) X(x, lw_type_family) X(x, lw_numeric_kind) X(x, lw_name_basis)
#define OPEN_TYPES(X, x) X(x, lw_vi_execution_system) X(x, lw_vi_priority) X(x, lw_vi_kind) X(x, lw_vi_control_style)

#define AS_REFERS(x, t, T) lw_##t##_row: LW_T_##T,
#define AS_NAME(x, e) e: #e,
#define AS_ONE(x, e) e: 1,
#define AS_OPEN(x, e) e: LW_FIELD_FLAG_OPEN,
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

#define DOC(S, m) LW_DOC_##S##__##m
#define FIELD(S, m, T, key, ref) {#m, DOC(S, m), AT(S, m, PLAIN(MEMBER(S, m))), (uint16_t)SZ(S, m), T, key, ref, NULL, 0, 0, NULL, NULL},
#define ELEMENT(S, m, i, e, T, key, ref, flags) {#m "_" #e, DOC(S, m##_##e), AT(S, m[i], PLAIN(MEMBER(S, m[i]))), (uint16_t)SZ(S, m[i]), T, key, ref, NULL, flags, 0, NULL, NULL},
#define ROWS(S, m, flags) {#m, DOC(S, m), AT(S, m##_first, PLAIN(MEMBER(S, m##_count))), (uint16_t)(SZ(S, m##_first) + SZ(S, m##_count)), LW_FIELD_TYPE_ROWS, 0, REFERS(MEMBER(S, m##_first)), NULL, flags, 0, NULL, NULL},
#define ENUM(S, m, T, key, ref) {#m, DOC(S, m), AT(S, m, CODED(MEMBER(S, m))), (uint16_t)SZ(S, m), T, key, ref, VALUES_OF(MEMBER(S, m)), OPENNESS(MEMBER(S, m)), 0, NULL, NULL},
#define SORTED (LW_FIELD_FLAG_SORTED << 8)
#define NULLABLE (LW_FIELD_FLAG_NULLABLE << 8)
#define ROW(S, m, key) {#m, DOC(S, m), AT(S, m, REFERS(MEMBER(S, m)) != LW_NO_TABLE), (uint16_t)SZ(S, m), LW_FIELD_TYPE_ROW, (uint8_t)((key) & 0xff), REFERS(MEMBER(S, m)), NULL, (uint16_t)((key) >> 8), 0, NULL, NULL},
#define EXTRA(...) EXTRA_(__VA_ARGS__)
#define EXTRA_(S, m, T, key, ref, v, flags, sel, nc, cs) {#m, DOC(S, m), AT(S, m, PLAIN(MEMBER(S, m))), (uint16_t)SZ(S, m), T, key, ref, v, flags, nc, sel, cs},

#define FIELD_SIZE(S, m, T, key, ref) +SZ(S, m)
#define ELEMENT_SIZE(S, m, i, ...) +SZ(S, m[i])
#define ROWS_SIZE(S, m, flags) +SZ(S, m##_first) + SZ(S, m##_count)
#define ENUM_SIZE(S, m, T, key, ref) +SZ(S, m)
#define ROW_SIZE(S, m, key) +SZ(S, m)
#define EXTRA_SIZE(S, m, ...) +SZ(S, m)

#define TABLE(name, S, SIZE)                                                                              \
  static const lw_field name##_fields[] = {name##_FIELDS(FIELD, ELEMENT, ROWS, ENUM, ROW, EXTRA)};        \
  _Static_assert(0 name##_FIELDS(FIELD_SIZE, ELEMENT_SIZE, ROWS_SIZE, ENUM_SIZE, ROW_SIZE, EXTRA_SIZE) == sizeof(S), \
                 #S " has padding or a field the description leaves out");                               \
  _Static_assert(sizeof(S) == (SIZE), #S " is not the size the description expects");

static const lw_case section_body_cases[] = {{LW_T_FILE, EVERY_BIT, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE}};
static const lw_case carries_cases[] = {
    {LW_CARRIES_BASIS_TYPE, EVERY_BIT, LW_FIELD_TYPE_CODE, 0, LW_T_TYPE_CODE}, {LW_CARRIES_BASIS_EVIDENCE, EVERY_BIT, LW_FIELD_TYPE_CODE, 0, LW_T_TYPE_CODE},
    {LW_CARRIES_BASIS_CATALOG, EVERY_BIT, LW_FIELD_TYPE_CODE, 0, LW_T_TYPE_CODE}};
static const lw_case record_value_cases[] = {
    {LW_RECORD_SHAPE_OBJECT, EVERY_BIT, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE},  {LW_RECORD_SHAPE_LIST, EVERY_BIT, LW_FIELD_TYPE_ROWS, 0, LW_T_ITEM},
    {LW_RECORD_SHAPE_NUMBER, EVERY_BIT, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE},  {LW_RECORD_SHAPE_BYTES, EVERY_BIT, LW_FIELD_TYPE_SPAN, 0, LW_NO_TABLE},
    {LW_RECORD_SHAPE_REFERENCE, EVERY_BIT, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE}, {LW_RECORD_SHAPE_TOKEN, EVERY_BIT, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE}};
static const lw_case type_a_cases[] = {
    {LW_TYPE_SHAPE_NUMERIC, EVERY_BIT, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE},  {LW_TYPE_SHAPE_ENUM, EVERY_BIT, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE},
    {LW_TYPE_SHAPE_STRING, EVERY_BIT, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE},   {LW_TYPE_SHAPE_ARRAY, EVERY_BIT, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE},
    {LW_TYPE_SHAPE_FUNCTION, EVERY_BIT, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE}, {LW_TYPE_SHAPE_MEASURE, EVERY_BIT, LW_FIELD_TYPE_CODE, 0, LW_T_MEASURE_FLAVOR},
    {LW_TYPE_SHAPE_REFNUM, EVERY_BIT, LW_FIELD_TYPE_CODE, 0, LW_T_REFNUM_KIND}, {LW_TYPE_SHAPE_POINTER, EVERY_BIT, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE},
    {LW_TYPE_SHAPE_TYPEDEF, EVERY_BIT, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE},  {LW_TYPE_SHAPE_POLY, EVERY_BIT, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE},
    {LW_TYPE_SHAPE_TAG, EVERY_BIT, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE},      {LW_TYPE_SHAPE_BLOCK, EVERY_BIT, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE},
    {LW_TYPE_SHAPE_BLOCK_OF, EVERY_BIT, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE}, {LW_TYPE_SHAPE_HOLDER, EVERY_BIT, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE},
    {LW_TYPE_SHAPE_UNIT, EVERY_BIT, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE}};
static const lw_case type_b_cases[] = {
    {LW_TYPE_SHAPE_FUNCTION, EVERY_BIT, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE}, {LW_TYPE_SHAPE_REFNUM, EVERY_BIT, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE},
    {LW_TYPE_SHAPE_TYPEDEF, EVERY_BIT, LW_FIELD_TYPE_ROW, 0, LW_T_TYPE},    {LW_TYPE_SHAPE_TAG, EVERY_BIT, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE},
    {LW_TYPE_SHAPE_BLOCK_OF, EVERY_BIT, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE}};
static const lw_case type_c_cases[] = {{LW_TYPE_SHAPE_FUNCTION, EVERY_BIT, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE}};
static const lw_case link_part_value_cases[] = {
    {LW_LINK_PART_KIND_NAME, EVERY_BIT, LW_FIELD_TYPE_ROWS, 0, LW_T_TEXT},     {LW_LINK_PART_KIND_PATH, EVERY_BIT, LW_FIELD_TYPE_FOURCC, 0, LW_NO_TABLE},
    {LW_LINK_PART_KIND_NUMBER, EVERY_BIT, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE},  {LW_LINK_PART_KIND_WORDS, EVERY_BIT, LW_FIELD_TYPE_ROWS, 0, LW_T_WORD}};
static const lw_case link_part_bytes_cases[] = {
    {LW_LINK_PART_KIND_PATH, EVERY_BIT, LW_FIELD_TYPE_SPAN, 0, LW_NO_TABLE}, {LW_LINK_PART_KIND_TEXT, EVERY_BIT, LW_FIELD_TYPE_TEXT, 0, LW_T_UTF8_TEXT}};
static const lw_case text_block_value_cases[] = {
    {LW_TEXT_FORM_PATH, EVERY_BIT, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE}, {LW_TEXT_FORM_BOOKMARKS, EVERY_BIT, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE}};
static const lw_case number_block_value_cases[] = {{LW_NUMBER_FORM_ZEROS, EVERY_BIT, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE}};
static const lw_case node_what_cases[] = {
    {LW_NODE_KIND_PRIMITIVE, EVERY_BIT, LW_FIELD_TYPE_CODE, 0, LW_T_PRIMITIVE},   {LW_NODE_KIND_SUB_VI, EVERY_BIT, LW_FIELD_TYPE_ROW, 0, LW_T_LINK},
    {LW_NODE_KIND_STRUCTURE, EVERY_BIT, LW_FIELD_TYPE_ROW, 0, LW_T_STRUCTURE},    {LW_NODE_KIND_CONSTANT, EVERY_BIT, LW_FIELD_TYPE_ROW, 0, LW_T_CONSTANT},
    {LW_NODE_KIND_PANEL_TERMINAL, EVERY_BIT, LW_FIELD_TYPE_ROW, 0, LW_T_CONTROL}, {LW_NODE_KIND_BORDER, EVERY_BIT, LW_FIELD_TYPE_ROW, 0, LW_T_TERMINAL},
    {LW_NODE_KIND_XNODE, EVERY_BIT, LW_FIELD_TYPE_ROW, 0, LW_T_IMAGE},            {LW_NODE_KIND_VARIABLE, EVERY_BIT, LW_FIELD_TYPE_ROW, 0, LW_T_LINK}};
static const lw_case wire_type_code_cases[] = {{LW_WIRE_FLAG_HAS_TYPE_CODE, LW_WIRE_FLAG_HAS_TYPE_CODE, LW_FIELD_TYPE_CODE, 0, LW_T_TYPE_CODE}};
static const lw_case wire_dimensions_cases[] = {{LW_WIRE_FLAG_HAS_DIMENSIONS, LW_WIRE_FLAG_HAS_DIMENSIONS, LW_FIELD_TYPE_U8, 0, LW_NO_TABLE}};
static const lw_case primitive_terminal_id_cases[] = {
    {0, EVERY_BIT, LW_FIELD_TYPE_CODE, 0, LW_T_PRIMITIVE}, {1, EVERY_BIT, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE}};

#define file_FIELDS(F, A, R, E, P, X)                                                                  \
  F(lw_file, kind, LW_FIELD_TYPE_FOURCC, 0, LW_NO_TABLE) \
  F(lw_file, creator, LW_FIELD_TYPE_FOURCC, 0, LW_NO_TABLE)           \
  F(lw_file, format, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE)        \
  E(lw_file, wrapper, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE) \
  F(lw_file, image_at, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE)

#define section_FIELDS(F, A, R, E, P, X)                                                               \
  F(lw_section, tag, LW_FIELD_TYPE_FOURCC, 2, LW_T_TAG)          \
  F(lw_section, id, LW_FIELD_TYPE_I32, 1, LW_NO_TABLE)               \
  F(lw_section, name, LW_FIELD_TYPE_TEXT, 0, LW_T_UTF8_TEXT) \
  F(lw_section, data_order, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  X(lw_section, name_order, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_NULLABLE, NULL, NO_CASES) \
  F(lw_section, compressed, LW_FIELD_TYPE_BOOL, 0, LW_NO_TABLE)        \
  F(lw_section, body_table, LW_FIELD_TYPE_TABLE, 0, LW_NO_TABLE)  \
  X(lw_section, body, LW_FIELD_TYPE_ROW, 0, LW_NO_TABLE, NULL, 0, "body_table", CASES(section_body_cases))

#define opaque_FIELDS(F, A, R, E, P, X) \
  F(lw_opaque, bytes, LW_FIELD_TYPE_UNDECODED, 0, LW_NO_TABLE)

#define deviation_FIELDS(F, A, R, E, P, X)                                                             \
  E(lw_deviation, rule, LW_FIELD_TYPE_CODE, 0, LW_T_RULE_INFO)                   \
  F(lw_deviation, table, LW_FIELD_TYPE_TABLE, 0, LW_NO_TABLE) \
  X(lw_deviation, row, LW_FIELD_TYPE_ROW, 0, LW_NO_TABLE, NULL, 0, "table", NO_CASES)                                    \
  F(lw_deviation, bytes, LW_FIELD_TYPE_SPAN, 0, LW_NO_TABLE)

#define word_FIELDS(F, A, R, E, P, X) F(lw_word, value, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE)

#define text_FIELDS(F, A, R, E, P, X) F(lw_text, text, LW_FIELD_TYPE_TEXT, 0, LW_T_UTF8_TEXT)

#define heap_FIELDS(F, A, R, E, P, X)                                                                  \
  P(lw_heap, section, 0)                   \
  R(lw_heap, records, 0)                              \
  F(lw_heap, rest, LW_FIELD_TYPE_UNDECODED, 0, LW_NO_TABLE)

#define record_FIELDS(F, A, R, E, P, X)                                                                \
  F(lw_record, end, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE)        \
  F(lw_record, id, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE)                \
  E(lw_record, shape, LW_FIELD_TYPE_U8, 0, LW_NO_TABLE)                              \
  E(lw_record, flags, LW_FIELD_TYPE_U8, 0, LW_NO_TABLE)                           \
  X(lw_record, value, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, 0, "shape", CASES(record_value_cases))                                    \
  F(lw_record, extent, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE)

#define item_FIELDS(F, A, R, E, P, X)                                                                  \
  F(lw_item, value, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE)                            \
  E(lw_item, kind, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE)

#define type_pool_FIELDS(F, A, R, E, P, X)                                                             \
  P(lw_type_pool, section, 0)      \
  R(lw_type_pool, types, 0)                                \
  F(lw_type_pool, nested_count, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  R(lw_type_pool, top_types, 0)                   \
  E(lw_type_pool, grammar, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE)

#define type_FIELDS(F, A, R, E, P, X)                                                                  \
  F(lw_type, code, LW_FIELD_TYPE_CODE, 0, LW_T_TYPE_CODE)                              \
  F(lw_type, flags, LW_FIELD_TYPE_U8, 0, LW_NO_TABLE)        \
  E(lw_type, shape, LW_FIELD_TYPE_U8, 0, LW_NO_TABLE)                                  \
  F(lw_type, has_label, LW_FIELD_TYPE_BOOL, 0, LW_NO_TABLE)            \
  F(lw_type, label, LW_FIELD_TYPE_TEXT, 0, LW_T_UTF8_TEXT)                           \
  X(lw_type, a, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, 0, "shape", CASES(type_a_cases))                                          \
  X(lw_type, b, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, 0, "shape", CASES(type_b_cases))                                          \
  X(lw_type, c, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, 0, "shape", CASES(type_c_cases))                                          \
  R(lw_type, words, 0)                                                   \
  R(lw_type, texts, 0)                                                   \
  R(lw_type, extra_words, 0)                                                   \
  F(lw_type, rest, LW_FIELD_TYPE_UNDECODED, 0, LW_NO_TABLE)

#define type_map_FIELDS(F, A, R, E, P, X)                                                              \
  P(lw_type_map, section, 0)                       \
  E(lw_type_map, form, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE)                           \
  P(lw_type_map, pool, NULLABLE)              \
  F(lw_type_map, first_position, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  R(lw_type_map, entries, 0)

#define type_map_entry_FIELDS(F, A, R, E, P, X)                                                        \
  F(lw_type_map_entry, type_index, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  E(lw_type_map_entry, flags, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE)

#define heap_type_list_FIELDS(F, A, R, E, P, X)                                                            \
  P(lw_heap_type_list, section, 0)                     \
  E(lw_heap_type_list, form, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE)                       \
  F(lw_heap_type_list, a, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE)                                     \
  F(lw_heap_type_list, b, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE)                                     \
  P(lw_heap_type_list, pool, NULLABLE)    \
  R(lw_heap_type_list, words, 0)                                              \
  F(lw_heap_type_list, rest, LW_FIELD_TYPE_UNDECODED, 0, LW_NO_TABLE)

#define data_space_FIELDS(F, A, R, E, P, X)                                                            \
  P(lw_data_space, section, 0)                     \
  R(lw_data_space, slots, 0)                              \
  F(lw_data_space, rest, LW_FIELD_TYPE_UNDECODED, 0, LW_NO_TABLE)

#define data_slot_FIELDS(F, A, R, E, P, X)                                                             \
  P(lw_data_slot, entry, 0)     \
  F(lw_data_slot, rest, LW_FIELD_TYPE_UNDECODED, 0, LW_NO_TABLE) \
  F(lw_data_slot, value, LW_FIELD_TYPE_SPAN, 0, LW_NO_TABLE)

#define link_list_FIELDS(F, A, R, E, P, X)                                                             \
  P(lw_link_list, section, 0)  \
  F(lw_link_list, version, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE)                \
  F(lw_link_list, has_library, LW_FIELD_TYPE_BOOL, 0, LW_NO_TABLE) \
  F(lw_link_list, root, LW_FIELD_TYPE_FOURCC, 0, LW_NO_TABLE)               \
  F(lw_link_list, qualified_name, LW_FIELD_TYPE_TEXT, 0, LW_T_UTF8_TEXT) \
  R(lw_link_list, words, LW_FIELD_FLAG_ROLE_UNKNOWN)                        \
  R(lw_link_list, links, 0)                                      \
  F(lw_link_list, rest, LW_FIELD_TYPE_UNDECODED, 0, LW_NO_TABLE)

#define link_FIELDS(F, A, R, E, P, X)                                                                  \
  F(lw_link, kind, LW_FIELD_TYPE_FOURCC, 0, LW_NO_TABLE)                            \
  R(lw_link, parts, 0)

#define link_part_FIELDS(F, A, R, E, P, X)                                                             \
  E(lw_link_part, kind, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE)                         \
  E(lw_link_part, slot, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE)                              \
  X(lw_link_part, value, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, 0, "kind", CASES(link_part_value_cases))                                  \
  F(lw_link_part, extent, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE)                                 \
  X(lw_link_part, bytes, LW_FIELD_TYPE_SPAN, 0, LW_NO_TABLE, NULL, 0, "kind", CASES(link_part_bytes_cases)) \
  F(lw_link_part, rest, LW_FIELD_TYPE_UNDECODED, 0, LW_NO_TABLE)

#define fault_FIELDS(F, A, R, E, P, X)                                                                 \
  P(lw_fault, section, 0)     \
  F(lw_fault, at, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  E(lw_fault, reason, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE)

#define object_FIELDS(F, A, R, E, P, X)                                                                \
  F(lw_object, oid, LW_FIELD_TYPE_U32, 1, LW_NO_TABLE)                                 \
  P(lw_object, record, 0)                   \
  P(lw_object, parent, NULLABLE)         \
  F(lw_object, end, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE)                  \
  X(lw_object, class_code, LW_FIELD_TYPE_CODE, 0, LW_T_CLASS, NULL, 0, "heap", NO_CASES)                              \
  E(lw_object, heap, LW_FIELD_TYPE_U8, 0, LW_NO_TABLE)                                  \
  E(lw_object, role, LW_FIELD_TYPE_U8, 0, LW_NO_TABLE)                                 \
  E(lw_object, flags, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE)                      \
  A(lw_object, bounds, 0, left, LW_FIELD_TYPE_I32, 0, LW_NO_TABLE, 0)                       \
  A(lw_object, bounds, 1, top, LW_FIELD_TYPE_I32, 0, LW_NO_TABLE, 0)                         \
  A(lw_object, bounds, 2, right, LW_FIELD_TYPE_I32, 0, LW_NO_TABLE, 0)                     \
  A(lw_object, bounds, 3, bottom, LW_FIELD_TYPE_I32, 0, LW_NO_TABLE, 0)                   \
  F(lw_object, has_bounds, LW_FIELD_TYPE_BOOL, 0, LW_NO_TABLE)            \
  X(lw_object, carries, LW_FIELD_TYPE_U8, 0, LW_NO_TABLE, NULL, 0, "carries_basis", CASES(carries_cases)) \
  E(lw_object, carries_basis, LW_FIELD_TYPE_U8, 0, LW_NO_TABLE) \
  F(lw_object, depth, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  F(lw_object, label, LW_FIELD_TYPE_TEXT, 0, LW_T_UTF8_TEXT) \
  P(lw_object, type, NULLABLE)                           \
  A(lw_object, colors, 0, background, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, LW_FIELD_FLAG_NULLABLE)     \
  A(lw_object, colors, 1, foreground, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, LW_FIELD_FLAG_NULLABLE)     \
  A(lw_object, colors, 2, content, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, LW_FIELD_FLAG_NULLABLE)        \
  A(lw_object, colors, 3, chrome, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, LW_FIELD_FLAG_NULLABLE)

#define reference_FIELDS(F, A, R, E, P, X)                                                             \
  P(lw_reference, owner, 0)                   \
  P(lw_reference, record, 0)                  \
  F(lw_reference, target_oid, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE)                    \
  P(lw_reference, target, NULLABLE)    \
  F(lw_reference, record_id, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE)

#define extent_FIELDS(F, A, R, E, P, X)                                                                \
  F(lw_extent, table, LW_FIELD_TYPE_TABLE, 0, LW_NO_TABLE)               \
  X(lw_extent, field_index, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_NULLABLE, NULL, NO_CASES)                                     \
  X(lw_extent, row, LW_FIELD_TYPE_ROW, 0, LW_NO_TABLE, NULL, 0, "table", NO_CASES)                                \
  F(lw_extent, at, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE)       \
  F(lw_extent, len, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE)

#define node_FIELDS(F, A, R, E, P, X) \
  P(lw_node, object, SORTED) \
  E(lw_node, kind, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  X(lw_node, what, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_NULLABLE, "kind", CASES(node_what_cases)) \
  F(lw_node, variant, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  E(lw_node, border, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  P(lw_node, frame, 0) \
  P(lw_node, inside, NULLABLE) \
  R(lw_node, terminals, 0) \
  F(lw_node, text, LW_FIELD_TYPE_TEXT, 0, LW_T_UTF8_TEXT) \
  F(lw_node, path, LW_FIELD_TYPE_SPAN, 0, LW_NO_TABLE) \
  E(lw_node, path_base, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  R(lw_node, path_components, 0) \
  P(lw_node, diagram, 0)

#define terminal_FIELDS(F, A, R, E, P, X) \
  P(lw_terminal, object, 0) \
  P(lw_terminal, node, SORTED) \
  F(lw_terminal, index, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  P(lw_terminal, wire, NULLABLE) \
  P(lw_terminal, stands_for, NULLABLE) \
  P(lw_terminal, type, NULLABLE) \
  E(lw_terminal, direction, LW_FIELD_TYPE_U8, 0, LW_NO_TABLE) \
  E(lw_terminal, role, LW_FIELD_TYPE_U8, 0, LW_NO_TABLE) \
  E(lw_terminal, flags, LW_FIELD_TYPE_U8, 0, LW_NO_TABLE) \
  F(lw_terminal, reserved, LW_FIELD_TYPE_U8, 0, LW_NO_TABLE) \
  P(lw_terminal, pair, NULLABLE) \
  P(lw_terminal, frame, 0) \
  P(lw_terminal, border, NULLABLE) \
  E(lw_terminal, part_flags, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  X(lw_terminal, glyph, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_NULLABLE, NULL, NO_CASES) \
  F(lw_terminal, name, LW_FIELD_TYPE_TEXT, 0, LW_T_UTF8_TEXT) \
  A(lw_terminal, attach, 0, x, LW_FIELD_TYPE_I32, 0, LW_NO_TABLE, 0) \
  A(lw_terminal, attach, 1, y, LW_FIELD_TYPE_I32, 0, LW_NO_TABLE, 0) \
  A(lw_terminal, rect, 0, left, LW_FIELD_TYPE_I32, 0, LW_NO_TABLE, 0) \
  A(lw_terminal, rect, 1, top, LW_FIELD_TYPE_I32, 0, LW_NO_TABLE, 0) \
  A(lw_terminal, rect, 2, right, LW_FIELD_TYPE_I32, 0, LW_NO_TABLE, 0) \
  A(lw_terminal, rect, 3, bottom, LW_FIELD_TYPE_I32, 0, LW_NO_TABLE, 0)

#define wire_FIELDS(F, A, R, E, P, X) \
  P(lw_wire, object, SORTED) \
  X(lw_wire, type_code, LW_FIELD_TYPE_CODE, 0, LW_T_TYPE_CODE, NULL, 0, "flags", CASES(wire_type_code_cases)) \
  X(lw_wire, dimensions, LW_FIELD_TYPE_U8, 0, LW_NO_TABLE, NULL, 0, "flags", CASES(wire_dimensions_cases)) \
  E(lw_wire, route_fidelity, LW_FIELD_TYPE_U8, 0, LW_NO_TABLE) \
  E(lw_wire, flags, LW_FIELD_TYPE_U8, 0, LW_NO_TABLE) \
  F(lw_wire, type_depth, LW_FIELD_TYPE_U8, 0, LW_NO_TABLE) \
  F(lw_wire, reserved_1, LW_FIELD_TYPE_U8, 0, LW_NO_TABLE) \
  F(lw_wire, reserved_2, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE) \
  P(lw_wire, type, NULLABLE) \
  P(lw_wire, frame, 0) \
  P(lw_wire, inside, NULLABLE) \
  F(lw_wire, net, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  P(lw_wire, net_type, NULLABLE) \
  F(lw_wire, net_carries, LW_FIELD_TYPE_CODE, 0, LW_T_TYPE_CODE) \
  F(lw_wire, reserved_3, LW_FIELD_TYPE_U8, 0, LW_NO_TABLE) \
  F(lw_wire, reserved_4, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE) \
  E(lw_wire, net_flags, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  P(lw_wire, source, NULLABLE) \
  R(lw_wire, ends, 0) \
  R(lw_wire, segments, 0)

#define wire_end_FIELDS(F, A, R, E, P, X) \
  P(lw_wire_end, wire, 0) \
  P(lw_wire_end, terminal, NULLABLE) \
  P(lw_wire_end, object, NULLABLE) \
  F(lw_wire_end, object_oid, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  P(lw_wire_end, type, NULLABLE) \
  E(lw_wire_end, flags, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  A(lw_wire_end, anchor, 0, left, LW_FIELD_TYPE_I32, 0, LW_NO_TABLE, 0) \
  A(lw_wire_end, anchor, 1, top, LW_FIELD_TYPE_I32, 0, LW_NO_TABLE, 0) \
  A(lw_wire_end, anchor, 2, right, LW_FIELD_TYPE_I32, 0, LW_NO_TABLE, 0) \
  A(lw_wire_end, anchor, 3, bottom, LW_FIELD_TYPE_I32, 0, LW_NO_TABLE, 0) \
  A(lw_wire_end, meets, 0, left, LW_FIELD_TYPE_I32, 0, LW_NO_TABLE, 0) \
  A(lw_wire_end, meets, 1, top, LW_FIELD_TYPE_I32, 0, LW_NO_TABLE, 0) \
  A(lw_wire_end, meets, 2, right, LW_FIELD_TYPE_I32, 0, LW_NO_TABLE, 0) \
  A(lw_wire_end, meets, 3, bottom, LW_FIELD_TYPE_I32, 0, LW_NO_TABLE, 0) \
  P(lw_wire_end, segment, NULLABLE) \
  F(lw_wire_end, segment_point, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  E(lw_wire_end, placement, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  A(lw_wire_end, heading, 0, x, LW_FIELD_TYPE_I32, 0, LW_NO_TABLE, 0) \
  A(lw_wire_end, heading, 1, y, LW_FIELD_TYPE_I32, 0, LW_NO_TABLE, 0)

#define wire_segment_FIELDS(F, A, R, E, P, X) \
  A(lw_wire_segment, from, 0, x, LW_FIELD_TYPE_I32, 0, LW_NO_TABLE, 0) \
  A(lw_wire_segment, from, 1, y, LW_FIELD_TYPE_I32, 0, LW_NO_TABLE, 0) \
  A(lw_wire_segment, to, 0, x, LW_FIELD_TYPE_I32, 0, LW_NO_TABLE, 0) \
  A(lw_wire_segment, to, 1, y, LW_FIELD_TYPE_I32, 0, LW_NO_TABLE, 0) \
  E(lw_wire_segment, from_junction, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE) \
  E(lw_wire_segment, to_junction, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE)

#define structure_FIELDS(F, A, R, E, P, X) \
  P(lw_structure, object, SORTED) \
  E(lw_structure, kind, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  R(lw_structure, frames, 0) \
  P(lw_structure, shown, NULLABLE) \
  P(lw_structure, default_frame, NULLABLE) \
  F(lw_structure, label, LW_FIELD_TYPE_TEXT, 0, LW_T_UTF8_TEXT)

#define frame_FIELDS(F, A, R, E, P, X) \
  P(lw_frame, object, 0) \
  P(lw_frame, structure, SORTED | NULLABLE) \
  F(lw_frame, index, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  R(lw_frame, ranges, 0) \
  E(lw_frame, flags, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE)

#define case_range_FIELDS(F, A, R, E, P, X) \
  F(lw_case_range, low, LW_FIELD_TYPE_I32, 0, LW_NO_TABLE) \
  F(lw_case_range, high, LW_FIELD_TYPE_I32, 0, LW_NO_TABLE) \
  E(lw_case_range, low_bound, LW_FIELD_TYPE_U8, 0, LW_NO_TABLE) \
  E(lw_case_range, high_bound, LW_FIELD_TYPE_U8, 0, LW_NO_TABLE) \
  E(lw_case_range, text_form, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE) \
  F(lw_case_range, text, LW_FIELD_TYPE_TEXT, 0, LW_T_UTF8_TEXT) \
  F(lw_case_range, high_text, LW_FIELD_TYPE_TEXT, 0, LW_T_UTF8_TEXT) \
  F(lw_case_range, order, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE)

#define constant_FIELDS(F, A, R, E, P, X) \
  P(lw_constant, object, NULLABLE) \
  P(lw_constant, type, NULLABLE) \
  E(lw_constant, kind, LW_FIELD_TYPE_U8, 0, LW_NO_TABLE) \
  F(lw_constant, reserved_1, LW_FIELD_TYPE_U8, 0, LW_NO_TABLE) \
  F(lw_constant, reserved_2, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE) \
  F(lw_constant, first_shown, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  F(lw_constant, integer, LW_FIELD_TYPE_I64, 0, LW_NO_TABLE) \
  F(lw_constant, number, LW_FIELD_TYPE_F64, 0, LW_NO_TABLE) \
  F(lw_constant, text, LW_FIELD_TYPE_TEXT, 0, LW_T_UTF8_TEXT) \
  F(lw_constant, raw, LW_FIELD_TYPE_SPAN, 0, LW_NO_TABLE) \
  F(lw_constant, label, LW_FIELD_TYPE_TEXT, 0, LW_T_UTF8_TEXT) \
  F(lw_constant, format, LW_FIELD_TYPE_TEXT, 0, LW_T_UTF8_TEXT) \
  R(lw_constant, elements, 0) \
  R(lw_constant, dimensions, 0) \
  R(lw_constant, path_components, 0) \
  E(lw_constant, path_base, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  F(lw_constant, reserved_3, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  F(lw_constant, fraction, LW_FIELD_TYPE_U64, 0, LW_NO_TABLE)

#define control_FIELDS(F, A, R, E, P, X) \
  P(lw_control, object, SORTED) \
  P(lw_control, display, NULLABLE) \
  P(lw_control, type, NULLABLE) \
  X(lw_control, pane_index, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_NULLABLE, NULL, NO_CASES) \
  F(lw_control, indicator, LW_FIELD_TYPE_BOOL, 0, LW_NO_TABLE) \
  E(lw_control, flags, LW_FIELD_TYPE_U8, 0, LW_NO_TABLE) \
  F(lw_control, reserved, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE) \
  R(lw_control, items, 0) \
  P(lw_control, terminal_node, NULLABLE) \
  F(lw_control, minimum, LW_FIELD_TYPE_F64, 0, LW_NO_TABLE) \
  F(lw_control, maximum, LW_FIELD_TYPE_F64, 0, LW_NO_TABLE) \
  P(lw_control, label_row, NULLABLE) \
  P(lw_control, default_value, NULLABLE)

#define draw_FIELDS(F, A, R, E, P, X) \
  P(lw_draw, object, 0) \
  E(lw_draw, flags, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  E(lw_draw, part, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  A(lw_draw, rect, 0, left, LW_FIELD_TYPE_I32, 0, LW_NO_TABLE, 0) \
  A(lw_draw, rect, 1, top, LW_FIELD_TYPE_I32, 0, LW_NO_TABLE, 0) \
  A(lw_draw, rect, 2, right, LW_FIELD_TYPE_I32, 0, LW_NO_TABLE, 0) \
  A(lw_draw, rect, 3, bottom, LW_FIELD_TYPE_I32, 0, LW_NO_TABLE, 0) \
  P(lw_draw, wire, NULLABLE) \
  X(lw_draw, glyph, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_NULLABLE, NULL, NO_CASES) \
  P(lw_draw, target, NULLABLE) \
  A(lw_draw, target_rect, 0, left, LW_FIELD_TYPE_I32, 0, LW_NO_TABLE, 0) \
  A(lw_draw, target_rect, 1, top, LW_FIELD_TYPE_I32, 0, LW_NO_TABLE, 0) \
  A(lw_draw, target_rect, 2, right, LW_FIELD_TYPE_I32, 0, LW_NO_TABLE, 0) \
  A(lw_draw, target_rect, 3, bottom, LW_FIELD_TYPE_I32, 0, LW_NO_TABLE, 0)

#define link_name_FIELDS(F, A, R, E, P, X) \
  R(lw_link_name, texts, 0)

#define link_path_FIELDS(F, A, R, E, P, X) \
  P(lw_link_path, link, SORTED) \
  P(lw_link_path, link_part, 0) \
  E(lw_link_path, path_base, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  R(lw_link_path, components, 0) \
  F(lw_link_path, in_vi_lib, LW_FIELD_TYPE_BOOL, 0, LW_NO_TABLE)

#define type_view_FIELDS(F, A, R, E, P, X) \
  P(lw_type_view, resolved, 0) \
  P(lw_type_view, element, NULLABLE) \
  R(lw_type_view, members, 0) \
  E(lw_type_view, flags, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  P(lw_type_view, pool, NULLABLE)

#define type_member_FIELDS(F, A, R, E, P, X) \
  P(lw_type_member, type, NULLABLE) \
  E(lw_type_member, flags, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE)


#define summary_FIELDS(F, A, R, E, P, X) \
  F(lw_summary, name, LW_FIELD_TYPE_TEXT, 0, LW_T_UTF8_TEXT) \
  F(lw_summary, title, LW_FIELD_TYPE_TEXT, 0, LW_T_UTF8_TEXT) \
  P(lw_summary, version_row, NULLABLE) \
  R(lw_summary, libraries, 0) \
  P(lw_summary, diagram, NULLABLE) \
  P(lw_summary, panel, NULLABLE) \
  E(lw_summary, text_encoding, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  E(lw_summary, text_encoding_basis, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  P(lw_summary, connector, NULLABLE)

#define utf8_text_FIELDS(F, A, R, E, P, X) \
  X(lw_utf8_text, source, LW_FIELD_TYPE_SPAN, 1, LW_NO_TABLE, NULL, LW_FIELD_FLAG_SORTED, NULL, NO_CASES) \
  F(lw_utf8_text, utf8, LW_FIELD_TYPE_TEXT, 0, LW_NO_TABLE)

#define coverage_FIELDS(F, A, R, E, P, X) \
  P(lw_coverage, section, SORTED) \
  F(lw_coverage, inflated_len, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  F(lw_coverage, undecoded, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  F(lw_coverage, stored_at, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  F(lw_coverage, stored_len, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE)

#define object_text_FIELDS(F, A, R, E, P, X) \
  P(lw_object_text, object, SORTED) \
  E(lw_object_text, kind, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  F(lw_object_text, text, LW_FIELD_TYPE_TEXT, 0, LW_T_UTF8_TEXT)

#define label_FIELDS(F, A, R, E, P, X) \
  P(lw_label, object, SORTED) \
  P(lw_label, owner, 0) \
  E(lw_label, flags, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  P(lw_label, font, NULLABLE) \
  R(lw_label, runs, 0) \
  X(lw_label, part_role, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_NULLABLE, NULL, NO_CASES)

#define text_run_FIELDS(F, A, R, E, P, X) \
  F(lw_text_run, start, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  P(lw_text_run, font, NULLABLE) \
  X(lw_text_run, color, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_NULLABLE, NULL, NO_CASES)

#define named_code_FIELDS(F, A, R, E, P, X) \
  F(lw_named_code, code, LW_FIELD_TYPE_U32, 1, LW_NO_TABLE) \
  F(lw_named_code, name, LW_FIELD_TYPE_TEXT, 0, LW_NO_TABLE)

#define primitive_FIELDS(F, A, R, E, P, X) \
  F(lw_primitive, id, LW_FIELD_TYPE_U32, 1, LW_NO_TABLE) \
  F(lw_primitive, name, LW_FIELD_TYPE_TEXT, 0, LW_NO_TABLE) \
  E(lw_primitive, name_basis, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE)

#define primitive_terminal_FIELDS(F, A, R, E, P, X) \
  X(lw_primitive_terminal, id, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_SORTED, "by_class", CASES(primitive_terminal_id_cases)) \
  F(lw_primitive_terminal, terminal_index, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE) \
  F(lw_primitive_terminal, by_class, LW_FIELD_TYPE_BOOL, 0, LW_NO_TABLE) \
  A(lw_primitive_terminal, size, 0, width, LW_FIELD_TYPE_I16, 0, LW_NO_TABLE, 0) \
  A(lw_primitive_terminal, size, 1, height, LW_FIELD_TYPE_I16, 0, LW_NO_TABLE, 0) \
  A(lw_primitive_terminal, offset, 0, x, LW_FIELD_TYPE_I16, 0, LW_NO_TABLE, 0) \
  A(lw_primitive_terminal, offset, 1, y, LW_FIELD_TYPE_I16, 0, LW_NO_TABLE, 0)

#define tag_FIELDS(F, A, R, E, P, X)                                                                   \
  F(lw_tag, tag, LW_FIELD_TYPE_FOURCC, 1, LW_NO_TABLE)                               \
  F(lw_tag, body_table, LW_FIELD_TYPE_TABLE_ID, 0, LW_NO_TABLE) \
  F(lw_tag, reserved, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE)                                        \
  F(lw_tag, name, LW_FIELD_TYPE_TEXT, 0, LW_NO_TABLE)                                       \
  F(lw_tag, doc, LW_FIELD_TYPE_TEXT, 0, LW_NO_TABLE)

#define class_FIELDS(F, A, R, E, P, X)                                                                 \
  F(lw_class, code, LW_FIELD_TYPE_U16, 1, LW_NO_TABLE)                                \
  E(lw_class, heap, LW_FIELD_TYPE_U8, 2, LW_NO_TABLE)                                  \
  E(lw_class, role, LW_FIELD_TYPE_U8, 0, LW_NO_TABLE)                                 \
  E(lw_class, standing, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE)                               \
  F(lw_class, reserved, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE)                               \
  F(lw_class, name, LW_FIELD_TYPE_TEXT, 0, LW_NO_TABLE) \
  F(lw_class, key, LW_FIELD_TYPE_TEXT, 0, LW_NO_TABLE)

#define attribute_FIELDS(F, A, R, E, P, X)                                                             \
  F(lw_attribute, id, LW_FIELD_TYPE_U16, 1, LW_NO_TABLE)                               \
  E(lw_attribute, id_space, LW_FIELD_TYPE_U16, 2, LW_NO_TABLE)                              \
  E(lw_attribute, value_kind, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE)                            \
  E(lw_attribute, standing, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE)                           \
  F(lw_attribute, name, LW_FIELD_TYPE_TEXT, 0, LW_NO_TABLE)

#define type_code_FIELDS(F, A, R, E, P, X)                                                             \
  F(lw_type_code, code, LW_FIELD_TYPE_U8, 1, LW_NO_TABLE)                              \
  F(lw_type_code, width, LW_FIELD_TYPE_U8, 0, LW_NO_TABLE) \
  E(lw_type_code, numeric_kind, LW_FIELD_TYPE_U8, 0, LW_NO_TABLE) \
  E(lw_type_code, family, LW_FIELD_TYPE_U8, 0, LW_NO_TABLE)                       \
  F(lw_type_code, name, LW_FIELD_TYPE_TEXT, 0, LW_NO_TABLE)

#define rule_info_FIELDS(F, A, R, E, P, X)                                                             \
  E(lw_rule_info, rule, LW_FIELD_TYPE_U16, 1, LW_NO_TABLE)                                   \
  X(lw_rule_info, table, LW_FIELD_TYPE_TABLE_ID, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_NULLABLE, NULL, NO_CASES)       \
  F(lw_rule_info, reserved, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE)                                  \
  F(lw_rule_info, name, LW_FIELD_TYPE_TEXT, 0, LW_NO_TABLE)                                 \
  F(lw_rule_info, doc, LW_FIELD_TYPE_TEXT, 0, LW_NO_TABLE)

#define enum_value_FIELDS(F, A, R, E, P, X)                                                      \
  F(lw_enum_value, type, LW_FIELD_TYPE_TEXT, 0, LW_NO_TABLE) \
  F(lw_enum_value, name, LW_FIELD_TYPE_TEXT, 0, LW_NO_TABLE) \
  F(lw_enum_value, doc, LW_FIELD_TYPE_TEXT, 0, LW_NO_TABLE) \
  F(lw_enum_value, value, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  F(lw_enum_value, is_flag, LW_FIELD_TYPE_BOOL, 0, LW_NO_TABLE)

#define text_block_FIELDS(F, A, R, E, P, X) \
  P(lw_text_block, section, 0) \
  E(lw_text_block, form, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  X(lw_text_block, value, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, 0, "form", CASES(text_block_value_cases)) \
  F(lw_text_block, text, LW_FIELD_TYPE_TEXT, 0, LW_T_UTF8_TEXT) \
  R(lw_text_block, texts, 0) \
  R(lw_text_block, words, 0) \
  F(lw_text_block, slack, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  F(lw_text_block, rest, LW_FIELD_TYPE_UNDECODED, 0, LW_NO_TABLE)

#define number_block_FIELDS(F, A, R, E, P, X) \
  P(lw_number_block, section, 0) \
  E(lw_number_block, form, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  X(lw_number_block, value, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, 0, "form", CASES(number_block_value_cases)) \
  R(lw_number_block, words, 0) \
  R(lw_number_block, records, 0) \
  F(lw_number_block, rest, LW_FIELD_TYPE_UNDECODED, 0, LW_NO_TABLE)

#define number_record_FIELDS(F, A, R, E, P, X) \
  F(lw_number_record, word, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  X(lw_number_record, unknown_4, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  X(lw_number_record, unknown_8, LW_FIELD_TYPE_U8, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  E(lw_number_record, scope, LW_FIELD_TYPE_U8, 0, LW_NO_TABLE) \
  F(lw_number_record, reserved, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE)

#define digest_FIELDS(F, A, R, E, P, X) \
  P(lw_digest, section, 0) \
  E(lw_digest, form, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  F(lw_digest, version, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  F(lw_digest, digest, LW_FIELD_TYPE_CLASSED, 0, LW_NO_TABLE) \
  F(lw_digest, second, LW_FIELD_TYPE_CLASSED, 0, LW_NO_TABLE) \
  F(lw_digest, third, LW_FIELD_TYPE_CLASSED, 0, LW_NO_TABLE) \
  F(lw_digest, rest, LW_FIELD_TYPE_UNDECODED, 0, LW_NO_TABLE)

#define version_FIELDS(F, A, R, E, P, X) \
  P(lw_version, section, 0) \
  F(lw_version, version, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  F(lw_version, region, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE) \
  F(lw_version, reserved, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE) \
  F(lw_version, version_text, LW_FIELD_TYPE_TEXT, 0, LW_T_UTF8_TEXT) \
  F(lw_version, info_text, LW_FIELD_TYPE_TEXT, 0, LW_T_UTF8_TEXT) \
  F(lw_version, rest, LW_FIELD_TYPE_UNDECODED, 0, LW_NO_TABLE)

#define save_record_FIELDS(F, A, R, E, P, X) \
  P(lw_save_record, section, 0) \
  F(lw_save_record, version, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  E(lw_save_record, status_flags, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  E(lw_save_record, option_flags, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  F(lw_save_record, flags_12, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  E(lw_save_record, state_flags, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  X(lw_save_record, unknown_28, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  E(lw_save_record, execution_system, LW_FIELD_TYPE_I32, 0, LW_NO_TABLE) \
  F(lw_save_record, panel_grid, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  F(lw_save_record, diagram_grid, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  X(lw_save_record, unknown_16, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  E(lw_save_record, window_flags, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE) \
  E(lw_save_record, hidden_button_flags, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE) \
  E(lw_save_record, panel_flags, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE) \
  E(lw_save_record, priority, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE) \
  E(lw_save_record, kind, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE) \
  F(lw_save_record, region, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE) \
  E(lw_save_record, control_style, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE) \
  X(lw_save_record, unknown_40, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  X(lw_save_record, unknown_44, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  X(lw_save_record, unknown_48, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  X(lw_save_record, unknown_52, LW_FIELD_TYPE_SPAN, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  X(lw_save_record, unknown_80, LW_FIELD_TYPE_SPAN, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  F(lw_save_record, digest_96, LW_FIELD_TYPE_CLASSED, 0, LW_NO_TABLE) \
  E(lw_save_record, tail_form, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  X(lw_save_record, unknown_112, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  X(lw_save_record, unknown_116, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  X(lw_save_record, unknown_136, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  X(lw_save_record, unknown_140, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  X(lw_save_record, unknown_120, LW_FIELD_TYPE_SPAN, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  F(lw_save_record, digest_144, LW_FIELD_TYPE_CLASSED, 0, LW_NO_TABLE) \
  F(lw_save_record, rest, LW_FIELD_TYPE_UNDECODED, 0, LW_NO_TABLE)

#define history_FIELDS(F, A, R, E, P, X) \
  P(lw_history, section, 0) \
  F(lw_history, format_version, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  F(lw_history, flags, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  F(lw_history, revision, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  X(lw_history, zero_12, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  X(lw_history, zero_28, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  X(lw_history, zero_32, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  X(lw_history, unknown_rect_top, LW_FIELD_TYPE_I16, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  X(lw_history, unknown_rect_left, LW_FIELD_TYPE_I16, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  X(lw_history, unknown_rect_bottom, LW_FIELD_TYPE_I16, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  X(lw_history, unknown_rect_right, LW_FIELD_TYPE_I16, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  X(lw_history, unknown_16, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  X(lw_history, unknown_36, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES)

#define font_table_FIELDS(F, A, R, E, P, X) \
  P(lw_font_table, section, 0) \
  F(lw_font_table, version, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE) \
  F(lw_font_table, platform, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE) \
  F(lw_font_table, predefined_slots, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE) \
  F(lw_font_table, reserved, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE) \
  R(lw_font_table, fonts, 0) \
  F(lw_font_table, rest, LW_FIELD_TYPE_UNDECODED, 0, LW_NO_TABLE)

#define font_FIELDS(F, A, R, E, P, X) \
  F(lw_font, name_offset, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  F(lw_font, size, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE) \
  X(lw_font, unknown_6, LW_FIELD_TYPE_U8, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  F(lw_font, style, LW_FIELD_TYPE_U8, 0, LW_NO_TABLE) \
  F(lw_font, weight, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE) \
  F(lw_font, resolved_size, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE) \
  X(lw_font, unknown_12, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  X(lw_font, unknown_14, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  F(lw_font, name, LW_FIELD_TYPE_TEXT, 0, LW_T_UTF8_TEXT)

#define type_ref_FIELDS(F, A, R, E, P, X) \
  P(lw_type_ref, section, 0) \
  E(lw_type_ref, form, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  F(lw_type_ref, index, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  P(lw_type_ref, pool, NULLABLE) \
  F(lw_type_ref, rest, LW_FIELD_TYPE_UNDECODED, 0, LW_NO_TABLE)

#define icon_FIELDS(F, A, R, E, P, X) \
  P(lw_icon, section, 0) \
  F(lw_icon, depth, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  F(lw_icon, pixels, LW_FIELD_TYPE_SPAN, 0, LW_NO_TABLE)

#define image_FIELDS(F, A, R, E, P, X) \
  P(lw_image, section, 0) \
  E(lw_image, form, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  F(lw_image, width, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE) \
  F(lw_image, height, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE) \
  F(lw_image, depth, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE) \
  X(lw_image, unknown_16, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  F(lw_image, pixel_bytes, LW_FIELD_TYPE_I32, 0, LW_NO_TABLE) \
  P(lw_image, picture, NULLABLE) \
  F(lw_image, length_12, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  F(lw_image, length_18, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  X(lw_image, unknown_40, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  X(lw_image, unknown_44, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  X(lw_image, unknown_46, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  F(lw_image, head, LW_FIELD_TYPE_UNDECODED, 0, LW_NO_TABLE) \
  F(lw_image, pixels, LW_FIELD_TYPE_CLASSED, 0, LW_NO_TABLE) \
  F(lw_image, rest, LW_FIELD_TYPE_UNDECODED, 0, LW_NO_TABLE)

#define picture_FIELDS(F, A, R, E, P, X) \
  P(lw_picture, section, 0) \
  E(lw_picture, form, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  F(lw_picture, width, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  F(lw_picture, height, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  F(lw_picture, ticks_per_second, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  F(lw_picture, layer_count, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  F(lw_picture, frame_count, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  F(lw_picture, play_time, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  F(lw_picture, simplicity_profile, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  F(lw_picture, bit_depth, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE) \
  F(lw_picture, color_type, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE) \
  F(lw_picture, compression, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE) \
  F(lw_picture, filter, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE) \
  F(lw_picture, interlace, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE) \
  F(lw_picture, reserved, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE) \
  R(lw_picture, chunks, 0) \
  F(lw_picture, rest, LW_FIELD_TYPE_UNDECODED, 0, LW_NO_TABLE)

#define picture_chunk_FIELDS(F, A, R, E, P, X) \
  F(lw_picture_chunk, type, LW_FIELD_TYPE_FOURCC, 0, LW_NO_TABLE) \
  F(lw_picture_chunk, data, LW_FIELD_TYPE_SPAN, 0, LW_NO_TABLE)

#define code_FIELDS(F, A, R, E, P, X) \
  P(lw_code, section, 0) \
  E(lw_code, form, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  F(lw_code, architecture, LW_FIELD_TYPE_FOURCC, 0, LW_NO_TABLE) \
  X(lw_code, unknown_0, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  F(lw_code, table_at, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  X(lw_code, unknown_12, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  X(lw_code, unknown_16, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  X(lw_code, unknown_24, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  X(lw_code, unknown_28, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  F(lw_code, fill, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  X(lw_code, trailer_unknown_4, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  F(lw_code, trailer_fill, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  F(lw_code, counted, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  R(lw_code, regions, 0) \
  R(lw_code, imports, 0) \
  R(lw_code, texts, LW_FIELD_FLAG_ROLE_UNKNOWN) \
  X(lw_code, entries, LW_FIELD_TYPE_SPAN, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  F(lw_code, pages, LW_FIELD_TYPE_SPAN, 0, LW_NO_TABLE) \
  F(lw_code, rest, LW_FIELD_TYPE_UNDECODED, 0, LW_NO_TABLE)

#define code_region_FIELDS(F, A, R, E, P, X) \
  F(lw_code_region, offset, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  F(lw_code_region, bytes, LW_FIELD_TYPE_CLASSED, 0, LW_NO_TABLE) \
  R(lw_code_region, fixups, 0)

#define code_import_FIELDS(F, A, R, E, P, X) \
  X(lw_code_import, unknown_0, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  X(lw_code_import, unknown_2, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  R(lw_code_import, fixups, 0)

#define code_fixup_FIELDS(F, A, R, E, P, X) \
  X(lw_code_fixup, unknown_0, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  F(lw_code_fixup, region, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE) \
  F(lw_code_fixup, offset, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  X(lw_code_fixup, unknown_8, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES)


#define tag_store_FIELDS(F, A, R, E, P, X) \
  P(lw_tag_store, section, 0) \
  E(lw_tag_store, form, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  E(lw_tag_store, value_framing, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  R(lw_tag_store, objects, 0) \
  R(lw_tag_store, entries, 0) \
  F(lw_tag_store, rest, LW_FIELD_TYPE_UNDECODED, 0, LW_NO_TABLE)

#define tag_entry_FIELDS(F, A, R, E, P, X) \
  F(lw_tag_entry, name, LW_FIELD_TYPE_TEXT, 0, LW_T_UTF8_TEXT) \
  P(lw_tag_entry, variant, NULLABLE) \
  F(lw_tag_entry, value, LW_FIELD_TYPE_UNDECODED, 0, LW_NO_TABLE)

#define variant_FIELDS(F, A, R, E, P, X) \
  P(lw_variant, section, 0) \
  F(lw_variant, version, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  P(lw_variant, pool, 0) \
  F(lw_variant, name, LW_FIELD_TYPE_TEXT, 0, LW_T_UTF8_TEXT) \
  F(lw_variant, data, LW_FIELD_TYPE_SPAN, 0, LW_NO_TABLE) \
  F(lw_variant, classed, LW_FIELD_TYPE_CLASSED, 0, LW_NO_TABLE) \
  P(lw_variant, icon_edit, NULLABLE) \
  R(lw_variant, attributes, 0)

#define icon_edit_FIELDS(F, A, R, E, P, X) \
  F(lw_icon_edit, version, LW_FIELD_TYPE_TEXT, 0, LW_T_UTF8_TEXT) \
  R(lw_icon_edit, class_name_parts, 0) \
  F(lw_icon_edit, class_major, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE) \
  F(lw_icon_edit, class_minor, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE) \
  F(lw_icon_edit, class_fix, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE) \
  F(lw_icon_edit, class_build, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE) \
  X(lw_icon_edit, data_unknown_0, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  X(lw_icon_edit, data_unknown_2, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  F(lw_icon_edit, path_type, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  R(lw_icon_edit, path_components, 0) \
  F(lw_icon_edit, composite, LW_FIELD_TYPE_CLASSED, 0, LW_NO_TABLE) \
  R(lw_icon_edit, layers, 0) \
  R(lw_icon_edit, texts, LW_FIELD_FLAG_ROLE_UNKNOWN) \
  R(lw_icon_edit, words, LW_FIELD_FLAG_ROLE_UNKNOWN) \
  F(lw_icon_edit, font, LW_FIELD_TYPE_TEXT, 0, LW_T_UTF8_TEXT) \
  R(lw_icon_edit, end_bytes, LW_FIELD_FLAG_ROLE_UNKNOWN)

#define icon_layer_FIELDS(F, A, R, E, P, X) \
  R(lw_icon_layer, class_name_parts, 0) \
  F(lw_icon_layer, class_major, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE) \
  F(lw_icon_layer, class_minor, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE) \
  F(lw_icon_layer, class_fix, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE) \
  F(lw_icon_layer, class_build, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE) \
  X(lw_icon_layer, unknown_0, LW_FIELD_TYPE_I32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  X(lw_icon_layer, unknown_4, LW_FIELD_TYPE_I32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  F(lw_icon_layer, name, LW_FIELD_TYPE_TEXT, 0, LW_T_UTF8_TEXT) \
  X(lw_icon_layer, end_unknown_0, LW_FIELD_TYPE_U8, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  X(lw_icon_layer, end_unknown_1, LW_FIELD_TYPE_U8, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  X(lw_icon_layer, end_unknown_2, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  E(lw_icon_layer, picture_form, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  F(lw_icon_layer, rect_top, LW_FIELD_TYPE_I16, 0, LW_NO_TABLE) \
  F(lw_icon_layer, rect_left, LW_FIELD_TYPE_I16, 0, LW_NO_TABLE) \
  F(lw_icon_layer, rect_bottom, LW_FIELD_TYPE_I16, 0, LW_NO_TABLE) \
  F(lw_icon_layer, rect_right, LW_FIELD_TYPE_I16, 0, LW_NO_TABLE) \
  F(lw_icon_layer, depth, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE) \
  X(lw_icon_layer, picture_unknown_28, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  X(lw_icon_layer, picture_unknown_20, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  X(lw_icon_layer, picture_unknown_24, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  F(lw_icon_layer, pixels, LW_FIELD_TYPE_CLASSED, 0, LW_NO_TABLE) \
  F(lw_icon_layer, mask, LW_FIELD_TYPE_CLASSED, 0, LW_NO_TABLE) \
  F(lw_icon_layer, picture, LW_FIELD_TYPE_CLASSED, 0, LW_NO_TABLE)

#define print_FIELDS(F, A, R, E, P, X) \
  P(lw_print, section, 0) \
  X(lw_print, zero_0, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  X(lw_print, unknown_4, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  X(lw_print, zero_16, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  X(lw_print, zero_24, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  F(lw_print, pixels_per_point, LW_FIELD_TYPE_F32, 0, LW_NO_TABLE) \
  F(lw_print, margin_top, LW_FIELD_TYPE_F32, 0, LW_NO_TABLE) \
  F(lw_print, margin_left, LW_FIELD_TYPE_F32, 0, LW_NO_TABLE) \
  F(lw_print, margin_bottom, LW_FIELD_TYPE_F32, 0, LW_NO_TABLE) \
  F(lw_print, margin_right, LW_FIELD_TYPE_F32, 0, LW_NO_TABLE) \
  X(lw_print, unknown_116, LW_FIELD_TYPE_F32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  F(lw_print, printable_height_pixels, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE) \
  F(lw_print, printable_width_pixels, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE) \
  F(lw_print, printable_height_points, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE) \
  F(lw_print, printable_width_points, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE) \
  F(lw_print, printable_height_points_again, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE) \
  F(lw_print, printable_width_points_again, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE) \
  X(lw_print, unknown_8, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  X(lw_print, unknown_12, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  X(lw_print, unknown_36, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  X(lw_print, unknown_40, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  X(lw_print, unknown_44, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  X(lw_print, unknown_76, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  X(lw_print, unknown_80, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  X(lw_print, unknown_84, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  X(lw_print, unknown_88, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  X(lw_print, unknown_108, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  R(lw_print, extra_words, 0)

#define metafile_FIELDS(F, A, R, E, P, X) \
  P(lw_metafile, section, 0) \
  F(lw_metafile, bounds_left, LW_FIELD_TYPE_I32, 0, LW_NO_TABLE) \
  F(lw_metafile, bounds_top, LW_FIELD_TYPE_I32, 0, LW_NO_TABLE) \
  F(lw_metafile, bounds_right, LW_FIELD_TYPE_I32, 0, LW_NO_TABLE) \
  F(lw_metafile, bounds_bottom, LW_FIELD_TYPE_I32, 0, LW_NO_TABLE) \
  F(lw_metafile, frame_left, LW_FIELD_TYPE_I32, 0, LW_NO_TABLE) \
  F(lw_metafile, frame_top, LW_FIELD_TYPE_I32, 0, LW_NO_TABLE) \
  F(lw_metafile, frame_right, LW_FIELD_TYPE_I32, 0, LW_NO_TABLE) \
  F(lw_metafile, frame_bottom, LW_FIELD_TYPE_I32, 0, LW_NO_TABLE) \
  F(lw_metafile, version, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  F(lw_metafile, file_bytes, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  F(lw_metafile, header_record_count, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  F(lw_metafile, handle_count, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE) \
  F(lw_metafile, reserved, LW_FIELD_TYPE_U16, 0, LW_NO_TABLE) \
  F(lw_metafile, description_length, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  F(lw_metafile, description_offset, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  F(lw_metafile, palette_entries, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  F(lw_metafile, device_width, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  F(lw_metafile, device_height, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  F(lw_metafile, device_width_mm, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  F(lw_metafile, device_height_mm, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  F(lw_metafile, header_rest, LW_FIELD_TYPE_UNDECODED, 0, LW_NO_TABLE) \
  R(lw_metafile, records, 0) \
  F(lw_metafile, rest, LW_FIELD_TYPE_UNDECODED, 0, LW_NO_TABLE)

#define metafile_record_FIELDS(F, A, R, E, P, X) \
  F(lw_metafile_record, type, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  F(lw_metafile_record, rest, LW_FIELD_TYPE_UNDECODED, 0, LW_NO_TABLE) \
  R(lw_metafile_record, words, 0) \
  F(lw_metafile_record, bitmap_info, LW_FIELD_TYPE_CLASSED, 0, LW_NO_TABLE) \
  F(lw_metafile_record, bits, LW_FIELD_TYPE_CLASSED, 0, LW_NO_TABLE) \
  F(lw_metafile_record, windows_metafile, LW_FIELD_TYPE_CLASSED, 0, LW_NO_TABLE)

#define text_record_FIELDS(F, A, R, E, P, X) \
  P(lw_text_record, section, 0) \
  X(lw_text_record, unknown_8, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  F(lw_text_record, background, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  X(lw_text_record, zero_36, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  F(lw_text_record, rect_top, LW_FIELD_TYPE_I16, 0, LW_NO_TABLE) \
  F(lw_text_record, rect_left, LW_FIELD_TYPE_I16, 0, LW_NO_TABLE) \
  F(lw_text_record, rect_bottom, LW_FIELD_TYPE_I16, 0, LW_NO_TABLE) \
  F(lw_text_record, rect_right, LW_FIELD_TYPE_I16, 0, LW_NO_TABLE) \
  X(lw_text_record, unknown_0, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  X(lw_text_record, unknown_4, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  X(lw_text_record, unknown_20, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  X(lw_text_record, unknown_24, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  X(lw_text_record, unknown_28, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  X(lw_text_record, unknown_32, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  X(lw_text_record, unknown_44, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  X(lw_text_record, unknown_48, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  X(lw_text_record, unknown_52, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  X(lw_text_record, unknown_56, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  X(lw_text_record, unknown_60, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  X(lw_text_record, unknown_64, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  X(lw_text_record, unknown_68, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  R(lw_text_record, runs, 0)

#define c_heap_FIELDS(F, A, R, E, P, X) \
  P(lw_c_heap, section, 0) \
  R(lw_c_heap, records, 0) \
  F(lw_c_heap, rest, LW_FIELD_TYPE_UNDECODED, 0, LW_NO_TABLE) \
  R(lw_c_heap, values, 0)

#define directory_FIELDS(F, A, R, E, P, X) \
  P(lw_directory, section, 0) \
  X(lw_directory, unknown_0, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  F(lw_directory, version, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  X(lw_directory, unknown_12, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  X(lw_directory, unknown_16, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  R(lw_directory, entries, 0)

#define directory_entry_FIELDS(F, A, R, E, P, X) \
  F(lw_directory_entry, id, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  F(lw_directory_entry, kind, LW_FIELD_TYPE_FOURCC, 0, LW_NO_TABLE) \
  F(lw_directory_entry, version, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE) \
  X(lw_directory_entry, unknown_12, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  X(lw_directory_entry, unknown_16, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  X(lw_directory_entry, unknown_20, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  X(lw_directory_entry, unknown_24, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  X(lw_directory_entry, unknown_28, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE, NULL, LW_FIELD_FLAG_ROLE_UNKNOWN, NULL, NO_CASES) \
  F(lw_directory_entry, name, LW_FIELD_TYPE_TEXT, 0, LW_T_UTF8_TEXT)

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
TABLE(heap_type_list, lw_heap_type_list, 36)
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
TABLE(tag_entry, lw_tag_entry, 20)
TABLE(variant, lw_variant, 48)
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
#define derived_word_FIELDS(F, A, R, E, P, X) F(lw_word, value, LW_FIELD_TYPE_U32, 0, LW_NO_TABLE)
#define derived_text_FIELDS(F, A, R, E, P, X) F(lw_text, text, LW_FIELD_TYPE_TEXT, 0, LW_T_UTF8_TEXT)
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

#define VALUE(e, c, m) {#e, m, LW_DOC_##c, (uint32_t)(c), 0, sizeof(enum e), (enum e)-1 < (enum e)1, 0},
#define BIT(e, c, m) {#e, m, LW_DOC_##c, (uint32_t)(c), 1, sizeof(enum e), (enum e)-1 < (enum e)1, 0},
#define SENTINEL(c, m) {"lw_sentinel", m, LW_DOC_##c, (uint32_t)(c), 0, sizeof(uint32_t), 0, 0},

__attribute__((visibility("hidden"))) const lw_schema_enum_value lw_schema_enum_values[] = {LW_ENUM_VALUES(VALUE, BIT, SENTINEL)};

__attribute__((visibility("hidden"))) const uint32_t lw_schema_enum_value_count = COUNT(lw_schema_enum_values);

#define PLACED(t) (1ull << (t))
#define PLACED_FIELDS                                                                                          \
  (PLACED(LW_T_FILE) | PLACED(LW_T_SECTION) | PLACED(LW_T_OPAQUE) | PLACED(LW_T_HEAP) | PLACED(LW_T_HEAP_TYPE_LIST) | PLACED(LW_T_DATA_SPACE) |      \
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

#define INFO(tname, table, name, S, LAYER) [tname] = {table, #S, LW_DOC_##tname, name##_fields, COUNT(name##_fields), (uint16_t)sizeof(S), LAYER, (tname) < 64 && ((PLACED_FIELDS >> ((tname) & 63)) & 1)},

static const lw_table_info tables[LW_T_COUNT_] = {
    INFO(LW_T_FILE, "file", file, lw_file, LW_LAYER_STORED)
    INFO(LW_T_SECTION, "section", section, lw_section, LW_LAYER_STORED)
    INFO(LW_T_OPAQUE, "opaque", opaque, lw_opaque, LW_LAYER_STORED)
    INFO(LW_T_DEVIATION, "deviation", deviation, lw_deviation, LW_LAYER_STORED)
    INFO(LW_T_WORD, "word", word, lw_word, LW_LAYER_STORED)
    INFO(LW_T_TEXT, "text", text, lw_text, LW_LAYER_STORED)
    INFO(LW_T_HEAP, "heap", heap, lw_heap, LW_LAYER_STORED)
    INFO(LW_T_RECORD, "record", record, lw_record, LW_LAYER_STORED)
    INFO(LW_T_ITEM, "item", item, lw_item, LW_LAYER_STORED)
    INFO(LW_T_TYPE_POOL, "type_pool", type_pool, lw_type_pool, LW_LAYER_STORED)
    INFO(LW_T_TYPE, "type", type, lw_type, LW_LAYER_STORED)
    INFO(LW_T_TYPE_MAP, "type_map", type_map, lw_type_map, LW_LAYER_STORED)
    INFO(LW_T_TYPE_MAP_ENTRY, "type_map_entry", type_map_entry, lw_type_map_entry, LW_LAYER_STORED)
    INFO(LW_T_HEAP_TYPE_LIST, "heap_type_list", heap_type_list, lw_heap_type_list, LW_LAYER_STORED)
    INFO(LW_T_DATA_SPACE, "data_space", data_space, lw_data_space, LW_LAYER_STORED)
    INFO(LW_T_DATA_SLOT, "data_slot", data_slot, lw_data_slot, LW_LAYER_STORED)
    INFO(LW_T_LINK_LIST, "link_list", link_list, lw_link_list, LW_LAYER_STORED)
    INFO(LW_T_LINK, "link", link, lw_link, LW_LAYER_STORED)
    INFO(LW_T_LINK_PART, "link_part", link_part, lw_link_part, LW_LAYER_STORED)
    INFO(LW_T_TEXT_BLOCK, "text_block", text_block, lw_text_block, LW_LAYER_STORED)
    INFO(LW_T_NUMBER_BLOCK, "number_block", number_block, lw_number_block, LW_LAYER_STORED)
    INFO(LW_T_NUMBER_RECORD, "number_record", number_record, lw_number_record, LW_LAYER_STORED)
    INFO(LW_T_DIGEST, "digest", digest, lw_digest, LW_LAYER_STORED)
    INFO(LW_T_VERSION, "version", version, lw_version, LW_LAYER_STORED)
    INFO(LW_T_SAVE_RECORD, "save_record", save_record, lw_save_record, LW_LAYER_STORED)
    INFO(LW_T_HISTORY, "history", history, lw_history, LW_LAYER_STORED)
    INFO(LW_T_FONT_TABLE, "font_table", font_table, lw_font_table, LW_LAYER_STORED)
    INFO(LW_T_FONT, "font", font, lw_font, LW_LAYER_STORED)
    INFO(LW_T_TYPE_REF, "type_ref", type_ref, lw_type_ref, LW_LAYER_STORED)
    INFO(LW_T_ICON, "icon", icon, lw_icon, LW_LAYER_STORED)
    INFO(LW_T_IMAGE, "image", image, lw_image, LW_LAYER_STORED)
    INFO(LW_T_PICTURE, "picture", picture, lw_picture, LW_LAYER_STORED)
    INFO(LW_T_PICTURE_CHUNK, "picture_chunk", picture_chunk, lw_picture_chunk, LW_LAYER_STORED)
    INFO(LW_T_CODE, "code", code, lw_code, LW_LAYER_STORED)
    INFO(LW_T_CODE_REGION, "code_region", code_region, lw_code_region, LW_LAYER_STORED)
    INFO(LW_T_CODE_IMPORT, "code_import", code_import, lw_code_import, LW_LAYER_STORED)
    INFO(LW_T_CODE_FIXUP, "code_fixup", code_fixup, lw_code_fixup, LW_LAYER_STORED)
    INFO(LW_T_TAG_STORE, "tag_store", tag_store, lw_tag_store, LW_LAYER_STORED)
    INFO(LW_T_TAG_ENTRY, "tag_entry", tag_entry, lw_tag_entry, LW_LAYER_STORED)
    INFO(LW_T_VARIANT, "variant", variant, lw_variant, LW_LAYER_STORED)
    INFO(LW_T_ICON_EDIT, "icon_edit", icon_edit, lw_icon_edit, LW_LAYER_STORED)
    INFO(LW_T_ICON_LAYER, "icon_layer", icon_layer, lw_icon_layer, LW_LAYER_STORED)
    INFO(LW_T_PRINT, "print", print, lw_print, LW_LAYER_STORED)
    INFO(LW_T_METAFILE, "metafile", metafile, lw_metafile, LW_LAYER_STORED)
    INFO(LW_T_METAFILE_RECORD, "metafile_record", metafile_record, lw_metafile_record, LW_LAYER_STORED)
    INFO(LW_T_TEXT_RECORD, "text_record", text_record, lw_text_record, LW_LAYER_STORED)
    INFO(LW_T_C_HEAP, "c_heap", c_heap, lw_c_heap, LW_LAYER_STORED)
    INFO(LW_T_DIRECTORY, "directory", directory, lw_directory, LW_LAYER_STORED)
    INFO(LW_T_DIRECTORY_ENTRY, "directory_entry", directory_entry, lw_directory_entry, LW_LAYER_STORED)
    INFO(LW_T_FAULT, "fault", fault, lw_fault, LW_LAYER_DERIVED)
    INFO(LW_T_OBJECT, "object", object, lw_object, LW_LAYER_DERIVED)
    INFO(LW_T_REFERENCE, "reference", reference, lw_reference, LW_LAYER_DERIVED)
    INFO(LW_T_EXTENT, "extent", extent, lw_extent, LW_LAYER_DERIVED)
    INFO(LW_T_NODE, "node", node, lw_node, LW_LAYER_DERIVED)
    INFO(LW_T_TERMINAL, "terminal", terminal, lw_terminal, LW_LAYER_DERIVED)
    INFO(LW_T_WIRE, "wire", wire, lw_wire, LW_LAYER_DERIVED)
    INFO(LW_T_WIRE_END, "wire_end", wire_end, lw_wire_end, LW_LAYER_DERIVED)
    INFO(LW_T_WIRE_SEGMENT, "wire_segment", wire_segment, lw_wire_segment, LW_LAYER_DERIVED)
    INFO(LW_T_STRUCTURE, "structure", structure, lw_structure, LW_LAYER_DERIVED)
    INFO(LW_T_FRAME, "frame", frame, lw_frame, LW_LAYER_DERIVED)
    INFO(LW_T_CASE_RANGE, "case_range", case_range, lw_case_range, LW_LAYER_DERIVED)
    INFO(LW_T_CONSTANT, "constant", constant, lw_constant, LW_LAYER_DERIVED)
    INFO(LW_T_CONTROL, "control", control, lw_control, LW_LAYER_DERIVED)
    INFO(LW_T_DRAW, "draw", draw, lw_draw, LW_LAYER_DERIVED)
    INFO(LW_T_DERIVED_WORD, "derived_word", derived_word, lw_word, LW_LAYER_DERIVED)
    INFO(LW_T_DERIVED_TEXT, "derived_text", derived_text, lw_text, LW_LAYER_DERIVED)
    INFO(LW_T_LINK_NAME, "link_name", link_name, lw_link_name, LW_LAYER_DERIVED)
    INFO(LW_T_LINK_PATH, "link_path", link_path, lw_link_path, LW_LAYER_DERIVED)
    INFO(LW_T_TYPE_VIEW, "type_view", type_view, lw_type_view, LW_LAYER_DERIVED)
    INFO(LW_T_TYPE_MEMBER, "type_member", type_member, lw_type_member, LW_LAYER_DERIVED)
    INFO(LW_T_SUMMARY, "summary", summary, lw_summary, LW_LAYER_DERIVED)
    INFO(LW_T_UTF8_TEXT, "utf8_text", utf8_text, lw_utf8_text, LW_LAYER_DERIVED)
    INFO(LW_T_COVERAGE, "coverage", coverage, lw_coverage, LW_LAYER_DERIVED)
    INFO(LW_T_OBJECT_TEXT, "object_text", object_text, lw_object_text, LW_LAYER_DERIVED)
    INFO(LW_T_LABEL, "label", label, lw_label, LW_LAYER_DERIVED)
    INFO(LW_T_TEXT_RUN, "text_run", text_run, lw_text_run, LW_LAYER_DERIVED)
    INFO(LW_T_TAG, "tag", tag, lw_tag, LW_LAYER_CATALOG)
    INFO(LW_T_CLASS, "class", class, lw_class, LW_LAYER_CATALOG)
    INFO(LW_T_ATTRIBUTE, "attribute", attribute, lw_attribute, LW_LAYER_CATALOG)
    INFO(LW_T_TYPE_CODE, "type_code", type_code, lw_type_code, LW_LAYER_CATALOG)
    INFO(LW_T_REFNUM_KIND, "refnum_kind", named_code, lw_named_code, LW_LAYER_CATALOG)
    INFO(LW_T_MEASURE_FLAVOR, "measure_flavor", named_code, lw_named_code, LW_LAYER_CATALOG)
    INFO(LW_T_PRIMITIVE, "primitive", primitive, lw_primitive, LW_LAYER_CATALOG)
    INFO(LW_T_PRIMITIVE_TERMINAL, "primitive_terminal", primitive_terminal, lw_primitive_terminal, LW_LAYER_CATALOG)
    INFO(LW_T_RULE_INFO, "rule_info", rule_info, lw_rule_info, LW_LAYER_CATALOG)
    INFO(LW_T_ENUM_VALUE, "enum_value", enum_value, lw_enum_value, LW_LAYER_CATALOG)
};

LW_API const lw_table_info *lw_describe(lw_table table) {
  return table < LW_T_COUNT_ ? &tables[table] : NULL;
}

LW_API uint16_t lw_table_count(void) { return LW_T_COUNT_; }
