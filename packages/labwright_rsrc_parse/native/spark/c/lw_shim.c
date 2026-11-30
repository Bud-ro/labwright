#include <limits.h>
#include <stdint.h>
#include <stdlib.h>
#include <zlib.h>

#include "labwright_rsrc.h"

#define LW_EXPORT __attribute__((visibility("default")))
#define LW_SHIM_MAX_COUNT ((uint64_t)1 << 62)
#define LW_SHIM_FAILED (-1)
#define LW_SHIM_OUT_OF_MEMORY (-2)

enum {
  LW_SLOT_STATUS,
  LW_SLOT_DETAIL,
  LW_SLOT_SECTION_ROWS,
  LW_SLOT_INFLATED_CAPACITY,
  LW_SLOT_INFLATED_LENGTH,
  LW_SLOT_BLOCK_SIZE,
  LW_SLOT_FILE_AT,
  LW_SLOT_FILE_LENGTH,
  LW_SLOT_SEC_RELS_AT,
  LW_SLOT_OWN_SECTIONS,
  LW_SLOT_DESCRIPTOR_COUNT,
  LW_SLOT_DEFLATE_CAPACITY,
  LW_SLOT_DONE,
  LW_SLOT_SECTION_ROW_SIZE,
  LW_SLOT_PAIR_SIZE,
  LW_SLOT_PLAN_SIZE,
  LW_SLOT_SEGMENT_SIZE,
  LW_SLOT_SEGMENT_CAPACITY,
  LW_SLOT_SEGMENT_COUNT,
  LW_SLOT_COUNT
};

typedef struct lw_bounds {
  int64_t first;
  int64_t last;
} lw_bounds;

typedef struct lw_array {
  void *data;
  const lw_bounds *bounds;
} lw_array;

extern void lw_spark_sizes(lw_array output);
extern void lw_spark_parse_measure(lw_array file, lw_array output);
extern void lw_spark_parse_build(lw_array file, lw_array rows, lw_array inflated, lw_array output);
extern void lw_spark_sections_build(lw_array file, lw_array inflated, lw_array loose, lw_array rows, lw_array output);
extern void lw_spark_seal(lw_array file, lw_array rows, lw_array inflated, uint64_t inflated_length,
                          uint64_t has_container, lw_array block, lw_array output);
extern void lw_spark_emit_open(lw_array doc, lw_array edits, lw_array payloads, lw_array output);
extern void lw_spark_emit_measure(lw_array file, lw_array edits, lw_array output);
extern void lw_spark_emit_plan(lw_array file, lw_array sec_rels, lw_array edits, lw_array payloads, uint64_t flags,
                               lw_array sorted, lw_array order, lw_array plans, lw_array descriptors,
                               lw_array deflated, lw_array segments, lw_array output);
extern void lw_spark_emit_fill(lw_array file, lw_array payloads, lw_array descriptors, lw_array deflated,
                               lw_array segments, lw_array block, lw_array output);

static lw_bounds lw_span(uint64_t count) { return (lw_bounds){0, (int64_t)count - 1}; }

static lw_array lw_view(const void *data, const lw_bounds *bounds) { return (lw_array){(void *)data, bounds}; }

static void *lw_allocate(uint64_t count, uint64_t size) {
  if (size != 0 && count > SIZE_MAX / size) return NULL;
  const size_t bytes = (size_t)(count * size);
  return malloc(bytes != 0 ? bytes : 1);
}

static lw_status lw_finish(const uint64_t *slots, lw_status status, uint64_t *detail) {
  if (detail != NULL) *detail = status == (lw_status)slots[LW_SLOT_STATUS] ? slots[LW_SLOT_DETAIL] : 0;
  return status;
}

void lw_shim_inflate(const uint8_t *source, int64_t source_at, int64_t source_length, uint8_t *target,
                     int64_t target_at, int64_t target_length, int64_t *produced) {
  z_stream stream = {0};
  uint8_t unused = 0;
  *produced = LW_SHIM_FAILED;
  if (source_length > UINT_MAX || target_length > UINT_MAX) return;
  if (inflateInit2(&stream, MAX_WBITS) != Z_OK) {
    *produced = LW_SHIM_OUT_OF_MEMORY;
    return;
  }
  stream.next_in = (Bytef *)(source + source_at);
  stream.avail_in = (uInt)source_length;
  stream.next_out = target_length != 0 ? target + target_at : &unused;
  stream.avail_out = (uInt)target_length;
  const int code = inflate(&stream, Z_FINISH);
  if (code == Z_STREAM_END) *produced = (int64_t)stream.total_out;
  if (code == Z_MEM_ERROR) *produced = LW_SHIM_OUT_OF_MEMORY;
  inflateEnd(&stream);
}

void lw_shim_deflate(const uint8_t *source, int64_t source_at, int64_t source_length, uint8_t *target,
                     int64_t target_at, int64_t target_capacity, int64_t *produced) {
  uLongf length = (uLongf)target_capacity;
  const int code = compress2(target + target_at, &length, source + source_at, (uLong)source_length,
                             Z_DEFAULT_COMPRESSION);
  *produced = code == Z_OK ? (int64_t)length : code == Z_MEM_ERROR ? LW_SHIM_OUT_OF_MEMORY : LW_SHIM_FAILED;
}

int64_t lw_shim_deflate_bound(int64_t source_length) { return (int64_t)compressBound((uLong)source_length); }

static lw_status lw_seal(lw_array file, lw_array rows, lw_array inflated, uint64_t inflated_length,
                         uint64_t has_container, uint64_t *slots, lw_array output, lw_doc **out) {
  const lw_bounds block_bounds = lw_span(slots[LW_SLOT_BLOCK_SIZE]);
  void *block = lw_allocate(slots[LW_SLOT_BLOCK_SIZE], 1);
  if (block == NULL) return LW_OUT_OF_MEMORY;
  lw_spark_seal(file, rows, inflated, inflated_length, has_container, lw_view(block, &block_bounds), output);
  if (slots[LW_SLOT_DONE] == 0) {
    free(block);
    return LW_OUT_OF_MEMORY;
  }
  *out = block;
  return LW_OK;
}

LW_EXPORT lw_status lw_parse(const uint8_t *bytes, size_t len, uint32_t flags, lw_doc **out, uint64_t *detail) {
  uint64_t slots[LW_SLOT_COUNT] = {0};
  const lw_bounds slot_bounds = lw_span(LW_SLOT_COUNT);
  const lw_array output = lw_view(slots, &slot_bounds);
  const lw_bounds file_bounds = lw_span(len);
  const lw_array file = lw_view(bytes, &file_bounds);
  (void)flags;
  *out = NULL;
  if (len > LW_SHIM_MAX_COUNT) return lw_finish(slots, LW_TOO_LARGE, detail);
  lw_spark_sizes(output);
  lw_spark_parse_measure(file, output);
  if (slots[LW_SLOT_STATUS] != LW_OK) return lw_finish(slots, (lw_status)slots[LW_SLOT_STATUS], detail);
  const lw_bounds row_bounds = lw_span(slots[LW_SLOT_SECTION_ROWS]);
  const lw_bounds inflated_bounds = lw_span(slots[LW_SLOT_INFLATED_CAPACITY]);
  void *rows = lw_allocate(slots[LW_SLOT_SECTION_ROWS], slots[LW_SLOT_SECTION_ROW_SIZE]);
  void *inflated = lw_allocate(slots[LW_SLOT_INFLATED_CAPACITY], 1);
  lw_status status = LW_OUT_OF_MEMORY;
  if (rows != NULL && inflated != NULL) {
    lw_spark_parse_build(file, lw_view(rows, &row_bounds), lw_view(inflated, &inflated_bounds), output);
    status = (lw_status)slots[LW_SLOT_STATUS];
    if (status == LW_OK) {
      status = lw_seal(file, lw_view(rows, &row_bounds), lw_view(inflated, &inflated_bounds),
                       slots[LW_SLOT_INFLATED_LENGTH], 1, slots, output, out);
    }
  }
  free(rows);
  free(inflated);
  return lw_finish(slots, status, detail);
}

LW_EXPORT lw_status lw_parse_sections(const uint8_t *file, size_t file_len, const uint8_t *inflated,
                                      size_t inflated_len, const lw_loose_section *sections, size_t n,
                                      uint32_t flags, lw_doc **out, uint64_t *detail) {
  uint64_t slots[LW_SLOT_COUNT] = {0};
  const lw_bounds slot_bounds = lw_span(LW_SLOT_COUNT);
  const lw_array output = lw_view(slots, &slot_bounds);
  const lw_bounds file_bounds = lw_span(file_len);
  const lw_bounds inflated_bounds = lw_span(inflated_len);
  const lw_bounds row_bounds = lw_span(n);
  (void)flags;
  *out = NULL;
  if (file_len > LW_SHIM_MAX_COUNT || inflated_len > LW_SHIM_MAX_COUNT || n > LW_SHIM_MAX_COUNT) {
    return lw_finish(slots, LW_OUT_OF_MEMORY, detail);
  }
  lw_spark_sizes(output);
  void *rows = lw_allocate(n, slots[LW_SLOT_SECTION_ROW_SIZE]);
  lw_status status = LW_OUT_OF_MEMORY;
  if (rows != NULL) {
    lw_spark_sections_build(lw_view(file, &file_bounds), lw_view(inflated, &inflated_bounds),
                            lw_view(sections, &row_bounds), lw_view(rows, &row_bounds), output);
    status = (lw_status)slots[LW_SLOT_STATUS];
    if (status == LW_OK) {
      status = lw_seal(lw_view(file, &file_bounds), lw_view(rows, &row_bounds), lw_view(inflated, &inflated_bounds),
                       inflated_len, 0, slots, output, out);
    }
  }
  free(rows);
  return lw_finish(slots, status, detail);
}

LW_EXPORT lw_status lw_emit(const lw_doc *doc, const lw_edit *edits, size_t n, const uint8_t *payloads,
                            size_t payloads_len, uint32_t flags, lw_bytes **out, uint64_t *detail) {
  uint64_t slots[LW_SLOT_COUNT] = {0};
  const lw_bounds slot_bounds = lw_span(LW_SLOT_COUNT);
  const lw_array output = lw_view(slots, &slot_bounds);
  const lw_bounds doc_bounds = lw_span(doc->size);
  const lw_bounds edit_bounds = lw_span(n);
  const lw_bounds payload_bounds = lw_span(payloads_len);
  const lw_array edit_view = lw_view(edits, &edit_bounds);
  const lw_array payload_view = lw_view(payloads, &payload_bounds);
  *out = NULL;
  if (doc->size > LW_SHIM_MAX_COUNT || n > LW_SHIM_MAX_COUNT || payloads_len > LW_SHIM_MAX_COUNT) {
    return lw_finish(slots, LW_OUT_OF_MEMORY, detail);
  }
  lw_spark_sizes(output);
  lw_spark_emit_open(lw_view(doc, &doc_bounds), edit_view, payload_view, output);
  if (slots[LW_SLOT_STATUS] != LW_OK) return lw_finish(slots, (lw_status)slots[LW_SLOT_STATUS], detail);
  const lw_bounds file_bounds = lw_span(slots[LW_SLOT_FILE_LENGTH]);
  const lw_bounds own_bounds = lw_span(slots[LW_SLOT_OWN_SECTIONS]);
  const lw_array file = lw_view((const uint8_t *)doc + slots[LW_SLOT_FILE_AT], &file_bounds);
  const lw_array sec_rels = lw_view((const uint8_t *)doc + slots[LW_SLOT_SEC_RELS_AT], &own_bounds);
  lw_spark_emit_measure(file, edit_view, output);
  if (slots[LW_SLOT_STATUS] != LW_OK) return lw_finish(slots, (lw_status)slots[LW_SLOT_STATUS], detail);
  const lw_bounds descriptor_bounds = lw_span(slots[LW_SLOT_DESCRIPTOR_COUNT]);
  const lw_bounds deflated_bounds = lw_span(slots[LW_SLOT_DEFLATE_CAPACITY]);
  const lw_bounds segment_bounds = lw_span(slots[LW_SLOT_SEGMENT_CAPACITY]);
  void *sorted = lw_allocate(slots[LW_SLOT_OWN_SECTIONS], slots[LW_SLOT_PAIR_SIZE]);
  void *order = lw_allocate(n, slots[LW_SLOT_PAIR_SIZE]);
  void *plans = lw_allocate(n, slots[LW_SLOT_PLAN_SIZE]);
  void *descriptors = lw_allocate(slots[LW_SLOT_DESCRIPTOR_COUNT], slots[LW_SLOT_PAIR_SIZE]);
  void *deflated = lw_allocate(slots[LW_SLOT_DEFLATE_CAPACITY], 1);
  void *segments = lw_allocate(slots[LW_SLOT_SEGMENT_CAPACITY], slots[LW_SLOT_SEGMENT_SIZE]);
  lw_status status = LW_OUT_OF_MEMORY;
  if (sorted != NULL && order != NULL && plans != NULL && descriptors != NULL && deflated != NULL &&
      segments != NULL) {
    lw_spark_emit_plan(file, sec_rels, edit_view, payload_view, flags, lw_view(sorted, &own_bounds),
                       lw_view(order, &edit_bounds), lw_view(plans, &edit_bounds),
                       lw_view(descriptors, &descriptor_bounds), lw_view(deflated, &deflated_bounds),
                       lw_view(segments, &segment_bounds), output);
    status = (lw_status)slots[LW_SLOT_STATUS];
    if (status == LW_OK) {
      const lw_bounds block_bounds = lw_span(slots[LW_SLOT_BLOCK_SIZE]);
      const lw_bounds piece_bounds = lw_span(slots[LW_SLOT_SEGMENT_COUNT]);
      void *block = lw_allocate(slots[LW_SLOT_BLOCK_SIZE], 1);
      status = LW_OUT_OF_MEMORY;
      if (block != NULL) {
        lw_spark_emit_fill(file, payload_view, lw_view(descriptors, &descriptor_bounds),
                           lw_view(deflated, &deflated_bounds), lw_view(segments, &piece_bounds),
                           lw_view(block, &block_bounds), output);
        if (slots[LW_SLOT_DONE] != 0) {
          *out = block;
          status = LW_OK;
        } else {
          free(block);
        }
      }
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
