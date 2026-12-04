#include <stddef.h>
#include <stdint.h>

#include "labwright_rsrc.h"

#define LW_PTR sizeof(void *)
#define SZ(S, m) sizeof(((S *)0)->m)

#define FIELD(S, m, T, key, ref, d) {#m, d, (uint16_t)offsetof(S, m), (uint16_t)SZ(S, m), T, key, ref},
#define NAMED(S, m, n, T, key, ref, d) {n, d, (uint16_t)offsetof(S, m), (uint16_t)SZ(S, m), T, key, ref},
#define ROWS(S, m, ref, d) {#m, d, (uint16_t)offsetof(S, m##_first), (uint16_t)(SZ(S, m##_first) + SZ(S, m##_count)), LW_ROWS, 0, ref},

#define FIELD_SIZE(S, m, T, key, ref, d) +SZ(S, m)
#define NAMED_SIZE(S, m, n, T, key, ref, d) +SZ(S, m)
#define ROWS_SIZE(S, m, ref, d) +SZ(S, m##_first) + SZ(S, m##_count)

#define TABLE(name, S, SIZE)                                                     \
  static const lw_field name##_fields[] = {name##_FIELDS(FIELD, NAMED, ROWS)};               \
  _Static_assert(0 name##_FIELDS(FIELD_SIZE, NAMED_SIZE, ROWS_SIZE) == sizeof(S),            \
                 #S " has padding or a field the description leaves out");                  \
  _Static_assert(sizeof(S) == (SIZE), #S " is not the size the description expects");

#define file_FIELDS(F, N, R)                                                                  \
  F(lw_file, kind, LW_FOURCC, 0, LW_NO_TABLE, "LVIN a VI, LVCC a control, LVAR a library, LMNU a menu") \
  F(lw_file, creator, LW_FOURCC, 0, LW_NO_TABLE, "the program that wrote the file")           \
  F(lw_file, format, LW_U16, 0, LW_NO_TABLE, "the format version word of the header")        \
  F(lw_file, wrapper, LW_U16, 0, LW_NO_TABLE, "lw_wrapper: what the RSRC image was found inside")

#define section_FIELDS(F, N, R)                                                               \
  F(lw_section, tag, LW_FOURCC, 1, LW_NO_TABLE, "the block the section belongs to")          \
  F(lw_section, id, LW_I32, 1, LW_NO_TABLE, "the section id within its block")               \
  F(lw_section, name, LW_TEXT, 0, LW_NO_TABLE, "platform code page; empty when the section has none") \
  F(lw_section, data_order, LW_U32, 0, LW_NO_TABLE, "its place among the sections in the data area") \
  F(lw_section, name_order, LW_U32, 0, LW_NO_TABLE, "its place in the name table; LW_NONE when unnamed") \
  F(lw_section, compressed, LW_U16, 0, LW_NO_TABLE, "1 when stored as a zlib stream")        \
  F(lw_section, body_table, LW_TABLE, 0, LW_NO_TABLE, "the table that holds the head row")  \
  F(lw_section, body, LW_U32, 0, LW_NO_TABLE, "the head row; for LW_T_FILE the nested document")

#define opaque_FIELDS(F, N, R) \
  F(lw_opaque, bytes, LW_UNDECODED, 0, LW_NO_TABLE, "the body of the section")

#define deviation_FIELDS(F, N, R)                                                             \
  F(lw_deviation, rule, LW_CODE, 0, LW_T_RULE, "the rule the file breaks")                   \
  F(lw_deviation, table, LW_TABLE, 0, LW_NO_TABLE, "the table of the row the rule applies to") \
  F(lw_deviation, row, LW_U32, 0, LW_NO_TABLE, "that row")                                    \
  F(lw_deviation, bytes, LW_SPAN, 0, LW_NO_TABLE, "what the file holds in place of what the rule implies")

#define word_FIELDS(F, N, R) F(lw_word, value, LW_U32, 0, LW_NO_TABLE, "a number")

#define text_FIELDS(F, N, R) F(lw_text, text, LW_TEXT, 0, LW_NO_TABLE, "platform code page")

#define heap_FIELDS(F, N, R)                                                                  \
  F(lw_heap, section, LW_ROW, 0, LW_T_SECTION, "the BDHb or FPHb section")                   \
  R(lw_heap, records, LW_T_RECORD, "its records in file order")                              \
  F(lw_heap, tail, LW_UNDECODED, 0, LW_NO_TABLE, "what follows the last record that could be framed")

#define record_FIELDS(F, N, R)                                                                \
  F(lw_record, end, LW_U32, 0, LW_NO_TABLE, "one past the last row inside its scope")        \
  F(lw_record, id, LW_U16, 0, LW_NO_TABLE, "the 10-bit id: page in bits 8-9")                \
  F(lw_record, shape, LW_U8, 0, LW_NO_TABLE, "lw_record_shape")                              \
  F(lw_record, form, LW_U8, 0, LW_NO_TABLE, "lw_record_form bits")                           \
  F(lw_record, value, LW_U32, 0, LW_NO_TABLE, "by shape")                                    \
  F(lw_record, extent, LW_U32, 0, LW_NO_TABLE, "by shape")

#define item_FIELDS(F, N, R)                                                                  \
  F(lw_item, value, LW_U32, 0, LW_NO_TABLE, "a number or an oid")                            \
  F(lw_item, kind, LW_U32, 0, LW_NO_TABLE, "lw_item_kind")

#define type_pool_FIELDS(F, N, R)                                                             \
  F(lw_type_pool, section, LW_ROW, 0, LW_T_SECTION, "the section that holds the pool")      \
  R(lw_type_pool, types, LW_T_TYPE, "the pool in pool order")                                \
  F(lw_type_pool, nested_count, LW_U32, 0, LW_NO_TABLE, "base types nested inside typedefs after the pool") \
  R(lw_type_pool, top, LW_T_WORD, "the top-level list, each a type index")                   \
  F(lw_type_pool, grammar, LW_U32, 0, LW_NO_TABLE, "lw_type_grammar")

#define type_FIELDS(F, N, R)                                                                  \
  F(lw_type, code, LW_CODE, 0, LW_T_TYPE_CODE, "the type code")                              \
  F(lw_type, flags, LW_U8, 0, LW_NO_TABLE, "the flag byte without the has-label bit")        \
  F(lw_type, shape, LW_U8, 0, LW_NO_TABLE, "lw_type_shape")                                  \
  F(lw_type, has_label, LW_U8, 0, LW_NO_TABLE, "1 when the type carries a label")            \
  F(lw_type, label, LW_TEXT, 0, LW_NO_TABLE, "platform code page")                           \
  F(lw_type, a, LW_U32, 0, LW_NO_TABLE, "by shape")                                          \
  F(lw_type, b, LW_U32, 0, LW_NO_TABLE, "by shape")                                          \
  R(lw_type, words, LW_T_WORD, "by shape")                                                   \
  R(lw_type, texts, LW_T_TEXT, "by shape")                                                   \
  F(lw_type, rest, LW_UNDECODED, 0, LW_NO_TABLE, "the part of the body not read")

#define type_map_FIELDS(F, N, R)                                                              \
  F(lw_type_map, section, LW_ROW, 0, LW_T_SECTION, "the TM80 section")                       \
  F(lw_type_map, form, LW_U32, 0, LW_NO_TABLE, "lw_type_map_form")                           \
  F(lw_type_map, pool, LW_ROW, 0, LW_T_TYPE_POOL, "the pool its entries index")              \
  F(lw_type_map, first, LW_U32, 0, LW_NO_TABLE, "indexed form: the top-level position of its first entry") \
  R(lw_type_map, entries, LW_T_TYPE_MAP_ENTRY, "its entries")

#define type_map_entry_FIELDS(F, N, R)                                                        \
  F(lw_type_map_entry, type, LW_U32, 0, LW_NO_TABLE, "top-level position or type index, by form") \
  F(lw_type_map_entry, flags, LW_U32, 0, LW_NO_TABLE, "lw_type_map_flags")

#define heap_types_FIELDS(F, N, R)                                                            \
  F(lw_heap_types, section, LW_ROW, 0, LW_T_SECTION, "the DTHP section")                     \
  F(lw_heap_types, form, LW_U32, 0, LW_NO_TABLE, "lw_heap_types_form")                       \
  F(lw_heap_types, a, LW_U32, 0, LW_NO_TABLE, "by form")                                     \
  F(lw_heap_types, b, LW_U32, 0, LW_NO_TABLE, "by form")                                     \
  F(lw_heap_types, pool, LW_ROW, 0, LW_T_TYPE_POOL, "the section's own pool, or LW_NONE")    \
  R(lw_heap_types, words, LW_T_WORD, "by form")                                              \
  F(lw_heap_types, rest, LW_UNDECODED, 0, LW_NO_TABLE, "the part of the body not read")

#define data_space_FIELDS(F, N, R)                                                            \
  F(lw_data_space, section, LW_ROW, 0, LW_T_SECTION, "the DFDS section")                     \
  R(lw_data_space, slots, LW_T_DATA_SLOT, "its default values")                              \
  F(lw_data_space, rest, LW_UNDECODED, 0, LW_NO_TABLE, "what follows the last value measured")

#define data_slot_FIELDS(F, N, R)                                                             \
  F(lw_data_slot, entry, LW_ROW, 0, LW_T_TYPE_MAP_ENTRY, "the entry it is the value of")     \
  F(lw_data_slot, before, LW_UNDECODED, 0, LW_NO_TABLE, "bytes between the previous value and this one") \
  F(lw_data_slot, value, LW_SPAN, 0, LW_NO_TABLE, "the flattened value")

#define link_list_FIELDS(F, N, R)                                                             \
  F(lw_link_list, section, LW_ROW, 0, LW_T_SECTION, "the LIvi, LIbd, LIfp or LIds section")  \
  F(lw_link_list, version, LW_U16, 0, LW_NO_TABLE, "the list's version word")                \
  F(lw_link_list, has_library, LW_U16, 0, LW_NO_TABLE, "1 when the library name and words are present") \
  F(lw_link_list, root, LW_FOURCC, 0, LW_NO_TABLE, "the root four characters")               \
  F(lw_link_list, library, LW_TEXT, 0, LW_NO_TABLE, "the qualified name of the owning library") \
  R(lw_link_list, words, LW_T_WORD, "numbers whose role is not known")                        \
  R(lw_link_list, links, LW_T_LINK, "its dependencies")                                      \
  F(lw_link_list, rest, LW_UNDECODED, 0, LW_NO_TABLE, "what follows the last link read")

#define link_FIELDS(F, N, R)                                                                  \
  F(lw_link, kind, LW_FOURCC, 0, LW_T_LINK_KIND, "the link kind")                            \
  R(lw_link, name, LW_T_TEXT, "the qualified name, outermost first")                         \
  F(lw_link, path, LW_ROW, 0, LW_T_LINK_PART, "the part holding its path, or LW_NONE")       \
  R(lw_link, parts, LW_T_LINK_PART, "its whole body in file order")

#define link_part_FIELDS(F, N, R)                                                             \
  F(lw_link_part, kind, LW_U16, 0, LW_NO_TABLE, "lw_link_part_kind")                         \
  F(lw_link_part, slot, LW_U16, 0, LW_NO_TABLE, "lw_link_slot")                              \
  F(lw_link_part, value, LW_U32, 0, LW_NO_TABLE, "by kind")                                  \
  F(lw_link_part, extent, LW_U32, 0, LW_NO_TABLE, "by kind")                                 \
  F(lw_link_part, bytes, LW_SPAN, 0, LW_NO_TABLE, "by kind")                                 \
  F(lw_link_part, skipped, LW_UNDECODED, 0, LW_NO_TABLE, "bytes the grammar steps over")

#define fault_FIELDS(F, N, R)                                                                 \
  F(lw_fault, section, LW_ROW, 0, LW_T_SECTION, "the section that could not be decoded")     \
  F(lw_fault, at, LW_U32, 0, LW_NO_TABLE, "offset in the inflated body where decoding stopped") \
  F(lw_fault, reason, LW_U32, 0, LW_NO_TABLE, "lw_fault_reason")

#define object_FIELDS(F, N, R)                                                                \
  F(lw_object, oid, LW_U32, 1, LW_NO_TABLE, "the object id")                                 \
  F(lw_object, record, LW_ROW, 0, LW_T_RECORD, "the record that opens it")                   \
  F(lw_object, parent, LW_ROW, 0, LW_T_OBJECT, "its parent, or LW_NONE at the root")         \
  F(lw_object, end, LW_U32, 0, LW_NO_TABLE, "one past its last descendant")                  \
  F(lw_object, class_code, LW_CODE, 0, LW_T_CLASS, "its class")                              \
  F(lw_object, heap, LW_U8, 0, LW_NO_TABLE, "lw_heap_kind")                                  \
  F(lw_object, role, LW_U8, 0, LW_NO_TABLE, "lw_class_role")                                 \
  F(lw_object, flags, LW_U32, 0, LW_NO_TABLE, "its objFlags attribute")                      \
  N(lw_object, bounds[0], "left", LW_I16, 0, LW_NO_TABLE, "left edge")                       \
  N(lw_object, bounds[1], "top", LW_I16, 0, LW_NO_TABLE, "top edge")                         \
  N(lw_object, bounds[2], "right", LW_I16, 0, LW_NO_TABLE, "right edge")                     \
  N(lw_object, bounds[3], "bottom", LW_I16, 0, LW_NO_TABLE, "bottom edge")                   \
  F(lw_object, has_bounds, LW_U16, 0, LW_NO_TABLE, "1 when the bounds are known")            \
  F(lw_object, depth, LW_U16, 0, LW_NO_TABLE, "how many objects enclose it")                 \
  F(lw_object, label, LW_TEXT, 0, LW_NO_TABLE, "platform code page")                         \
  F(lw_object, type, LW_ROW, 0, LW_T_TYPE, "its type, or LW_NONE")                           \
  N(lw_object, colors[0], "background", LW_U32, 0, LW_NO_TABLE, "0x00RRGGBB or LW_NONE")     \
  N(lw_object, colors[1], "foreground", LW_U32, 0, LW_NO_TABLE, "0x00RRGGBB or LW_NONE")     \
  N(lw_object, colors[2], "content", LW_U32, 0, LW_NO_TABLE, "0x00RRGGBB or LW_NONE")        \
  N(lw_object, colors[3], "chrome", LW_U32, 0, LW_NO_TABLE, "0x00RRGGBB or LW_NONE")

#define reference_FIELDS(F, N, R)                                                             \
  F(lw_reference, owner, LW_ROW, 0, LW_T_OBJECT, "the object that refers")                   \
  F(lw_reference, record, LW_ROW, 0, LW_T_RECORD, "the record that refers")                  \
  F(lw_reference, target_oid, LW_U32, 0, LW_NO_TABLE, "the oid it names")                    \
  F(lw_reference, target, LW_ROW, 0, LW_T_OBJECT, "the object with that oid, or LW_NONE")    \
  F(lw_reference, kind, LW_U32, 0, LW_NO_TABLE, "the record's id")

#define extent_FIELDS(F, N, R)                                                                \
  F(lw_extent, table, LW_TABLE, 0, LW_NO_TABLE, "the table of the stored row")               \
  F(lw_extent, reserved, LW_U16, 0, LW_NO_TABLE, "zero")                                     \
  F(lw_extent, row, LW_U32, 0, LW_NO_TABLE, "the stored row")                                \
  F(lw_extent, at, LW_U32, 0, LW_NO_TABLE, "where it starts in the inflated emission")       \
  F(lw_extent, len, LW_U32, 0, LW_NO_TABLE, "how many bytes it takes")

#define tag_FIELDS(F, N, R)                                                                   \
  F(lw_tag, tag, LW_FOURCC, 1, LW_NO_TABLE, "the section tag")                               \
  F(lw_tag, body_table, LW_U16, 0, LW_NO_TABLE, "the table that holds a head row of this tag") \
  F(lw_tag, reserved, LW_U16, 0, LW_NO_TABLE, "zero")                                        \
  F(lw_tag, name, LW_CSTR, 0, LW_NO_TABLE, "C string")                                       \
  F(lw_tag, doc, LW_CSTR, 0, LW_NO_TABLE, "C string")

#define class_FIELDS(F, N, R)                                                                 \
  F(lw_class, code, LW_U16, 1, LW_NO_TABLE, "the class code; key with heap, as (heap << 16) | code")                                \
  F(lw_class, heap, LW_U16, 1, LW_NO_TABLE, "lw_heap_kind")                                  \
  F(lw_class, role, LW_U16, 0, LW_NO_TABLE, "lw_class_role")                                 \
  F(lw_class, standing, LW_U16, 0, LW_NO_TABLE, "lw_standing")                               \
  F(lw_class, name, LW_CSTR, 0, LW_NO_TABLE, "C string")

#define attribute_FIELDS(F, N, R)                                                             \
  F(lw_attribute, id, LW_U16, 1, LW_NO_TABLE, "the record id")                               \
  F(lw_attribute, space, LW_U16, 1, LW_NO_TABLE, "lw_id_space")                              \
  F(lw_attribute, value, LW_U16, 0, LW_NO_TABLE, "lw_value_kind")                            \
  F(lw_attribute, standing, LW_U16, 0, LW_NO_TABLE, "lw_standing")                           \
  F(lw_attribute, name, LW_CSTR, 0, LW_NO_TABLE, "C string")

#define type_code_FIELDS(F, N, R)                                                             \
  F(lw_type_code, code, LW_U8, 1, LW_NO_TABLE, "the type code")                              \
  F(lw_type_code, shape, LW_U8, 0, LW_NO_TABLE, "lw_type_shape")                             \
  F(lw_type_code, standing, LW_U16, 0, LW_NO_TABLE, "lw_standing")                           \
  F(lw_type_code, reserved, LW_U32, 0, LW_NO_TABLE, "zero")                                  \
  F(lw_type_code, name, LW_CSTR, 0, LW_NO_TABLE, "C string")

#define link_kind_FIELDS(F, N, R)                                                             \
  F(lw_link_kind, kind, LW_FOURCC, 1, LW_NO_TABLE, "the link kind")                          \
  F(lw_link_kind, standing, LW_U32, 0, LW_NO_TABLE, "lw_standing")                           \
  F(lw_link_kind, name, LW_CSTR, 0, LW_NO_TABLE, "C string")

#define rule_info_FIELDS(F, N, R)                                                             \
  F(lw_rule_info, rule, LW_U16, 1, LW_NO_TABLE, "lw_rule")                                   \
  F(lw_rule_info, table, LW_U16, 0, LW_NO_TABLE, "the table whose rows it applies to")       \
  F(lw_rule_info, reserved, LW_U32, 0, LW_NO_TABLE, "zero")                                  \
  F(lw_rule_info, name, LW_CSTR, 0, LW_NO_TABLE, "C string")                                 \
  F(lw_rule_info, doc, LW_CSTR, 0, LW_NO_TABLE, "C string")

TABLE(file, lw_file, 12)
TABLE(section, lw_section, 32)
TABLE(opaque, lw_opaque, 8)
TABLE(deviation, lw_deviation, 16)
TABLE(word, lw_word, 4)
TABLE(text, lw_text, 8)
TABLE(heap, lw_heap, 20)
TABLE(record, lw_record, 16)
TABLE(item, lw_item, 8)
TABLE(type_pool, lw_type_pool, 28)
TABLE(type, lw_type, 44)
TABLE(type_map, lw_type_map, 24)
TABLE(type_map_entry, lw_type_map_entry, 8)
TABLE(heap_types, lw_heap_types, 36)
TABLE(data_space, lw_data_space, 20)
TABLE(data_slot, lw_data_slot, 20)
TABLE(link_list, lw_link_list, 44)
TABLE(link, lw_link, 24)
TABLE(link_part, lw_link_part, 28)
TABLE(fault, lw_fault, 12)
TABLE(object, lw_object, 64)
TABLE(reference, lw_reference, 20)
TABLE(extent, lw_extent, 16)
TABLE(tag, lw_tag, 8 + 2 * LW_PTR)
TABLE(class, lw_class, 8 + LW_PTR)
TABLE(attribute, lw_attribute, 8 + LW_PTR)
TABLE(type_code, lw_type_code, 8 + LW_PTR)
TABLE(link_kind, lw_link_kind, 8 + LW_PTR)
TABLE(rule_info, lw_rule_info, 8 + 2 * LW_PTR)

#define COUNT(a) ((uint16_t)(sizeof(a) / sizeof((a)[0])))
#define INFO(tname, name, S, LAYER, DOC) [tname] = {#S, DOC, name##_fields, COUNT(name##_fields), (uint16_t)sizeof(S), LAYER},

static const lw_table_info tables[LW_T_COUNT_] = {
    INFO(LW_T_FILE, file, lw_file, LW_STORED, "the file as a whole; one row")
    INFO(LW_T_SECTION, section, lw_section, LW_STORED, "every section, block by block in the order the file lists them")
    INFO(LW_T_OPAQUE, opaque, lw_opaque, LW_STORED, "the body of a section the library does not read")
    INFO(LW_T_DEVIATION, deviation, lw_deviation, LW_STORED, "where the file breaks a rule lw_emit would apply")
    INFO(LW_T_WORD, word, lw_word, LW_STORED, "lists of numbers owned by rows of other tables")
    INFO(LW_T_TEXT, text, lw_text, LW_STORED, "lists of texts owned by rows of other tables")
    INFO(LW_T_HEAP, heap, lw_heap, LW_STORED, "one per BDHb or FPHb section")
    INFO(LW_T_RECORD, record, lw_record, LW_STORED, "every record of every heap, in file order")
    INFO(LW_T_ITEM, item, lw_item, LW_STORED, "the items of records that are lists")
    INFO(LW_T_TYPE_POOL, type_pool, lw_type_pool, LW_STORED, "one per type pool")
    INFO(LW_T_TYPE, type, lw_type, LW_STORED, "one per type descriptor")
    INFO(LW_T_TYPE_MAP, type_map, lw_type_map, LW_STORED, "one per TM80 section")
    INFO(LW_T_TYPE_MAP_ENTRY, type_map_entry, lw_type_map_entry, LW_STORED, "one per entry of a type map")
    INFO(LW_T_HEAP_TYPES, heap_types, lw_heap_types, LW_STORED, "one per DTHP section")
    INFO(LW_T_DATA_SPACE, data_space, lw_data_space, LW_STORED, "one per DFDS section")
    INFO(LW_T_DATA_SLOT, data_slot, lw_data_slot, LW_STORED, "one default value")
    INFO(LW_T_LINK_LIST, link_list, lw_link_list, LW_STORED, "one per link info section")
    INFO(LW_T_LINK, link, lw_link, LW_STORED, "one dependency")
    INFO(LW_T_LINK_PART, link_part, lw_link_part, LW_STORED, "the pieces of a dependency's body, in file order")
    INFO(LW_T_FAULT, fault, lw_fault, LW_DERIVED, "what could not be decoded, and why")
    INFO(LW_T_OBJECT, object, lw_object, LW_DERIVED, "the objects the heap records describe, as a tree")
    INFO(LW_T_REFERENCE, reference, lw_reference, LW_DERIVED, "every reference from one object to another")
    INFO(LW_T_EXTENT, extent, lw_extent, LW_DERIVED, "where each stored row lies in the emitted file")
    INFO(LW_T_TAG, tag, lw_tag, LW_CATALOGUE, "what the library knows of each section tag")
    INFO(LW_T_CLASS, class, lw_class, LW_CATALOGUE, "what the library knows of each object class")
    INFO(LW_T_ATTRIBUTE, attribute, lw_attribute, LW_CATALOGUE, "what the library knows of each record id")
    INFO(LW_T_TYPE_CODE, type_code, lw_type_code, LW_CATALOGUE, "what the library knows of each type code")
    INFO(LW_T_LINK_KIND, link_kind, lw_link_kind, LW_CATALOGUE, "what the library knows of each link kind")
    INFO(LW_T_RULE, rule_info, lw_rule_info, LW_CATALOGUE, "the rules deviations and refusals name")
};

const lw_table_info *lw_describe(uint16_t table) {
  return table < LW_T_COUNT_ ? &tables[table] : NULL;
}

uint16_t lw_table_count(void) { return LW_T_COUNT_; }

uint32_t lw_abi(void) { return LW_ABI; }
