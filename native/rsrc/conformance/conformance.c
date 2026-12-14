#define _POSIX_C_SOURCE 200809L
#include <dirent.h>
#include <inttypes.h>
#include <libdeflate.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>

#include "labwright_rsrc.h"

enum { HEADER_LEN = 32, DATA_OFFSET = 32, WORD = 4, DESCRIPTOR_LEN = 20, BLOCK_ENTRY_LEN = 12 };
enum { H_INFO_OFFSET = 16, H_INFO_SIZE = 20, H_DATA_OFFSET = 24, H_DATA_SIZE = 28 };
enum { I_BLOCK_LIST_REL = 0x2c, I_NAME_TABLE_REL = 0x30, I_MIN_LEN = 0x38 };
enum { D_SEC_REL = 12, B_COUNT_MINUS1 = 4, B_DESC_REL = 8 };
enum { ENV_STREAM_AT = 4, ENV_MIN_LEN = 10, ZLIB_CMF = 0x78, ZLIB_CHECK = 31, ZLIB_FDICT = 0x20 };
enum { MAX_DECLARED = 64u << 20, MAX_EXPANSION = 1032, PAD_UNIT = 4, MAX_DEPTH = 8 };
enum { PNG_SIG_LEN = 8, PNG_TYPE_AT = 4, PNG_DATA_AT = 8, PNG_CRC_LEN = 4 };
enum { CHECK_INFLATED = 1, CHECK_REPARSE, CHECK_STORED, CHECK_EDIT, CHECK_NESTED, CHECK_REFERENCE, CHECK_EXTENTS, CHECK_DERIVED, CHECK_COUNT };
enum { MAX_TAGS = 4096, MAX_REPORTED = 40 };
#define MAX_REASONS 64
#define MAX_RULES 256
enum { TAG_BDHB = 0x42444862u, TAG_FPHB = 0x46504862u };
enum { CODE_REFNUM = 0x70, CODE_TYPED_REFNUM = 0x71 };

static const char RSRC_MAGIC[] = "RSRC\r\n";
static const uint8_t PNG_SIG[PNG_SIG_LEN] = {0x89, 'P', 'N', 'G', '\r', '\n', 0x1a, '\n'};

typedef struct buf {
  uint8_t *p;
  size_t len, cap;
} buf;

static void buf_reserve(buf *b, size_t more) {
  if (b->len + more <= b->cap) return;
  size_t cap = b->cap ? b->cap : 4096;
  while (cap < b->len + more) cap *= 2;
  b->p = realloc(b->p, cap);
  if (!b->p) {
    fprintf(stderr, "out of memory\n");
    exit(2);
  }
  b->cap = cap;
}

static void buf_put(buf *b, const void *src, size_t len) {
  buf_reserve(b, len);
  if (len) memcpy(b->p + b->len, src, len);
  b->len += len;
}

static void buf_zeros(buf *b, size_t len) {
  buf_reserve(b, len);
  memset(b->p + b->len, 0, len);
  b->len += len;
}

static uint32_t be32(const uint8_t *p) {
  return (uint32_t)p[0] << 24 | (uint32_t)p[1] << 16 | (uint32_t)p[2] << 8 | p[3];
}

static void put_be32(uint8_t *p, uint32_t v) {
  p[0] = (uint8_t)(v >> 24);
  p[1] = (uint8_t)(v >> 16);
  p[2] = (uint8_t)(v >> 8);
  p[3] = (uint8_t)v;
}

static size_t pad_len(size_t at) { return (PAD_UNIT - at % PAD_UNIT) % PAD_UNIT; }

static struct libdeflate_decompressor *decompressor;

static int is_magic(const uint8_t *p, size_t len) {
  return len >= sizeof RSRC_MAGIC - 1 && memcmp(p, RSRC_MAGIC, sizeof RSRC_MAGIC - 1) == 0;
}

static int envelope(const uint8_t *payload, size_t len, buf *out) {
  if (len < ENV_MIN_LEN || payload[ENV_STREAM_AT] != ZLIB_CMF) return 0;
  uint8_t flags = payload[ENV_STREAM_AT + 1];
  if (((unsigned)ZLIB_CMF << 8 | flags) % ZLIB_CHECK != 0 || (flags & ZLIB_FDICT)) return 0;
  uint32_t declared = be32(payload);
  if (declared > MAX_DECLARED || (uint64_t)declared > (uint64_t)MAX_EXPANSION * (len - ENV_STREAM_AT)) return 0;
  out->len = 0;
  buf_reserve(out, declared ? declared : 1);
  size_t in_read = 0, written = 0;
  enum libdeflate_result r = libdeflate_zlib_decompress_ex(decompressor, payload + ENV_STREAM_AT, len - ENV_STREAM_AT,
                                                           out->p, declared, &in_read, &written);
  if (r != LIBDEFLATE_SUCCESS || written != declared || in_read != len - ENV_STREAM_AT) return 0;
  out->len = declared;
  return 1;
}

static const uint8_t *png_image(const uint8_t *png, size_t len, size_t *image_len) {
  size_t at = PNG_SIG_LEN;
  while (at + PNG_DATA_AT + PNG_CRC_LEN <= len) {
    uint64_t data_len = be32(png + at);
    uint64_t crc_at = at + PNG_DATA_AT + data_len;
    if (crc_at + PNG_CRC_LEN > len) return NULL;
    const uint8_t *type = png + at + PNG_TYPE_AT;
    if (memcmp(type, "niVI", 4) == 0) {
      uint32_t crc = libdeflate_crc32(0, type, (size_t)(crc_at - at - PNG_TYPE_AT));
      if (crc != be32(png + crc_at)) return NULL;
      *image_len = (size_t)data_len;
      return png + at + PNG_DATA_AT;
    }
    if (memcmp(type, "IEND", 4) == 0) return NULL;
    at = (size_t)crc_at + PNG_CRC_LEN;
  }
  return NULL;
}

typedef struct desc {
  uint32_t tag;
  int32_t id;
  uint32_t at;
  uint32_t sec_rel;
} desc;

typedef struct layout {
  desc *d;
  size_t n;
  uint32_t info_offset, info_size;
} layout;

static int read_layout(const uint8_t *img, size_t len, layout *l) {
  l->d = NULL;
  l->n = 0;
  if (len < HEADER_LEN || !is_magic(img, len) || be32(img + H_DATA_OFFSET) != DATA_OFFSET) return 0;
  uint64_t info_offset = be32(img + H_INFO_OFFSET), info_size = be32(img + H_INFO_SIZE);
  if (info_offset < DATA_OFFSET || info_offset + info_size > len || info_size < I_MIN_LEN) return 0;
  const uint8_t *info = img + info_offset;
  uint64_t list = be32(info + I_BLOCK_LIST_REL);
  if (list + WORD > info_size) return 0;
  uint64_t blocks = (uint64_t)be32(info + list) + 1;
  if (list + WORD + blocks * BLOCK_ENTRY_LEN > info_size) return 0;
  size_t total = 0;
  for (uint64_t b = 0; b < blocks; b++) {
    const uint8_t *e = info + list + WORD + b * BLOCK_ENTRY_LEN;
    uint64_t n = (uint64_t)be32(e + B_COUNT_MINUS1) + 1;
    uint64_t first = list + be32(e + B_DESC_REL);
    if (first + n * DESCRIPTOR_LEN > info_size) return 0;
    total += (size_t)n;
  }
  l->d = calloc(total ? total : 1, sizeof(desc));
  for (uint64_t b = 0; b < blocks; b++) {
    const uint8_t *e = info + list + WORD + b * BLOCK_ENTRY_LEN;
    uint64_t n = (uint64_t)be32(e + B_COUNT_MINUS1) + 1;
    uint64_t first = list + be32(e + B_DESC_REL);
    for (uint64_t k = 0; k < n; k++) {
      uint32_t at = (uint32_t)(first + k * DESCRIPTOR_LEN);
      desc *d = &l->d[l->n++];
      d->tag = be32(e);
      d->id = (int32_t)be32(info + at);
      d->at = at;
      d->sec_rel = be32(info + at + D_SEC_REL);
      uint64_t pos = (uint64_t)DATA_OFFSET + d->sec_rel;
      if (pos + WORD > info_offset || pos + WORD + be32(img + pos) > info_offset) {
        free(l->d);
        l->d = NULL;
        return 0;
      }
    }
  }
  l->info_offset = (uint32_t)info_offset;
  l->info_size = (uint32_t)info_size;
  return 1;
}

static int by_sec_rel(const void *a, const void *b) {
  const desc *x = *(desc *const *)a, *y = *(desc *const *)b;
  return x->sec_rel < y->sec_rel ? -1 : x->sec_rel > y->sec_rel;
}

static int is_heap_tag(uint32_t tag) { return tag == TAG_BDHB || tag == TAG_FPHB; }

static int ref_inflate(const uint8_t *img, size_t len, buf *out, int depth);

static void section_body(const uint8_t *img, const desc *d, buf *scratch, const uint8_t **body, size_t *body_len) {
  const uint8_t *payload = img + DATA_OFFSET + d->sec_rel + WORD;
  size_t stored = be32(img + DATA_OFFSET + d->sec_rel);
  if (envelope(payload, stored, scratch)) {
    *body = scratch->p;
    *body_len = scratch->len;
  } else {
    *body = payload;
    *body_len = stored;
  }
}

static int ref_inflate(const uint8_t *img, size_t len, buf *out, int depth) {
  layout l;
  if (!read_layout(img, len, &l)) return 0;
  desc **order = malloc((l.n ? l.n : 1) * sizeof *order);
  for (size_t i = 0; i < l.n; i++) order[i] = &l.d[i];
  qsort(order, l.n, sizeof *order, by_sec_rel);
  uint32_t *new_rel = malloc((l.n ? l.n : 1) * sizeof *new_rel);
  out->len = 0;
  buf_put(out, img, HEADER_LEN);
  size_t lead_end = l.n ? DATA_OFFSET + order[0]->sec_rel : l.info_offset;
  buf_put(out, img + DATA_OFFSET, lead_end - DATA_OFFSET);
  buf scratch = {0}, nested = {0};
  int ok = 1;
  for (size_t k = 0; k < l.n && ok; k++) {
    const desc *d = order[k];
    size_t end = DATA_OFFSET + d->sec_rel + WORD + be32(img + DATA_OFFSET + d->sec_rel);
    size_t next = k + 1 < l.n ? DATA_OFFSET + order[k + 1]->sec_rel : l.info_offset;
    if (next < end) {
      ok = 0;
      break;
    }
    const uint8_t *body;
    size_t body_len;
    section_body(img, d, &scratch, &body, &body_len);
    if (!is_heap_tag(d->tag) && is_magic(body, body_len) && depth < MAX_DEPTH &&
        ref_inflate(body, body_len, &nested, depth + 1)) {
      body = nested.p;
      body_len = nested.len;
    }
    new_rel[d - l.d] = (uint32_t)(out->len - DATA_OFFSET);
    uint8_t w[WORD];
    put_be32(w, (uint32_t)body_len);
    buf_put(out, w, WORD);
    buf_put(out, body, body_len);
    const uint8_t *gap = img + end;
    size_t gap_len = next - end, standard = gap_len == pad_len(end);
    for (size_t i = 0; standard && i < gap_len; i++) standard = gap[i] == 0;
    if (standard)
      buf_zeros(out, pad_len(out->len));
    else
      buf_put(out, gap, gap_len);
  }
  free(scratch.p);
  free(nested.p);
  if (ok) {
    uint32_t info_offset = (uint32_t)out->len;
    const uint8_t *info = img + l.info_offset;
    buf_put(out, info, l.info_size);
    uint8_t *new_info = out->p + info_offset;
    for (size_t i = 0; i < l.n; i++) put_be32(new_info + l.d[i].at + D_SEC_REL, new_rel[i]);
    int copy_current = memcmp(info, img, HEADER_LEN) == 0;
    put_be32(out->p + H_INFO_OFFSET, info_offset);
    if (be32(img + H_DATA_SIZE) == l.info_offset - DATA_OFFSET) put_be32(out->p + H_DATA_SIZE, info_offset - DATA_OFFSET);
    if (copy_current) memcpy(new_info, out->p, HEADER_LEN);
    buf_put(out, img + l.info_offset + l.info_size, len - l.info_offset - l.info_size);
  }
  free(order);
  free(new_rel);
  free(l.d);
  return ok;
}

typedef struct tag_stat {
  uint32_t tag;
  uint64_t sections, opaque, total, undecoded, classed;
} tag_stat;

typedef struct stats {
  uint64_t files, accepted, not_rsrc, too_large, out_of_memory, documents, nested;
  uint64_t failures[CHECK_COUNT];
  uint64_t failed_files;
  uint64_t reported;
  tag_stat tags[MAX_TAGS];
  size_t tag_count;
  uint64_t deviations[MAX_RULES];
  uint64_t faults[MAX_REASONS];
  uint64_t records, heaps, tails, tail_bytes, top_tails, top_tail_bytes;
} stats;

static stats S;
static uint8_t has_undecoded[LW_T_COUNT_];

static tag_stat *tag_entry(uint32_t tag) {
  for (size_t i = 0; i < S.tag_count; i++)
    if (S.tags[i].tag == tag) return &S.tags[i];
  if (S.tag_count == MAX_TAGS) return NULL;
  S.tags[S.tag_count].tag = tag;
  return &S.tags[S.tag_count++];
}

static uint32_t field_u32(const uint8_t *row, const lw_field *f) {
  uint32_t v;
  memcpy(&v, row + f->offset, sizeof v);
  return v;
}

static void compute_has_undecoded(void) {
  for (int pass = 0; pass < LW_T_COUNT_; pass++) {
    for (lw_table t = 0; t < lw_table_count(); t++) {
      const lw_table_info *info = lw_describe(t);
      for (uint16_t i = 0; i < info->field_count; i++) {
        const lw_field *f = &info->fields[i];
        if (f->type == LW_FIELD_TYPE_UNDECODED || f->type == LW_FIELD_TYPE_CLASSED ||
            ((f->type == LW_FIELD_TYPE_ROWS || f->type == LW_FIELD_TYPE_ROW) && f->refers < LW_T_COUNT_ && f->refers != LW_T_SECTION &&
             has_undecoded[f->refers]))
          has_undecoded[t] = 1;
      }
    }
  }
}

static uint64_t stored_sum(const lw_doc *doc, lw_field_type want, lw_table table, uint32_t row) {
  if (table >= LW_T_COUNT_ || !has_undecoded[table] || table == LW_T_TYPE_POOL) return 0;
  const lw_table_info *info = lw_describe(table);
  uint32_t count = 0;
  const uint8_t *rows = lw_rows(doc, table, &count);
  if (!rows || row >= count) return 0;
  const uint8_t *r = rows + (size_t)row * info->row_size;
  uint64_t sum = 0;
  for (uint16_t i = 0; i < info->field_count; i++) {
    const lw_field *f = &info->fields[i];
    if (f->type == want) {
      lw_span s;
      memcpy(&s, r + f->offset, sizeof s);
      sum += s.len;
    } else if (f->type == LW_FIELD_TYPE_ROWS) {
      uint32_t first = field_u32(r, f), n;
      memcpy(&n, r + f->offset + sizeof(uint32_t), sizeof n);
      for (uint32_t k = 0; k < n; k++) sum += stored_sum(doc, want, f->refers, first + k);
    } else if (f->type == LW_FIELD_TYPE_ROW && f->refers != LW_T_SECTION && field_u32(r, f) != LW_NONE) {
      sum += stored_sum(doc, want, f->refers, field_u32(r, f));
    }
  }
  return sum;
}

enum { ID_SPACE = 1 << 16, NO_ATTRIBUTE = 0xff };

static uint8_t payload_kind[2][ID_SPACE];

static void compute_payload_kinds(void) {
  memset(payload_kind, NO_ATTRIBUTE, sizeof payload_kind);
  uint32_t n = 0;
  const lw_attribute *a = lw_rows(NULL, LW_T_ATTRIBUTE, &n);
  for (uint32_t i = 0; i < n; i++)
    if (a[i].id_space == LW_ID_SPACE_ATTRIBUTE || a[i].id_space == LW_ID_SPACE_OPCODE) payload_kind[a[i].id_space == LW_ID_SPACE_OPCODE][a[i].id] = (uint8_t)a[i].value_kind;
}

static uint64_t pooled_rest(const lw_doc *doc, uint32_t section) {
  uint32_t pn = 0, tn = 0;
  const lw_type_pool *pools = lw_rows(doc, LW_T_TYPE_POOL, &pn);
  const lw_type *types = lw_rows(doc, LW_T_TYPE, &tn);
  uint64_t sum = 0;
  for (uint32_t p = 0; p < pn; p++) {
    if (pools[p].section != section) continue;
    for (uint32_t k = 0; k < pools[p].types_count + pools[p].nested_count && pools[p].types_first + k < tn; k++)
      sum += types[pools[p].types_first + k].rest.len;
  }
  return sum;
}

enum { DEFAULT_DATA = 0x25a };

static int default_read(const lw_doc *doc, uint32_t at) {
  uint32_t kn = 0, on = 0;
  const lw_constant *k = lw_rows(doc, LW_T_CONSTANT, &kn);
  const lw_object *o = lw_rows(doc, LW_T_OBJECT, &on);
  for (uint32_t i = 0; i < kn; i++)
    if (k[i].object < on && o[k[i].object].heap != LW_HEAP_KIND_DIAGRAM && k[i].kind != LW_CONSTANT_KIND_UNDECODED && k[i].raw.len &&
        k[i].raw.at == at)
      return 1;
  return 0;
}

static void record_payloads(const lw_doc *doc, uint32_t heap, uint64_t *undecoded) {
  uint32_t hn = 0, rn = 0;
  const lw_heap *heaps = lw_rows(doc, LW_T_HEAP, &hn);
  const lw_record *records = lw_rows(doc, LW_T_RECORD, &rn);
  if (heap >= hn) return;
  for (uint32_t k = 0; k < heaps[heap].records_count && heaps[heap].records_first + k < rn; k++) {
    const lw_record *r = &records[heaps[heap].records_first + k];
    if (r->shape != LW_RECORD_SHAPE_BYTES) continue;
    int opcode = (r->flags & LW_RECORD_FLAG_OPCODE) != 0;
    uint8_t kind = payload_kind[opcode][r->id];
    if (kind == NO_ATTRIBUTE || kind == LW_VALUE_KIND_UNKNOWN || kind == LW_VALUE_KIND_NUMBER ||
        (!opcode && r->id == DEFAULT_DATA && !default_read(doc, r->value)))
      *undecoded += r->extent;
  }
}

static void c_heap_payloads(const lw_doc *doc, uint32_t c_heap, uint64_t *classed) {
  uint32_t hn = 0, rn = 0;
  const lw_c_heap *heaps = lw_rows(doc, LW_T_C_HEAP, &hn);
  const lw_record *records = lw_rows(doc, LW_T_RECORD, &rn);
  if (c_heap >= hn) return;
  for (uint32_t k = 0; k < heaps[c_heap].records_count && heaps[c_heap].records_first + k < rn; k++)
    if (records[heaps[c_heap].records_first + k].shape == LW_RECORD_SHAPE_BYTES) *classed += records[heaps[c_heap].records_first + k].extent;
}

static uint8_t *emit_alloc(const lw_doc *doc, lw_emit_form form, size_t *len) {
  size_t need = 0;
  lw_status st = lw_emit(doc, form, NULL, 0, &need);
  if (st != LW_STATUS_BUFFER_TOO_SMALL && st != LW_STATUS_OK) return NULL;
  uint8_t *out = malloc(need ? need : 1);
  if (lw_emit(doc, form, out, need, len) != LW_STATUS_OK) {
    free(out);
    return NULL;
  }
  return out;
}

static int same(const uint8_t *a, size_t alen, const uint8_t *b, size_t blen) {
  return a && b && alen == blen && memcmp(a, b, alen) == 0;
}

static void fail(const char *path, int depth, int check, const char *what) {
  S.failures[check]++;
  if (S.reported++ < MAX_REPORTED) fprintf(stderr, "FAIL check %d (%s) depth %d: %s\n", check, what, depth, path);
}

static int identity_edit(const lw_doc *doc, lw_doc **out) {
  lw_edit *e;
  if (lw_edit_begin(doc, &e) != LW_STATUS_OK) return 0;
  for (lw_table t = 0; t < lw_table_count(); t++) {
    const lw_table_info *info = lw_describe(t);
    if (info->layer != LW_LAYER_STORED) continue;
    uint32_t n = 0;
    const void *rows = lw_rows(doc, t, &n);
    void *copy = malloc(n ? (size_t)n * info->row_size : 1);
    if (n) memcpy(copy, rows, (size_t)n * info->row_size);
    lw_status st = lw_edit_table(e, t, copy, n);
    free(copy);
    if (st != LW_STATUS_OK) {
      lw_edit_abort(e);
      return 0;
    }
  }
  lw_refusal refusal;
  lw_status st = lw_edit_commit(e, out, &refusal);
  if (st == LW_STATUS_INVALID_EDIT)
    fprintf(stderr, "refusal table %u field %u row %u rule %u\n", refusal.table, refusal.field_index, refusal.row, refusal.rule);
  return st == LW_STATUS_OK;
}

static void account(const lw_doc *doc, const uint8_t *img, size_t len, int depth) {
  layout l;
  if (!read_layout(img, len, &l)) return;
  uint32_t n = 0;
  const lw_section *sections = lw_rows(doc, LW_T_SECTION, &n);
  buf scratch = {0};
  for (uint32_t i = 0; i < n; i++) {
    if (sections[i].body_table == LW_T_FILE) continue;
    const desc *d = NULL;
    for (size_t k = 0; k < l.n; k++)
      if (l.d[k].tag == sections[i].tag && l.d[k].id == sections[i].id) d = &l.d[k];
    if (!d) continue;
    const uint8_t *body;
    size_t body_len;
    section_body(img, d, &scratch, &body, &body_len);
    tag_stat *ts = tag_entry(sections[i].tag);
    if (!ts) continue;
    ts->sections++;
    if (sections[i].body_table == LW_T_OPAQUE) ts->opaque++;
    ts->total += body_len;
    ts->undecoded += stored_sum(doc, LW_FIELD_TYPE_UNDECODED, sections[i].body_table, sections[i].body) + pooled_rest(doc, i);
    ts->classed += stored_sum(doc, LW_FIELD_TYPE_CLASSED, sections[i].body_table, sections[i].body);
    if (sections[i].body_table == LW_T_HEAP) record_payloads(doc, sections[i].body, &ts->undecoded);
    if (sections[i].body_table == LW_T_C_HEAP) c_heap_payloads(doc, sections[i].body, &ts->classed);
  }
  free(scratch.p);
  free(l.d);
  uint32_t dn = 0;
  const lw_deviation *devs = lw_rows(doc, LW_T_DEVIATION, &dn);
  for (uint32_t i = 0; i < dn; i++) S.deviations[devs[i].rule < MAX_RULES ? devs[i].rule : MAX_RULES - 1]++;
  uint32_t fn = 0;
  const lw_fault *faults = lw_rows(doc, LW_T_FAULT, &fn);
  for (uint32_t i = 0; i < fn; i++) S.faults[faults[i].reason < MAX_REASONS ? faults[i].reason : MAX_REASONS - 1]++;
  uint32_t hn = 0;
  const lw_heap *heaps = lw_rows(doc, LW_T_HEAP, &hn);
  for (uint32_t i = 0; i < hn; i++) {
    S.heaps++;
    S.records += heaps[i].records_count;
    if (heaps[i].rest.len) {
      S.tails++;
      S.tail_bytes += heaps[i].rest.len;
      if (!depth) {
        S.top_tails++;
        S.top_tail_bytes += heaps[i].rest.len;
      }
    }
  }
}

typedef struct {
  uint64_t key;
  uint64_t at, end, fields_end;
} row_span;

static row_span *row_find(row_span *map, size_t cap, uint64_t key) {
  size_t i = (size_t)((key * 0x9e3779b97f4a7c15ull) >> 20) & (cap - 1);
  while (map[i].key && map[i].key != key) i = (i + 1) & (cap - 1);
  return &map[i];
}

static int extent_holds_span(const lw_doc *doc, const lw_extent *e, const lw_field *f, const uint8_t *image) {
  if (f->type != LW_FIELD_TYPE_SPAN && f->type != LW_FIELD_TYPE_TEXT && f->type != LW_FIELD_TYPE_UNDECODED && f->type != LW_FIELD_TYPE_CLASSED) return 1;
  const lw_table_info *info = lw_describe(e->table);
  uint32_t rows_in = 0;
  const uint8_t *rows = lw_rows(doc, e->table, &rows_in);
  lw_span s;
  memcpy(&s, rows + (size_t)e->row * info->row_size + f->offset, sizeof s);
  size_t pool_len = 0;
  const uint8_t *pool = lw_pool(doc, &pool_len);
  return s.len == e->len && (uint64_t)s.at + s.len <= pool_len && memcmp(pool + s.at, image + e->at, s.len) == 0;
}

static int extents_nest(const lw_doc *doc, const uint8_t *image, size_t image_len) {
  uint32_t n = 0;
  const lw_extent *e = lw_rows(doc, LW_T_EXTENT, &n);
  if (!e || n == 0) return 0;
  uint64_t *stack = malloc(n * sizeof *stack);
  size_t cap = 16;
  while (cap < 2 * (size_t)n) cap <<= 1;
  row_span *rows = calloc(cap, sizeof *rows);
  size_t depth = 0;
  int ok = 1;
  for (uint32_t i = 0; i < n && ok; i++) {
    uint64_t at = e[i].at, end = at + e[i].len;
    const lw_table_info *info = lw_describe(e[i].table);
    uint32_t rows_in = 0;
    lw_rows(doc, e[i].table, &rows_in);
    if (end > image_len || !info || info->layer != LW_LAYER_STORED || e[i].row >= rows_in) ok = 0;
    if (!ok) break;
    uint64_t key = ((uint64_t)e[i].table + 1) << 32 | e[i].row;
    row_span *r = row_find(rows, cap, key);
    if (e[i].field_index != LW_NO_FIELD) {
      int outside = e[i].table == LW_T_SECTION ? at < r->end : at < r->at || end > r->end;
      if (e[i].field_index >= info->field_count || r->key != key || outside || at < r->fields_end || e[i].len == 0 ||
          !extent_holds_span(doc, &e[i], &info->fields[e[i].field_index], image))
        ok = 0;
      r->fields_end = end;
      continue;
    }
    if (i && (e[i - 1].at > at || (e[i - 1].at == at && e[i - 1].len < e[i].len))) ok = 0;
    while (depth && stack[depth - 1] <= at && !(stack[depth - 1] == at && e[i].len == 0)) depth--;
    if (depth && end > stack[depth - 1]) ok = 0;
    stack[depth++] = end;
    r->key = key;
    r->at = at;
    r->end = end;
    r->fields_end = at;
  }
  free(rows);
  free(stack);
  return ok;
}

static double derived_seconds[LW_T_COUNT_];
static uint64_t derived_rows[LW_T_COUNT_];

static double seconds_between(const struct timespec *a, const struct timespec *b) {
  return (double)(b->tv_sec - a->tv_sec) + (double)(b->tv_nsec - a->tv_nsec) / 1e9;
}

static int derived_in_range(const lw_doc *doc) {
  size_t pool_len = 0;
  int ok = 1;
  for (lw_table t = 0; t < lw_table_count(); t++) {
    const lw_table_info *info = lw_describe(t);
    if (info->layer != LW_LAYER_DERIVED) continue;
    uint32_t n = 0;
    struct timespec t0, t1;
    clock_gettime(CLOCK_MONOTONIC, &t0);
    const uint8_t *rows = lw_rows(doc, t, &n);
    clock_gettime(CLOCK_MONOTONIC, &t1);
    derived_seconds[t] += seconds_between(&t0, &t1);
    derived_rows[t] += n;
    lw_pool(doc, &pool_len);
    if (n && !rows) ok = 0;
    for (uint32_t r = 0; r < n && ok; r++) {
      const uint8_t *row = rows + (size_t)r * info->row_size;
      for (uint16_t i = 0; i < info->field_count && ok; i++) {
        const lw_field *f = &info->fields[i];
        uint32_t a, b;
        uint16_t u16;
        switch (f->type) {
          case LW_FIELD_TYPE_ROW:
          case LW_FIELD_TYPE_ROWS: {
            if (f->refers == LW_NO_TABLE) break;
            uint32_t limit = 0;
            lw_rows(doc, f->refers, &limit);
            memcpy(&a, row + f->offset, 4);
            if (f->type == LW_FIELD_TYPE_ROW) {
              if (a != LW_NONE && a >= limit) ok = 0;
            } else {
              memcpy(&b, row + f->offset + 4, 4);
              if ((uint64_t)a + b > limit) ok = 0;
            }
            break;
          }
          case LW_FIELD_TYPE_SPAN:
          case LW_FIELD_TYPE_UNDECODED:
          case LW_FIELD_TYPE_TEXT:
            memcpy(&a, row + f->offset, 4);
            memcpy(&b, row + f->offset + 4, 4);
            if ((uint64_t)a + b > pool_len) ok = 0;
            break;
          case LW_FIELD_TYPE_TABLE:
          case LW_FIELD_TYPE_TABLE_ID:
            memcpy(&u16, row + f->offset, 2);
            if (u16 >= lw_table_count()) ok = 0;
            break;
          default:
            break;
        }
      }
    }
  }
  return ok;
}

static uint64_t sr_terminals, sr_paired, sr_no_border, sr_no_partner, sr_partner_unpaired;

static int related(const lw_object *ob, const uint32_t *ref_start, const lw_reference *rf, uint32_t a, uint32_t b) {
  if (ob[a].parent == b || ob[b].parent == a) return 1;
  for (uint32_t k = ref_start[a]; k < ref_start[a + 1]; k++)
    if (rf[k].target == b) return 1;
  for (uint32_t k = ref_start[b]; k < ref_start[b + 1]; k++)
    if (rf[k].target == a) return 1;
  return 0;
}

static int shift_pairs(const lw_doc *doc) {
  uint32_t nt = 0, no = 0, nr = 0, nn = 0;
  const lw_terminal *te = lw_rows(doc, LW_T_TERMINAL, &nt);
  const lw_node *nd = lw_rows(doc, LW_T_NODE, &nn);
  uint32_t shifts = 0;
  for (uint32_t t = 0; t < nt; t++)
    if (te[t].role == LW_TERMINAL_ROLE_SHIFT_LEFT || te[t].role == LW_TERMINAL_ROLE_SHIFT_RIGHT) shifts++;
  if (!shifts) return 1;
  const lw_object *ob = lw_rows(doc, LW_T_OBJECT, &no);
  const lw_reference *rf = lw_rows(doc, LW_T_REFERENCE, &nr);
  uint32_t *ref_start = calloc((size_t)no + 2, sizeof *ref_start);
  lw_reference *sorted = malloc(((size_t)nr + 1) * sizeof *sorted);
  for (uint32_t k = 0; k < nr; k++)
    if (rf[k].owner != LW_NONE) ref_start[rf[k].owner + 2]++;
  for (uint32_t i = 2; i < no + 2; i++) ref_start[i] += ref_start[i - 1];
  for (uint32_t k = 0; k < nr; k++)
    if (rf[k].owner != LW_NONE) sorted[ref_start[rf[k].owner + 1]++] = rf[k];
  int ok = 1;
  for (uint32_t t = 0; t < nt; t++) {
    uint8_t role = te[t].role;
    if (role != LW_TERMINAL_ROLE_SHIFT_LEFT && role != LW_TERMINAL_ROLE_SHIFT_RIGHT) continue;
    sr_terminals++;
    uint8_t other = role == LW_TERMINAL_ROLE_SHIFT_LEFT ? LW_TERMINAL_ROLE_SHIFT_RIGHT : LW_TERMINAL_ROLE_SHIFT_LEFT;
    if (te[t].pair != LW_NONE) {
      sr_paired++;
      const lw_terminal *p = &te[te[t].pair];
      if (p->role != other || p->node != te[t].node) ok = 0;
      continue;
    }
    if (te[t].border == LW_NONE) {
      sr_no_border++;
      continue;
    }
    const lw_node *node = &nd[te[t].node];
    int found = 0;
    for (uint32_t u = node->terminals_first; u < node->terminals_first + node->terminals_count && !found; u++)
      if (te[u].role == other && te[u].border != LW_NONE && related(ob, ref_start, sorted, te[t].border, te[u].border)) found = 1;
    if (found) {
      sr_partner_unpaired++;
      ok = 0;
    } else {
      sr_no_partner++;
    }
  }
  free(ref_start);
  free(sorted);
  return ok;
}

static uint64_t top_frames, unframed_nodes, unframed_wires, inner_nodes, inner_wires, disagreeing_wires, typed_ends, ends_unlike_wire;

static int ends_read(const lw_doc *doc) {
  uint32_t nw = 0, ne = 0;
  const lw_wire *wi = lw_rows(doc, LW_T_WIRE, &nw);
  const lw_wire_end *en = lw_rows(doc, LW_T_WIRE_END, &ne);
  int ok = 1;
  for (uint32_t i = 0; i < nw; i++) {
    for (uint32_t k = 0; k < wi[i].ends_count; k++) {
      const lw_wire_end *e = &en[wi[i].ends_first + k];
      if (e->type == LW_NONE) continue;
      typed_ends++;
      if (e->type != wi[i].type) ends_unlike_wire++;
      if (!(wi[i].flags & LW_WIRE_FLAG_HAS_TYPE_CODE) || e->object == LW_NONE) ok = 0;
    }
    if (wi[i].source == LW_NONE || wi[i].type_code == CODE_REFNUM || wi[i].type_code == CODE_TYPED_REFNUM) continue;
    uint32_t own = en[wi[i].source].type;
    if (own != LW_NONE && own != wi[i].type) ok = 0;
  }
  return ok;
}

static int framed(const lw_doc *doc) {
  uint32_t nf = 0, nn = 0, nw = 0;
  const lw_frame *fr = lw_rows(doc, LW_T_FRAME, &nf);
  const lw_node *nd = lw_rows(doc, LW_T_NODE, &nn);
  const lw_wire *wi = lw_rows(doc, LW_T_WIRE, &nw);
  uint64_t before = unframed_nodes + unframed_wires;
  for (uint32_t f = 0; f < nf; f++)
    if (fr[f].structure == LW_NONE) top_frames++;
  for (uint32_t i = 0; i < nn; i++) {
    if (nd[i].frame == LW_NONE) unframed_nodes++;
    if (nd[i].inside != LW_NONE) inner_nodes++;
  }
  for (uint32_t i = 0; i < nw; i++) {
    if (wi[i].frame == LW_NONE) unframed_wires++;
    if (wi[i].inside != LW_NONE) inner_wires++;
    if (wi[i].flags & LW_WIRE_FLAG_ENDS_DISAGREE) disagreeing_wires++;
  }
  return unframed_nodes + unframed_wires == before;
}

static int check_doc(const lw_doc *doc, const uint8_t *img, size_t len, const char *path, int depth) {
  int failed = 0;
  S.documents++;
  if (depth) S.nested++;
  buf expected = {0};
  if (!ref_inflate(img, len, &expected, 0)) {
    fail(path, depth, CHECK_REFERENCE, "reference inflater refused an accepted file");
    free(expected.p);
    return 1;
  }
  account(doc, img, len, depth);
  size_t e1_len = 0;
  uint8_t *e1 = emit_alloc(doc, LW_EMIT_FORM_INFLATED, &e1_len);
  if (!same(e1, e1_len, expected.p, expected.len)) {
    fail(path, depth, CHECK_INFLATED, "emit inflated differs from the reference inflation");
    failed = 1;
  }
  if (!derived_in_range(doc)) {
    fail(path, depth, CHECK_DERIVED, "a derived row names a row or byte outside its document");
    failed = 1;
  }
  if (!ends_read(doc)) {
    fail(path, depth, CHECK_DERIVED, "a wire end reads a type its wire does not, or its wire reads none");
    failed = 1;
  }
  if (!framed(doc)) {
    fail(path, depth, CHECK_DERIVED, "a diagram node or wire lies in no frame");
    failed = 1;
  }
  if (!shift_pairs(doc)) {
    fail(path, depth, CHECK_DERIVED, "a shift register terminal whose partner record has a terminal on the node is unpaired");
    failed = 1;
  }
  if (!e1 || !extents_nest(doc, e1, e1_len)) {
    fail(path, depth, CHECK_EXTENTS, "extents leave the image, are out of order, overlap without nesting, or a span field's extent is not its bytes");
    failed = 1;
  }
  if (e1) {
    lw_doc *d2 = NULL;
    size_t e2_len = 0;
    uint8_t *e2 = NULL;
    if (lw_parse(e1, e1_len, &d2) == LW_STATUS_OK) e2 = emit_alloc(d2, LW_EMIT_FORM_INFLATED, &e2_len);
    if (!same(e2, e2_len, e1, e1_len)) {
      fail(path, depth, CHECK_REPARSE, "parse(emit inflated) emits different bytes");
      failed = 1;
    }
    free(e2);
    lw_release(d2);
  }
  size_t s_len = 0;
  uint8_t *s = emit_alloc(doc, LW_EMIT_FORM_STORED, &s_len);
  {
    lw_doc *d3 = NULL;
    size_t e3_len = 0;
    uint8_t *e3 = NULL;
    if (s && lw_parse(s, s_len, &d3) == LW_STATUS_OK) e3 = emit_alloc(d3, LW_EMIT_FORM_INFLATED, &e3_len);
    if (!same(e3, e3_len, expected.p, expected.len)) {
      fail(path, depth, CHECK_STORED, "parse(emit stored) does not inflate to the reference");
      failed = 1;
    }
    free(e3);
    lw_release(d3);
  }
  free(s);
  {
    lw_doc *d4 = NULL;
    size_t e4_len = 0;
    uint8_t *e4 = NULL;
    if (identity_edit(doc, &d4)) e4 = emit_alloc(d4, LW_EMIT_FORM_INFLATED, &e4_len);
    if (!same(e4, e4_len, e1, e1_len)) {
      fail(path, depth, CHECK_EDIT, "an identity edit emits different bytes");
      failed = 1;
    }
    free(e4);
    lw_release(d4);
  }
  free(e1);
  free(expected.p);
  uint32_t n = 0;
  const lw_section *sections = lw_rows(doc, LW_T_SECTION, &n);
  layout l;
  if (read_layout(img, len, &l)) {
    buf scratch = {0};
    for (uint32_t i = 0; i < n; i++) {
      if (sections[i].body_table != LW_T_FILE) continue;
      lw_doc *inner = NULL;
      const desc *d = NULL;
      for (size_t k = 0; k < l.n; k++)
        if (l.d[k].tag == sections[i].tag && l.d[k].id == sections[i].id) d = &l.d[k];
      if (lw_open(doc, i, &inner) != LW_STATUS_OK || !d) {
        fail(path, depth, CHECK_NESTED, "a nested document cannot be opened");
        failed = 1;
        continue;
      }
      const uint8_t *body;
      size_t body_len;
      section_body(img, d, &scratch, &body, &body_len);
      uint8_t *copy = malloc(body_len ? body_len : 1);
      memcpy(copy, body, body_len);
      if (check_doc(inner, copy, body_len, path, depth + 1)) {
        fail(path, depth, CHECK_NESTED, "a nested document fails a check");
        failed = 1;
      }
      free(copy);
    }
    free(scratch.p);
    free(l.d);
  }
  return failed;
}

static uint8_t *read_file(const char *path, size_t *len) {
  FILE *f = fopen(path, "rb");
  if (!f) return NULL;
  buf b = {0};
  uint8_t chunk[1 << 16];
  size_t n;
  while ((n = fread(chunk, 1, sizeof chunk, f)) > 0) buf_put(&b, chunk, n);
  fclose(f);
  *len = b.len;
  if (!b.p) b.p = malloc(1);
  return b.p;
}

static const uint8_t *image_of(const uint8_t *bytes, size_t len, size_t *image_len) {
  if (len >= PNG_SIG_LEN && memcmp(bytes, PNG_SIG, PNG_SIG_LEN) == 0) return png_image(bytes, len, image_len);
  *image_len = len;
  return bytes;
}

static double parse_seconds;
static int parse_only;
static int derived_only;

static void check_file(const char *path) {
  size_t len = 0;
  uint8_t *bytes = read_file(path, &len);
  if (!bytes) return;
  S.files++;
  lw_doc *doc = NULL;
  struct timespec t0, t1;
  clock_gettime(CLOCK_MONOTONIC, &t0);
  lw_status st = lw_parse(bytes, len, &doc);
  clock_gettime(CLOCK_MONOTONIC, &t1);
  parse_seconds += (double)(t1.tv_sec - t0.tv_sec) + (double)(t1.tv_nsec - t0.tv_nsec) / 1e9;
  if (st == LW_STATUS_NOT_RSRC) S.not_rsrc++;
  if (st == LW_STATUS_TOO_LARGE) S.too_large++;
  if (st == LW_STATUS_OUT_OF_MEMORY) S.out_of_memory++;
  if (st == LW_STATUS_OK) {
    S.accepted++;
    if (derived_only) {
      if (!derived_in_range(doc)) {
        fail(path, 0, CHECK_DERIVED, "a derived row names a row or byte outside its document");
        S.failed_files++;
      }
    } else if (!parse_only) {
      size_t image_len = 0;
      const uint8_t *img = image_of(bytes, len, &image_len);
      if (!img || check_doc(doc, img, image_len, path, 0)) S.failed_files++;
    }
    lw_release(doc);
  }
  free(bytes);
}

static int by_name(const void *a, const void *b) { return strcmp(*(char *const *)a, *(char *const *)b); }

static void walk(const char *dir) {
  DIR *d = opendir(dir);
  if (!d) return;
  char **names = NULL;
  size_t n = 0, cap = 0;
  struct dirent *e;
  while ((e = readdir(d))) {
    if (!strcmp(e->d_name, ".") || !strcmp(e->d_name, "..") || !strcmp(e->d_name, ".git")) continue;
    if (n == cap) {
      cap = cap ? cap * 2 : 64;
      names = realloc(names, cap * sizeof *names);
    }
    names[n++] = strdup(e->d_name);
  }
  closedir(d);
  qsort(names, n, sizeof *names, by_name);
  for (size_t i = 0; i < n; i++) {
    size_t plen = strlen(dir) + strlen(names[i]) + 2;
    char *path = malloc(plen);
    snprintf(path, plen, "%s/%s", dir, names[i]);
    struct stat st;
    if (lstat(path, &st) == 0) {
      if (S_ISDIR(st.st_mode))
        walk(path);
      else if (S_ISREG(st.st_mode))
        check_file(path);
    }
    free(path);
    free(names[i]);
  }
  free(names);
}

static void fourcc(uint32_t v, char out[5]) {
  for (int i = 0; i < 4; i++) {
    unsigned char c = (unsigned char)(v >> (24 - 8 * i));
    out[i] = c >= 0x20 && c < 0x7f ? (char)c : '?';
  }
  out[4] = 0;
}

static int by_tag(const void *a, const void *b) {
  const tag_stat *x = a, *y = b;
  return x->tag < y->tag ? -1 : x->tag > y->tag;
}

static const char *rule_name(uint32_t rule) {
  uint32_t n = 0;
  const lw_rule_info *rules = lw_rows(NULL, LW_T_RULE_INFO, &n);
  for (uint32_t i = 0; i < n; i++)
    if (rules[i].rule == rule) {
      static char name[256];
      size_t len = 0;
      const uint8_t *pool = lw_pool(NULL, &len);
      snprintf(name, sizeof name, "%.*s", (int)rules[i].name.len, (const char *)pool + rules[i].name.at);
      return name;
    }
  return "?";
}

static void summary(double wall) {
  static const char *names[CHECK_COUNT] = {"", "emit inflated = reference", "reparse emits the same", "stored round trip",
                                           "identity edit", "nested documents", "reference accepts", "extents and fields nest",
                                           "derived rows in range"};
  printf("files %" PRIu64 "  accepted %" PRIu64 "  not_rsrc %" PRIu64 "  too_large %" PRIu64 "  out_of_memory %" PRIu64 "\n",
         S.files, S.accepted, S.not_rsrc, S.too_large, S.out_of_memory);
  printf("documents checked %" PRIu64 " (nested %" PRIu64 ")  files failing %" PRIu64 "\n", S.documents, S.nested, S.failed_files);
  for (int c = 1; c < CHECK_COUNT; c++) printf("  check %d %-28s failures %" PRIu64 "\n", c, names[c], S.failures[c]);
  printf("top frames %" PRIu64 "  nodes without a frame %" PRIu64 "  wires without a frame %" PRIu64 "  nodes inside a node %" PRIu64 "  wires inside a node %" PRIu64 "  wires whose ends disagree %" PRIu64 "\n",
         top_frames, unframed_nodes, unframed_wires, inner_nodes, inner_wires, disagreeing_wires);
  printf("wire ends with a type %" PRIu64 "  of which unlike their wire's %" PRIu64 "\n", typed_ends, ends_unlike_wire);
  printf("shift register terminals %" PRIu64 "  paired %" PRIu64 "  unpaired: no border object %" PRIu64 ", no partner record %" PRIu64 ", partner record unpaired %" PRIu64 "\n",
         sr_terminals, sr_paired, sr_no_border, sr_no_partner, sr_partner_unpaired);
  printf("heaps %" PRIu64 "  records %" PRIu64 "  heaps with a tail %" PRIu64 " (outermost documents %" PRIu64 ")  tail bytes %" PRIu64 " (outermost documents %" PRIu64 ")\n",
         S.heaps, S.records, S.tails, S.top_tails, S.tail_bytes, S.top_tail_bytes);
  printf("deviations by rule:");
  for (int r = 0; r < MAX_RULES; r++)
    if (S.deviations[r]) printf(" %s %" PRIu64, rule_name((uint32_t)r), S.deviations[r]);
  printf("\nfaults by reason:");
  for (int r = 0; r < MAX_REASONS; r++)
    if (S.faults[r]) printf(" %d:%" PRIu64, r, S.faults[r]);
  printf("\n");
  qsort(S.tags, S.tag_count, sizeof S.tags[0], by_tag);
  uint64_t total = 0, und = 0, cls = 0;
  printf("%-6s %10s %8s %14s %14s %8s %14s\n", "tag", "sections", "opaque", "body bytes", "undecoded", "share", "classed");
  for (size_t i = 0; i < S.tag_count; i++) {
    char t[5];
    fourcc(S.tags[i].tag, t);
    total += S.tags[i].total;
    und += S.tags[i].undecoded;
    cls += S.tags[i].classed;
    printf("%-6s %10" PRIu64 " %8" PRIu64 " %14" PRIu64 " %14" PRIu64 " %7.2f%% %14" PRIu64 "\n", t, S.tags[i].sections, S.tags[i].opaque, S.tags[i].total,
           S.tags[i].undecoded, S.tags[i].total ? 100.0 * (double)S.tags[i].undecoded / (double)S.tags[i].total : 0.0, S.tags[i].classed);
  }
  printf("%-6s %10s %8s %14" PRIu64 " %14" PRIu64 " %7.2f%% %14" PRIu64 "\n", "all", "", "", total, und, total ? 100.0 * (double)und / (double)total : 0.0, cls);
  double derived = 0;
  for (lw_table t = 0; t < lw_table_count(); t++) derived += derived_seconds[t];
  printf("parse time %.3f s  derived time %.3f s  wall %.3f s\n", parse_seconds, derived, wall);
  if (derived > 0) {
    printf("derived tables, in the order requested:");
    for (lw_table t = 0; t < lw_table_count(); t++)
      if (lw_describe(t)->layer == LW_LAYER_DERIVED) printf(" %s %" PRIu64 " rows %.3f s;", lw_describe(t)->table, derived_rows[t], derived_seconds[t]);
    printf("\n");
  }
}

static void print_bytes(const uint8_t *p, uint32_t len) {
  for (uint32_t i = 0; i < len; i++) printf("%02x", p[i]);
}

static void print_text(const uint8_t *p, uint32_t len) {
  putchar('"');
  for (uint32_t i = 0; i < len; i++) {
    unsigned char c = p[i];
    if (c == '"' || c == '\\')
      printf("\\%c", c);
    else if (c >= 0x20 && c < 0x7f)
      putchar(c);
    else
      printf("\\x%02x", c);
  }
  putchar('"');
}

static int bytes_record(const uint8_t *row) {
  lw_record rec;
  memcpy(&rec, row, sizeof rec);
  return rec.shape == LW_RECORD_SHAPE_BYTES;
}

static void dump_doc(const lw_doc *doc, const char *name) {
  size_t doc_pool_len = 0, catalog_pool_len = 0;
  const uint8_t *catalog_pool = lw_pool(NULL, &catalog_pool_len);
  printf("document %s\n", name);
  for (lw_table t = 0; t < lw_table_count(); t++) {
    const lw_table_info *info = lw_describe(t);
    const int in_catalog = info->layer == LW_LAYER_CATALOG;
    uint32_t n = 0;
    const uint8_t *rows = lw_rows(doc, t, &n);
    const uint8_t *doc_pool = lw_pool(doc, &doc_pool_len);
    const uint8_t *pool = in_catalog ? catalog_pool : doc_pool;
    size_t pool_len = in_catalog ? catalog_pool_len : doc_pool_len;
    printf("table %s rows %u\n", info->table, n);
    for (uint32_t r = 0; r < n; r++) {
      const uint8_t *row = rows + (size_t)r * info->row_size;
      printf("  %u:", r);
      for (uint16_t i = 0; i < info->field_count; i++) {
        const lw_field *f = &info->fields[i];
        const uint8_t *v = row + f->offset;
        uint8_t u8;
        uint16_t u16;
        uint32_t u32;
        uint64_t u64;
        int16_t i16;
        int32_t i32;
        int64_t i64;
        float f32;
        double f64;
        lw_span s;
        char cc[5];
        printf(" %s=", f->name);
        switch (f->type) {
          case LW_FIELD_TYPE_U8:
            memcpy(&u8, v, 1);
            printf("%u", u8);
            break;
          case LW_FIELD_TYPE_U16:
          case LW_FIELD_TYPE_TABLE:
          case LW_FIELD_TYPE_TABLE_ID:
            memcpy(&u16, v, 2);
            printf("%u", u16);
            break;
          case LW_FIELD_TYPE_U64:
            memcpy(&u64, v, 8);
            printf("%" PRIu64, u64);
            break;
          case LW_FIELD_TYPE_I16:
            memcpy(&i16, v, 2);
            printf("%d", i16);
            break;
          case LW_FIELD_TYPE_I32:
            memcpy(&i32, v, 4);
            printf("%d", i32);
            break;
          case LW_FIELD_TYPE_I64:
            memcpy(&i64, v, 8);
            printf("%" PRId64, i64);
            break;
          case LW_FIELD_TYPE_F32:
            memcpy(&f32, v, 4);
            printf("%.9g", (double)f32);
            break;
          case LW_FIELD_TYPE_F64:
            memcpy(&f64, v, 8);
            printf("%.17g", f64);
            break;
          case LW_FIELD_TYPE_FOURCC:
            memcpy(&u32, v, 4);
            fourcc(u32, cc);
            printf("%s", cc);
            break;
          case LW_FIELD_TYPE_ROWS:
            memcpy(&u32, v, 4);
            printf("%u+", u32);
            memcpy(&u32, v + 4, 4);
            printf("%u", u32);
            break;
          case LW_FIELD_TYPE_CODE:
          case LW_FIELD_TYPE_BOOL:
            u32 = 0;
            if (f->size == 1) {
              memcpy(&u8, v, 1);
              u32 = u8;
            } else if (f->size == 2) {
              memcpy(&u16, v, 2);
              u32 = u16;
            } else
              memcpy(&u32, v, 4);
            printf("%u", u32);
            break;
          case LW_FIELD_TYPE_SPAN:
          case LW_FIELD_TYPE_UNDECODED:
          case LW_FIELD_TYPE_CLASSED:
          case LW_FIELD_TYPE_TEXT:
            memcpy(&s, v, sizeof s);
            if ((uint64_t)s.at + s.len > pool_len) {
              printf("<out of pool>");
            } else if (f->type == LW_FIELD_TYPE_TEXT) {
              print_text(pool + s.at, s.len);
            } else {
              printf("%u:", s.len);
              print_bytes(pool + s.at, s.len);
            }
            break;
          default:
            memcpy(&u32, v, 4);
            if (t == LW_T_RECORD && !strcmp(f->name, "value") && bytes_record(row)) {
              lw_record rec;
              memcpy(&rec, row, sizeof rec);
              if ((uint64_t)rec.value + rec.extent > pool_len)
                printf("<out of pool>");
              else
                print_bytes(pool + rec.value, rec.extent);
            } else if (u32 == LW_NONE)
              printf("none");
            else
              printf("%u", u32);
        }
      }
      printf("\n");
    }
  }
  uint32_t n = 0;
  const lw_section *sections = lw_rows(doc, LW_T_SECTION, &n);
  for (uint32_t i = 0; i < n; i++) {
    lw_doc *inner;
    if (sections[i].body_table == LW_T_FILE && lw_open(doc, i, &inner) == LW_STATUS_OK) {
      char sub[256];
      snprintf(sub, sizeof sub, "%s/%u", name, i);
      dump_doc(inner, sub);
    }
  }
}

static int dump(const char *path) {
  size_t len = 0;
  uint8_t *bytes = read_file(path, &len);
  if (!bytes) return 2;
  lw_doc *doc;
  lw_status st = lw_parse(bytes, len, &doc);
  free(bytes);
  if (st != LW_STATUS_OK) {
    printf("status %d\n", st);
    return 1;
  }
  dump_doc(doc, "0");
  lw_release(doc);
  return 0;
}

static const uint8_t *catalog_pool;
static size_t catalog_pool_len;

static int same_text(lw_span a, lw_span b) {
  return a.len == b.len && !memcmp(catalog_pool + a.at, catalog_pool + b.at, a.len);
}

static int is_text(lw_span a, const char *b) {
  return a.len == strlen(b) && !memcmp(catalog_pool + a.at, b, a.len);
}

static int catalog_spans_in_pool(void) {
  int bad = 0;
  for (lw_table t = 0; t < lw_table_count(); t++) {
    const lw_table_info *info = lw_describe(t);
    if (info->layer != LW_LAYER_CATALOG) continue;
    uint32_t n = 0;
    const uint8_t *rows = lw_rows(NULL, t, &n);
    for (uint32_t r = 0; r < n; r++)
      for (uint16_t i = 0; i < info->field_count; i++) {
        const lw_field *f = &info->fields[i];
        if (f->type != LW_FIELD_TYPE_TEXT && f->type != LW_FIELD_TYPE_SPAN) continue;
        lw_span s;
        memcpy(&s, rows + (size_t)r * info->row_size + f->offset, sizeof s);
        if ((uint64_t)s.at + s.len > catalog_pool_len) {
          fprintf(stderr, "%s row %u: %s lies outside the catalog pool\n", info->table, r, f->name);
          bad = 1;
        }
      }
  }
  return bad;
}

static int open_enum(lw_span type) {
  for (lw_table t = 0; t < lw_table_count(); t++) {
    const lw_table_info *info = lw_describe(t);
    for (uint16_t f = 0; f < info->field_count; f++) {
      const lw_field *field = &info->fields[f];
      if ((field->flags & LW_FIELD_FLAG_OPEN) && field->values && is_text(type, field->values)) return 1;
    }
  }
  return 0;
}

static int check_enums(void) {
  uint32_t n = 0;
  catalog_pool = lw_pool(NULL, &catalog_pool_len);
  if (catalog_spans_in_pool()) return 1;
  const lw_enum_value *values = lw_rows(NULL, LW_T_ENUM_VALUE, &n);
  int bad = 0;
  for (uint32_t i = 0; i < n; i++) {
    uint32_t first = i;
    while (first > 0 && same_text(values[first - 1].type, values[i].type)) first--;
    for (uint32_t j = 0; j < first; j++)
      if (same_text(values[j].type, values[i].type)) {
        fprintf(stderr, "the values of %.*s are not contiguous\n", (int)values[i].type.len, (const char *)catalog_pool + values[i].type.at);
        bad = 1;
      }
    if (values[i].is_flag != values[first].is_flag) bad = 1;
    int repeated = 0;
    for (uint32_t j = first; j < i; j++) repeated |= values[j].value == values[i].value;
    int misplaced = is_text(values[i].type, "lw_sentinel") ? 0 : open_enum(values[i].type) ? repeated : values[i].value != i - first;
    int alias = i > first && values[i - 1].value == values[i].value;
    if (values[i].is_flag ? (values[i].value == 0 || (repeated && !alias)) : misplaced) {
      fprintf(stderr, "%.*s.%.*s has the value %u\n", (int)values[i].type.len, (const char *)catalog_pool + values[i].type.at, (int)values[i].name.len,
              (const char *)catalog_pool + values[i].name.at, values[i].value);
      bad = 1;
    }
  }
  for (lw_table t = 0; t < lw_table_count(); t++) {
    const lw_table_info *info = lw_describe(t);
    for (uint16_t f = 0; f < info->field_count; f++) {
      const char *e = info->fields[f].values;
      if (!e) continue;
      uint32_t i = 0;
      while (i < n && !is_text(values[i].type, e)) i++;
      if (i == n) {
        fprintf(stderr, "%s.%s names the enumeration %s, which LW_T_ENUM_VALUE does not list\n", info->table, info->fields[f].name, e);
        bad = 1;
      }
    }
  }
  return bad;
}

int main(int argc, char **argv) {
  if (check_enums()) return 2;
  decompressor = libdeflate_alloc_decompressor();
  compute_has_undecoded();
  compute_payload_kinds();
  if (argc == 3 && !strcmp(argv[1], "--dump")) return dump(argv[2]);
  if (argc == 3 && !strcmp(argv[1], "--parse-only")) parse_only = 1;
  if (argc == 3 && !strcmp(argv[1], "--derived-only")) derived_only = 1;
  if (argc != 2 && !parse_only && !derived_only) {
    fprintf(stderr, "usage: %s CORPUS_DIR | --dump FILE | --parse-only CORPUS_DIR | --derived-only CORPUS_DIR\n", argv[0]);
    return 2;
  }
  struct timespec t0, t1;
  clock_gettime(CLOCK_MONOTONIC, &t0);
  struct stat st;
  const char *root = argv[argc - 1];
  if (stat(root, &st) == 0 && S_ISREG(st.st_mode))
    check_file(root);
  else
    walk(root);
  clock_gettime(CLOCK_MONOTONIC, &t1);
  summary((double)(t1.tv_sec - t0.tv_sec) + (double)(t1.tv_nsec - t0.tv_nsec) / 1e9);
  libdeflate_free_decompressor(decompressor);
  uint64_t failures = 0;
  for (int c = 1; c < CHECK_COUNT; c++) failures += S.failures[c];
  return failures ? 1 : 0;
}
