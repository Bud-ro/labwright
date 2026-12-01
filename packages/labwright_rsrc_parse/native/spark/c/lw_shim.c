#include <limits.h>
#include <stdint.h>
#include <stdlib.h>

#ifdef LW_LIBDEFLATE
#include <libdeflate.h>
#else
#include <zlib.h>
#endif

#include "labwright_rsrc.h"
#include "lw_api.h"

#define LW_EXPORT __attribute__((visibility("default")))
#define LW_SHIM_MAX_COUNT ((uint64_t)1 << 62)
#define LW_SHIM_FAILED (-1)
#define LW_SHIM_OUT_OF_MEMORY (-2)
#define LW_SHIM_ROW_ALIGNMENT 16u
#define LW_SHIM_MAX_WALKS 4
#define LW_SHIM_MAX_WRITES 2
#define LW_SHIM_DEFLATE_LEVEL 6

extern void lw_spark_sizes(uint64_t *output);
extern void lw_spark_parse_measure(const uint8_t *file, uint64_t file_count, uint64_t *output);
extern void lw_spark_parse_build(const uint8_t *file, uint64_t file_count, void *rows, uint64_t rows_count,
                                 uint8_t *inflated, uint64_t inflated_count, uint64_t *output);
extern void lw_spark_sections_build(const uint8_t *file, uint64_t file_count, const uint8_t *inflated,
                                    uint64_t inflated_count, const lw_loose_section *loose, uint64_t loose_count,
                                    void *rows, uint64_t rows_count, uint64_t *output);
extern void lw_spark_heap_sizes(uint64_t *sizes);
extern void lw_spark_heap_estimate(uint64_t file_length, const void *rows, uint64_t rows_count,
                                   uint64_t inflated_length, uint64_t *needed);
extern void lw_spark_block_capacity(const uint8_t *file, uint64_t file_count, const void *rows, uint64_t rows_count,
                                    uint64_t inflated_length, uint64_t has_container, const uint64_t *capacities,
                                    uint64_t *output);
extern void lw_spark_heap_walk(const uint8_t *file, uint64_t file_count, const void *rows, uint64_t rows_count,
                               const uint8_t *inflated, uint64_t inflated_count, uint64_t inflated_length,
                               uint64_t has_container, uint64_t walk_heaps, void *stack, uint64_t stack_count,
                               void *heaps, uint64_t heaps_count, void *objects, uint64_t objects_count,
                               void *bounds, uint64_t bounds_count, void *colors, uint64_t colors_count,
                               void *details, uint64_t details_count, void *refs, uint64_t refs_count,
                               void *text_runs, uint64_t text_runs_count, void *items, uint64_t items_count,
                               void *selector_ranges,
                               uint64_t selector_ranges_count, void *selector_strings,
                               uint64_t selector_strings_count, void *plot_names, uint64_t plot_names_count,
                               void *plot_colors, uint64_t plot_colors_count, void *constants,
                               uint64_t constants_count, void *frame_rows, uint64_t frame_rows_count, void *signals,
                               uint64_t signals_count, void *primitives, uint64_t primitives_count, void *calls,
                               uint64_t calls_count, void *numerics, uint64_t numerics_count, void *graphs,
                               uint64_t graphs_count, uint8_t *strings, uint64_t strings_count, void *ref_source,
                               uint64_t ref_source_count, void *plot_name_source, uint64_t plot_name_source_count,
                               void *plot_color_source, uint64_t plot_color_source_count, uint8_t *block,
                               uint64_t block_count, uint64_t *needed, uint64_t *output);
extern void lw_spark_emit_open(const uint8_t *doc, uint64_t doc_count, const lw_edit *edits, uint64_t edits_count,
                               const uint8_t *payloads, uint64_t payloads_count, uint64_t *output);
extern void lw_spark_emit_measure(const uint8_t *file, uint64_t file_count, const lw_edit *edits,
                                  uint64_t edits_count, uint64_t sections, uint64_t payloads_length, uint64_t *output);
extern void lw_spark_emit_write(const uint8_t *file, uint64_t file_count, const uint32_t *sec_rels,
                                uint64_t sec_rels_count, const lw_edit *edits, uint64_t edits_count,
                                const uint8_t *payloads, uint64_t payloads_count, uint64_t flags, void *sorted,
                                uint64_t sorted_count, void *order, uint64_t order_count, void *edit_plans,
                                uint64_t edit_plans_count, void *descriptors, uint64_t descriptors_count,
                                uint8_t *deflated, uint64_t deflated_count, void *pieces, uint64_t pieces_count,
                                uint8_t *block, uint64_t block_count, uint64_t *output);

static void *lw_allocate(uint64_t count, uint64_t size) {
  if (size != 0 && count > SIZE_MAX / size) return NULL;
  const size_t bytes = (size_t)(count * size);
  return malloc(bytes != 0 ? bytes : 1);
}

static void *lw_fitted(void *block, uint64_t capacity, uint64_t size) {
  if (size == 0 || size >= capacity) return block;
  void *fitted = realloc(block, (size_t)size);
  return fitted != NULL ? fitted : block;
}

static lw_status lw_finish(const uint64_t *slots, lw_status status, uint64_t *detail) {
  if (detail != NULL) *detail = status == (lw_status)slots[LW_SLOT_STATUS] ? slots[LW_SLOT_DETAIL] : 0;
  return status;
}

static lw_status lw_refuse(uint64_t *slots, lw_fault fault) {
  slots[LW_SLOT_STATUS] = LW_INTERNAL_FAULT;
  slots[LW_SLOT_DETAIL] = fault;
  return LW_INTERNAL_FAULT;
}

#ifdef LW_LIBDEFLATE

typedef struct lw_inflater {
  struct libdeflate_decompressor *state;
} lw_inflater;

static int lw_inflater_ready(lw_inflater *inflater) {
  if (inflater->state == NULL) inflater->state = libdeflate_alloc_decompressor();
  return inflater->state != NULL;
}

static void lw_inflater_close(lw_inflater *inflater) {
  if (inflater->state != NULL) libdeflate_free_decompressor(inflater->state);
  inflater->state = NULL;
}

static int64_t lw_inflater_run(lw_inflater *inflater, const uint8_t *source, size_t source_length, uint8_t *target,
                               size_t target_length) {
  size_t written = 0;
  const enum libdeflate_result code =
      libdeflate_zlib_decompress(inflater->state, source, source_length, target, target_length, &written);
  return code == LIBDEFLATE_SUCCESS ? (int64_t)written : LW_SHIM_FAILED;
}

void lw_shim_deflate(const uint8_t *source, int64_t source_at, int64_t source_length, uint8_t *target,
                     int64_t target_at, int64_t target_capacity, int64_t *produced) {
  struct libdeflate_compressor *deflater = libdeflate_alloc_compressor(LW_SHIM_DEFLATE_LEVEL);
  *produced = LW_SHIM_OUT_OF_MEMORY;
  if (deflater == NULL) return;
  const size_t length = libdeflate_zlib_compress(deflater, source + source_at, (size_t)source_length,
                                                 target + target_at, (size_t)target_capacity);
  libdeflate_free_compressor(deflater);
  *produced = length != 0 ? (int64_t)length : LW_SHIM_FAILED;
}

int64_t lw_shim_deflate_bound(int64_t source_length) {
  return (int64_t)libdeflate_zlib_compress_bound(NULL, (size_t)source_length);
}

#else

typedef struct lw_inflater {
  z_stream state;
} lw_inflater;

static int lw_inflater_ready(lw_inflater *inflater) {
  if (inflater->state.state != NULL) return inflateReset(&inflater->state) == Z_OK;
  return inflateInit2(&inflater->state, MAX_WBITS) == Z_OK;
}

static void lw_inflater_close(lw_inflater *inflater) {
  if (inflater->state.state != NULL) inflateEnd(&inflater->state);
  inflater->state.state = NULL;
}

static int64_t lw_inflater_run(lw_inflater *inflater, const uint8_t *source, size_t source_length, uint8_t *target,
                               size_t target_length) {
  z_stream *stream = &inflater->state;
  stream->next_in = (Bytef *)source;
  stream->avail_in = (uInt)source_length;
  stream->next_out = target;
  stream->avail_out = (uInt)target_length;
  const int code = inflate(stream, Z_FINISH);
  if (code == Z_STREAM_END) return (int64_t)stream->total_out;
  return code == Z_MEM_ERROR ? LW_SHIM_OUT_OF_MEMORY : LW_SHIM_FAILED;
}

void lw_shim_deflate(const uint8_t *source, int64_t source_at, int64_t source_length, uint8_t *target,
                     int64_t target_at, int64_t target_capacity, int64_t *produced) {
  uLongf length = (uLongf)target_capacity;
  const int code = compress2(target + target_at, &length, source + source_at, (uLong)source_length,
                             LW_SHIM_DEFLATE_LEVEL);
  *produced = code == Z_OK ? (int64_t)length : code == Z_MEM_ERROR ? LW_SHIM_OUT_OF_MEMORY : LW_SHIM_FAILED;
}

int64_t lw_shim_deflate_bound(int64_t source_length) { return (int64_t)compressBound((uLong)source_length); }

#endif

static _Thread_local lw_inflater *lw_shared_inflater;

void lw_shim_inflate(const uint8_t *source, int64_t source_at, int64_t source_length, uint8_t *target,
                     int64_t target_at, int64_t target_length, int64_t *produced) {
  lw_inflater own = {0};
  lw_inflater *inflater = lw_shared_inflater != NULL ? lw_shared_inflater : &own;
  uint8_t unused = 0;
  *produced = LW_SHIM_FAILED;
  if (source_length > UINT_MAX || target_length > UINT_MAX) return;
  if (!lw_inflater_ready(inflater)) {
    *produced = LW_SHIM_OUT_OF_MEMORY;
  } else {
    *produced = lw_inflater_run(inflater, source + source_at, (size_t)source_length,
                                target_length != 0 ? target + target_at : &unused, (size_t)target_length);
  }
  if (inflater == &own) lw_inflater_close(&own);
}

typedef struct lw_scratch {
  void *arena;
  uint8_t *data[LW_SCRATCH_COUNT];
  uint64_t capacity[LW_SCRATCH_COUNT];
  uint64_t needed[LW_SCRATCH_COUNT];
  uint64_t size[LW_SCRATCH_COUNT];
  uint64_t count[LW_SCRATCH_COUNT];
} lw_scratch;

#define LW_TABLE(scratch, which) (scratch)->data[which], (scratch)->count[which]

static void lw_scratch_start(lw_scratch *scratch) {
  scratch->arena = NULL;
  for (int i = 0; i < LW_SCRATCH_COUNT; i++) {
    scratch->data[i] = NULL;
    scratch->capacity[i] = 0;
    scratch->needed[i] = 0;
    scratch->count[i] = 0;
  }
}

static int lw_scratch_reserve(lw_scratch *scratch) {
  uint64_t at[LW_SCRATCH_COUNT];
  uint64_t total = 0;
  for (int i = 0; i < LW_SCRATCH_COUNT; i++) {
    const uint64_t size = scratch->size[i];
    if (size == 0 || scratch->capacity[i] > (LW_SHIM_MAX_COUNT - LW_SHIM_ROW_ALIGNMENT) / size) return 0;
    const uint64_t bytes = (scratch->capacity[i] * size + LW_SHIM_ROW_ALIGNMENT - 1) / LW_SHIM_ROW_ALIGNMENT *
                           LW_SHIM_ROW_ALIGNMENT;
    if (bytes > LW_SHIM_MAX_COUNT - total) return 0;
    at[i] = total;
    total += bytes;
  }
  free(scratch->arena);
  scratch->arena = lw_allocate(total, 1);
  if (scratch->arena == NULL) return 0;
  for (int i = 0; i < LW_SCRATCH_COUNT; i++) {
    scratch->data[i] = (uint8_t *)scratch->arena + at[i];
    scratch->count[i] = scratch->capacity[i];
  }
  return 1;
}

static lw_status lw_walk(const uint8_t *file, uint64_t file_count, const void *rows, uint64_t rows_count,
                         const uint8_t *inflated, uint64_t inflated_count, uint64_t inflated_length,
                         uint64_t has_container, uint64_t walk_heaps, uint64_t *slots, lw_scratch *scratch,
                         lw_doc **out) {
  uint64_t block_capacity = 0;
  lw_spark_heap_sizes(scratch->size);
  if (walk_heaps != 0) lw_spark_heap_estimate(file_count, rows, rows_count, inflated_length, scratch->capacity);
  for (int walk = 0; walk < LW_SHIM_MAX_WALKS; walk++) {
    if (!lw_scratch_reserve(scratch)) return LW_OUT_OF_MEMORY;
    lw_spark_block_capacity(file, file_count, rows, rows_count, inflated_length, has_container, scratch->capacity,
                            slots);
    if (slots[LW_SLOT_STATUS] != LW_OK) return (lw_status)slots[LW_SLOT_STATUS];
    if (slots[LW_SLOT_BLOCK_SIZE] > block_capacity) block_capacity = slots[LW_SLOT_BLOCK_SIZE];
    uint8_t *block = lw_allocate(block_capacity, 1);
    if (block == NULL) return LW_OUT_OF_MEMORY;
    lw_spark_heap_walk(file, file_count, rows, rows_count, inflated, inflated_count, inflated_length,
                       has_container, walk_heaps, LW_TABLE(scratch, LW_SCRATCH_STACK),
                       LW_TABLE(scratch, LW_SCRATCH_HEAP), LW_TABLE(scratch, LW_SCRATCH_OBJECT),
                       LW_TABLE(scratch, LW_SCRATCH_BOUNDS), LW_TABLE(scratch, LW_SCRATCH_COLOR),
                       LW_TABLE(scratch, LW_SCRATCH_DETAIL), LW_TABLE(scratch, LW_SCRATCH_REF),
                       LW_TABLE(scratch, LW_SCRATCH_TEXT_RUN), LW_TABLE(scratch, LW_SCRATCH_ITEM),
                       LW_TABLE(scratch, LW_SCRATCH_SELECTOR_RANGE), LW_TABLE(scratch, LW_SCRATCH_SELECTOR_STRING),
                       LW_TABLE(scratch, LW_SCRATCH_PLOT_NAME), LW_TABLE(scratch, LW_SCRATCH_PLOT_COLOR),
                       LW_TABLE(scratch, LW_SCRATCH_CONSTANT), LW_TABLE(scratch, LW_SCRATCH_FRAMES),
                       LW_TABLE(scratch, LW_SCRATCH_SIGNAL), LW_TABLE(scratch, LW_SCRATCH_PRIMITIVE),
                       LW_TABLE(scratch, LW_SCRATCH_FOREIGN_CALL), LW_TABLE(scratch, LW_SCRATCH_NUMERIC_RANGE),
                       LW_TABLE(scratch, LW_SCRATCH_GRAPH), LW_TABLE(scratch, LW_SCRATCH_STRINGS),
                       LW_TABLE(scratch, LW_SCRATCH_REF_SOURCE), LW_TABLE(scratch, LW_SCRATCH_PLOT_NAME_SOURCE),
                       LW_TABLE(scratch, LW_SCRATCH_PLOT_COLOR_SOURCE), block, block_capacity, scratch->needed,
                       slots);
    if (slots[LW_SLOT_STATUS] == LW_OK && slots[LW_SLOT_DONE] != 0) {
      *out = (lw_doc *)lw_fitted(block, block_capacity, slots[LW_SLOT_BLOCK_SIZE]);
      return LW_OK;
    }
    free(block);
    if (slots[LW_SLOT_STATUS] != LW_OK) return (lw_status)slots[LW_SLOT_STATUS];
    if (slots[LW_SLOT_BLOCK_SIZE] > block_capacity) block_capacity = slots[LW_SLOT_BLOCK_SIZE];
    for (int i = 0; i < LW_SCRATCH_COUNT; i++) {
      if (scratch->needed[i] > scratch->capacity[i]) scratch->capacity[i] = scratch->needed[i];
    }
  }
  return lw_refuse(slots, LW_FAULT_WALKS_EXHAUSTED);
}

LW_EXPORT lw_status lw_parse(const uint8_t *bytes, size_t len, uint32_t flags, lw_doc **out, uint64_t *detail) {
  uint64_t slots[LW_SLOT_COUNT] = {0};
  lw_scratch scratch;
  *out = NULL;
  if (len > LW_SHIM_MAX_COUNT) return lw_finish(slots, LW_TOO_LARGE, detail);
  lw_spark_sizes(slots);
  lw_spark_parse_measure(bytes, len, slots);
  if (slots[LW_SLOT_STATUS] != LW_OK) return lw_finish(slots, (lw_status)slots[LW_SLOT_STATUS], detail);
  const uint64_t rows_count = slots[LW_SLOT_SECTION_ROWS];
  const uint64_t inflated_count = slots[LW_SLOT_INFLATED_CAPACITY];
  void *rows = lw_allocate(rows_count, slots[LW_SLOT_SECTION_ROW_SIZE]);
  uint8_t *inflated = lw_allocate(inflated_count, 1);
  lw_status status = LW_OUT_OF_MEMORY;
  lw_scratch_start(&scratch);
  if (rows != NULL && inflated != NULL) {
    lw_inflater inflater = {0};
    lw_shared_inflater = &inflater;
    lw_spark_parse_build(bytes, len, rows, rows_count, inflated, inflated_count, slots);
    lw_shared_inflater = NULL;
    lw_inflater_close(&inflater);
    status = (lw_status)slots[LW_SLOT_STATUS];
    const uint64_t inflated_length = slots[LW_SLOT_INFLATED_LENGTH];
    if (status == LW_OK) {
      status = lw_walk(bytes, len, rows, rows_count, inflated, inflated_count, inflated_length, 1,
                       flags & LW_PARSE_HEAPS, slots, &scratch, out);
    }
  }
  free(scratch.arena);
  free(rows);
  free(inflated);
  return lw_finish(slots, status, detail);
}

LW_EXPORT lw_status lw_parse_sections(const uint8_t *file, size_t file_len, const uint8_t *inflated,
                                      size_t inflated_len, const lw_loose_section *sections, size_t n,
                                      uint32_t flags, lw_doc **out, uint64_t *detail) {
  uint64_t slots[LW_SLOT_COUNT] = {0};
  lw_scratch scratch;
  *out = NULL;
  if (file_len > LW_SHIM_MAX_COUNT || inflated_len > LW_SHIM_MAX_COUNT || n > LW_SHIM_MAX_COUNT) {
    return lw_finish(slots, LW_TOO_LARGE, detail);
  }
  lw_spark_sizes(slots);
  void *rows = lw_allocate(n, slots[LW_SLOT_SECTION_ROW_SIZE]);
  lw_status status = LW_OUT_OF_MEMORY;
  lw_scratch_start(&scratch);
  if (rows != NULL) {
    lw_spark_sections_build(file, file_len, inflated, inflated_len, sections, n, rows, n, slots);
    status = (lw_status)slots[LW_SLOT_STATUS];
    if (status == LW_OK) {
      status = lw_walk(file, file_len, rows, n, inflated, inflated_len, inflated_len, 0, flags & LW_PARSE_HEAPS,
                       slots, &scratch, out);
    }
  }
  free(scratch.arena);
  free(rows);
  return lw_finish(slots, status, detail);
}

LW_EXPORT lw_status lw_emit(const lw_doc *doc, const lw_edit *edits, size_t n, const uint8_t *payloads,
                            size_t payloads_len, uint32_t flags, lw_bytes **out, uint64_t *detail) {
  uint64_t slots[LW_SLOT_COUNT] = {0};
  *out = NULL;
  if (doc->size > LW_SHIM_MAX_COUNT || n > LW_SHIM_MAX_COUNT || payloads_len > LW_SHIM_MAX_COUNT) {
    return lw_finish(slots, LW_TOO_LARGE, detail);
  }
  lw_spark_sizes(slots);
  lw_spark_emit_open((const uint8_t *)doc, doc->size, edits, n, payloads, payloads_len, slots);
  if (slots[LW_SLOT_STATUS] != LW_OK) return lw_finish(slots, (lw_status)slots[LW_SLOT_STATUS], detail);
  const uint64_t file_count = slots[LW_SLOT_FILE_LENGTH];
  const uint64_t sections_count = slots[LW_SLOT_SECTIONS];
  const uint8_t *file = (const uint8_t *)doc + slots[LW_SLOT_FILE_AT];
  const uint32_t *sec_rels = (const uint32_t *)((const uint8_t *)doc + slots[LW_SLOT_SEC_RELS_AT]);
  lw_spark_emit_measure(file, file_count, edits, n, sections_count, payloads_len, slots);
  if (slots[LW_SLOT_STATUS] != LW_OK) return lw_finish(slots, (lw_status)slots[LW_SLOT_STATUS], detail);
  const uint64_t descriptor_count = slots[LW_SLOT_DESCRIPTOR_COUNT];
  const uint64_t deflated_count = slots[LW_SLOT_DEFLATE_CAPACITY];
  const uint64_t segment_capacity = slots[LW_SLOT_SEGMENT_CAPACITY];
  uint64_t block_capacity = slots[LW_SLOT_BLOCK_CAPACITY];
  void *sorted = lw_allocate(sections_count, slots[LW_SLOT_PAIR_SIZE]);
  void *order = lw_allocate(n, slots[LW_SLOT_PAIR_SIZE]);
  void *plans = lw_allocate(n, slots[LW_SLOT_PLAN_SIZE]);
  void *descriptors = lw_allocate(descriptor_count, slots[LW_SLOT_PAIR_SIZE]);
  uint8_t *deflated = lw_allocate(deflated_count, 1);
  void *segments = lw_allocate(segment_capacity, slots[LW_SLOT_SEGMENT_SIZE]);
  lw_status status = LW_OUT_OF_MEMORY;
  if (sorted != NULL && order != NULL && plans != NULL && descriptors != NULL && deflated != NULL &&
      segments != NULL) {
    for (int write = 0; write < LW_SHIM_MAX_WRITES; write++) {
      uint8_t *block = lw_allocate(block_capacity, 1);
      status = LW_OUT_OF_MEMORY;
      if (block == NULL) break;
      lw_spark_emit_write(file, file_count, sec_rels, sections_count, edits, n, payloads, payloads_len, flags, sorted,
                          sections_count, order, n, plans, n, descriptors, descriptor_count, deflated, deflated_count,
                          segments, segment_capacity, block, block_capacity, slots);
      status = (lw_status)slots[LW_SLOT_STATUS];
      if (status == LW_OK && slots[LW_SLOT_DONE] != 0) {
        *out = (lw_bytes *)lw_fitted(block, block_capacity, slots[LW_SLOT_BLOCK_SIZE]);
        break;
      }
      free(block);
      if (status != LW_OK) break;
      status = lw_refuse(slots, LW_FAULT_WRITES_EXHAUSTED);
      if (slots[LW_SLOT_BLOCK_SIZE] <= block_capacity) break;
      block_capacity = slots[LW_SLOT_BLOCK_SIZE];
    }
  }
  free(sorted);
  free(order);
  free(plans);
  free(descriptors);
  free(deflated);
  free(segments);
  return lw_finish(slots, status, detail);
}

LW_EXPORT void lw_free(void *block) { free(block); }
