#include <ctype.h>
#include <stdatomic.h>
#include <threads.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#include <libdeflate.h>

#include "labwright_rsrc.h"

#define LW_EXPORT __attribute__((visibility("default")))

enum { BUILD_OK, BUILD_NOT_RSRC, BUILD_TOO_LARGE, BUILD_NO_ROOM };
enum { EMIT_OK, EMIT_TOO_SMALL, EMIT_TOO_LARGE, EMIT_INVALID };
enum { PNG_NONE, PNG_FOUND, PNG_REFUSED, PNG_NO_FILE };
enum { HEADER_LEN = 32, LENGTH_WORD = 4, MAX_DEPTH = 8, DEFLATE_LEVEL = 6, FILE_ROWS = 1 };
enum { DEVIATIONS_PER_SECTION = 3, FILE_DEVIATIONS = 6 };
enum { CONTAINER_WORD_ARRAYS = 10, FILE_RULES = 5, FRAME_FIELDS = 6 };

#define MAX_INFLATED ((uint64_t)256 << 20)
#define TAG_BDHB 0x42444862u
#define TAG_FPHB 0x46504862u

typedef struct lw_heap_row {
  uint32_t section, records_first, records_count;
  lw_span tail;
} lw_heap_row;

extern const uint32_t lw_spark_rule_row_range, lw_spark_rule_span_range, lw_spark_rule_table_code;
extern const uint32_t lw_spark_reason_heap_too_short, lw_spark_reason_nested_file_refused;

extern void lw_spark_png(const uint8_t *file, uint64_t file_len, uint32_t *found, uint64_t *start, uint64_t *len);
extern void lw_spark_measure(const uint8_t *image, uint64_t image_len, uint64_t *section_count, uint32_t *state);
extern void lw_spark_container(const uint8_t *image, uint64_t image_len, uint32_t wrap, lw_file *file,
                               lw_section *sections, uint64_t section_count, uint32_t *stored_at, uint32_t *stored_len,
                               uint32_t *sec_rel, uint32_t *name_at, uint32_t *order, uint64_t *key,
                               lw_deviation *deviations, uint64_t deviation_cap, uint64_t *deviation_count,
                               uint8_t *pool, uint64_t pool_cap, uint64_t *pool_len, uint32_t *gap_dev,
                               uint32_t *word8_dev, uint32_t *word16_dev, uint32_t *by_name, uint32_t *firsts,
                               uint32_t *file_devs, int64_t *frame, uint32_t *state);
extern void lw_spark_declared(const uint8_t *payload, uint64_t payload_len, uint32_t *is_envelope, uint64_t *len);
extern void lw_spark_magic(const uint8_t *content, uint64_t content_len, uint32_t *has);
extern void lw_spark_frame(const uint8_t *content, uint64_t content_len, uint32_t section, uint32_t heap_index,
                           lw_record *records, uint64_t record_cap, uint64_t *record_count, lw_item *items,
                           uint64_t item_cap, uint64_t *item_count, uint8_t *pool, uint64_t pool_cap,
                           uint64_t *pool_len, lw_deviation *deviations, uint64_t deviation_cap,
                           uint64_t *deviation_count, uint32_t *scopes, uint64_t scope_cap, lw_heap *heap,
                           lw_fault *fault, uint32_t *faulted, uint32_t *state);
extern void lw_spark_emit(const lw_file *file, const lw_section *sections, uint64_t section_count,
                          const lw_deviation *deviations, uint64_t deviation_count, const lw_heap *heaps,
                          uint64_t heap_count, const lw_record *records, uint64_t record_count, const lw_item *items,
                          uint64_t item_count, const lw_opaque *opaques, uint64_t opaque_count, const lw_type *type_rows, uint64_t type_count, const lw_word *word_rows,
                          uint64_t word_count, const lw_text *text_rows, uint64_t text_count, const lw_type_pool *pools,
                          uint64_t pool_count, const lw_type_map *maps, uint64_t map_count,
                          const lw_type_map_entry *entries, uint64_t entry_count, const lw_heap_types *heap_types,
                          uint64_t heap_types_count, uint32_t *type_dev, const uint8_t *pool,
                          uint64_t pool_len, const uint8_t *ext, uint64_t ext_len, const uint32_t *ext_at,
                          const uint32_t *ext_size, uint32_t *order, uint32_t *by_name, uint32_t *names,
                          uint32_t *sec_rels, uint32_t *gap_dev, uint32_t *word8_dev, uint32_t *word16_dev,
                          uint32_t *payloads, uint32_t *heap_dev, uint32_t *firsts, uint32_t *scopes, uint64_t scope_cap,
                          uint8_t *target, uint64_t target_cap, uint32_t *file_devs, int64_t *frame,
                          uint64_t *total, uint32_t *state);
extern void lw_spark_extents(const lw_section *sections, uint64_t section_count, const lw_deviation *deviations,
                             uint64_t deviation_count, const lw_heap *heaps, uint64_t heap_count,
                             const lw_record *records, uint64_t record_count, const lw_item *items,
                             uint64_t item_count, const lw_opaque *opaques, uint64_t opaque_count,
                             const lw_type *type_rows, uint64_t type_count, const lw_word *word_rows,
                          uint64_t word_count, const lw_text *text_rows, uint64_t text_count, const lw_type_pool *pools,
                          uint64_t pool_count, const lw_type_map *maps, uint64_t map_count,
                          const lw_type_map_entry *entries, uint64_t entry_count, const lw_heap_types *heap_types,
                          uint64_t heap_types_count, uint32_t *type_dev, const uint8_t *pool, uint64_t pool_len,
                             const uint32_t *ext_size, uint32_t *order, uint32_t *by_name, uint32_t *names,
                             uint32_t *gap_dev, uint32_t *word8_dev, uint32_t *word16_dev, uint32_t *payloads,
                             uint32_t *heap_dev, uint32_t *sec_rels, uint32_t *firsts, uint32_t *scopes,
                             uint64_t scope_cap, lw_extent *marks,
                             uint64_t mark_cap, uint64_t *mark_count, uint32_t *state);
extern void lw_spark_convert(lw_section *sections, uint64_t section_count, lw_opaque *opaques, uint64_t *opaque_count,
                             const uint8_t *pool, uint64_t pool_len, uint8_t *scratch, uint8_t *echo,
                             uint64_t scratch_cap, lw_type *types, uint64_t type_cap, uint64_t *type_count,
                             lw_word *words, uint64_t word_cap, uint64_t *word_count, lw_text *texts,
                             uint64_t text_cap, uint64_t *text_count, lw_deviation *deviations,
                             uint64_t deviation_cap, uint64_t *deviation_count, uint32_t *pend_row,
                             uint32_t *pend_at, uint32_t *pend_end, uint32_t *type_dev, lw_type_pool *pools,
                             uint64_t pool_cap, uint64_t *pool_count, lw_type_map *maps, uint64_t map_cap,
                             uint64_t *map_count, lw_type_map_entry *entries, uint64_t entry_cap,
                             uint64_t *entry_count, lw_heap_types *heap_types, uint64_t heap_types_cap,
                             uint64_t *heap_types_count, lw_fault *faults, uint64_t fault_cap,
                             uint64_t *fault_count, uint8_t *dropped, uint32_t *renumber, uint8_t *store,
                             uint64_t store_len, uint32_t *where, uint32_t file_kind, const uint32_t *inner,
                             uint64_t inner_len, uint32_t *version, uint32_t *state);
extern void lw_spark_room(const lw_section *sections, uint64_t section_count, const lw_opaque *opaques,
                          uint64_t opaque_count, uint32_t *need, uint64_t *widest);
extern void lw_spark_declared_extents(const lw_section *sections, uint64_t section_count, const lw_type *types,
                                      uint64_t type_count, const lw_word *words, uint64_t word_count, const lw_text *texts,
                                      uint64_t text_count, const lw_type_pool *pools, uint64_t pool_count,
                                      uint32_t *type_dev, const lw_deviation *deviations, uint64_t deviation_count,
                                      const uint8_t *pool, uint64_t pool_len, const uint8_t *store, uint64_t store_len,
                                      const uint32_t *where, const lw_record *records, uint64_t record_count,
                                      const lw_item *items, uint64_t item_count, uint32_t *scopes, uint64_t scope_cap,
                                      uint32_t *sec_at, lw_extent *marks, lw_extent *spare,
                                      uint64_t mark_cap, uint64_t *mark_count, uint32_t *state);
extern void lw_spark_validate_typed(const lw_section *sections, uint64_t section_count, const lw_deviation *deviations,
                                    uint64_t deviation_count, const lw_type *types, uint64_t type_count,
                                    const lw_word *words, uint64_t word_count, const lw_text *texts,
                                    uint64_t text_count, const lw_type_pool *pools, uint64_t pool_count,
                                    const lw_type_map *maps, uint64_t map_count, const lw_type_map_entry *entries,
                                    uint64_t entry_count, const lw_heap_types *heap_types,
                                    uint64_t heap_types_count, const uint8_t *pool, uint64_t pool_len,
                                    const uint8_t *store, uint64_t store_len, const uint32_t *where,
                                    const lw_record *records, uint64_t record_count, const lw_item *items,
                                    uint64_t item_count, uint32_t *scopes, uint64_t scope_cap,
                                    uint8_t *owned, uint32_t *type_dev, uint32_t earlier, const lw_refusal *earlier_why,
                                    uint32_t *refused, lw_refusal *why);
#define TYPED_ROWS(doc)                                                                                         \
  rows_of(doc, LW_T_TYPE), count_of(doc, LW_T_TYPE), rows_of(doc, LW_T_WORD), count_of(doc, LW_T_WORD),         \
      rows_of(doc, LW_T_TEXT), count_of(doc, LW_T_TEXT), rows_of(doc, LW_T_TYPE_POOL),                          \
      count_of(doc, LW_T_TYPE_POOL), rows_of(doc, LW_T_TYPE_MAP), count_of(doc, LW_T_TYPE_MAP),                 \
      rows_of(doc, LW_T_TYPE_MAP_ENTRY), count_of(doc, LW_T_TYPE_MAP_ENTRY), rows_of(doc, LW_T_HEAP_TYPES),     \
      count_of(doc, LW_T_HEAP_TYPES)
extern void lw_spark_typed_body(const lw_section *section, const lw_type *type_rows, uint64_t type_count,
                                const lw_word *word_rows, uint64_t word_count, const lw_text *text_rows,
                                uint64_t text_count, const lw_type_pool *pools, uint64_t pool_count,
                                const lw_type_map *maps, uint64_t map_count, const lw_type_map_entry *entries,
                                uint64_t entry_count, const lw_heap_types *heap_types, uint64_t heap_types_count,
                                uint32_t *type_dev, const lw_deviation *deviations, uint64_t deviation_count,
                                const uint8_t *pool, uint64_t pool_len, const uint8_t *store, uint64_t store_len,
                                const uint32_t *where, const lw_record *records, uint64_t record_count,
                                const lw_item *items, uint64_t item_count, uint32_t *scopes, uint64_t scope_cap,
                                uint8_t *target, uint64_t target_cap, uint64_t *total, uint32_t *state);
extern void lw_spark_c_heap_bound(const lw_c_heap *c_heaps, uint64_t count, uint64_t *rows, uint64_t *bytes,
                                  uint64_t *widest);
extern void lw_spark_frame_c_heaps(lw_c_heap *c_heaps, uint64_t count, uint8_t *pool, uint64_t pool_cap,
                                   uint64_t *pool_len, lw_record *records, uint64_t record_cap, uint64_t *record_count,
                                   lw_item *items, uint64_t item_cap, uint64_t *item_count, uint32_t *scopes,
                                   uint64_t scope_cap, uint8_t *content, uint64_t content_cap, lw_fault *faults,
                                   uint64_t fault_cap, uint64_t *fault_count, uint32_t *state);
extern void lw_spark_scratch_sizes(uint32_t *sizes);
extern void lw_spark_objects(const lw_section *sections, uint64_t section_count, const lw_heap *heaps,
                             uint64_t heap_count, const lw_record *records, uint64_t record_count, const uint8_t *pool,
                             uint64_t pool_len, const lw_word *words, uint64_t word_count, const lw_type *types,
                             uint64_t type_count, const lw_type_pool *pools, uint64_t pool_count,
                             const lw_heap_types *heap_types, uint64_t heap_types_count, const lw_class *classes,
                             uint64_t class_count, lw_object *objects, lw_reference *references, void *work, void *scopes,
                             uint64_t *keys, uint32_t *order, uint32_t *spare, uint64_t cap, uint64_t *object_count,
                             uint64_t *reference_count, uint32_t *state);
extern void lw_spark_text_bound(const lw_record *records, uint64_t record_count, uint64_t *bound);
extern void lw_spark_texts(const lw_section *sections, uint64_t section_count, const lw_heap *heaps, uint64_t heap_count,
                           const lw_record *records, uint64_t record_count, const uint8_t *pool, uint64_t pool_len,
                           const lw_object *objects, uint64_t object_count, const lw_font_table *font_tables,
                           uint64_t font_table_count, const lw_font *fonts, uint64_t font_count, void *work,
                           void *found, uint64_t *keys, uint32_t *order, uint64_t found_cap, void *runs, void *scopes,
                           uint64_t run_cap, lw_object_text *texts, lw_label *labels, lw_text_run *text_runs,
                           uint64_t *text_count, uint64_t *label_count, uint64_t *run_count, uint32_t *state);
extern void lw_spark_view_bound(const lw_type *types, uint64_t type_count, const lw_word *words, uint64_t word_count,
                                uint64_t *bound);
extern void lw_spark_type_views(const lw_type *types, uint64_t type_count, const lw_word *words, uint64_t word_count,
                                const lw_type_pool *pools, uint64_t pool_count, lw_type_view *views,
                                lw_type_member *members, uint64_t member_cap, uint64_t *member_count, uint32_t *state);
extern void lw_spark_link_bound(const lw_link *links, uint64_t link_count, const lw_link_part *parts,
                                uint64_t part_count, uint64_t *paths, uint64_t *components);
extern void lw_spark_links(const lw_link *links, uint64_t link_count, const lw_link_part *parts, uint64_t part_count,
                           const uint8_t *pool, uint64_t pool_len, lw_link_name *names, lw_link_path *paths,
                           uint64_t path_cap, lw_text *texts, uint64_t text_cap, uint64_t *path_count,
                           uint64_t *text_count, uint32_t *state);
extern void lw_spark_library_bound(const lw_section *sections, uint64_t section_count, const lw_text_block *blocks,
                                   uint64_t block_count, uint64_t *bound);
extern void lw_spark_summary(const lw_section *sections, uint64_t section_count, const lw_heap *heaps, uint64_t heap_count,
                             const lw_record *records, uint64_t record_count, const uint8_t *pool, uint64_t pool_len,
                             const lw_text *texts, uint64_t text_count, const lw_type *types, uint64_t type_count,
                             const lw_version *versions, uint64_t version_count, const lw_font_table *font_tables,
                             uint64_t font_table_count, const lw_font *fonts, uint64_t font_count,
                             const lw_text_block *blocks, uint64_t block_count, const lw_link_list *link_lists,
                             uint64_t link_list_count, const lw_object *objects, uint64_t object_count,
                             const lw_text *link_texts, uint64_t link_text_count, lw_summary *summary,
                             lw_text *texts_out, uint64_t text_cap, uint64_t *text_made, uint32_t *state);
extern void lw_spark_graph_scratch_sizes(uint32_t *sizes);
extern void lw_spark_graph_context(const uint64_t *counts, const lw_section *sections, const lw_heap *heaps,
                                   const lw_record *records, const uint8_t *pool, const lw_object *objects,
                                   const lw_reference *references, void *facts, uint32_t *ref_rows, void *scopes,
                                   uint64_t *keys, uint32_t *order, uint32_t *spare, uint32_t *state);
extern void lw_spark_structures(const uint64_t *counts, const lw_record *records, const uint8_t *pool,
                                const lw_object *objects, const void *facts, uint32_t *frame_list, void *sel,
                                void *strings, uint32_t *frame_of, lw_structure *structures, lw_frame *frames,
                                lw_case_range *ranges, uint64_t *made, uint32_t *state);
extern void lw_spark_constants(const uint64_t *counts, const uint64_t *caps, const lw_record *records,
                               const uint8_t *pool, const lw_object *objects, const lw_reference *references,
                               const lw_type *types, const lw_word *words, const lw_type_pool *pools, const void *facts,
                               const uint32_t *ref_rows, const uint64_t *keys, const uint32_t *order,
                               lw_control *controls, lw_text *items,
                               uint32_t *typed, lw_constant *elements, lw_word *dims, lw_text *parts,
                               lw_constant *rows, lw_word *dims_out, lw_text *parts_out, const lw_text *prefix,
                               lw_text *texts_out, void *paths_of, uint64_t *made, uint32_t *state);
extern void lw_spark_diagram_scratch_sizes(uint32_t *sizes);
typedef struct graph_caps {
  uint64_t pairs, path_nodes, meetings, segments, items, slots, draws;
} graph_caps;
extern void lw_spark_constant_first_caps(uint64_t derived_texts, uint64_t *caps);
extern void lw_spark_constant_grow_caps(uint64_t derived_texts, uint64_t *caps, uint32_t *ok);
extern void lw_spark_graph_first_caps(uint64_t objects, graph_caps *caps);
extern void lw_spark_graph_grow_caps(graph_caps *caps, uint32_t *ok);
extern void lw_spark_nodes(const uint64_t *counts, const graph_caps *caps, const lw_section *sections,
                           const lw_record *records, const uint8_t *pool, const lw_object *objects,
                           const lw_reference *references, const lw_type *types, const lw_version *versions,
                           const lw_image *images, const lw_link_list *link_lists, const lw_link *links,
                           const lw_link_part *link_parts, const lw_text *texts, const lw_structure *structures,
                           const lw_frame *frames, const void *paths_of, const void *facts, const uint32_t *ref_rows,
                           const uint64_t *keys, const uint32_t *order, uint32_t *attach_of, uint32_t *dco_of,
                           void *slots, uint32_t *list_a, uint32_t *list_b, void *pending, void *pairs,
                           lw_node *nodes, lw_terminal *terminals, uint64_t *made, uint32_t *state);
extern void lw_spark_graph(const uint64_t *counts, const graph_caps *caps, const lw_section *sections,
                           const lw_record *records, const uint8_t *pool, const lw_object *objects,
                           const lw_reference *references, const lw_type *types, const lw_word *words,
                           const lw_type_pool *type_pools, const lw_version *versions, const lw_image *images,
                           const lw_link_list *link_lists, const lw_link *links, const lw_link_part *link_parts,
                           const lw_text *texts, const lw_type_ref *type_refs, const lw_number_block *blocks,
                           const lw_structure *structures, const lw_frame *frames, const void *paths_of,
                           const void *facts, const uint32_t *ref_rows, const uint64_t *keys, const uint32_t *order,
                           uint32_t *attach_of, uint32_t *dco_of, void *slots, uint32_t *list_a, uint32_t *list_b, void *pending, void *pairs, lw_node *nodes, lw_terminal *terminals,
                           lw_wire *wires, lw_wire_end *ends, void *paths, void *path_nodes, uint32_t *wire_of,
                           void *hidden, void *sums, void *visible, void *drawn, uint32_t *parent, void *meetings,
                           void *cover,
                           void *icons, void *furniture, void *shells, lw_wire_segment *segments,
                           lw_control *controls, lw_text *items, uint32_t *typed, uint32_t *data_items,
                           uint32_t *bound, lw_pane_slot *pane_slots, void *draw_slots, uint64_t *sort_key,
                           lw_draw *draws, uint64_t *made, uint32_t *state);
enum { CATALOGUE_FIRST = LW_T_TAG, CATALOGUE_TABLES = LW_T_COUNT_ - LW_T_TAG, CATALOGUE_POOL = CATALOGUE_TABLES };
extern void lw_spark_catalogue(void *tag, void *class_rows, void *attribute, void *type_code, void *link_kind,
                               void *refnum_kind, void *measure_flavour, void *primitive, void *primitive_terminal,
                               void *rule, void *enum_rows, uint8_t *pool, const uint32_t *caps, uint32_t *counts);
extern void lw_spark_heap_body(uint64_t heap_index, const lw_heap *heaps, uint64_t heap_count,
                               const lw_record *records, uint64_t record_count, const lw_item *items,
                               uint64_t item_count, const lw_deviation *deviations, uint64_t deviation_count,
                               const uint8_t *pool, uint64_t pool_len, uint32_t *scopes, uint64_t scope_cap,
                               uint8_t *target, uint64_t target_cap, uint64_t *total, uint32_t *state);
extern void lw_spark_validate(uint64_t file_count, uint64_t inner_count, const lw_section *sections,
                              uint64_t section_count, const lw_opaque *opaques, uint64_t opaque_count,
                              const lw_deviation *deviations, uint64_t deviation_count, const lw_heap *heaps,
                              uint64_t heap_count, const lw_c_heap *c_heaps, uint64_t c_heap_count,
                              const lw_record *records, uint64_t record_count,
                              const lw_item *items, uint64_t item_count, uint64_t type_count,
                              uint64_t link_list_count, const uint8_t *pool, uint64_t pool_len,
                              uint32_t *order,
                              uint64_t *key, uint8_t *tag_dup, uint8_t *data_seen, uint8_t *name_seen,
                              uint8_t *heap_owned, uint8_t *opaque_owned, uint8_t *dev_dup, uint32_t *stack,
                              uint32_t *refused, lw_refusal *why);

extern void lw_spark_utf8_spans(lw_span *spans, uint64_t count, const uint8_t *pool, uint64_t pool_len, uint64_t *keys,
                                uint32_t *order, uint64_t *kept, uint64_t *bound);
extern void lw_spark_utf8_texts(const lw_span *spans, uint64_t kept, const uint8_t *pool, uint64_t pool_len,
                                uint32_t encoding, lw_utf8_text *rows, uint8_t *extra, uint64_t extra_cap,
                                uint64_t *extra_len, uint32_t *state);
extern void lw_spark_coverage(const lw_section *sections, uint64_t section_count, const lw_deviation *deviations,
                              uint64_t deviation_count, const lw_heap *heaps, uint64_t heap_count,
                              const lw_record *records, uint64_t record_count, const lw_item *items,
                              uint64_t item_count, const lw_opaque *opaques, uint64_t opaque_count,
                              const lw_type *type_rows, uint64_t type_count, const lw_word *word_rows,
                              uint64_t word_count, const lw_text *text_rows, uint64_t text_count,
                              const lw_type_pool *pools, uint64_t pool_count, const lw_type_map *maps,
                              uint64_t map_count, const lw_type_map_entry *entries, uint64_t entry_count,
                              const lw_heap_types *heap_types, uint64_t heap_types_count, 
                              const lw_attribute *attributes, uint64_t attribute_count, const uint8_t *pool,
                              uint64_t pool_len, const uint8_t *store, uint64_t store_len, const uint32_t *where,
                              const uint32_t *ext_len, const uint64_t *inner, uint32_t *type_dev, uint32_t *heap_dev,
                              uint32_t *payloads, lw_coverage *rows, uint32_t *state);

void lw_shell_crc32(const uint8_t *source, int64_t from, int64_t count, uint32_t *result) {
  *result = (uint32_t)libdeflate_crc32(0, source + from, (size_t)count);
}



typedef struct block {
  atomic_uint refs;
  uint32_t count;
  void *rows;
} block;

typedef struct pool {
  atomic_uint refs;
  size_t len;
  uint8_t *bytes;
} pool;

typedef struct inners {
  atomic_uint refs;
  size_t count;
  lw_doc **docs;
} inners;

enum { GROUP_OBJECTS, GROUP_TEXTS, GROUP_VIEWS, GROUP_LINKS, GROUP_SUMMARY, GROUP_STRUCTURES, GROUP_CONSTANTS, GROUP_NODES,
       GROUP_COVERAGE, GROUP_UTF8, GROUP_COUNT };
enum { GROUP_TABLES = 9 };

typedef struct group {
  block *blocks[GROUP_TABLES];
} group;

typedef struct graph_ctx {
  void *facts;
  uint32_t *ref_rows, *order;
  uint64_t *keys;
} graph_ctx;

struct lw_doc {
  atomic_uint refs;
  block *tables[LW_T_COUNT_];
  _Atomic(block *) extents;
  _Atomic(group *) groups[GROUP_COUNT];
  pool *pool;
  inners *inners;
  uint32_t version[2];
  mtx_t ctx_lock;
  graph_ctx *ctx;
  uint32_t ctx_users;
};

struct lw_edit {
  lw_doc *base;
  block *tables[LW_T_COUNT_];
  uint8_t replaced[LW_T_COUNT_];
  uint8_t *pool;
  size_t pool_len, pool_cap;
  int has_pool, failed;
};

static void block_release(block *b) {
  if (!b || atomic_fetch_sub_explicit(&b->refs, 1, memory_order_acq_rel) != 1) return;
  free(b->rows);
  free(b);
}

static block *block_retain(block *b) {
  atomic_fetch_add_explicit(&b->refs, 1, memory_order_relaxed);
  return b;
}

static block *block_take(void *rows, uint32_t count) {
  block *b = malloc(sizeof *b);
  if (!b) {
    free(rows);
    return NULL;
  }
  atomic_init(&b->refs, 1);
  b->count = count;
  b->rows = rows;
  return b;
}

static void group_release(group *g) {
  if (!g) return;
  for (int k = 0; k < GROUP_TABLES; k++) block_release(g->blocks[k]);
  free(g);
}

static block *fitted_block(void *rows, uint64_t count, size_t size) {
  if (count == 0) {
    free(rows);
    rows = NULL;
  } else {
    void *p = realloc(rows, (size_t)count * size);
    if (p) rows = p;
  }
  return block_take(rows, (uint32_t)count);
}

static void pool_release(pool *p) {
  if (!p || atomic_fetch_sub_explicit(&p->refs, 1, memory_order_acq_rel) != 1) return;
  free(p->bytes);
  free(p);
}

static pool *pool_take(uint8_t *bytes, size_t len) {
  pool *p = malloc(sizeof *p);
  if (!p) {
    free(bytes);
    return NULL;
  }
  atomic_init(&p->refs, 1);
  p->len = len;
  p->bytes = bytes;
  return p;
}

static void inners_release(inners *in) {
  if (!in || atomic_fetch_sub_explicit(&in->refs, 1, memory_order_acq_rel) != 1) return;
  for (size_t i = 0; i < in->count; i++) lw_release(in->docs[i]);
  free(in->docs);
  free(in);
}

static lw_doc *doc_new(void) {
  lw_doc *d = calloc(1, sizeof *d);
  if (d && mtx_init(&d->ctx_lock, mtx_plain) != thrd_success) {
    free(d);
    return NULL;
  }
  if (d) {
    atomic_init(&d->refs, 1);
    atomic_init(&d->extents, NULL);
    for (int g = 0; g < GROUP_COUNT; g++) atomic_init(&d->groups[g], NULL);
  }
  return d;
}

static uint32_t count_of(const lw_doc *d, uint16_t t) {
  return t < LW_T_COUNT_ && d->tables[t] ? d->tables[t]->count : 0;
}

static const void *rows_of(const lw_doc *d, uint16_t t) {
  static const uint64_t none = 0;
  return t < LW_T_COUNT_ && d->tables[t] && d->tables[t]->rows ? d->tables[t]->rows : (const void *)&none;
}

static const uint8_t *pool_bytes(const lw_doc *d) {
  static const uint8_t none = 0;
  return d->pool ? d->pool->bytes : &none;
}

static size_t pool_len(const lw_doc *d) { return d->pool ? d->pool->len : 0; }

typedef struct vec {
  void *p;
  uint64_t len, cap;
} vec;

static int reserve(vec *v, size_t more, size_t size) {
  if (more > SIZE_MAX / size - v->len) return 0;
  size_t need = v->len + more;
  if (need <= v->cap) return 1;
  size_t cap = v->cap ? v->cap : 16;
  while (cap < need) cap = cap > SIZE_MAX / 2 ? need : cap * 2;
  void *p = realloc(v->p, cap * size);
  if (!p) return 0;
  v->p = p;
  v->cap = cap;
  return 1;
}

static void *fitted(vec *v, size_t size) {
  if (v->len == 0) {
    free(v->p);
    v->p = NULL;
    return NULL;
  }
  void *p = realloc(v->p, v->len * size);
  if (p) v->p = p;
  void *out = v->p;
  v->p = NULL;
  return out;
}

enum { STORED_FIRST = LW_T_DATA_SPACE, STORED_COUNT = LW_T_DIRECTORY_ENTRY - LW_T_DATA_SPACE + 1, WHERE_FIELDS = 3 };

typedef struct store {
  uint8_t *bytes;
  uint64_t len;
  uint32_t where[STORED_COUNT * WHERE_FIELDS];
} store;

static int store_of(const lw_doc *d, store *st) {
  st->len = 0;
  for (uint16_t k = 0; k < STORED_COUNT; k++) {
    uint64_t n = count_of(d, STORED_FIRST + k), size = lw_describe(STORED_FIRST + k)->row_size;
    st->where[WHERE_FIELDS * k] = (uint32_t)st->len;
    st->where[WHERE_FIELDS * k + 1] = st->where[WHERE_FIELDS * k + 2] = (uint32_t)n;
    st->len += n * size;
  }
  st->bytes = malloc(st->len ? (size_t)st->len : 1);
  for (uint16_t k = 0; st->bytes && k < STORED_COUNT; k++)
    memcpy(st->bytes + st->where[WHERE_FIELDS * k], rows_of(d, STORED_FIRST + k), (size_t)count_of(d, STORED_FIRST + k) * lw_describe(STORED_FIRST + k)->row_size);
  return st->bytes && st->len <= UINT32_MAX;
}

typedef struct builder {
  lw_file file;
  vec t[LW_T_COUNT_], pool, inners;
  store st;
  uint32_t version[2];
} builder;

static void builder_free(builder *b) {
  for (int t = 0; t < LW_T_COUNT_; t++) free(b->t[t].p);
  free(b->pool.p);
  free(b->st.bytes);
  for (size_t i = 0; i < b->inners.len; i++) lw_release(((lw_doc **)b->inners.p)[i]);
  free(b->inners.p);
}

static int put_table(lw_doc *d, uint16_t t, vec *v, size_t size) {
  if (v->len == 0) return 1;
  uint32_t count = (uint32_t)v->len;
  void *rows = fitted(v, size);
  block *b = block_take(rows, count);
  if (!b) return 0;
  d->tables[t] = b;
  return 1;
}

static lw_status finish(builder *b, lw_doc **out) {
  lw_doc *d = doc_new();
  if (!d) return LW_OUT_OF_MEMORY;
  lw_file *file = malloc(sizeof *file);
  if (!file) {
    lw_release(d);
    return LW_OUT_OF_MEMORY;
  }
  *file = b->file;
  d->tables[LW_T_FILE] = block_take(file, FILE_ROWS);
  int ok = d->tables[LW_T_FILE] != NULL;
  memcpy(d->version, b->version, sizeof d->version);
  for (uint16_t k = 0; ok && b->st.bytes && k < STORED_COUNT; k++) {
    size_t size = lw_describe(STORED_FIRST + k)->row_size, n = b->st.where[WHERE_FIELDS * k + 2];
    ok = reserve(&b->t[STORED_FIRST + k], n, size);
    if (ok && n) memcpy(b->t[STORED_FIRST + k].p, b->st.bytes + b->st.where[WHERE_FIELDS * k], n * size);
    b->t[STORED_FIRST + k].len = ok ? n : 0;
  }
  for (uint16_t t = LW_T_SECTION; ok && t < LW_T_OBJECT; t++) ok = put_table(d, t, &b->t[t], lw_describe(t)->row_size);
  if (ok && b->pool.len) {
    size_t len = b->pool.len;
    d->pool = pool_take(fitted(&b->pool, 1), len);
    ok = d->pool != NULL;
  }
  if (ok && b->inners.len) {
    inners *in = malloc(sizeof *in);
    ok = in != NULL;
    if (ok) {
      atomic_init(&in->refs, 1);
      in->count = b->inners.len;
      in->docs = fitted(&b->inners, sizeof(lw_doc *));
      b->inners.len = 0;
      d->inners = in;
    }
  }
  if (!ok) {
    lw_release(d);
    return LW_OUT_OF_MEMORY;
  }
  *out = d;
  return LW_OK;
}

static lw_status build_status(uint32_t state) {
  switch (state) {
    case BUILD_OK: return LW_OK;
    case BUILD_NOT_RSRC: return LW_NOT_RSRC;
    case BUILD_TOO_LARGE: return LW_TOO_LARGE;
    default: return LW_OUT_OF_MEMORY;
  }
}

static int is_heap_tag(uint32_t tag) { return tag == TAG_BDHB || tag == TAG_FPHB; }

static int push(vec *v, const void *row, size_t size) {
  if (!reserve(v, 1, size)) return 0;
  memcpy((uint8_t *)v->p + v->len * size, row, size);
  v->len++;
  return 1;
}

static lw_status add_fault(builder *b, uint32_t section, uint32_t at, uint32_t reason) {
  lw_fault f = {section, at, reason};
  return push(&b->t[LW_T_FAULT], &f, sizeof f) ? LW_OK : LW_OUT_OF_MEMORY;
}

static lw_status add_pool(builder *b, const uint8_t *bytes, size_t len, lw_span *span) {
  if ((uint64_t)b->pool.len + len > UINT32_MAX) return LW_TOO_LARGE;
  if (!reserve(&b->pool, len, 1)) return LW_OUT_OF_MEMORY;
  if (len) memcpy((uint8_t *)b->pool.p + b->pool.len, bytes, len);
  span->at = (uint32_t)b->pool.len;
  span->len = (uint32_t)len;
  b->pool.len += len;
  return LW_OK;
}

typedef struct scratch {
  struct libdeflate_decompressor *inflater;
  vec inflated, scopes;
} scratch;

static int inflate_into(scratch *s, const uint8_t *payload, size_t len, uint8_t *out, size_t declared) {
  if (!s->inflater) s->inflater = libdeflate_alloc_decompressor();
  if (!s->inflater) return -1;
  size_t read = 0, written = 0;
  enum libdeflate_result r = libdeflate_zlib_decompress_ex(s->inflater, payload + LENGTH_WORD, len - LENGTH_WORD, out,
                                                           declared, &read, &written);
  return r == LIBDEFLATE_SUCCESS && written == declared && read == len - LENGTH_WORD;
}

static lw_status parse_image(const uint8_t *image, size_t len, uint16_t wrapper, uint32_t depth, lw_doc **out);

static lw_status frame_heap(builder *b, scratch *s, const uint8_t *body, size_t len, uint32_t row) {
  size_t half = len / 2 + 1;
  if (!reserve(&b->t[LW_T_RECORD], half, sizeof(lw_record)) || !reserve(&b->t[LW_T_ITEM], half, sizeof(lw_item)) ||
      !reserve(&b->pool, len + LENGTH_WORD, 1) || !reserve(&b->t[LW_T_DEVIATION], 1, sizeof(lw_deviation)) ||
      !reserve(&b->t[LW_T_HEAP], 1, sizeof(lw_heap)))
    return LW_OUT_OF_MEMORY;
  s->scopes.len = 0;
  if (!reserve(&s->scopes, half, sizeof(uint32_t))) return LW_OUT_OF_MEMORY;
  uint64_t records = b->t[LW_T_RECORD].len, items = b->t[LW_T_ITEM].len, used = b->pool.len, devs = b->t[LW_T_DEVIATION].len;
  lw_heap heap;
  lw_fault fault;
  uint32_t faulted = 0, state = 0;
  lw_spark_frame(body, len, row, (uint32_t)b->t[LW_T_HEAP].len, b->t[LW_T_RECORD].p, b->t[LW_T_RECORD].cap, &records, b->t[LW_T_ITEM].p, b->t[LW_T_ITEM].cap,
                 &items, b->pool.p, b->pool.cap, &used, b->t[LW_T_DEVIATION].p, b->t[LW_T_DEVIATION].cap, &devs, s->scopes.p,
                 s->scopes.cap, &heap, &fault, &faulted, &state);
  if (state != BUILD_OK) return build_status(state);
  b->t[LW_T_RECORD].len = (size_t)records;
  b->t[LW_T_ITEM].len = (size_t)items;
  b->pool.len = (size_t)used;
  b->t[LW_T_DEVIATION].len = (size_t)devs;
  if (faulted && !push(&b->t[LW_T_FAULT], &fault, sizeof fault)) return LW_OUT_OF_MEMORY;
  ((lw_section *)b->t[LW_T_SECTION].p)[row].body_table = LW_T_HEAP;
  ((lw_section *)b->t[LW_T_SECTION].p)[row].body = (uint32_t)b->t[LW_T_HEAP].len;
  push(&b->t[LW_T_HEAP], &heap, sizeof heap);
  return LW_OK;
}

static lw_status read_body(builder *b, scratch *s, const uint8_t *payload, size_t len, uint32_t row, uint32_t depth,
                           uint64_t *inflated_total) {
  lw_section *sec = &((lw_section *)b->t[LW_T_SECTION].p)[row];
  const int heap = is_heap_tag(sec->tag);
  const uint8_t *body = payload;
  size_t body_len = len;
  int in_pool = 0;
  lw_span pooled = {0, 0};
  uint32_t is_envelope = 0;
  uint64_t declared = 0;
  lw_spark_declared(payload, len, &is_envelope, &declared);
  if (is_envelope) {
    if (*inflated_total + declared > MAX_INFLATED) return LW_TOO_LARGE;
    if (heap) {
      s->inflated.len = 0;
      if (!reserve(&s->inflated, declared ? declared : 1, 1)) return LW_OUT_OF_MEMORY;
      int r = inflate_into(s, payload, len, s->inflated.p, declared);
      if (r < 0) return LW_OUT_OF_MEMORY;
      if (r) {
        *inflated_total += declared;
        sec->compressed = 1;
        body = s->inflated.p;
        body_len = declared;
      }
    } else {
      if (b->pool.len + declared > UINT32_MAX) return LW_TOO_LARGE;
      if (!reserve(&b->pool, declared ? declared : 1, 1)) return LW_OUT_OF_MEMORY;
      sec = &((lw_section *)b->t[LW_T_SECTION].p)[row];
      int r = inflate_into(s, payload, len, (uint8_t *)b->pool.p + b->pool.len, declared);
      if (r < 0) return LW_OUT_OF_MEMORY;
      if (r) {
        *inflated_total += declared;
        sec->compressed = 1;
        pooled.at = (uint32_t)b->pool.len;
        pooled.len = (uint32_t)declared;
        in_pool = 1;
        b->pool.len += declared;
        body = (const uint8_t *)b->pool.p + pooled.at;
        body_len = declared;
      }
    }
  }
  lw_status st;
  if (heap) {
    if (body_len >= LENGTH_WORD) return frame_heap(b, s, body, body_len, row);
    if ((st = add_fault(b, row, 0, lw_spark_reason_heap_too_short)) != LW_OK) return st;
  } else {
    uint32_t has = 0;
    lw_spark_magic(body, body_len, &has);
    if (has) {
      lw_doc *inner = NULL;
      st = depth < MAX_DEPTH ? parse_image(body, body_len, LW_WRAPPER_NONE, depth + 1, &inner) : LW_NOT_RSRC;
      if (st == LW_OUT_OF_MEMORY) return st;
      if (st == LW_OK) {
        if (!push(&b->inners, &inner, sizeof inner)) {
          lw_release(inner);
          return LW_OUT_OF_MEMORY;
        }
        sec = &((lw_section *)b->t[LW_T_SECTION].p)[row];
        sec->body_table = LW_T_FILE;
        sec->body = (uint32_t)(b->inners.len - 1);
        if (in_pool) b->pool.len = pooled.at;
        return LW_OK;
      }
      if ((st = add_fault(b, row, 0, lw_spark_reason_nested_file_refused)) != LW_OK) return st;
    }
  }
  if (!in_pool && (st = add_pool(b, body, body_len, &pooled)) != LW_OK) return st;
  lw_opaque o = {pooled};
  sec = &((lw_section *)b->t[LW_T_SECTION].p)[row];
  sec->body_table = LW_T_OPAQUE;
  sec->body = (uint32_t)b->t[LW_T_OPAQUE].len;
  return push(&b->t[LW_T_OPAQUE], &o, sizeof o) ? LW_OK : LW_OUT_OF_MEMORY;
}

#define ROWS(x) b->t[x].p, b->t[x].cap, &b->t[x].len

static lw_status convert(builder *b) {
  uint32_t need[LW_T_OBJECT] = {0};
  uint64_t widest = 0, opaques = b->t[LW_T_OPAQUE].len + 1;
  lw_spark_room(b->t[LW_T_SECTION].p, b->t[LW_T_SECTION].len, b->t[LW_T_OPAQUE].p, b->t[LW_T_OPAQUE].len, need, &widest);
  for (uint16_t t = LW_T_DEVIATION; t < LW_T_OBJECT; t++)
    if ((t < STORED_FIRST || t >= STORED_FIRST + STORED_COUNT) && !reserve(&b->t[t], need[t] + 1, lw_describe(t)->row_size)) return LW_OUT_OF_MEMORY;
  for (uint16_t k = 0; k < STORED_COUNT; b->st.len += (uint64_t)need[STORED_FIRST + k] * lw_describe(STORED_FIRST + k)->row_size, k++) {
    b->st.where[WHERE_FIELDS * k] = (uint32_t)b->st.len;
    b->st.where[WHERE_FIELDS * k + 1] = need[STORED_FIRST + k];
  }
  if (b->st.len > UINT32_MAX) return LW_TOO_LARGE;
  b->st.bytes = malloc(b->st.len ? (size_t)b->st.len : 1);
  uint32_t *inner = malloc((2 * b->inners.len + 1) * sizeof *inner);
  for (size_t i = 0; inner && i < b->inners.len; i++) memcpy(inner + 2 * i, ((lw_doc **)b->inners.p)[i]->version, 2 * sizeof *inner);
  uint8_t *scratch = malloc((size_t)widest * 2 + 2 + opaques);
  uint32_t *w = malloc(((size_t)b->t[LW_T_TYPE].cap * 4 + opaques) * sizeof(uint32_t));
  lw_status st = LW_OUT_OF_MEMORY;
  if (scratch && w && inner && b->st.bytes) {
    uint32_t state = 0, *pend_row = w, *pend_at = w + b->t[LW_T_TYPE].cap, *pend_end = pend_at + b->t[LW_T_TYPE].cap,
             *type_dev = pend_end + b->t[LW_T_TYPE].cap, *renumber = type_dev + b->t[LW_T_TYPE].cap;
    lw_spark_convert(b->t[LW_T_SECTION].p, b->t[LW_T_SECTION].len, b->t[LW_T_OPAQUE].p, &b->t[LW_T_OPAQUE].len, b->pool.p,
                     b->pool.len, scratch, scratch + widest + 1, widest + 1, ROWS(LW_T_TYPE), ROWS(LW_T_WORD), ROWS(LW_T_TEXT),
                     ROWS(LW_T_DEVIATION), pend_row, pend_at, pend_end, type_dev, ROWS(LW_T_TYPE_POOL), ROWS(LW_T_TYPE_MAP),
                     ROWS(LW_T_TYPE_MAP_ENTRY), ROWS(LW_T_HEAP_TYPES), ROWS(LW_T_FAULT), scratch + 2 * widest + 2, renumber,
                     b->st.bytes, b->st.len, b->st.where, b->file.kind, inner, 2 * b->inners.len, b->version, &state);
    st = build_status(state);
  }
  free(inner);
  free(scratch);
  free(w);
  return st;
}

static lw_status frame_c_heaps(builder *b, scratch *s) {
  const uint16_t k = LW_T_C_HEAP - STORED_FIRST;
  uint64_t n = b->st.where[WHERE_FIELDS * k + 2], rows = 0, bytes = 0, widest = 0;
  if (n == 0) return LW_OK;
  lw_c_heap *heaps = (lw_c_heap *)(b->st.bytes + b->st.where[WHERE_FIELDS * k]);
  lw_spark_c_heap_bound(heaps, n, &rows, &bytes, &widest);
  s->scopes.len = 0;
  if (!reserve(&b->t[LW_T_RECORD], rows, sizeof(lw_record)) || !reserve(&b->t[LW_T_ITEM], rows, sizeof(lw_item)) ||
      !reserve(&b->pool, bytes, 1) || !reserve(&b->t[LW_T_FAULT], n, sizeof(lw_fault)) ||
      !reserve(&s->scopes, rows, sizeof(uint32_t)))
    return LW_OUT_OF_MEMORY;
  uint8_t *content = malloc(widest + 1);
  if (!content) return LW_OUT_OF_MEMORY;
  uint32_t state = 0;
  lw_spark_frame_c_heaps(heaps, n, b->pool.p, b->pool.cap, &b->pool.len, ROWS(LW_T_RECORD), ROWS(LW_T_ITEM),
                         s->scopes.p, s->scopes.cap, content, widest + 1, ROWS(LW_T_FAULT), &state);
  free(content);
  return build_status(state);
}

static lw_status parse_image(const uint8_t *image, size_t len, uint16_t wrapper, uint32_t depth, lw_doc **out) {
  uint64_t n = 0;
  uint32_t state = 0;
  if (len > UINT32_MAX) {
    uint32_t has = 0;
    lw_spark_magic(image, HEADER_LEN, &has);
    return has ? LW_TOO_LARGE : LW_NOT_RSRC;
  }
  lw_spark_measure(image, len, &n, &state);
  if (state != BUILD_OK) return build_status(state);
  builder b;
  memset(&b, 0, sizeof b);
  scratch s;
  memset(&s, 0, sizeof s);
  size_t words = (size_t)n ? (size_t)n : 1;
  uint32_t *stored_at = malloc((words * CONTAINER_WORD_ARRAYS + 1) * sizeof(uint32_t));
  uint64_t *key = malloc(words * sizeof(uint64_t));
  lw_status st = LW_OUT_OF_MEMORY;
  if (!stored_at || !key || !reserve(&b.t[LW_T_SECTION], words, sizeof(lw_section)) ||
      !reserve(&b.t[LW_T_DEVIATION], DEVIATIONS_PER_SECTION * words + FILE_DEVIATIONS, sizeof(lw_deviation)) ||
      !reserve(&b.pool, len + HEADER_LEN, 1))
    goto done;
  uint32_t *stored_len = stored_at + words, *sec_rel = stored_len + words, *name_at = sec_rel + words,
           *order = name_at + words, *gap_dev = order + words, *word8_dev = gap_dev + words,
           *word16_dev = word8_dev + words, *by_name = word16_dev + words, *firsts = by_name + words;
  uint64_t devs = 0, used = 0;
  uint32_t file_devs[FILE_RULES];
  int64_t frame[FRAME_FIELDS];
  lw_spark_container(image, len, wrapper, &b.file, b.t[LW_T_SECTION].p, n, stored_at, stored_len, sec_rel, name_at, order, key,
                     b.t[LW_T_DEVIATION].p, b.t[LW_T_DEVIATION].cap, &devs, b.pool.p, b.pool.cap, &used, gap_dev, word8_dev,
                     word16_dev, by_name, firsts, file_devs, frame, &state);
  if (state != BUILD_OK) {
    st = build_status(state);
    goto done;
  }
  b.t[LW_T_SECTION].len = (size_t)n;
  b.t[LW_T_DEVIATION].len = (size_t)devs;
  b.pool.len = (size_t)used;
  uint64_t inflated_total = 0;
  st = LW_OK;
  for (uint32_t r = 0; r < n && st == LW_OK; r++)
    st = read_body(&b, &s, image + stored_at[r], stored_len[r], r, depth, &inflated_total);
  if (st == LW_OK) st = convert(&b);
  if (st == LW_OK) st = frame_c_heaps(&b, &s);
  if (st == LW_OK) st = finish(&b, out);
done:
  free(stored_at);
  free(key);
  free(s.inflated.p);
  free(s.scopes.p);
  libdeflate_free_decompressor(s.inflater);
  builder_free(&b);
  return st;
}

LW_EXPORT lw_status lw_parse(const uint8_t *bytes, size_t len, lw_doc **doc) {
  static const uint8_t empty = 0;
  if (!doc) return LW_NOT_RSRC;
  if (len == 0) bytes = &empty;
  if (!bytes) return LW_NOT_RSRC;
  uint32_t found = PNG_NONE;
  uint64_t start = 0, image_len = 0;
  lw_spark_png(bytes, len > UINT32_MAX ? UINT32_MAX : len, &found, &start, &image_len);
  if (found == PNG_REFUSED) return LW_NOT_RSRC;
  if (found == PNG_NO_FILE) return LW_NO_FILE_INSIDE;
  if (found == PNG_FOUND) return parse_image(bytes + start, (size_t)image_len, LW_WRAPPER_PNG, 0, doc);
  return parse_image(bytes, len, LW_WRAPPER_NONE, 0, doc);
}


static once_flag catalogue_once = ONCE_FLAG_INIT;
static void *catalogue_rows[CATALOGUE_TABLES];
static uint32_t catalogue_counts[CATALOGUE_TABLES + 1];
static uint8_t *catalogue_bytes;

typedef struct schema_value {
  const char *type;
  const char *name;
  const char *doc;
  uint32_t value;
  uint32_t is_flag;
} schema_value;

extern const schema_value lw_schema_enum_values[];
extern const uint32_t lw_schema_enum_value_count;

static lw_span catalogue_text(uint8_t *pool, uint32_t *at, const char *text, size_t skip, int lower) {
  const size_t len = strlen(text) - skip;
  for (size_t k = 0; pool && k < len; k++)
    pool[*at + k] = (uint8_t)(lower ? tolower((unsigned char)text[skip + k]) : (unsigned char)text[skip + k]);
  const lw_span s = {*at, (uint32_t)len};
  *at += (uint32_t)len;
  return s;
}

static uint32_t header_enums(lw_enum_value *rows, uint8_t *pool) {
  static const char prefix[] = "LW_";
  uint32_t at = 0;
  const char *last = NULL;
  lw_span type = {0, 0};
  for (uint32_t i = 0; i < lw_schema_enum_value_count; i++) {
    const schema_value *v = &lw_schema_enum_values[i];
    if (!last || strcmp(v->type, last)) type = catalogue_text(pool, &at, v->type, 0, 0);
    last = v->type;
    const lw_span name = catalogue_text(pool, &at, v->name, sizeof prefix - 1, 1);
    const lw_span doc = catalogue_text(pool, &at, v->doc, 0, 0);
    if (rows) rows[i] = (lw_enum_value){type, name, doc, v->value, v->is_flag};
  }
  return at;
}

static void catalogue_build(void) {
  static uint64_t none[1];
  enum { ENUM_SLOT = LW_T_ENUM - CATALOGUE_FIRST };
  uint32_t caps[CATALOGUE_TABLES + 1] = {0}, counts[CATALOGUE_TABLES + 1] = {0};
  counts[ENUM_SLOT] = lw_schema_enum_value_count;
  counts[CATALOGUE_POOL] = header_enums(NULL, NULL);
  lw_spark_catalogue(none, none, none, none, none, none, none, none, none, none, none, (uint8_t *)none, caps, counts);
  void *rows[CATALOGUE_TABLES];
  int ok = 1;
  for (int k = 0; k < CATALOGUE_TABLES; k++) {
    rows[k] = malloc((size_t)counts[k] * lw_describe(CATALOGUE_FIRST + k)->row_size);
    ok &= rows[k] != NULL;
  }
  uint8_t *pool = malloc(counts[CATALOGUE_POOL]);
  if (ok && pool) {
    memcpy(caps, counts, sizeof caps);
    memset(counts, 0, sizeof counts);
    counts[ENUM_SLOT] = lw_schema_enum_value_count;
    counts[CATALOGUE_POOL] = header_enums(rows[ENUM_SLOT], pool);
    lw_spark_catalogue(rows[0], rows[1], rows[2], rows[3], rows[4], rows[5], rows[6], rows[7], rows[8], rows[9], rows[10],
                       pool, caps, counts);
    if (!memcmp(caps, counts, sizeof caps)) {
      memcpy(catalogue_rows, rows, sizeof rows);
      memcpy(catalogue_counts, counts, sizeof counts);
      catalogue_bytes = pool;
      return;
    }
  }
  for (int k = 0; k < CATALOGUE_TABLES; k++) free(rows[k]);
  free(pool);
}

static const void *catalogue_of(uint16_t table, uint32_t *count) {
  call_once(&catalogue_once, catalogue_build);
  *count = catalogue_bytes ? catalogue_counts[table - CATALOGUE_FIRST] : 0;
  return catalogue_bytes ? catalogue_rows[table - CATALOGUE_FIRST] : NULL;
}

static const uint8_t *catalogue_pool(size_t *len) {
  call_once(&catalogue_once, catalogue_build);
  *len = catalogue_bytes ? catalogue_counts[CATALOGUE_TABLES] : 0;
  return catalogue_bytes;
}

enum { SCRATCH_WORK, SCRATCH_SCOPE, SCRATCH_TEXT_WORK, SCRATCH_FOUND, SCRATCH_RUN, SCRATCH_TEXT_SCOPE, SCRATCH_KINDS };

static once_flag scratch_once = ONCE_FLAG_INIT;
static uint32_t scratch_size[SCRATCH_KINDS];

static void scratch_measure(void) { lw_spark_scratch_sizes(scratch_size); }

static group *compute_objects(const lw_doc *doc) {
  call_once(&scratch_once, scratch_measure);
  const uint64_t cap = count_of(doc, LW_T_RECORD);
  const size_t n = cap ? (size_t)cap : 1;
  lw_object *objects = malloc(n * sizeof *objects);
  lw_reference *refs = malloc(n * sizeof *refs);
  void *work = malloc(n * scratch_size[SCRATCH_WORK]);
  void *scopes = malloc(n * scratch_size[SCRATCH_SCOPE]);
  uint64_t *keys = malloc(n * sizeof *keys);
  uint32_t *order = malloc(n * sizeof *order);
  uint32_t *spare = malloc(n * sizeof *spare);
  group *g = calloc(1, sizeof *g);
  uint64_t objects_made = 0, refs_made = 0;
  uint32_t state = 1, class_count = 0;
  const lw_class *classes = catalogue_of(LW_T_CLASS, &class_count);
  if (objects && refs && work && scopes && keys && order && spare && g)
    lw_spark_objects(rows_of(doc, LW_T_SECTION), count_of(doc, LW_T_SECTION), rows_of(doc, LW_T_HEAP),
                     count_of(doc, LW_T_HEAP), rows_of(doc, LW_T_RECORD), cap, pool_bytes(doc), pool_len(doc),
                     rows_of(doc, LW_T_WORD), count_of(doc, LW_T_WORD), rows_of(doc, LW_T_TYPE),
                     count_of(doc, LW_T_TYPE), rows_of(doc, LW_T_TYPE_POOL), count_of(doc, LW_T_TYPE_POOL),
                     rows_of(doc, LW_T_HEAP_TYPES), count_of(doc, LW_T_HEAP_TYPES), classes, class_count, objects, refs,
                     work, scopes, keys, order, spare, cap, &objects_made, &refs_made, &state);
  free(work);
  free(scopes);
  free(keys);
  free(order);
  free(spare);
  if (state != 0 || !g) {
    free(objects);
    free(refs);
    free(g);
    return NULL;
  }
  g->blocks[0] = fitted_block(objects, objects_made, sizeof *objects);
  g->blocks[1] = fitted_block(refs, refs_made, sizeof *refs);
  if (!g->blocks[0] || !g->blocks[1]) {
    group_release(g);
    return NULL;
  }
  return g;
}

static const group *group_of(const lw_doc *doc, int which);

static group *compute_texts(const lw_doc *doc) {
  call_once(&scratch_once, scratch_measure);
  const group *objects_group = group_of(doc, GROUP_OBJECTS);
  if (!objects_group) return NULL;
  const block *objects = objects_group->blocks[0];
  const uint64_t n = objects->count, records = count_of(doc, LW_T_RECORD);
  uint64_t found_cap = 0;
  lw_spark_text_bound(rows_of(doc, LW_T_RECORD), records, &found_cap);
  const size_t on = n ? (size_t)n : 1, fn = found_cap ? (size_t)found_cap : 1, rn = records ? (size_t)records : 1;
  void *work = malloc(on * scratch_size[SCRATCH_TEXT_WORK]);
  void *found = malloc(fn * scratch_size[SCRATCH_FOUND]);
  uint64_t *keys = malloc(fn * sizeof *keys);
  uint32_t *order = malloc(fn * sizeof *order);
  void *runs = malloc(rn * scratch_size[SCRATCH_RUN]);
  void *scopes = malloc(rn * scratch_size[SCRATCH_TEXT_SCOPE]);
  lw_object_text *texts = malloc(fn * sizeof *texts);
  lw_label *labels = malloc(on * sizeof *labels);
  lw_text_run *text_runs = malloc(rn * sizeof *text_runs);
  group *g = calloc(1, sizeof *g);
  uint64_t text_count = 0, label_count = 0, run_count = 0;
  uint32_t state = 1;
  if (work && found && keys && order && runs && scopes && texts && labels && text_runs && g)
    lw_spark_texts(rows_of(doc, LW_T_SECTION), count_of(doc, LW_T_SECTION), rows_of(doc, LW_T_HEAP),
                   count_of(doc, LW_T_HEAP), rows_of(doc, LW_T_RECORD), records, pool_bytes(doc), pool_len(doc),
                   objects->rows ? objects->rows : rows_of(doc, LW_T_COUNT_), n, rows_of(doc, LW_T_FONT_TABLE),
                   count_of(doc, LW_T_FONT_TABLE), rows_of(doc, LW_T_FONT), count_of(doc, LW_T_FONT), work, found,
                   keys, order, found_cap, runs, scopes, records, texts, labels, text_runs, &text_count, &label_count,
                   &run_count, &state);
  free(work);
  free(found);
  free(keys);
  free(order);
  free(runs);
  free(scopes);
  if (state != 0 || !g) {
    free(texts);
    free(labels);
    free(text_runs);
    free(g);
    return NULL;
  }
  g->blocks[0] = fitted_block(texts, text_count, sizeof *texts);
  g->blocks[1] = fitted_block(labels, label_count, sizeof *labels);
  g->blocks[2] = fitted_block(text_runs, run_count, sizeof *text_runs);
  if (!g->blocks[0] || !g->blocks[1] || !g->blocks[2]) {
    group_release(g);
    return NULL;
  }
  return g;
}

static group *group_of_rows(void *const rows[GROUP_TABLES], const uint64_t counts[GROUP_TABLES], const size_t sizes[GROUP_TABLES],
                           int tables) {
  group *g = calloc(1, sizeof *g);
  int ok = g != NULL;
  for (int k = 0; k < tables; k++) {
    block *b = ok ? fitted_block(rows[k], counts[k], sizes[k]) : NULL;
    if (!ok) free(rows[k]);
    if (ok && !b) ok = 0;
    if (b) g->blocks[k] = b;
  }
  if (!ok) {
    group_release(g);
    return NULL;
  }
  return g;
}

static group *compute_views(const lw_doc *doc) {
  const uint64_t n = count_of(doc, LW_T_TYPE);
  uint64_t cap = 0, made = 0;
  uint32_t state = 1;
  lw_spark_view_bound(rows_of(doc, LW_T_TYPE), n, rows_of(doc, LW_T_WORD), count_of(doc, LW_T_WORD), &cap);
  lw_type_view *views = malloc(n ? (size_t)n * sizeof *views : 1);
  lw_type_member *members = malloc(cap ? (size_t)cap * sizeof *members : 1);
  if (views && members)
    lw_spark_type_views(rows_of(doc, LW_T_TYPE), n, rows_of(doc, LW_T_WORD), count_of(doc, LW_T_WORD),
                        rows_of(doc, LW_T_TYPE_POOL), count_of(doc, LW_T_TYPE_POOL), views, members, cap, &made, &state);
  if (state != 0) {
    free(views);
    free(members);
    return NULL;
  }
  void *rows[GROUP_TABLES] = {views, members};
  const uint64_t counts[GROUP_TABLES] = {n, made};
  const size_t sizes[GROUP_TABLES] = {sizeof *views, sizeof *members};
  return group_of_rows(rows, counts, sizes, 2);
}

static group *compute_links(const lw_doc *doc) {
  const uint64_t n = count_of(doc, LW_T_LINK);
  uint64_t path_cap = 0, text_cap = 0, paths_made = 0, texts_made = 0;
  uint32_t state = 1;
  lw_spark_link_bound(rows_of(doc, LW_T_LINK), n, rows_of(doc, LW_T_LINK_PART), count_of(doc, LW_T_LINK_PART), &path_cap,
                      &text_cap);
  lw_link_name *names = malloc(n ? (size_t)n * sizeof *names : 1);
  lw_link_path *paths = malloc(path_cap ? (size_t)path_cap * sizeof *paths : 1);
  lw_text *texts = malloc(text_cap ? (size_t)text_cap * sizeof *texts : 1);
  if (names && paths && texts)
    lw_spark_links(rows_of(doc, LW_T_LINK), n, rows_of(doc, LW_T_LINK_PART), count_of(doc, LW_T_LINK_PART),
                   pool_bytes(doc), pool_len(doc), names, paths, path_cap, texts, text_cap, &paths_made, &texts_made,
                   &state);
  if (state != 0) {
    free(names);
    free(paths);
    free(texts);
    return NULL;
  }
  void *rows[GROUP_TABLES] = {names, paths, texts};
  const uint64_t counts[GROUP_TABLES] = {n, paths_made, texts_made};
  const size_t sizes[GROUP_TABLES] = {sizeof *names, sizeof *paths, sizeof *texts};
  return group_of_rows(rows, counts, sizes, 3);
}

#define BLOCK_ROWS(b) ((b)->rows ? (b)->rows : rows_of(doc, LW_T_COUNT_))

static group *compute_summary(const lw_doc *doc) {
  const group *objects_group = group_of(doc, GROUP_OBJECTS), *links_group = group_of(doc, GROUP_LINKS);
  if (!objects_group || !links_group) return NULL;
  const block *objects = objects_group->blocks[0], *link_texts = links_group->blocks[2];
  uint64_t bound = 0, made = 0;
  uint32_t state = 1;
  lw_spark_library_bound(rows_of(doc, LW_T_SECTION), count_of(doc, LW_T_SECTION), rows_of(doc, LW_T_TEXT_BLOCK),
                         count_of(doc, LW_T_TEXT_BLOCK), &bound);
  const uint64_t cap = link_texts->count + bound;
  lw_summary *summary = malloc(sizeof *summary);
  lw_text *texts = malloc(cap ? (size_t)cap * sizeof *texts : 1);
  if (summary && texts)
    lw_spark_summary(rows_of(doc, LW_T_SECTION), count_of(doc, LW_T_SECTION), rows_of(doc, LW_T_HEAP),
                     count_of(doc, LW_T_HEAP), rows_of(doc, LW_T_RECORD), count_of(doc, LW_T_RECORD), pool_bytes(doc),
                     pool_len(doc), rows_of(doc, LW_T_TEXT), count_of(doc, LW_T_TEXT), rows_of(doc, LW_T_TYPE),
                     count_of(doc, LW_T_TYPE), rows_of(doc, LW_T_VERSION), count_of(doc, LW_T_VERSION),
                     rows_of(doc, LW_T_FONT_TABLE), count_of(doc, LW_T_FONT_TABLE), rows_of(doc, LW_T_FONT),
                     count_of(doc, LW_T_FONT), rows_of(doc, LW_T_TEXT_BLOCK), count_of(doc, LW_T_TEXT_BLOCK),
                     rows_of(doc, LW_T_LINK_LIST), count_of(doc, LW_T_LINK_LIST), BLOCK_ROWS(objects), objects->count,
                     BLOCK_ROWS(link_texts), link_texts->count, summary, texts, cap, &made, &state);
  if (state != 0) {
    free(summary);
    free(texts);
    return NULL;
  }
  void *rows[GROUP_TABLES] = {summary, texts};
  const uint64_t counts[GROUP_TABLES] = {1, made};
  const size_t sizes[GROUP_TABLES] = {sizeof *summary, sizeof *texts};
  return group_of_rows(rows, counts, sizes, 2);
}

enum { GRAPH_FACTS, GRAPH_SCOPE, GRAPH_SELECTOR, GRAPH_STRING, GRAPH_NODE_PATH, GRAPH_SCRATCH_KINDS };

static once_flag graph_scratch_once = ONCE_FLAG_INIT;
static uint32_t graph_scratch_size[GRAPH_SCRATCH_KINDS];

static void graph_scratch_measure(void) { lw_spark_graph_scratch_sizes(graph_scratch_size); }

typedef struct graph_in {
  uint64_t counts[LW_T_COUNT_ + 1];
  const void *rows[LW_T_COUNT_];
} graph_in;

static int graph_in_of(const lw_doc *doc, graph_in *in) {
  call_once(&graph_scratch_once, graph_scratch_measure);
  const group *objects_group = group_of(doc, GROUP_OBJECTS);
  if (!objects_group) return 0;
  for (int t = 0; t < LW_T_COUNT_; t++) {
    in->counts[t] = count_of(doc, (uint16_t)t);
    in->rows[t] = rows_of(doc, (uint16_t)t);
  }
  for (int k = 0; k < 2; k++) {
    const block *b = objects_group->blocks[k];
    in->counts[LW_T_OBJECT + k] = b->count;
    in->rows[LW_T_OBJECT + k] = BLOCK_ROWS(b);
  }
  in->counts[LW_T_COUNT_] = pool_len(doc);
  return 1;
}

typedef struct temps {
  void *p[48];
  int n, failed;
} temps;

static void *temp(temps *t, uint64_t count, size_t size) {
  void *p = malloc(count ? (size_t)count * size : size);
  if (!p || t->n == (int)(sizeof t->p / sizeof t->p[0])) {
    free(p);
    t->failed = 1;
    return NULL;
  }
  t->p[t->n++] = p;
  return p;
}

static void temps_free(temps *t) {
  for (int k = 0; k < t->n; k++) free(t->p[k]);
}

static void *temp_keep(temps *t, void *p) {
  for (int k = 0; k < t->n; k++)
    if (t->p[k] == p) t->p[k] = NULL;
  return p;
}

static void ctx_free(graph_ctx *c) {
  if (!c) return;
  free(c->facts);
  free(c->ref_rows);
  free(c->order);
  free(c->keys);
  free(c);
}

static graph_ctx *ctx_build(const lw_doc *doc, const graph_in *in) {
  const uint64_t n = in->counts[LW_T_OBJECT];
  temps t = {0};
  graph_ctx *c = calloc(1, sizeof *c);
  void *facts = temp(&t, n, graph_scratch_size[GRAPH_FACTS]);
  uint32_t *ref_rows = temp(&t, in->counts[LW_T_REFERENCE], sizeof *ref_rows), *order = temp(&t, n, sizeof *order);
  uint64_t *keys = temp(&t, n, sizeof *keys);
  void *scopes = temp(&t, in->counts[LW_T_RECORD], graph_scratch_size[GRAPH_SCOPE]);
  uint32_t *spare = temp(&t, n, sizeof *spare);
  uint32_t state = 1;
  if (c && !t.failed)
    lw_spark_graph_context(in->counts, in->rows[LW_T_SECTION], in->rows[LW_T_HEAP], in->rows[LW_T_RECORD],
                           pool_bytes(doc), in->rows[LW_T_OBJECT], in->rows[LW_T_REFERENCE], facts, ref_rows, scopes,
                           keys, order, spare, &state);
  if (state != 0) {
    temps_free(&t);
    free(c);
    return NULL;
  }
  *c = (graph_ctx){temp_keep(&t, facts), temp_keep(&t, ref_rows), temp_keep(&t, order), temp_keep(&t, keys)};
  temps_free(&t);
  return c;
}

enum { FULL_STATE = 2, GRAPH_CAP_FLOOR = 4096 };

static int graph_texts_in(const lw_doc *doc, graph_in *in) {
  const group *summary_group = group_of(doc, GROUP_SUMMARY);
  if (!summary_group) return 0;
  in->counts[LW_T_DERIVED_TEXT] = summary_group->blocks[1]->count;
  in->rows[LW_T_DERIVED_TEXT] = BLOCK_ROWS(summary_group->blocks[1]);
  return 1;
}

static int group_done(lw_doc *d, int which, int self) {
  return which == self || atomic_load_explicit(&d->groups[which], memory_order_acquire) != NULL;
}

typedef group *graph_body(const lw_doc *doc, graph_in *in, const graph_ctx *c);

static group *with_context(const lw_doc *doc, int which, int texts, graph_body *body) {
  lw_doc *d = (lw_doc *)doc;
  graph_in in;
  if (!graph_in_of(doc, &in) || (texts && !graph_texts_in(doc, &in))) return NULL;
  mtx_lock(&d->ctx_lock);
  if (!d->ctx) d->ctx = ctx_build(doc, &in);
  const graph_ctx *c = d->ctx;
  d->ctx_users += c != NULL;
  mtx_unlock(&d->ctx_lock);
  if (!c) return NULL;
  group *g = body(doc, &in, c);
  mtx_lock(&d->ctx_lock);
  if (--d->ctx_users == 0 && group_done(d, GROUP_STRUCTURES, which) && group_done(d, GROUP_CONSTANTS, which) &&
      (group_done(d, GROUP_NODES, which) || group_done(d, GROUP_UTF8, which))) {
    ctx_free(d->ctx);
    d->ctx = NULL;
  }
  mtx_unlock(&d->ctx_lock);
  return g;
}

static group *structures_of(const lw_doc *doc, graph_in *in, const graph_ctx *c) {
  const uint64_t n = in->counts[LW_T_OBJECT], records = in->counts[LW_T_RECORD];
  temps t = {0};
  uint32_t *frame_list = temp(&t, n, sizeof *frame_list);
  void *sel = temp(&t, records, graph_scratch_size[GRAPH_SELECTOR]);
  void *strings = temp(&t, records, graph_scratch_size[GRAPH_STRING]);
  uint32_t *frame_of = temp(&t, n, sizeof *frame_of);
  lw_structure *structures = temp(&t, n, sizeof *structures);
  lw_frame *frames = temp(&t, n, sizeof *frames);
  lw_case_range *ranges = temp(&t, records, sizeof *ranges);
  uint64_t made[LW_T_COUNT_ + 1] = {0};
  uint32_t state = 1;
  if (!t.failed)
    lw_spark_structures(in->counts, in->rows[LW_T_RECORD], pool_bytes(doc), in->rows[LW_T_OBJECT], c->facts,
                        frame_list, sel, strings, frame_of, structures, frames, ranges, made, &state);
  if (state != 0) {
    temps_free(&t);
    return NULL;
  }
  void *rows[GROUP_TABLES] = {temp_keep(&t, structures), temp_keep(&t, frames), temp_keep(&t, ranges)};
  temps_free(&t);
  const uint64_t counts[GROUP_TABLES] = {made[LW_T_STRUCTURE], made[LW_T_FRAME], made[LW_T_CASE_RANGE]};
  const size_t sizes[GROUP_TABLES] = {sizeof *structures, sizeof *frames, sizeof *ranges};
  return group_of_rows(rows, counts, sizes, 3);
}

static group *compute_structures(const lw_doc *doc) { return with_context(doc, GROUP_STRUCTURES, 0, structures_of); }

static group *constants_of(const lw_doc *doc, graph_in *in, const graph_ctx *c) {
  const uint64_t n = in->counts[LW_T_OBJECT];
  uint64_t caps[LW_T_COUNT_ + 1];
  lw_spark_constant_first_caps(in->counts[LW_T_DERIVED_TEXT], caps);
  for (;;) {
    temps t = {0};
    uint32_t *typed = temp(&t, n, sizeof *typed);
    lw_control *controls = temp(&t, n, sizeof *controls);
    lw_text *items = temp(&t, caps[LW_T_CONTROL], sizeof *items);
    lw_constant *elements = temp(&t, caps[LW_T_CONSTANT], sizeof *elements);
    lw_word *dims = temp(&t, caps[LW_T_DERIVED_WORD], sizeof *dims);
    lw_text *parts = temp(&t, caps[LW_T_DERIVED_TEXT], sizeof *parts);
    lw_constant *rows = temp(&t, caps[LW_T_CONSTANT] + n, sizeof *rows);
    lw_word *dims_out = temp(&t, caps[LW_T_DERIVED_WORD], sizeof *dims_out);
    lw_text *parts_out = temp(&t, caps[LW_T_DERIVED_TEXT], sizeof *parts_out);
    lw_text *texts_out = temp(&t, caps[LW_T_COUNT_], sizeof *texts_out);
    void *paths_of = temp(&t, n, graph_scratch_size[GRAPH_NODE_PATH]);
    uint64_t made[LW_T_COUNT_ + 1] = {0};
    uint32_t state = 1;
    if (!t.failed)
      lw_spark_constants(in->counts, caps, in->rows[LW_T_RECORD], pool_bytes(doc), in->rows[LW_T_OBJECT],
                         in->rows[LW_T_REFERENCE], in->rows[LW_T_TYPE], in->rows[LW_T_WORD], in->rows[LW_T_TYPE_POOL],
                         c->facts, c->ref_rows, c->keys, c->order, controls, items, typed, elements, dims, parts, rows,
                         dims_out, parts_out, in->rows[LW_T_DERIVED_TEXT], texts_out, paths_of, made, &state);
    if (state == FULL_STATE) {
      temps_free(&t);
      uint32_t grown = 0;
      lw_spark_constant_grow_caps(in->counts[LW_T_DERIVED_TEXT], caps, &grown);
      if (!grown) return NULL;
      continue;
    }
    if (state != 0) {
      temps_free(&t);
      return NULL;
    }
    void *out[GROUP_TABLES] = {temp_keep(&t, rows), temp_keep(&t, dims_out), temp_keep(&t, texts_out),
                               temp_keep(&t, paths_of)};
    temps_free(&t);
    const uint64_t counts[GROUP_TABLES] = {made[LW_T_CONSTANT], made[LW_T_DERIVED_WORD], made[LW_T_DERIVED_TEXT], n};
    const size_t sizes[GROUP_TABLES] = {sizeof *rows, sizeof *dims_out, sizeof *texts_out,
                                        graph_scratch_size[GRAPH_NODE_PATH]};
    return group_of_rows(out, counts, sizes, 4);
  }
}

static group *compute_constants(const lw_doc *doc) { return with_context(doc, GROUP_CONSTANTS, 1, constants_of); }

enum {
  DIAGRAM_SLOT,
  DIAGRAM_PENDING,
  DIAGRAM_PAIR,
  DIAGRAM_PATH,
  DIAGRAM_PATH_NODE,
  DIAGRAM_FLAG,
  DIAGRAM_MEETING,
  DIAGRAM_HEAP_ITEM,
  DIAGRAM_DRAW_SLOT,
  DIAGRAM_SUM,
  DIAGRAM_SCRATCH_KINDS
};

static once_flag diagram_scratch_once = ONCE_FLAG_INIT;
static uint32_t diagram_scratch_size[DIAGRAM_SCRATCH_KINDS];

static void diagram_scratch_measure(void) { lw_spark_diagram_scratch_sizes(diagram_scratch_size); }

static group *nodes_of(const lw_doc *doc, graph_in *in, const graph_ctx *c, int all) {
  const group *structures = group_of(doc, GROUP_STRUCTURES), *constants = group_of(doc, GROUP_CONSTANTS);
  if (!structures || !constants) return NULL;
  call_once(&diagram_scratch_once, diagram_scratch_measure);
  for (int k = 0; k < 2; k++) {
    in->counts[LW_T_STRUCTURE + k] = structures->blocks[k]->count;
    in->rows[LW_T_STRUCTURE + k] = BLOCK_ROWS(structures->blocks[k]);
  }
  const void *paths_of = BLOCK_ROWS(constants->blocks[3]);
  const uint64_t n = in->counts[LW_T_OBJECT], refs = in->counts[LW_T_REFERENCE];
  graph_caps caps;
  lw_spark_graph_first_caps(n, &caps);
  const uint64_t least = n < GRAPH_CAP_FLOOR ? n : GRAPH_CAP_FLOOR;
  uint64_t *const raised[] = {&caps.path_nodes, &caps.meetings, &caps.segments, &caps.slots, &caps.draws};
  for (size_t k = 0; k < sizeof raised / sizeof *raised; k++)
    if (*raised[k] < least) *raised[k] = least;
  for (;;) {
    temps t = {0};
    uint32_t *attach_of = temp(&t, n, sizeof *attach_of), *dco_of = temp(&t, n, sizeof *dco_of),
             *list_a = temp(&t, n, sizeof *list_a), *list_b = temp(&t, n, sizeof *list_b);
    void *slots = temp(&t, n, diagram_scratch_size[DIAGRAM_SLOT]);
    void *pending = temp(&t, n, diagram_scratch_size[DIAGRAM_PENDING]);
    void *pairs = temp(&t, caps.pairs, diagram_scratch_size[DIAGRAM_PAIR]);
    lw_node *nodes = temp(&t, n, sizeof *nodes);
    lw_terminal *terminals = temp(&t, n, sizeof *terminals);
    lw_wire *wires = NULL;
    lw_wire_end *ends = NULL;
    lw_wire_segment *segments = NULL;
    lw_control *controls = NULL;
    lw_pane_slot *pane_slots = NULL;
    lw_draw *draws = NULL;
    uint64_t made[LW_T_COUNT_ + 1] = {0};
    uint32_t state = 1;
    if (!all && !t.failed)
      lw_spark_nodes(in->counts, &caps, in->rows[LW_T_SECTION], in->rows[LW_T_RECORD], pool_bytes(doc),
                     in->rows[LW_T_OBJECT], in->rows[LW_T_REFERENCE], in->rows[LW_T_TYPE], in->rows[LW_T_VERSION],
                     in->rows[LW_T_IMAGE], in->rows[LW_T_LINK_LIST], in->rows[LW_T_LINK], in->rows[LW_T_LINK_PART],
                     in->rows[LW_T_TEXT], in->rows[LW_T_STRUCTURE], in->rows[LW_T_FRAME], paths_of, c->facts,
                     c->ref_rows, c->keys, c->order, attach_of, dco_of, slots, list_a, list_b, pending, pairs, nodes,
                     terminals, made, &state);
    if (all) {
      uint32_t *wire_of = temp(&t, n, sizeof *wire_of), *parent = temp(&t, n, sizeof *parent);
      wires = temp(&t, n, sizeof *wires);
      ends = temp(&t, refs, sizeof *ends);
      void *paths = temp(&t, n, diagram_scratch_size[DIAGRAM_PATH]);
      void *path_nodes = temp(&t, caps.path_nodes, diagram_scratch_size[DIAGRAM_PATH_NODE]);
      void *hidden = temp(&t, n, diagram_scratch_size[DIAGRAM_FLAG]), *sums = temp(&t, n, diagram_scratch_size[DIAGRAM_SUM]);
      void *visible = temp(&t, n, diagram_scratch_size[DIAGRAM_FLAG]);
      void *drawn = temp(&t, n, diagram_scratch_size[DIAGRAM_FLAG]);
      void *meetings = temp(&t, caps.meetings, diagram_scratch_size[DIAGRAM_MEETING]);
      void *cover = temp(&t, n, diagram_scratch_size[DIAGRAM_HEAP_ITEM]);
      void *icons = temp(&t, n, diagram_scratch_size[DIAGRAM_HEAP_ITEM]);
      void *furniture = temp(&t, n, diagram_scratch_size[DIAGRAM_HEAP_ITEM]);
      void *shells = temp(&t, n, diagram_scratch_size[DIAGRAM_HEAP_ITEM]);
      segments = temp(&t, caps.segments, sizeof *segments);
      controls = temp(&t, n, sizeof *controls);
      lw_text *items = temp(&t, caps.items, sizeof *items);
      uint32_t *typed = temp(&t, n, sizeof *typed), *data_items = temp(&t, n, sizeof *data_items),
               *bound = temp(&t, n, sizeof *bound);
      pane_slots = temp(&t, caps.slots, sizeof *pane_slots);
      void *draw_slots = temp(&t, n, diagram_scratch_size[DIAGRAM_DRAW_SLOT]);
      uint64_t *sort_key = temp(&t, n, sizeof *sort_key);
      draws = temp(&t, caps.draws, sizeof *draws);
      if (!t.failed)
        lw_spark_graph(in->counts, &caps, in->rows[LW_T_SECTION], in->rows[LW_T_RECORD], pool_bytes(doc),
                       in->rows[LW_T_OBJECT], in->rows[LW_T_REFERENCE], in->rows[LW_T_TYPE], in->rows[LW_T_WORD],
                       in->rows[LW_T_TYPE_POOL], in->rows[LW_T_VERSION], in->rows[LW_T_IMAGE], in->rows[LW_T_LINK_LIST],
                       in->rows[LW_T_LINK], in->rows[LW_T_LINK_PART], in->rows[LW_T_TEXT], in->rows[LW_T_TYPE_REF],
                       in->rows[LW_T_NUMBER_BLOCK], in->rows[LW_T_STRUCTURE], in->rows[LW_T_FRAME], paths_of,
                       c->facts, c->ref_rows, c->keys, c->order, attach_of, dco_of, slots, list_a, list_b, pending,
                       pairs, nodes, terminals, wires, ends, paths, path_nodes, wire_of, hidden, sums, visible, drawn,
                       parent, meetings, cover, icons, furniture, shells, segments, controls, items, typed, data_items,
                       bound, pane_slots, draw_slots, sort_key, draws, made, &state);
    }
    if (state == FULL_STATE) {
      temps_free(&t);
      uint32_t grown = 0;
      lw_spark_graph_grow_caps(&caps, &grown);
      if (!grown) return NULL;
      continue;
    }
    if (state != 0) {
      temps_free(&t);
      return NULL;
    }
    void *out[GROUP_TABLES] = {temp_keep(&t, nodes),    temp_keep(&t, terminals), temp_keep(&t, wires),
                               temp_keep(&t, ends),     temp_keep(&t, segments),  temp_keep(&t, controls),
                               temp_keep(&t, pane_slots), temp_keep(&t, draws)};
    temps_free(&t);
    const uint64_t counts[GROUP_TABLES] = {made[LW_T_NODE],     made[LW_T_TERMINAL],     made[LW_T_WIRE],
                                           made[LW_T_WIRE_END], made[LW_T_WIRE_SEGMENT], made[LW_T_CONTROL],
                                           made[LW_T_PANE_SLOT],   made[LW_T_DRAW]};
    const size_t sizes[GROUP_TABLES] = {sizeof *nodes,    sizeof *terminals, sizeof *wires,     sizeof *ends,
                                        sizeof *segments, sizeof *controls,  sizeof *pane_slots, sizeof *draws};
    return group_of_rows(out, counts, sizes, all ? 8 : 2);
  }
}

static group *all_nodes_of(const lw_doc *doc, graph_in *in, const graph_ctx *c) { return nodes_of(doc, in, c, 1); }

static group *bare_nodes_of(const lw_doc *doc, graph_in *in, const graph_ctx *c) { return nodes_of(doc, in, c, 0); }

static group *compute_nodes(const lw_doc *doc) { return with_context(doc, GROUP_NODES, 1, all_nodes_of); }

static group *compute_coverage(const lw_doc *doc);
static group *compute_utf8(const lw_doc *doc);

static group *(*const group_compute[GROUP_COUNT])(const lw_doc *) = {
    compute_objects, compute_texts, compute_views, compute_links, compute_summary, compute_structures,
    compute_constants, compute_nodes, compute_coverage, compute_utf8};

static const struct {
  uint16_t table;
  uint8_t group, slot;
} derived_place[] = {{LW_T_OBJECT, GROUP_OBJECTS, 0}, {LW_T_REFERENCE, GROUP_OBJECTS, 1},
                     {LW_T_OBJECT_TEXT, GROUP_TEXTS, 0}, {LW_T_LABEL, GROUP_TEXTS, 1}, {LW_T_TEXT_RUN, GROUP_TEXTS, 2},
                     {LW_T_TYPE_VIEW, GROUP_VIEWS, 0}, {LW_T_TYPE_MEMBER, GROUP_VIEWS, 1},
                     {LW_T_LINK_NAME, GROUP_LINKS, 0}, {LW_T_LINK_PATH, GROUP_LINKS, 1},
                     {LW_T_SUMMARY, GROUP_SUMMARY, 0}, {LW_T_DERIVED_TEXT, GROUP_CONSTANTS, 2},
                     {LW_T_STRUCTURE, GROUP_STRUCTURES, 0}, {LW_T_FRAME, GROUP_STRUCTURES, 1},
                     {LW_T_CASE_RANGE, GROUP_STRUCTURES, 2}, {LW_T_CONSTANT, GROUP_CONSTANTS, 0},
                     {LW_T_DERIVED_WORD, GROUP_CONSTANTS, 1}, {LW_T_NODE, GROUP_NODES, 0},
                     {LW_T_TERMINAL, GROUP_NODES, 1}, {LW_T_WIRE, GROUP_NODES, 2},
                     {LW_T_WIRE_END, GROUP_NODES, 3}, {LW_T_WIRE_SEGMENT, GROUP_NODES, 4},
                     {LW_T_CONTROL, GROUP_NODES, 5}, {LW_T_PANE_SLOT, GROUP_NODES, 6},
                     {LW_T_DRAW, GROUP_NODES, 7}, {LW_T_COVERAGE, GROUP_COVERAGE, 0},
                     {LW_T_UTF8_TEXT, GROUP_UTF8, 0}};

static const group *group_of(const lw_doc *doc, int which) {
  lw_doc *d = (lw_doc *)doc;
  group *g = atomic_load_explicit(&d->groups[which], memory_order_acquire);
  if (g) return g;
  group *made = group_compute[which](doc);
  if (!made) return NULL;
  group *expected = NULL;
  if (atomic_compare_exchange_strong_explicit(&d->groups[which], &expected, made, memory_order_acq_rel,
                                              memory_order_acquire))
    return made;
  group_release(made);
  return expected;
}

static const void *derived_rows(const lw_doc *doc, uint16_t table, uint32_t *count) {
  for (size_t k = 0; k < sizeof derived_place / sizeof derived_place[0]; k++) {
    if (derived_place[k].table != table) continue;
    const group *g = group_of(doc, derived_place[k].group);
    const block *b = g ? g->blocks[derived_place[k].slot] : NULL;
    if (!b) return NULL;
    *count = b->count;
    return b->rows;
  }
  return NULL;
}

static const lw_extent *extents_of(const lw_doc *doc, uint32_t *count);

LW_EXPORT const void *lw_rows(const lw_doc *doc, uint16_t table, uint32_t *count) {
  uint32_t n = 0;
  const void *rows = NULL;
  if (table < LW_T_COUNT_) {
    if (lw_describe(table)->layer == LW_CATALOGUE) {
      rows = catalogue_of(table, &n);
    } else if (doc && table == LW_T_EXTENT) {
      rows = extents_of(doc, &n);
    } else if (doc && lw_describe(table)->layer == LW_DERIVED && !doc->tables[table]) {
      rows = derived_rows(doc, table, &n);
    } else if (doc && doc->tables[table]) {
      n = doc->tables[table]->count;
      rows = doc->tables[table]->rows;
    }
  }
  if (count) *count = n;
  return rows;
}

LW_EXPORT const uint8_t *lw_pool(const lw_doc *doc, size_t *len) {
  if (!doc) {
    size_t n = 0;
    const uint8_t *p = catalogue_pool(&n);
    if (len) *len = n;
    return n ? p : NULL;
  }
  const group *texts = atomic_load_explicit(&((lw_doc *)doc)->groups[GROUP_UTF8], memory_order_acquire);
  const block *grown = texts ? texts->blocks[1] : NULL;
  size_t n = grown && grown->count ? grown->count : pool_len(doc);
  if (len) *len = n;
  return !n ? NULL : grown && grown->count ? grown->rows : doc->pool->bytes;
}

LW_EXPORT uint32_t lw_find(const lw_doc *doc, uint16_t table, uint64_t key) {
  if (table >= LW_T_COUNT_) return LW_NONE;
  if (table == LW_T_SECTION) {
    if (!doc) return LW_NONE;
    uint32_t n = count_of(doc, LW_T_SECTION);
    const lw_section *s = rows_of(doc, LW_T_SECTION);
    for (uint32_t r = 0; r < n; r++)
      if (((uint64_t)s[r].tag << 32 | (uint32_t)s[r].id) == key) return r;
    return LW_NONE;
  }
  const lw_table_info *info = lw_describe(table);
  if (table == LW_T_CLASS || table == LW_T_ATTRIBUTE) {
    uint32_t n = 0;
    const uint8_t *rows = lw_rows(doc, table, &n);
    for (uint32_t r = 0; rows && r < n; r++) {
      uint16_t low, high;
      memcpy(&low, rows + (size_t)r * info->row_size, sizeof low);
      memcpy(&high, rows + (size_t)r * info->row_size + sizeof low, sizeof high);
      if (((uint64_t)high << 16 | low) == key) return r;
    }
    return LW_NONE;
  }
  const lw_field *key_field = NULL;
  for (uint16_t i = 0; i < info->field_count && !key_field; i++)
    if (info->fields[i].is_key) key_field = &info->fields[i];
  if (!key_field) return LW_NONE;
  uint32_t n = 0;
  const uint8_t *rows = lw_rows(doc, table, &n);
  if (!rows) return LW_NONE;
  for (uint32_t r = 0; r < n; r++) {
    const uint8_t *v = rows + (size_t)r * info->row_size + key_field->offset;
    uint64_t value = 0;
    if (key_field->size == sizeof(uint8_t)) {
      value = v[0];
    } else if (key_field->size == sizeof(uint16_t)) {
      uint16_t w;
      memcpy(&w, v, sizeof w);
      value = w;
    } else {
      uint32_t w;
      memcpy(&w, v, sizeof w);
      value = w;
    }
    if (value == key) return r;
  }
  return LW_NONE;
}

LW_EXPORT lw_status lw_open(const lw_doc *doc, uint32_t section, lw_doc **inner) {
  if (!doc || !inner) return LW_NOT_RSRC;
  if (section >= count_of(doc, LW_T_SECTION)) return LW_NOT_RSRC;
  const lw_section *s = &((const lw_section *)rows_of(doc, LW_T_SECTION))[section];
  if (s->body_table != LW_T_FILE || !doc->inners || s->body >= doc->inners->count) return LW_NOT_RSRC;
  *inner = doc->inners->docs[s->body];
  return LW_OK;
}

LW_EXPORT void lw_retain(const lw_doc *doc) {
  if (doc) atomic_fetch_add_explicit(&((lw_doc *)doc)->refs, 1, memory_order_relaxed);
}

LW_EXPORT void lw_release(const lw_doc *doc) {
  lw_doc *d = (lw_doc *)doc;
  if (!d || atomic_fetch_sub_explicit(&d->refs, 1, memory_order_acq_rel) != 1) return;
  for (int t = 0; t < LW_T_COUNT_; t++) block_release(d->tables[t]);
  block_release(atomic_load_explicit(&d->extents, memory_order_acquire));
  for (int g = 0; g < GROUP_COUNT; g++) group_release(atomic_load_explicit(&d->groups[g], memory_order_acquire));
  pool_release(d->pool);
  inners_release(d->inners);
  ctx_free(d->ctx);
  mtx_destroy(&d->ctx_lock);
  free(d);
}

typedef struct emit_ext {
  vec bytes;
  uint32_t *at, *size;
  struct libdeflate_compressor *deflater;
  int sizes_only;
} emit_ext;

static lw_status envelope(emit_ext *e, const uint8_t *body, size_t len, uint32_t row) {
  if (len > UINT32_MAX) return LW_TOO_LARGE;
  if (!e->deflater) e->deflater = libdeflate_alloc_compressor(DEFLATE_LEVEL);
  if (!e->deflater) return LW_OUT_OF_MEMORY;
  size_t bound = libdeflate_zlib_compress_bound(e->deflater, len);
  if (!reserve(&e->bytes, LENGTH_WORD + bound, 1)) return LW_OUT_OF_MEMORY;
  uint8_t *out = (uint8_t *)e->bytes.p + e->bytes.len;
  out[0] = (uint8_t)(len >> 24);
  out[1] = (uint8_t)(len >> 16);
  out[2] = (uint8_t)(len >> 8);
  out[3] = (uint8_t)len;
  size_t n = libdeflate_zlib_compress(e->deflater, body, len, out + LENGTH_WORD, bound);
  if (n == 0) return LW_OUT_OF_MEMORY;
  e->at[row] = (uint32_t)e->bytes.len;
  e->size[row] = (uint32_t)(LENGTH_WORD + n);
  e->bytes.len += LENGTH_WORD + n;
  return e->bytes.len > UINT32_MAX ? LW_TOO_LARGE : LW_OK;
}

static lw_status raw_ext(emit_ext *e, const uint8_t *body, size_t len, uint32_t row) {
  if (len > UINT32_MAX || !reserve(&e->bytes, len, 1)) return len > UINT32_MAX ? LW_TOO_LARGE : LW_OUT_OF_MEMORY;
  if (len) memcpy((uint8_t *)e->bytes.p + e->bytes.len, body, len);
  e->at[row] = (uint32_t)e->bytes.len;
  e->size[row] = (uint32_t)len;
  e->bytes.len += len;
  return e->bytes.len > UINT32_MAX ? LW_TOO_LARGE : LW_OK;
}

static lw_status sized_ext(emit_ext *e, uint64_t len, uint32_t row) {
  if (len > UINT32_MAX) return LW_TOO_LARGE;
  e->size[row] = (uint32_t)len;
  return LW_OK;
}

static lw_status emit_status(uint32_t state) {
  switch (state) {
    case EMIT_OK: return LW_OK;
    case EMIT_TOO_SMALL: return LW_BUFFER_TOO_SMALL;
    case EMIT_TOO_LARGE: return LW_TOO_LARGE;
    default: return LW_NOT_RSRC;
  }
}

static uint8_t *emit_owned(const lw_doc *doc, lw_emit_form form, size_t *len, lw_status *st) {
  *st = lw_emit(doc, form, NULL, 0, len);
  if (*st != LW_BUFFER_TOO_SMALL && *st != LW_OK) return NULL;
  uint8_t *out = malloc(*len ? *len : 1);
  if (!out) {
    *st = LW_OUT_OF_MEMORY;
    return NULL;
  }
  *st = lw_emit(doc, form, out, *len, len);
  if (*st != LW_OK) {
    free(out);
    return NULL;
  }
  return out;
}

static void body_call(const lw_doc *doc, uint32_t r, uint32_t *scopes, uint32_t *type_dev, const store *st,
                      uint8_t *target, uint64_t cap, uint64_t *total, uint32_t *state) {
  const lw_section *s = &((const lw_section *)rows_of(doc, LW_T_SECTION))[r];
  if (s->body_table == LW_T_HEAP)
    lw_spark_heap_body(s->body, rows_of(doc, LW_T_HEAP), count_of(doc, LW_T_HEAP), rows_of(doc, LW_T_RECORD),
                       count_of(doc, LW_T_RECORD), rows_of(doc, LW_T_ITEM), count_of(doc, LW_T_ITEM),
                       rows_of(doc, LW_T_DEVIATION), count_of(doc, LW_T_DEVIATION), pool_bytes(doc), pool_len(doc), scopes,
                       count_of(doc, LW_T_RECORD), target, cap, total, state);
  else
    lw_spark_typed_body(s, TYPED_ROWS(doc), type_dev, rows_of(doc, LW_T_DEVIATION), count_of(doc, LW_T_DEVIATION),
                        pool_bytes(doc), pool_len(doc), st->bytes, st->len, st->where, rows_of(doc, LW_T_RECORD),
                        count_of(doc, LW_T_RECORD), rows_of(doc, LW_T_ITEM), count_of(doc, LW_T_ITEM), scopes,
                        count_of(doc, LW_T_RECORD), target, cap, total, state);
}

static lw_status body_bytes(const lw_doc *doc, uint32_t r, uint32_t *scopes, uint32_t *type_dev, const store *st,
                            uint8_t **body, size_t *len) {
  uint64_t total = 0;
  uint32_t state = 0;
  uint8_t none = 0;
  body_call(doc, r, scopes, type_dev, st, &none, 0, &total, &state);
  if (state != EMIT_TOO_SMALL && state != EMIT_OK) return emit_status(state);
  *body = malloc(total ? (size_t)total : 1);
  if (!*body) return LW_OUT_OF_MEMORY;
  body_call(doc, r, scopes, type_dev, st, *body, total, &total, &state);
  *len = (size_t)total;
  if (state != EMIT_OK) {
    free(*body);
    *body = NULL;
    return emit_status(state);
  }
  return LW_OK;
}

static lw_status external(const lw_doc *doc, lw_emit_form form, emit_ext *e, uint32_t *scopes, uint32_t *type_dev,
                          const store *store) {
  uint32_t n = count_of(doc, LW_T_SECTION);
  const lw_section *sections = rows_of(doc, LW_T_SECTION);
  for (uint32_t r = 0; r < n; r++) {
    const lw_section *s = &sections[r];
    const int compress = form == LW_EMIT_STORED && s->compressed != 0;
    e->at[r] = 0;
    e->size[r] = LW_NONE;
    lw_status st = LW_OK;
    if (s->body_table == LW_T_FILE) {
      if (!doc->inners || s->body >= doc->inners->count) return LW_NOT_RSRC;
      size_t len = 0;
      if (e->sizes_only && !compress) {
        st = lw_emit(doc->inners->docs[s->body], form, NULL, 0, &len);
        if (st == LW_OK || st == LW_BUFFER_TOO_SMALL) st = sized_ext(e, len, r);
      } else {
        uint8_t *body = emit_owned(doc->inners->docs[s->body], form, &len, &st);
        if (!body) return st;
        st = compress ? envelope(e, body, len, r) : raw_ext(e, body, len, r);
        free(body);
      }
    } else if (!compress && (s->body_table < STORED_FIRST || s->body_table >= STORED_FIRST + STORED_COUNT)) {
      continue;
    } else if (s->body_table != LW_T_OPAQUE && e->sizes_only && !compress) {
      uint64_t total = 0;
      uint32_t state = 0;
      uint8_t none = 0;
      body_call(doc, r, scopes, type_dev, store, &none, 0, &total, &state);
      st = state == EMIT_TOO_SMALL || state == EMIT_OK ? sized_ext(e, total, r) : emit_status(state);
    } else if (s->body_table != LW_T_OPAQUE) {
      uint8_t *body = NULL;
      size_t len = 0;
      st = body_bytes(doc, r, scopes, type_dev, store, &body, &len);
      if (st == LW_OK) st = compress ? envelope(e, body, len, r) : raw_ext(e, body, len, r);
      free(body);
    } else {
      if (s->body >= count_of(doc, LW_T_OPAQUE)) return LW_NOT_RSRC;
      lw_span span = ((const lw_opaque *)rows_of(doc, LW_T_OPAQUE))[s->body].bytes;
      if ((uint64_t)span.at + span.len > pool_len(doc)) return LW_NOT_RSRC;
      st = envelope(e, pool_bytes(doc) + span.at, span.len, r);
    }
    if (st != LW_OK) return st;
  }
  return LW_OK;
}

enum { EMIT_SECTION_WORDS = 11, BLOCK_FIRSTS_END = 1 };

LW_EXPORT lw_status lw_emit(const lw_doc *doc, lw_emit_form form, uint8_t *out, size_t cap, size_t *len) {
  if (!doc) return LW_NOT_RSRC;
  if (count_of(doc, LW_T_FILE) != FILE_ROWS) return LW_NOT_RSRC;
  uint32_t n = count_of(doc, LW_T_SECTION), h = count_of(doc, LW_T_HEAP), records = count_of(doc, LW_T_RECORD);
  size_t words = (size_t)n * EMIT_SECTION_WORDS + BLOCK_FIRSTS_END + h + records + count_of(doc, LW_T_TYPE) + 1;
  uint32_t *w = malloc(words * sizeof *w);
  if (!w) return LW_OUT_OF_MEMORY;
  emit_ext e;
  memset(&e, 0, sizeof e);
  e.at = w;
  e.size = w + n;
  uint32_t *order = e.size + n, *by_name = order + n, *names = by_name + n, *sec_rels = names + n,
           *gap_dev = sec_rels + n, *word8_dev = gap_dev + n, *word16_dev = word8_dev + n, *payloads = word16_dev + n,
           *firsts = payloads + n, *heap_dev = firsts + n + BLOCK_FIRSTS_END, *scopes = heap_dev + h,
           *type_dev = scopes + records;
  store sto;
  lw_status st = store_of(doc, &sto) ? external(doc, form, &e, scopes, type_dev, &sto) : LW_OUT_OF_MEMORY;
  if (st == LW_OK) {
    static uint8_t none = 0;
    uint64_t total = 0;
    uint32_t state = 0;
    uint32_t file_devs[FILE_RULES];
    int64_t frame[FRAME_FIELDS];
    if (!out) cap = 0;
    lw_spark_emit(rows_of(doc, LW_T_FILE), rows_of(doc, LW_T_SECTION), n, rows_of(doc, LW_T_DEVIATION),
                  count_of(doc, LW_T_DEVIATION), rows_of(doc, LW_T_HEAP), h, rows_of(doc, LW_T_RECORD), records,
                  rows_of(doc, LW_T_ITEM), count_of(doc, LW_T_ITEM), rows_of(doc, LW_T_OPAQUE), count_of(doc, LW_T_OPAQUE),
                  TYPED_ROWS(doc), type_dev, pool_bytes(doc), pool_len(doc), e.bytes.p ? e.bytes.p : &none,
                  e.bytes.len, e.at, e.size, order, by_name, names, sec_rels, gap_dev, word8_dev, word16_dev, payloads,
                  heap_dev, firsts, scopes, records, out ? out : &none, cap > UINT32_MAX ? UINT32_MAX : cap, file_devs,
                  frame, &total, &state);
    st = emit_status(state);
    if ((st == LW_OK || st == LW_BUFFER_TOO_SMALL) && len) *len = (size_t)total;
  }
  libdeflate_free_compressor(e.deflater);
  free(e.bytes.p);
  free(sto.bytes);
  free(w);
  return st;
}

enum { EXTENT_SECTION_WORDS = 12, EXTENT_FILE_MARKS = 11, EXTENT_SECTION_MARKS = 5, EXTENT_HEAP_MARKS = 2 };

static block *compute_extents(const lw_doc *doc) {
  uint32_t n = count_of(doc, LW_T_SECTION), h = count_of(doc, LW_T_HEAP), records = count_of(doc, LW_T_RECORD),
           items = count_of(doc, LW_T_ITEM);
  size_t words = (size_t)n * EXTENT_SECTION_WORDS + BLOCK_FIRSTS_END + h + records + count_of(doc, LW_T_TYPE) + 1;
  uint64_t cap = EXTENT_FILE_MARKS + (uint64_t)EXTENT_SECTION_MARKS * n + (uint64_t)EXTENT_HEAP_MARKS * h + records + items +
                 (uint64_t)count_of(doc, LW_T_TYPE) + count_of(doc, LW_T_WORD) + count_of(doc, LW_T_TEXT) +
                 count_of(doc, LW_T_TYPE_MAP_ENTRY) + 2 * (uint64_t)count_of(doc, LW_T_TYPE_POOL) +
                 count_of(doc, LW_T_TYPE_MAP) + count_of(doc, LW_T_HEAP_TYPES) + count_of(doc, LW_T_DEVIATION);
  for (uint16_t t = STORED_FIRST; t < STORED_FIRST + STORED_COUNT; t++) cap += (uint64_t)count_of(doc, t) * (1 + lw_describe(t)->field_count);
  store sto;
  uint32_t *w = store_of(doc, &sto) ? malloc(words * sizeof *w) : NULL;
  lw_extent *marks = malloc(2 * (size_t)cap * sizeof *marks);
  emit_ext e;
  memset(&e, 0, sizeof e);
  block *out = NULL;
  if (w && marks) {
    e.at = w;
    e.size = w + n;
    uint32_t *order = e.size + n, *by_name = order + n, *names = by_name + n, *gap_dev = names + n,
             *word8_dev = gap_dev + n, *word16_dev = word8_dev + n, *payloads = word16_dev + n, *sec_rels = payloads + n,
             *firsts = sec_rels + n, *heap_dev = firsts + n + BLOCK_FIRSTS_END, *scopes = heap_dev + h,
             *type_dev = scopes + records;
    e.sizes_only = 1;
    if (external(doc, LW_EMIT_INFLATED, &e, scopes, type_dev, &sto) == LW_OK) {
      uint64_t count = 0;
      uint32_t state = 0;
      lw_spark_extents(rows_of(doc, LW_T_SECTION), n, rows_of(doc, LW_T_DEVIATION), count_of(doc, LW_T_DEVIATION),
                       rows_of(doc, LW_T_HEAP), h, rows_of(doc, LW_T_RECORD), records, rows_of(doc, LW_T_ITEM), items,
                       rows_of(doc, LW_T_OPAQUE), count_of(doc, LW_T_OPAQUE), TYPED_ROWS(doc), type_dev, pool_bytes(doc),
                       pool_len(doc), e.size, order, by_name, names, gap_dev, word8_dev, word16_dev, payloads, heap_dev,
                       sec_rels, firsts, scopes, records, marks, cap, &count, &state);
      if (state == EMIT_OK)
        lw_spark_declared_extents(rows_of(doc, LW_T_SECTION), n, rows_of(doc, LW_T_TYPE), count_of(doc, LW_T_TYPE),
                                  rows_of(doc, LW_T_WORD), count_of(doc, LW_T_WORD), rows_of(doc, LW_T_TEXT),
                                  count_of(doc, LW_T_TEXT), rows_of(doc, LW_T_TYPE_POOL), count_of(doc, LW_T_TYPE_POOL),
                                  type_dev, rows_of(doc, LW_T_DEVIATION), count_of(doc, LW_T_DEVIATION), pool_bytes(doc),
                                  pool_len(doc), sto.bytes, sto.len, sto.where, rows_of(doc, LW_T_RECORD), records,
                                  rows_of(doc, LW_T_ITEM), items, scopes, records, e.at, marks, marks + cap, cap,
                                  &count,
                                  &state);
      if (state == EMIT_OK) {
        void *fitted_marks = count ? realloc(marks, (size_t)count * sizeof *marks) : NULL;
        if (count && fitted_marks) marks = fitted_marks;
        if (!count) {
          free(marks);
          marks = NULL;
        }
        out = block_take(marks, (uint32_t)count);
        marks = NULL;
      }
    }
  }
  libdeflate_free_compressor(e.deflater);
  free(e.bytes.p);
  free(marks);
  free(sto.bytes);
  free(w);
  return out;
}

static const lw_extent *extents_of(const lw_doc *doc, uint32_t *count) {
  lw_doc *d = (lw_doc *)doc;
  block *b = atomic_load_explicit(&d->extents, memory_order_acquire);
  if (!b) {
    block *made = compute_extents(doc);
    if (!made) return NULL;
    block *expected = NULL;
    if (atomic_compare_exchange_strong_explicit(&d->extents, &expected, made, memory_order_acq_rel,
                                                memory_order_acquire)) {
      b = made;
    } else {
      block_release(made);
      b = expected;
    }
  }
  *count = b->count;
  return b->rows;
}

static uint64_t inner_coverage(const lw_doc *doc, uint32_t section) {
  lw_doc *inner = NULL;
  uint32_t n = 0;
  uint64_t sum = 0;
  if (lw_open(doc, section, &inner) != LW_OK) return 0;
  const lw_coverage *rows = lw_rows(inner, LW_T_COVERAGE, &n);
  for (uint32_t k = 0; rows && k < n; k++) sum += rows[k].undecoded;
  return sum;
}

static group *compute_coverage(const lw_doc *doc) {
  const uint32_t n = count_of(doc, LW_T_SECTION), h = count_of(doc, LW_T_HEAP), records = count_of(doc, LW_T_RECORD);
  uint32_t *w = malloc(((size_t)3 * n + h + records + count_of(doc, LW_T_TYPE) + 1) * sizeof *w);
  uint64_t *inner = malloc(((size_t)n + 1) * sizeof *inner);
  lw_coverage *rows = malloc(((size_t)n + 1) * sizeof *rows);
  emit_ext e;
  memset(&e, 0, sizeof e);
  store sto = {0};
  uint32_t state = 1;
  if (w && inner && rows && store_of(doc, &sto)) {
    e.at = w;
    e.size = w + n;
    uint32_t *payloads = e.size + n, *heap_dev = payloads + n, *scopes = heap_dev + h, *type_dev = scopes + records;
    e.sizes_only = 1;
    if (external(doc, LW_EMIT_INFLATED, &e, scopes, type_dev, &sto) == LW_OK) {
      const lw_section *s = rows_of(doc, LW_T_SECTION);
      for (uint32_t r = 0; r < n; r++) inner[r] = s[r].body_table == LW_T_FILE ? inner_coverage(doc, r) : 0;
      uint32_t attribute_count = 0;
      const lw_attribute *attributes = catalogue_of(LW_T_ATTRIBUTE, &attribute_count);
      lw_spark_coverage(s, n, rows_of(doc, LW_T_DEVIATION), count_of(doc, LW_T_DEVIATION), rows_of(doc, LW_T_HEAP), h,
                        rows_of(doc, LW_T_RECORD), records, rows_of(doc, LW_T_ITEM), count_of(doc, LW_T_ITEM),
                        rows_of(doc, LW_T_OPAQUE), count_of(doc, LW_T_OPAQUE), TYPED_ROWS(doc), attributes,
                        attribute_count, pool_bytes(doc), pool_len(doc), sto.bytes, sto.len, sto.where, e.size, inner,
                        type_dev, heap_dev, payloads, rows, &state);
    }
  }
  libdeflate_free_compressor(e.deflater);
  free(e.bytes.p);
  free(sto.bytes);
  free(inner);
  free(w);
  if (state != 0) {
    free(rows);
    return NULL;
  }
  void *out[GROUP_TABLES] = {rows};
  const uint64_t counts[GROUP_TABLES] = {n};
  const size_t sizes[GROUP_TABLES] = {sizeof *rows};
  return group_of_rows(out, counts, sizes, 1);
}

static uint16_t text_fields(uint16_t t) {
  const lw_table_info *info = lw_describe(t);
  uint16_t n = 0;
  if (t == LW_T_UTF8_TEXT || info->layer == LW_CATALOGUE) return 0;
  for (uint16_t i = 0; i < info->field_count; i++) n += info->fields[i].type == LW_TEXT;
  return n;
}

static uint64_t text_spans(const lw_doc *doc, const group *nodes, lw_span *out) {
  uint64_t k = 0;
  for (uint16_t t = 0; t < LW_T_COUNT_; t++) {
    if (!text_fields(t)) continue;
    const lw_table_info *info = lw_describe(t);
    const block *own = nodes && (t == LW_T_NODE || t == LW_T_TERMINAL) ? nodes->blocks[t == LW_T_TERMINAL] : NULL;
    uint32_t n = own ? own->count : 0;
    const uint8_t *rows = own ? own->rows : lw_rows(doc, t, &n);
    for (uint16_t i = 0; rows && i < info->field_count; i++) {
      if (info->fields[i].type != LW_TEXT) continue;
      for (uint32_t r = 0; r < n; r++, k++)
        if (out) memcpy(&out[k], rows + (size_t)r * info->row_size + info->fields[i].offset, sizeof *out);
    }
  }
  return k;
}

static group *compute_utf8(const lw_doc *doc) {
  group *nodes = atomic_load_explicit(&((lw_doc *)doc)->groups[GROUP_NODES], memory_order_acquire)
                     ? NULL
                     : with_context(doc, GROUP_UTF8, 0, bare_nodes_of);
  const uint64_t total = text_spans(doc, nodes, NULL);
  lw_span *spans = malloc(((size_t)total + 1) * sizeof *spans);
  uint64_t *keys = malloc(((size_t)total + 1) * sizeof *keys);
  uint32_t *order = malloc(((size_t)total + 1) * sizeof *order);
  uint64_t kept = 0, bound = 0, extra_len = 0;
  uint32_t state = 1, ns = 0;
  lw_utf8_text *rows = NULL;
  uint8_t *extra = NULL, *grown = NULL;
  if (spans && keys && order && text_spans(doc, nodes, spans) == total) {
    lw_spark_utf8_spans(spans, total, pool_bytes(doc), pool_len(doc), keys, order, &kept, &bound);
    const lw_summary *summary = lw_rows(doc, LW_T_SUMMARY, &ns);
    rows = malloc(((size_t)kept + 1) * sizeof *rows);
    extra = malloc((size_t)bound + 1);
    if (rows && extra)
      lw_spark_utf8_texts(spans, kept, pool_bytes(doc), pool_len(doc),
                          ns ? summary[0].text_encoding : LW_ENCODING_WINDOWS_1252, rows, extra, bound, &extra_len,
                          &state);
  }
  if (state == 0 && extra_len) {
    grown = malloc(pool_len(doc) + (size_t)extra_len);
    if (grown) {
      memcpy(grown, pool_bytes(doc), pool_len(doc));
      memcpy(grown + pool_len(doc), extra, (size_t)extra_len);
    } else {
      state = 1;
    }
  }
  free(spans);
  free(keys);
  free(order);
  free(extra);
  group_release(nodes);
  if (state != 0) {
    free(rows);
    return NULL;
  }
  void *out[GROUP_TABLES] = {rows, grown};
  const uint64_t counts[GROUP_TABLES] = {kept, grown ? pool_len(doc) + extra_len : 0};
  const size_t sizes[GROUP_TABLES] = {sizeof *rows, 1};
  return group_of_rows(out, counts, sizes, 2);
}

LW_EXPORT lw_status lw_edit_begin(const lw_doc *base, lw_edit **edit) {
  if (!base || !edit) return LW_INVALID_EDIT;
  lw_edit *e = calloc(1, sizeof *e);
  if (!e) return LW_OUT_OF_MEMORY;
  lw_retain(base);
  e->base = (lw_doc *)base;
  *edit = e;
  return LW_OK;
}

LW_EXPORT lw_status lw_edit_bytes(lw_edit *e, const uint8_t *bytes, size_t len, lw_span *at) {
  if (!e || !at || (len && !bytes)) return LW_INVALID_EDIT;
  if (!e->has_pool) {
    size_t base_len = pool_len(e->base);
    e->pool = malloc(base_len ? base_len : 1);
    if (!e->pool) {
      e->failed = 1;
      return LW_OUT_OF_MEMORY;
    }
    if (base_len) memcpy(e->pool, e->base->pool->bytes, base_len);
    e->pool_len = e->pool_cap = base_len;
    e->has_pool = 1;
  }
  if ((uint64_t)e->pool_len + len > UINT32_MAX) {
    e->failed = 1;
    return LW_TOO_LARGE;
  }
  vec v = {e->pool, e->pool_len, e->pool_cap};
  if (!reserve(&v, len, 1)) {
    e->failed = 1;
    return LW_OUT_OF_MEMORY;
  }
  if (len) memcpy((uint8_t *)v.p + v.len, bytes, len);
  *at = (lw_span){(uint32_t)e->pool_len, (uint32_t)len};
  e->pool = v.p;
  e->pool_cap = v.cap;
  e->pool_len += len;
  return LW_OK;
}

LW_EXPORT lw_status lw_edit_table(lw_edit *e, uint16_t table, const void *rows, uint32_t count) {
  if (!e || table >= LW_T_FAULT) return LW_INVALID_EDIT;
  uint64_t size = (uint64_t)count * lw_describe(table)->row_size;
  if (size > UINT32_MAX) return LW_TOO_LARGE;
  if (size && !rows) return LW_INVALID_EDIT;
  void *copy = NULL;
  if (size) {
    copy = malloc((size_t)size);
    if (!copy) return LW_OUT_OF_MEMORY;
    memcpy(copy, rows, (size_t)size);
  }
  block *b = block_take(copy, count);
  if (!b) return LW_OUT_OF_MEMORY;
  block_release(e->tables[table]);
  e->tables[table] = b;
  e->replaced[table] = 1;
  return LW_OK;
}

LW_EXPORT void lw_edit_abort(lw_edit *e) {
  if (!e) return;
  for (int t = 0; t < LW_T_COUNT_; t++) block_release(e->tables[t]);
  free(e->pool);
  lw_release(e->base);
  free(e);
}

static uint32_t field_word(const uint8_t *row, uint16_t at) {
  uint32_t v;
  memcpy(&v, row + at, sizeof v);
  return v;
}

static int generic(const lw_doc *d, lw_refusal *why) {
  const uint64_t pool = pool_len(d);
  for (uint16_t t = 0; t < LW_T_FAULT; t++) {
    const lw_table_info *info = lw_describe(t);
    const uint8_t *all = rows_of(d, t);
    const uint32_t n = count_of(d, t);
    for (uint32_t r = 0; r < n; r++) {
      const uint8_t *row = all + (size_t)r * info->row_size;
      for (uint16_t i = 0; i < info->field_count; i++) {
        const lw_field *f = &info->fields[i];
        uint32_t rule = LW_NONE;
        if (f->type == LW_ROW) {
          uint32_t v = field_word(row, f->offset);
          if (v != LW_NONE && v >= count_of(d, f->refers)) rule = lw_spark_rule_row_range;
        } else if (f->type == LW_ROWS) {
          uint64_t first = field_word(row, f->offset), count = field_word(row, f->offset + sizeof(uint32_t));
          if (first + count > count_of(d, f->refers)) rule = lw_spark_rule_row_range;
        } else if (f->type == LW_SPAN || f->type == LW_UNDECODED || f->type == LW_TEXT) {
          uint64_t at = field_word(row, f->offset), len = field_word(row, f->offset + sizeof(uint32_t));
          if (at + len > pool) rule = lw_spark_rule_span_range;
        } else if (f->type == LW_TABLE) {
          uint16_t v;
          memcpy(&v, row + f->offset, sizeof v);
          if (v >= LW_T_COUNT_) rule = lw_spark_rule_table_code;
        }
        if (rule != LW_NONE) {
          why->table = t;
          why->field = i;
          why->row = r;
          why->rule = rule;
          return 1;
        }
      }
    }
  }
  return 0;
}

static lw_status validate(const lw_doc *d, lw_refusal *why, int *refused) {
  *refused = generic(d, why);
  if (*refused) return LW_OK;
  uint64_t n = count_of(d, LW_T_SECTION), m = count_of(d, LW_T_DEVIATION), h = count_of(d, LW_T_HEAP),
           o = count_of(d, LW_T_OPAQUE), r = count_of(d, LW_T_RECORD);
  uint64_t widest = (n > m ? n : m) + 1;
  uint32_t *words = malloc((size_t)(widest + r + 1) * sizeof *words);
  uint64_t *key = malloc((size_t)widest * sizeof *key);
  uint8_t *flags = malloc((size_t)(3 * n + h + o + m + 1));
  lw_status st = LW_OUT_OF_MEMORY;
  if (words && key && flags) {
    uint32_t is_refused = 0;
    lw_spark_validate(count_of(d, LW_T_FILE), d->inners ? d->inners->count : 0, rows_of(d, LW_T_SECTION), n,
                      rows_of(d, LW_T_OPAQUE), o, rows_of(d, LW_T_DEVIATION), m, rows_of(d, LW_T_HEAP), h,
                      rows_of(d, LW_T_C_HEAP), count_of(d, LW_T_C_HEAP), rows_of(d, LW_T_RECORD), r,
                      rows_of(d, LW_T_ITEM), count_of(d, LW_T_ITEM),
                      count_of(d, LW_T_TYPE), count_of(d, LW_T_LINK_LIST), pool_bytes(d), pool_len(d), words,
                      key, flags, flags + n, flags + 2 * n, flags + 3 * n, flags + 3 * n + h, flags + 3 * n + h + o,
                      words + widest, &is_refused, why);
    *refused = is_refused != 0;
    st = LW_OK;
  }
  if (st == LW_OK) {
    uint64_t owners = (uint64_t)count_of(d, LW_T_TYPE_POOL) + count_of(d, LW_T_TYPE_MAP) + count_of(d, LW_T_HEAP_TYPES);
    uint8_t *owned = malloc((size_t)owners + 1);
    uint32_t *type_dev = malloc(((size_t)count_of(d, LW_T_TYPE) + 1) * sizeof *type_dev);
    store sto;
    if (store_of(d, &sto) && owned && type_dev) {
      uint32_t is_refused = 0;
      lw_refusal earlier = *refused ? *why : (lw_refusal){0, 0, 0, 0};
      lw_spark_validate_typed(rows_of(d, LW_T_SECTION), n, rows_of(d, LW_T_DEVIATION), m, TYPED_ROWS(d),
                              pool_bytes(d), pool_len(d), sto.bytes, sto.len, sto.where, rows_of(d, LW_T_RECORD), r,
                              rows_of(d, LW_T_ITEM), count_of(d, LW_T_ITEM), words + widest, r, owned, type_dev,
                              *refused, &earlier,
                              &is_refused, why);
      *refused = is_refused != 0;
    } else {
      st = LW_OUT_OF_MEMORY;
    }
    free(sto.bytes);
    free(owned);
    free(type_dev);
  }
  free(words);
  free(key);
  free(flags);
  return st;
}

LW_EXPORT lw_status lw_edit_commit(lw_edit *e, lw_doc **out, lw_refusal *refusal) {
  if (!e) return LW_INVALID_EDIT;
  if (!out || e->failed) {
    lw_status st = out ? LW_OUT_OF_MEMORY : LW_INVALID_EDIT;
    lw_edit_abort(e);
    return st;
  }
  lw_doc *d = doc_new();
  lw_status st = LW_OUT_OF_MEMORY;
  if (!d) goto done;
  const lw_doc *base = e->base;
  for (int t = 0; t <= LW_T_FAULT; t++) {
    if (e->replaced[t]) {
      d->tables[t] = e->tables[t];
      e->tables[t] = NULL;
    } else if (base->tables[t]) {
      d->tables[t] = block_retain(base->tables[t]);
    }
  }
  if (e->replaced[LW_T_SECTION]) {
    block_release(d->tables[LW_T_FAULT]);
    d->tables[LW_T_FAULT] = NULL;
  }
  if (e->has_pool) {
    d->pool = pool_take(e->pool, e->pool_len);
    e->pool = NULL;
    e->has_pool = 0;
    if (!d->pool) goto done;
  } else if (base->pool) {
    atomic_fetch_add_explicit(&base->pool->refs, 1, memory_order_relaxed);
    d->pool = base->pool;
  }
  if (base->inners) {
    atomic_fetch_add_explicit(&base->inners->refs, 1, memory_order_relaxed);
    d->inners = base->inners;
  }
  lw_refusal why;
  int refused = 0;
  st = validate(d, &why, &refused);
  if (st == LW_OK && refused) {
    if (refusal) *refusal = why;
    st = LW_INVALID_EDIT;
  }
  if (st == LW_OK) {
    *out = d;
    d = NULL;
  }
done:
  lw_release(d);
  lw_edit_abort(e);
  return st;
}
