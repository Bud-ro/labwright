#include <stdatomic.h>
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
enum { REASON_HEAP_TOO_SHORT = 0, REASON_NESTED_FILE_REFUSED = 11 };
enum { RULE_ROW_RANGE = 12, RULE_SPAN_RANGE = 13, RULE_TABLE_CODE = 14 };
enum { DEVIATIONS_PER_SECTION = 3, FILE_DEVIATIONS = 6 };
enum { CONTAINER_WORD_ARRAYS = 10, FILE_RULES = 5, FRAME_FIELDS = 6 };

#define MAX_INFLATED ((uint64_t)256 << 20)
#define TAG_BDHB 0x42444862u
#define TAG_FPHB 0x46504862u

typedef struct lw_heap_row {
  uint32_t section, records_first, records_count;
  lw_span tail;
} lw_heap_row;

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
                             uint64_t *fault_count, uint8_t *dropped, uint32_t *renumber, uint32_t *state);
extern void lw_spark_validate_typed(const lw_section *sections, uint64_t section_count, const lw_deviation *deviations,
                                    uint64_t deviation_count, const lw_type *types, uint64_t type_count,
                                    const lw_word *words, uint64_t word_count, const lw_text *texts,
                                    uint64_t text_count, const lw_type_pool *pools, uint64_t pool_count,
                                    const lw_type_map *maps, uint64_t map_count, const lw_type_map_entry *entries,
                                    uint64_t entry_count, const lw_heap_types *heap_types,
                                    uint64_t heap_types_count, const uint8_t *pool, uint64_t pool_len,
                                    uint8_t *owned, uint32_t *type_dev, uint32_t *refused, lw_refusal *why);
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
                                const uint8_t *pool, uint64_t pool_len, uint8_t *target,
                                uint64_t target_cap, uint64_t *total, uint32_t *state);
extern const void *lw_catalogue_rows(uint16_t table, uint32_t *count);
extern const uint8_t *lw_catalogue_pool(size_t *len);
extern void lw_spark_heap_body(uint64_t heap_index, const lw_heap *heaps, uint64_t heap_count,
                               const lw_record *records, uint64_t record_count, const lw_item *items,
                               uint64_t item_count, const lw_deviation *deviations, uint64_t deviation_count,
                               const uint8_t *pool, uint64_t pool_len, uint32_t *scopes, uint64_t scope_cap,
                               uint8_t *target, uint64_t target_cap, uint64_t *total, uint32_t *state);
extern void lw_spark_validate(uint64_t file_count, uint64_t inner_count, const lw_section *sections,
                              uint64_t section_count, const lw_opaque *opaques, uint64_t opaque_count,
                              const lw_deviation *deviations, uint64_t deviation_count, const lw_heap *heaps,
                              uint64_t heap_count, const lw_record *records, uint64_t record_count,
                              const lw_item *items, uint64_t item_count, uint64_t type_count,
                              uint64_t link_list_count, const uint8_t *pool, uint64_t pool_len,
                              uint32_t *order,
                              uint64_t *key, uint8_t *tag_dup, uint8_t *data_seen, uint8_t *name_seen,
                              uint8_t *heap_owned, uint8_t *opaque_owned, uint8_t *dev_dup, uint32_t *stack,
                              uint32_t *refused, lw_refusal *why);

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

struct lw_doc {
  atomic_uint refs;
  block *tables[LW_T_COUNT_];
  _Atomic(block *) extents;
  pool *pool;
  inners *inners;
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
  if (d) {
    atomic_init(&d->refs, 1);
    atomic_init(&d->extents, NULL);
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
  size_t len, cap;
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

typedef struct builder {
  lw_file file;
  vec section, opaque, deviation, heap, record, item, fault, pool, inners;
  vec type, word, text, type_pool, type_map, type_map_entry, heap_types;
} builder;

static void builder_free(builder *b) {
  free(b->section.p);
  free(b->opaque.p);
  free(b->deviation.p);
  free(b->heap.p);
  free(b->record.p);
  free(b->item.p);
  free(b->fault.p);
  free(b->pool.p);
  free(b->type.p);
  free(b->word.p);
  free(b->text.p);
  free(b->type_pool.p);
  free(b->type_map.p);
  free(b->type_map_entry.p);
  free(b->heap_types.p);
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
  ok = ok && put_table(d, LW_T_SECTION, &b->section, sizeof(lw_section));
  ok = ok && put_table(d, LW_T_OPAQUE, &b->opaque, sizeof(lw_opaque));
  ok = ok && put_table(d, LW_T_DEVIATION, &b->deviation, sizeof(lw_deviation));
  ok = ok && put_table(d, LW_T_HEAP, &b->heap, sizeof(lw_heap));
  ok = ok && put_table(d, LW_T_RECORD, &b->record, sizeof(lw_record));
  ok = ok && put_table(d, LW_T_ITEM, &b->item, sizeof(lw_item));
  ok = ok && put_table(d, LW_T_FAULT, &b->fault, sizeof(lw_fault));
  ok = ok && put_table(d, LW_T_TYPE, &b->type, sizeof(lw_type));
  ok = ok && put_table(d, LW_T_WORD, &b->word, sizeof(lw_word));
  ok = ok && put_table(d, LW_T_TEXT, &b->text, sizeof(lw_text));
  ok = ok && put_table(d, LW_T_TYPE_POOL, &b->type_pool, sizeof(lw_type_pool));
  ok = ok && put_table(d, LW_T_TYPE_MAP, &b->type_map, sizeof(lw_type_map));
  ok = ok && put_table(d, LW_T_TYPE_MAP_ENTRY, &b->type_map_entry, sizeof(lw_type_map_entry));
  ok = ok && put_table(d, LW_T_HEAP_TYPES, &b->heap_types, sizeof(lw_heap_types));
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
  return push(&b->fault, &f, sizeof f) ? LW_OK : LW_OUT_OF_MEMORY;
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
  if (!reserve(&b->record, half, sizeof(lw_record)) || !reserve(&b->item, half, sizeof(lw_item)) ||
      !reserve(&b->pool, len + LENGTH_WORD, 1) || !reserve(&b->deviation, 1, sizeof(lw_deviation)) ||
      !reserve(&b->heap, 1, sizeof(lw_heap)))
    return LW_OUT_OF_MEMORY;
  s->scopes.len = 0;
  if (!reserve(&s->scopes, half, sizeof(uint32_t))) return LW_OUT_OF_MEMORY;
  uint64_t records = b->record.len, items = b->item.len, used = b->pool.len, devs = b->deviation.len;
  lw_heap heap;
  lw_fault fault;
  uint32_t faulted = 0, state = 0;
  lw_spark_frame(body, len, row, (uint32_t)b->heap.len, b->record.p, b->record.cap, &records, b->item.p, b->item.cap,
                 &items, b->pool.p, b->pool.cap, &used, b->deviation.p, b->deviation.cap, &devs, s->scopes.p,
                 s->scopes.cap, &heap, &fault, &faulted, &state);
  if (state != BUILD_OK) return build_status(state);
  b->record.len = (size_t)records;
  b->item.len = (size_t)items;
  b->pool.len = (size_t)used;
  b->deviation.len = (size_t)devs;
  if (faulted && !push(&b->fault, &fault, sizeof fault)) return LW_OUT_OF_MEMORY;
  ((lw_section *)b->section.p)[row].body_table = LW_T_HEAP;
  ((lw_section *)b->section.p)[row].body = (uint32_t)b->heap.len;
  push(&b->heap, &heap, sizeof heap);
  return LW_OK;
}

static lw_status read_body(builder *b, scratch *s, const uint8_t *payload, size_t len, uint32_t row, uint32_t depth,
                           uint64_t *inflated_total) {
  lw_section *sec = &((lw_section *)b->section.p)[row];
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
      sec = &((lw_section *)b->section.p)[row];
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
    if ((st = add_fault(b, row, 0, REASON_HEAP_TOO_SHORT)) != LW_OK) return st;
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
        sec = &((lw_section *)b->section.p)[row];
        sec->body_table = LW_T_FILE;
        sec->body = (uint32_t)(b->inners.len - 1);
        if (in_pool) b->pool.len = pooled.at;
        return LW_OK;
      }
      if ((st = add_fault(b, row, 0, REASON_NESTED_FILE_REFUSED)) != LW_OK) return st;
    }
  }
  if (!in_pool && (st = add_pool(b, body, body_len, &pooled)) != LW_OK) return st;
  lw_opaque o = {pooled};
  sec = &((lw_section *)b->section.p)[row];
  sec->body_table = LW_T_OPAQUE;
  sec->body = (uint32_t)b->opaque.len;
  return push(&b->opaque, &o, sizeof o) ? LW_OK : LW_OUT_OF_MEMORY;
}

#define TAG_VCTP 0x56435450u
#define TAG_TM80 0x544d3830u
#define TAG_DTHP 0x44544850u

static lw_status convert(builder *b) {
  const lw_section *secs = b->section.p;
  const lw_opaque *ops = b->opaque.p;
  uint64_t total = 0, widest = 0;
  for (size_t r = 0; r < b->section.len; r++) {
    uint32_t tag = secs[r].tag;
    if (secs[r].body_table != LW_T_OPAQUE || (tag != TAG_VCTP && tag != TAG_TM80 && tag != TAG_DTHP)) continue;
    uint64_t len = ops[secs[r].body].bytes.len;
    total += len;
    if (len > widest) widest = len;
  }
  if (total == 0) return LW_OK;
  uint64_t types = total / 2 + 1, words = total / 2 + 1, texts = total + 1, sections = b->section.len + 1;
  size_t opaques = b->opaque.len + 1;
  if (!reserve(&b->type, types, sizeof(lw_type)) || !reserve(&b->word, words, sizeof(lw_word)) ||
      !reserve(&b->text, texts, sizeof(lw_text)) || !reserve(&b->deviation, types, sizeof(lw_deviation)) ||
      !reserve(&b->type_pool, sections, sizeof(lw_type_pool)) || !reserve(&b->type_map, sections, sizeof(lw_type_map)) ||
      !reserve(&b->type_map_entry, words, sizeof(lw_type_map_entry)) ||
      !reserve(&b->heap_types, sections, sizeof(lw_heap_types)) || !reserve(&b->fault, sections, sizeof(lw_fault)))
    return LW_OUT_OF_MEMORY;
  uint8_t *scratch = malloc((size_t)widest * 2 + 2 + opaques);
  uint32_t *w = malloc(((size_t)b->type.cap * 4 + opaques) * sizeof(uint32_t));
  lw_status st = LW_OUT_OF_MEMORY;
  if (scratch && w) {
    uint64_t opaque_count = b->opaque.len, type_count = b->type.len, word_count = b->word.len, text_count = b->text.len,
             dev_count = b->deviation.len, pool_count = b->type_pool.len, map_count = b->type_map.len,
             entry_count = b->type_map_entry.len, heap_types_count = b->heap_types.len, fault_count = b->fault.len;
    uint32_t state = 0, *pend_row = w, *pend_at = w + b->type.cap, *pend_end = pend_at + b->type.cap,
             *type_dev = pend_end + b->type.cap, *renumber = type_dev + b->type.cap;
    lw_spark_convert(b->section.p, b->section.len, b->opaque.p, &opaque_count, b->pool.p, b->pool.len, scratch,
                     scratch + widest + 1, widest + 1, b->type.p, b->type.cap, &type_count, b->word.p, b->word.cap,
                     &word_count, b->text.p, b->text.cap, &text_count, b->deviation.p, b->deviation.cap, &dev_count,
                     pend_row, pend_at, pend_end, type_dev, b->type_pool.p, b->type_pool.cap, &pool_count,
                     b->type_map.p, b->type_map.cap, &map_count, b->type_map_entry.p, b->type_map_entry.cap,
                     &entry_count, b->heap_types.p, b->heap_types.cap, &heap_types_count, b->fault.p, b->fault.cap,
                     &fault_count, scratch + 2 * widest + 2, renumber, &state);
    st = build_status(state);
    if (st == LW_OK) {
      b->opaque.len = opaque_count;
      b->type.len = type_count;
      b->word.len = word_count;
      b->text.len = text_count;
      b->deviation.len = dev_count;
      b->type_pool.len = pool_count;
      b->type_map.len = map_count;
      b->type_map_entry.len = entry_count;
      b->heap_types.len = heap_types_count;
      b->fault.len = fault_count;
    }
  }
  free(scratch);
  free(w);
  return st;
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
  if (!stored_at || !key || !reserve(&b.section, words, sizeof(lw_section)) ||
      !reserve(&b.deviation, DEVIATIONS_PER_SECTION * words + FILE_DEVIATIONS, sizeof(lw_deviation)) ||
      !reserve(&b.pool, len + HEADER_LEN, 1))
    goto done;
  uint32_t *stored_len = stored_at + words, *sec_rel = stored_len + words, *name_at = sec_rel + words,
           *order = name_at + words, *gap_dev = order + words, *word8_dev = gap_dev + words,
           *word16_dev = word8_dev + words, *by_name = word16_dev + words, *firsts = by_name + words;
  uint64_t devs = 0, used = 0;
  uint32_t file_devs[FILE_RULES];
  int64_t frame[FRAME_FIELDS];
  lw_spark_container(image, len, wrapper, &b.file, b.section.p, n, stored_at, stored_len, sec_rel, name_at, order, key,
                     b.deviation.p, b.deviation.cap, &devs, b.pool.p, b.pool.cap, &used, gap_dev, word8_dev,
                     word16_dev, by_name, firsts, file_devs, frame, &state);
  if (state != BUILD_OK) {
    st = build_status(state);
    goto done;
  }
  b.section.len = (size_t)n;
  b.deviation.len = (size_t)devs;
  b.pool.len = (size_t)used;
  uint64_t inflated_total = 0;
  st = LW_OK;
  for (uint32_t r = 0; r < n && st == LW_OK; r++)
    st = read_body(&b, &s, image + stored_at[r], stored_len[r], r, depth, &inflated_total);
  if (st == LW_OK) st = convert(&b);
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

static const lw_extent *extents_of(const lw_doc *doc, uint32_t *count);

LW_EXPORT const void *lw_rows(const lw_doc *doc, uint16_t table, uint32_t *count) {
  uint32_t n = 0;
  const void *rows = NULL;
  if (table < LW_T_COUNT_) {
    if (lw_describe(table)->layer == LW_CATALOGUE) {
      rows = lw_catalogue_rows(table, &n);
    } else if (doc && table == LW_T_EXTENT) {
      rows = extents_of(doc, &n);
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
    const uint8_t *p = lw_catalogue_pool(&n);
    if (len) *len = n;
    return n ? p : NULL;
  }
  size_t n = pool_len(doc);
  if (len) *len = n;
  return n ? doc->pool->bytes : NULL;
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
  pool_release(d->pool);
  inners_release(d->inners);
  free(d);
}

typedef struct emit_ext {
  vec bytes;
  uint32_t *at, *size;
  struct libdeflate_compressor *deflater;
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

static lw_status heap_bytes(const lw_doc *doc, uint32_t heap, uint32_t *scopes, uint8_t **body, size_t *len) {
  uint64_t total = 0;
  uint32_t state = 0;
  uint8_t none = 0;
  uint64_t records = count_of(doc, LW_T_RECORD);
  lw_spark_heap_body(heap, rows_of(doc, LW_T_HEAP), count_of(doc, LW_T_HEAP), rows_of(doc, LW_T_RECORD), records,
                     rows_of(doc, LW_T_ITEM), count_of(doc, LW_T_ITEM), rows_of(doc, LW_T_DEVIATION),
                     count_of(doc, LW_T_DEVIATION), pool_bytes(doc), pool_len(doc), scopes, records, &none, 0, &total,
                     &state);
  if (state != EMIT_TOO_SMALL && state != EMIT_OK) return emit_status(state);
  *body = malloc(total ? (size_t)total : 1);
  if (!*body) return LW_OUT_OF_MEMORY;
  lw_spark_heap_body(heap, rows_of(doc, LW_T_HEAP), count_of(doc, LW_T_HEAP), rows_of(doc, LW_T_RECORD), records,
                     rows_of(doc, LW_T_ITEM), count_of(doc, LW_T_ITEM), rows_of(doc, LW_T_DEVIATION),
                     count_of(doc, LW_T_DEVIATION), pool_bytes(doc), pool_len(doc), scopes, records, *body, total,
                     &total, &state);
  *len = (size_t)total;
  if (state != EMIT_OK) {
    free(*body);
    *body = NULL;
    return emit_status(state);
  }
  return LW_OK;
}

static lw_status typed_bytes(const lw_doc *doc, uint32_t row, uint32_t *type_dev, uint8_t **body, size_t *len) {
  uint64_t total = 0;
  uint32_t state = 0;
  uint8_t none = 0;
  lw_spark_typed_body(&((const lw_section *)rows_of(doc, LW_T_SECTION))[row], TYPED_ROWS(doc), type_dev,
                      rows_of(doc, LW_T_DEVIATION), count_of(doc, LW_T_DEVIATION), pool_bytes(doc), pool_len(doc), &none, 0, &total, &state);
  if (state != EMIT_TOO_SMALL && state != EMIT_OK) return emit_status(state);
  *body = malloc(total ? (size_t)total : 1);
  if (!*body) return LW_OUT_OF_MEMORY;
  lw_spark_typed_body(&((const lw_section *)rows_of(doc, LW_T_SECTION))[row], TYPED_ROWS(doc), type_dev,
                      rows_of(doc, LW_T_DEVIATION), count_of(doc, LW_T_DEVIATION), pool_bytes(doc), pool_len(doc), *body, total, &total, &state);
  *len = (size_t)total;
  if (state != EMIT_OK) {
    free(*body);
    *body = NULL;
    return emit_status(state);
  }
  return LW_OK;
}

static lw_status external(const lw_doc *doc, lw_emit_form form, emit_ext *e, uint32_t *scopes, uint32_t *type_dev) {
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
      uint8_t *body = emit_owned(doc->inners->docs[s->body], form, &len, &st);
      if (!body) return st;
      st = compress ? envelope(e, body, len, r) : raw_ext(e, body, len, r);
      free(body);
    } else if (!compress) {
      continue;
    } else if (s->body_table == LW_T_HEAP) {
      uint8_t *body = NULL;
      size_t len = 0;
      st = heap_bytes(doc, s->body, scopes, &body, &len);
      if (st == LW_OK) st = envelope(e, body, len, r);
      free(body);
    } else if (s->body_table == LW_T_TYPE_POOL || s->body_table == LW_T_TYPE_MAP || s->body_table == LW_T_HEAP_TYPES) {
      uint8_t *body = NULL;
      size_t len = 0;
      st = typed_bytes(doc, r, type_dev, &body, &len);
      if (st == LW_OK) st = envelope(e, body, len, r);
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
  lw_status st = external(doc, form, &e, scopes, type_dev);
  if (st == LW_OK) {
    static uint8_t none = 0;
    uint64_t total = 0;
    uint32_t state = 0;
    uint32_t file_devs[FILE_RULES];
    int64_t frame[FRAME_FIELDS];
    if (!out) cap = 0;
    lw_spark_emit(rows_of(doc, LW_T_FILE), rows_of(doc, LW_T_SECTION), n, rows_of(doc, LW_T_DEVIATION),
                  count_of(doc, LW_T_DEVIATION), rows_of(doc, LW_T_HEAP), h, rows_of(doc, LW_T_RECORD), records,
                  rows_of(doc, LW_T_ITEM), count_of(doc, LW_T_ITEM), rows_of(doc, LW_T_OPAQUE),
                  count_of(doc, LW_T_OPAQUE), rows_of(doc, LW_T_TYPE), count_of(doc, LW_T_TYPE), rows_of(doc, LW_T_WORD),
                  count_of(doc, LW_T_WORD), rows_of(doc, LW_T_TEXT), count_of(doc, LW_T_TEXT),
                  rows_of(doc, LW_T_TYPE_POOL), count_of(doc, LW_T_TYPE_POOL), rows_of(doc, LW_T_TYPE_MAP),
                  count_of(doc, LW_T_TYPE_MAP), rows_of(doc, LW_T_TYPE_MAP_ENTRY), count_of(doc, LW_T_TYPE_MAP_ENTRY),
                  rows_of(doc, LW_T_HEAP_TYPES), count_of(doc, LW_T_HEAP_TYPES), type_dev, pool_bytes(doc), pool_len(doc), e.bytes.p ? e.bytes.p : &none,
                  e.bytes.len, e.at, e.size, order, by_name, names, sec_rels, gap_dev, word8_dev, word16_dev, payloads,
                  heap_dev, firsts, scopes, records, out ? out : &none, cap > UINT32_MAX ? UINT32_MAX : cap, file_devs,
                  frame, &total, &state);
    st = emit_status(state);
    if ((st == LW_OK || st == LW_BUFFER_TOO_SMALL) && len) *len = (size_t)total;
  }
  libdeflate_free_compressor(e.deflater);
  free(e.bytes.p);
  free(w);
  return st;
}

enum { EXTENT_SECTION_WORDS = 12, EXTENT_FILE_MARKS = 8, EXTENT_SECTION_MARKS = 5, EXTENT_HEAP_MARKS = 2 };

static block *compute_extents(const lw_doc *doc) {
  uint32_t n = count_of(doc, LW_T_SECTION), h = count_of(doc, LW_T_HEAP), records = count_of(doc, LW_T_RECORD),
           items = count_of(doc, LW_T_ITEM);
  size_t words = (size_t)n * EXTENT_SECTION_WORDS + BLOCK_FIRSTS_END + h + records + count_of(doc, LW_T_TYPE) + 1;
  uint64_t cap = EXTENT_FILE_MARKS + (uint64_t)EXTENT_SECTION_MARKS * n + (uint64_t)EXTENT_HEAP_MARKS * h + records + items +
                 (uint64_t)count_of(doc, LW_T_TYPE) + count_of(doc, LW_T_WORD) + count_of(doc, LW_T_TEXT) +
                 count_of(doc, LW_T_TYPE_MAP_ENTRY) + 2 * (uint64_t)count_of(doc, LW_T_TYPE_POOL) +
                 count_of(doc, LW_T_TYPE_MAP) + count_of(doc, LW_T_HEAP_TYPES) + count_of(doc, LW_T_DEVIATION);
  uint32_t *w = malloc(words * sizeof *w);
  lw_extent *marks = malloc((size_t)cap * sizeof *marks);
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
    if (external(doc, LW_EMIT_INFLATED, &e, scopes, type_dev) == LW_OK) {
      uint64_t count = 0;
      uint32_t state = 0;
      lw_spark_extents(rows_of(doc, LW_T_SECTION), n, rows_of(doc, LW_T_DEVIATION), count_of(doc, LW_T_DEVIATION),
                       rows_of(doc, LW_T_HEAP), h, rows_of(doc, LW_T_RECORD), records, rows_of(doc, LW_T_ITEM), items,
                       rows_of(doc, LW_T_OPAQUE), count_of(doc, LW_T_OPAQUE), rows_of(doc, LW_T_TYPE), count_of(doc, LW_T_TYPE), rows_of(doc, LW_T_WORD),
                  count_of(doc, LW_T_WORD), rows_of(doc, LW_T_TEXT), count_of(doc, LW_T_TEXT),
                  rows_of(doc, LW_T_TYPE_POOL), count_of(doc, LW_T_TYPE_POOL), rows_of(doc, LW_T_TYPE_MAP),
                  count_of(doc, LW_T_TYPE_MAP), rows_of(doc, LW_T_TYPE_MAP_ENTRY), count_of(doc, LW_T_TYPE_MAP_ENTRY),
                  rows_of(doc, LW_T_HEAP_TYPES), count_of(doc, LW_T_HEAP_TYPES), type_dev, pool_bytes(doc),
                       pool_len(doc), e.size, order, by_name, names, gap_dev,
                       word8_dev, word16_dev, payloads, heap_dev, sec_rels, firsts, scopes, records, marks, cap, &count,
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
          if (v != LW_NONE && v >= count_of(d, f->refers)) rule = RULE_ROW_RANGE;
        } else if (f->type == LW_ROWS) {
          uint64_t first = field_word(row, f->offset), count = field_word(row, f->offset + sizeof(uint32_t));
          if (first + count > count_of(d, f->refers)) rule = RULE_ROW_RANGE;
        } else if (f->type == LW_SPAN || f->type == LW_UNDECODED || f->type == LW_TEXT) {
          uint64_t at = field_word(row, f->offset), len = field_word(row, f->offset + sizeof(uint32_t));
          if (at + len > pool) rule = RULE_SPAN_RANGE;
        } else if (f->type == LW_TABLE) {
          uint16_t v;
          memcpy(&v, row + f->offset, sizeof v);
          if (v >= LW_T_COUNT_) rule = RULE_TABLE_CODE;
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
                      rows_of(d, LW_T_RECORD), r, rows_of(d, LW_T_ITEM), count_of(d, LW_T_ITEM),
                      count_of(d, LW_T_TYPE), count_of(d, LW_T_LINK_LIST), pool_bytes(d), pool_len(d), words,
                      key, flags, flags + n, flags + 2 * n, flags + 3 * n, flags + 3 * n + h, flags + 3 * n + h + o,
                      words + widest, &is_refused, why);
    *refused = is_refused != 0;
    st = LW_OK;
  }
  if (st == LW_OK && !*refused) {
    uint64_t owners = (uint64_t)count_of(d, LW_T_TYPE_POOL) + count_of(d, LW_T_TYPE_MAP) + count_of(d, LW_T_HEAP_TYPES);
    uint8_t *owned = malloc((size_t)owners + 1);
    uint32_t *type_dev = malloc(((size_t)count_of(d, LW_T_TYPE) + 1) * sizeof *type_dev);
    if (owned && type_dev) {
      uint32_t is_refused = 0;
      lw_spark_validate_typed(rows_of(d, LW_T_SECTION), n, rows_of(d, LW_T_DEVIATION), m, TYPED_ROWS(d),
                              pool_bytes(d), pool_len(d), owned, type_dev, &is_refused, why);
      *refused = is_refused != 0;
    } else {
      st = LW_OUT_OF_MEMORY;
    }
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
