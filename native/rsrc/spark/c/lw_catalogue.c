#include <ctype.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <threads.h>

#include "labwright_rsrc.h"

extern const lw_enum_value lw_schema_enum_values[];
extern const uint32_t lw_schema_enum_value_count;

#define COUNT(a) (sizeof(a) / sizeof((a)[0]))

static const lw_rule_info rules[] = {
    {0, LW_T_FILE, 0, "header_copy", "the info area begins with a copy of the 32-byte file header; bytes: the copy the file holds"},
    {1, LW_T_FILE, 0, "reserved_words", "the three words after the header copy are 0, 0 and 32; bytes: the 12 bytes the file holds"},
    {2, LW_T_FILE, 0, "data_size", "the header's data size is the info offset less the data offset; bytes: the word the file holds"},
    {3, LW_T_FILE, 0, "data_lead", "the first section of the data area starts at the data offset; bytes: what lies before it"},
    {4, LW_T_FILE, 0, "trailing_bytes", "the file ends where the info area ends; bytes: what follows it"},
    {5, LW_T_SECTION, 0, "section_gap", "a section's stored bytes are followed by zero bytes up to the next multiple of 4; bytes: what follows them up to the next section or the info area"},
    {6, LW_T_SECTION, 0, "descriptor_word8", "the word at offset 8 of a section descriptor is zero; bytes: the word the file holds"},
    {7, LW_T_SECTION, 0, "descriptor_word16", "the word at offset 16 of a section descriptor is zero; bytes: the word the file holds"},
    {8, LW_T_HEAP, 0, "heap_length", "a heap begins with its body length less 4; bytes: the word the file holds"},
    {9, LW_T_TYPE, 0, "type_length", "a type descriptor begins with its own length; bytes: the word the file holds, which for a base nested in a typedef exceeds its extent"},
    {10, LW_T_LINK_LIST, 0, "link_count", "a link list's entry count is the number of links it holds; bytes: the count the file holds where the walk stopped early"},
    {11, LW_T_LINK_LIST, 0, "link_terminator", "a link list ends with the word 3; bytes: the word the file holds"},
    {12, LW_NO_TABLE, 0, "row_range", "every row a field names lies inside its table"},
    {13, LW_NO_TABLE, 0, "span_range", "every span lies inside the pool"},
    {14, LW_NO_TABLE, 0, "table_code", "a table field names a table that can hold the row"},
    {15, LW_T_FILE, 0, "file_row", "LW_T_FILE has exactly one row"},
    {16, LW_T_SECTION, 0, "block_order", "the sections of one tag are contiguous"},
    {17, LW_T_SECTION, 0, "data_order", "data_order numbers the sections 0 to n-1"},
    {18, LW_T_SECTION, 0, "name_order", "name_order numbers the named sections 0 to n-1, and an unnamed section has an empty name"},
    {19, LW_T_SECTION, 0, "section_body", "each head row belongs to exactly one section and names it back"},
    {20, LW_T_DEVIATION, 0, "deviation_target", "a deviation names a row of its rule's table, with bytes of the rule's size"},
    {21, LW_T_HEAP, 0, "heap_records", "the heaps own consecutive runs of records in section order"},
    {22, LW_T_RECORD, 0, "record_scope", "scopes nest, and only an unclosed scope's record lies open at the end of its heap"},
    {23, LW_T_RECORD, 0, "record_form", "a record's fields can be written as one record form"},
    {24, LW_T_ITEM, 0, "item_form", "an item's kind and value fit the list that holds it"},
    {25, LW_T_SECTION, 0, "typed_form", "the rows of a typed section can be written as its body"},
};

typedef struct named {
  const char *name;
  uint32_t value;
} named;

static const named fault_reasons[] = {
    {"heap_too_short", 0}, {"heap_truncated", 1}, {"heap_unknown_lead", 2}, {"heap_marker", 3},
    {"heap_list_lead", 4}, {"heap_item_tag", 5}, {"heap_wide_escape", 6}, {"heap_reference_form", 7},
    {"heap_close_list", 8}, {"heap_close_unopened", 9}, {"heap_close_mismatch", 10}, {"nested_file_refused", 11},
    {"types_undecoded", 12}, {"reencode_differs", 13}, {"type_map_undecoded", 14}, {"heap_types_undecoded", 15},
    {"link_undecoded", 16}, {"link_stopped", 17}, {"data_space_no_context", 18}, {"data_space_undecoded", 19},
    {"data_space_stopped", 20}, {"declared_undecoded", 21},
};

static const named link_slots[] = {
    {"basic_name", 0}, {"basic_path", 1}, {"path_empty_tail", 2}, {"basic_tail", 3}, {"two_word", 4},
    {"vi_reference_flag", 5}, {"vi_reference", 6}, {"typed_tail", 7}, {"offsets", 8}, {"legacy_offsets", 9},
    {"heap_path", 10}, {"sub_vi_name", 11}, {"flag", 12}, {"fixed_skip", 13}, {"name", 14}, {"path", 15},
    {"boolean", 16}, {"string", 17}, {"count", 18}, {"api_cache_head", 19}, {"api_cache", 20},
    {"heap_api_offsets", 21}, {"file_tail", 22}, {"assembly_path", 23}, {"assembly_name", 24},
    {"function_name", 25}, {"type_descriptor", 26}, {"top_index", 27},
};

static const named type_map_flags[] = {
    {"stored_value0", 0x0001}, {"front_panel_operation", 0x0004}, {"unstored3", 0x0008}, {"chart_history", 0x0010},
    {"member3_stored", 0x0020}, {"member2_stored", 0x0040}, {"first_member_skipped", 0x0200},
    {"unstored10", 0x0400}, {"unstored11", 0x0800}, {"has_save_data", 0x2000},
};

enum { HEADER_PREFIX = 3 };

static once_flag enum_once = ONCE_FLAG_INIT;
static lw_enum_value *enum_rows;
static uint32_t enum_count;

static void add_private(lw_enum_value *out, uint32_t *at, const char *type, const named *values, size_t n, uint32_t is_flag) {
  for (size_t i = 0; i < n; i++) out[(*at)++] = (lw_enum_value){type, values[i].name, "", values[i].value, is_flag};
}

static void build_enums(void) {
  uint32_t header = lw_schema_enum_value_count;
  size_t total = header + COUNT(rules) + COUNT(fault_reasons) + COUNT(link_slots) + COUNT(type_map_flags);
  size_t name_bytes = 0;
  for (uint32_t i = 0; i < header; i++) name_bytes += strlen(lw_schema_enum_values[i].name) - HEADER_PREFIX + 1;
  lw_enum_value *out = malloc(total * sizeof *out);
  char *names = malloc(name_bytes);
  if (!out || !names) {
    free(out);
    free(names);
    return;
  }
  char *at_name = names;
  for (uint32_t i = 0; i < header; i++) {
    const char *upper = lw_schema_enum_values[i].name + HEADER_PREFIX;
    size_t len = strlen(upper);
    for (size_t k = 0; k < len; k++) at_name[k] = (char)tolower((unsigned char)upper[k]);
    at_name[len] = 0;
    out[i] = lw_schema_enum_values[i];
    out[i].name = at_name;
    at_name += len + 1;
  }
  uint32_t at = header;
  for (size_t i = 0; i < COUNT(rules); i++) out[at++] = (lw_enum_value){"lw_rule", rules[i].name, rules[i].doc, rules[i].rule, 0};
  add_private(out, &at, "lw_fault_reason", fault_reasons, COUNT(fault_reasons), 0);
  add_private(out, &at, "lw_link_slot", link_slots, COUNT(link_slots), 0);
  add_private(out, &at, "lw_type_map_flags", type_map_flags, COUNT(type_map_flags), 1);
  enum_rows = out;
  enum_count = at;
}

const void *lw_catalogue_rows(uint16_t table, uint32_t *count) {
  *count = 0;
  switch (table) {
    case LW_T_RULE:
      *count = COUNT(rules);
      return rules;
    case LW_T_ENUM:
      call_once(&enum_once, build_enums);
      *count = enum_rows ? enum_count : 0;
      return enum_rows;
    default:
      return NULL;
  }
}
