#include <libdeflate.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "labwright_rsrc.h"

enum { HEADER_LEN = 32, DATA_OFFSET = 32, PAD_UNIT = 4, BLOCK_LIST = 0x34, UNNAMED = 0xffffffffu, MAX_SECTIONS = 8 };
enum { DATA_SPACE_STOP = 16 };
enum { FIELD_ID = 1, FIELD_EXTENT = 5 };
enum { LONG_LIST_ROW = 16, REFERENCE_ROW = 12, TOKEN_ROW = 18, PAGE_TWO_SCOPE_ROW = 16, ID_BYTE_MASK = 0xff };
enum { TAG_OID = 0xfd, TAG_NUMBER = 0xfe, OBJECT_ITEMS = 2 };
enum { C_VALUES = 6 };

static int failures, checks;

static void expect(int ok, const char *what, int line) {
  checks++;
  if (!ok) {
    failures++;
    fprintf(stderr, "FAIL line %d: %s\n", line, what);
  }
}

#define EXPECT(x) expect((x), #x, __LINE__)

typedef struct buf {
  uint8_t *p;
  size_t len, cap;
} buf;

static void put(buf *b, const void *src, size_t len) {
  if (b->len + len > b->cap) {
    b->cap = (b->len + len) * 2 + 64;
    b->p = realloc(b->p, b->cap);
  }
  if (len) memcpy(b->p + b->len, src, len);
  b->len += len;
}

static void be32(buf *b, uint32_t v) {
  uint8_t w[4] = {(uint8_t)(v >> 24), (uint8_t)(v >> 16), (uint8_t)(v >> 8), (uint8_t)v};
  put(b, w, 4);
}

static void set_be32(uint8_t *p, uint32_t v) {
  p[0] = (uint8_t)(v >> 24);
  p[1] = (uint8_t)(v >> 16);
  p[2] = (uint8_t)(v >> 8);
  p[3] = (uint8_t)v;
}

static void zeros(buf *b, size_t n) {
  static const uint8_t z[64];
  put(b, z, n);
}

typedef struct section {
  const char *tag;
  int32_t id;
  const char *name;
  const uint8_t *payload;
  size_t len;
} section;

typedef struct image {
  const section *sections;
  size_t count;
  const uint8_t *copy;
  uint32_t reserved[3];
  const uint8_t *gap;
  size_t gap_len;
  size_t trailing;
  uint32_t word16;
} image;

static size_t pad_len(size_t at) { return (PAD_UNIT - at % PAD_UNIT) % PAD_UNIT; }

static buf build(image img) {
  buf out = {0};
  uint32_t rels[MAX_SECTIONS];
  zeros(&out, HEADER_LEN);
  for (size_t i = 0; i < img.count; i++) {
    rels[i] = (uint32_t)(out.len - DATA_OFFSET);
    be32(&out, (uint32_t)img.sections[i].len);
    put(&out, img.sections[i].payload, img.sections[i].len);
    if (i == 0 && img.gap)
      put(&out, img.gap, img.gap_len);
    else
      zeros(&out, pad_len(out.len));
  }
  size_t info = out.len;
  zeros(&out, HEADER_LEN);
  for (int i = 0; i < 3; i++) be32(&out, img.reserved[i]);
  be32(&out, BLOCK_LIST);
  size_t name_rel_at = out.len;
  be32(&out, 0);
  const char *tags[MAX_SECTIONS];
  size_t ntags = 0;
  for (size_t i = 0; i < img.count; i++)
    if (ntags == 0 || memcmp(tags[ntags - 1], img.sections[i].tag, 4) != 0) tags[ntags++] = img.sections[i].tag;
  be32(&out, (uint32_t)ntags - 1);
  uint32_t desc_rel = (uint32_t)(4 + ntags * 12);
  for (size_t t = 0; t < ntags; t++) {
    uint32_t n = 0;
    for (size_t i = 0; i < img.count; i++) n += memcmp(img.sections[i].tag, tags[t], 4) == 0;
    put(&out, tags[t], 4);
    be32(&out, n - 1);
    be32(&out, desc_rel);
    desc_rel += n * 20;
  }
  uint32_t name_at = 0;
  for (size_t i = 0; i < img.count; i++) {
    be32(&out, (uint32_t)img.sections[i].id);
    if (img.sections[i].name) {
      be32(&out, name_at);
      name_at += 1 + (uint32_t)strlen(img.sections[i].name);
    } else {
      be32(&out, UNNAMED);
    }
    be32(&out, 0);
    be32(&out, rels[i]);
    be32(&out, img.word16);
  }
  set_be32(out.p + name_rel_at, (uint32_t)(out.len - info));
  for (size_t i = 0; i < img.count; i++)
    if (img.sections[i].name) {
      uint8_t n = (uint8_t)strlen(img.sections[i].name);
      put(&out, &n, 1);
      put(&out, img.sections[i].name, n);
    }
  size_t info_size = out.len - info;
  zeros(&out, img.trailing);
  uint8_t *h = out.p;
  memcpy(h, "RSRC\r\n", 6);
  h[6] = 0;
  h[7] = 3;
  memcpy(h + 8, "LVIN", 4);
  memcpy(h + 12, "LBVW", 4);
  set_be32(h + 16, (uint32_t)info);
  set_be32(h + 20, (uint32_t)info_size);
  set_be32(h + 24, DATA_OFFSET);
  set_be32(h + 28, (uint32_t)(info - DATA_OFFSET));
  memcpy(out.p + info, img.copy ? img.copy : h, HEADER_LEN);
  return out;
}

static buf heap_body(const uint8_t *records, size_t len) {
  buf b = {0};
  be32(&b, (uint32_t)len);
  put(&b, records, len);
  return b;
}

static uint8_t *emitted(const lw_doc *d, lw_emit_form form, size_t *len) {
  EXPECT(lw_emit(d, form, NULL, 0, len) == LW_STATUS_BUFFER_TOO_SMALL);
  uint8_t *out = malloc(*len);
  EXPECT(lw_emit(d, form, out, *len, len) == LW_STATUS_OK);
  return out;
}

static lw_doc *round_trip(buf image) {
  lw_doc *d = NULL;
  EXPECT(lw_parse(image.p, image.len, &d) == LW_STATUS_OK);
  size_t len = 0;
  uint8_t *back = emitted(d, LW_EMIT_FORM_INFLATED, &len);
  EXPECT(len == image.len && memcmp(back, image.p, len) == 0);
  free(back);
  return d;
}

static const uint8_t all_forms_head[] = {
    0x10, 0x53, 0x02, 0xfe, 0x01, 0x23, 0xfd, 0x00, 0x05, 0x24, 0x01, 0x7f, 0x44, 0x02, 0x12, 0x34, 0x65, 0x03,
    0x01, 0x02, 0x03, 0x86, 0x04, 0x01, 0x02, 0x03, 0x04, 0x04, 0x05, 0xe5, 0x06, 0x05, 0x07, 0xc4, 0x2d, 0x02,
    0xaa, 0xbb, 0xc4, 0x22, 0xff, 0x00, 0x01, 0xcc, 0xc5, 0x10, 0xff, 0x00, 0xff};

static const uint8_t all_forms_word[] = {0xc6, 0x11, 0xfe, 0x00, 0x00, 0x01, 0x00};

static const uint8_t all_forms_tail[] = {
    0x14, 0x19, 0x01, 0xfd, 0x00, 0x07, 0x15, 0x4f, 0x01, 0xfd, 0x80, 0x00, 0x00, 0x00, 0x00,
    0x09, 0x16, 0x50, 0x01, 0xfd, 0x80, 0x00, 0x00, 0x01, 0x00, 0x00, 0x11, 0x2b, 0x02, 0xfb, 0x00, 0x01, 0x00,
    0x02, 0x12, 0x30, 0x03, 0xfe, 0x00, 0x01, 0xfd, 0x00, 0x02, 0xfd, 0x80, 0x00, 0x00, 0x02, 0x00, 0x00, 0x10,
    0x31, 0x00, 0xfb, 0x08, 0x31, 0x0a, 0x30, 0x09, 0x2b, 0x00, 0x00, 0x10, 0x77, 0x1d, 0x01, 0x10, 0x60, 0x02,
    0xfe, 0x00, 0x09, 0xfd, 0x80, 0x00, 0x00, 0x00, 0x00, 0x0b, 0x08, 0x60, 0x08, 0x53};

static buf all_forms(void) {
  buf b = {0};
  put(&b, all_forms_head, sizeof all_forms_head);
  uint8_t dd[255];
  memset(dd, 0xdd, sizeof dd);
  put(&b, dd, sizeof dd);
  put(&b, all_forms_word, sizeof all_forms_word);
  uint8_t ee[256];
  memset(ee, 0xee, sizeof ee);
  put(&b, ee, sizeof ee);
  put(&b, all_forms_tail, sizeof all_forms_tail);
  return b;
}

static const lw_record *records(const lw_doc *d, uint32_t *n) { return lw_rows(d, LW_T_RECORD, n); }

static void every_record_form(void) {
  buf forms = all_forms();
  buf body = heap_body(forms.p, forms.len);
  static const uint8_t counted_text[] = {0, 0, 0, 4, 't', 'e', 'x', 't'};
  section s[] = {{"BDHb", 0, NULL, body.p, body.len}, {"STRG", 3, "a name", counted_text, sizeof counted_text}};
  buf img = build((image){s, 2, NULL, {0, 0, 32}, NULL, 0, 0, 0});
  lw_doc *d = round_trip(img);
  uint32_t n = 0, nf = 0, nd = 0, ni = 0;
  const lw_record *r = records(d, &n);
  lw_rows(d, LW_T_FAULT, &nf);
  lw_rows(d, LW_T_DEVIATION, &nd);
  const lw_item *items = lw_rows(d, LW_T_ITEM, &ni);
  EXPECT(nf == 0 && nd == 0);
  static const uint8_t shapes[] = {0, 2, 2, 2, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 1, 1, 1, 5, 5, 5, 0};
  EXPECT(n == sizeof shapes);
  for (uint32_t i = 0; i < n && i < sizeof shapes; i++) EXPECT(r[i].shape == shapes[i]);
  EXPECT(r[0].end == n && r[0].value == 5 && r[0].extent == 0x123);
  EXPECT((r[6].flags & LW_RECORD_FLAG_ONE) && r[6].value == 1);
  EXPECT(r[8].flags & LW_RECORD_FLAG_OPCODE);
  EXPECT(r[9].flags & LW_RECORD_FLAG_LONG_LENGTH);
  EXPECT(!(r[10].flags & LW_RECORD_FLAG_LONG_LENGTH) && r[10].extent == 255);
  EXPECT((r[11].flags & LW_RECORD_FLAG_LONG_LENGTH) && r[11].extent == 256);
  EXPECT(r[13].flags & LW_RECORD_FLAG_WIDE_OID);
  EXPECT(!(r[14].flags & LW_RECORD_FLAG_WIDE_OID) && r[14].value == 0x10000);
  EXPECT(r[15].flags & LW_RECORD_FLAG_SHORT_LIST);
  EXPECT(r[18].value == 0x00 && r[20].value == 0x1d && (r[21].flags & LW_RECORD_FLAG_WIDE_OID));
  EXPECT(ni == 5 && items[4].kind == LW_ITEM_KIND_WIDE_OID && items[4].value == 0x20000);
  EXPECT(lw_find(d, LW_T_SECTION, (uint64_t)0x53545247u << 32 | 3) == 1);
  EXPECT(lw_find(d, LW_T_SECTION, 0) == LW_NONE);
  size_t pool_len = 0;
  const uint8_t *pool = lw_pool(d, &pool_len);
  const lw_section *secs = lw_rows(d, LW_T_SECTION, &n);
  EXPECT(secs[1].name.len == 6 && memcmp(pool + secs[1].name.at, "a name", 6) == 0);
  lw_release(d);
  free(img.p);
  free(body.p);
  free(forms.p);
}

static void compressed_sections(void) {
  buf forms = all_forms();
  buf body = heap_body(forms.p, forms.len);
  static const char text[] = "inflated text inflated text inflated text inflated text inflated text inflated text";
  struct libdeflate_compressor *c = libdeflate_alloc_compressor(6);
  buf packed[2] = {{0}, {0}};
  const uint8_t *src[2] = {body.p, (const uint8_t *)text};
  size_t src_len[2] = {body.len, sizeof text - 1};
  for (int i = 0; i < 2; i++) {
    be32(&packed[i], (uint32_t)src_len[i]);
    size_t bound = libdeflate_zlib_compress_bound(c, src_len[i]);
    uint8_t *tmp = malloc(bound);
    size_t n = libdeflate_zlib_compress(c, src[i], src_len[i], tmp, bound);
    put(&packed[i], tmp, n);
    free(tmp);
  }
  libdeflate_free_compressor(c);
  section stored_s[] = {{"BDHb", 0, NULL, packed[0].p, packed[0].len}, {"STRG", 0, NULL, packed[1].p, packed[1].len}};
  section plain_s[] = {{"BDHb", 0, NULL, body.p, body.len}, {"STRG", 0, NULL, (const uint8_t *)text, sizeof text - 1}};
  buf stored = build((image){stored_s, 2, NULL, {0, 0, 32}, NULL, 0, 0, 0});
  buf plain = build((image){plain_s, 2, NULL, {0, 0, 32}, NULL, 0, 0, 0});
  lw_doc *d = NULL;
  EXPECT(lw_parse(stored.p, stored.len, &d) == LW_STATUS_OK);
  uint32_t n = 0;
  const lw_section *secs = lw_rows(d, LW_T_SECTION, &n);
  for (uint32_t i = 0; i < n; i++) EXPECT(secs[i].compressed == 1);
  size_t len = 0;
  uint8_t *inflated = emitted(d, LW_EMIT_FORM_INFLATED, &len);
  EXPECT(len == plain.len && memcmp(inflated, plain.p, len) == 0);
  uint8_t *again = emitted(d, LW_EMIT_FORM_STORED, &len);
  lw_doc *d2 = NULL;
  EXPECT(lw_parse(again, len, &d2) == LW_STATUS_OK);
  uint8_t *inflated2 = emitted(d2, LW_EMIT_FORM_INFLATED, &len);
  EXPECT(len == plain.len && memcmp(inflated2, plain.p, len) == 0);
  free(inflated);
  free(again);
  free(inflated2);
  lw_release(d);
  lw_release(d2);
  free(stored.p);
  free(plain.p);
  free(packed[0].p);
  free(packed[1].p);
  free(body.p);
  free(forms.p);
}

static void container_deviations(void) {
  uint8_t copy[HEADER_LEN];
  memset(copy, 0x5a, sizeof copy);
  memcpy(copy, "RSRC\r\n", 6);
  static const uint8_t rec[] = {0x04, 0x01};
  buf body = heap_body(rec, sizeof rec);
  set_be32(body.p, 0xdeadbeef);
  static const uint8_t gap[] = {0, 0, 0, 0, 7};
  section s[] = {{"BDHb", 0, NULL, body.p, body.len}, {"STRG", 0, NULL, (const uint8_t *)"x", 1}};
  buf img = build((image){s, 2, copy, {1, 2, 3}, gap, sizeof gap, 4, 9});
  lw_doc *d = round_trip(img);
  uint32_t n = 0, seen[32] = {0};
  const lw_deviation *devs = lw_rows(d, LW_T_DEVIATION, &n);
  for (uint32_t i = 0; i < n; i++) seen[devs[i].rule]++;
  EXPECT(seen[LW_RULE_HEADER_COPY] == 1 && seen[LW_RULE_RESERVED_WORDS] == 1 && seen[LW_RULE_SECTION_GAP] == 1);
  EXPECT(seen[LW_RULE_TRAILING_BYTES] == 1 && seen[LW_RULE_DESCRIPTOR_WORD16] == 2 && seen[LW_RULE_HEAP_LENGTH] == 1);
  lw_release(d);
  free(img.p);
  free(body.p);
}

static void framing_stops(void) {
  static const uint8_t fa_list[] = {0x10, 0x19, 0x02, 0xfe, 0x01, 0xf4, 0xfd, 0x00, 0x01, 0x10, 0x19,
                                    0x02, 0xfe, 0x01, 0xf4, 0xfa, 0x00, 0x03, 0x08, 0x19};
  buf body = heap_body(fa_list, sizeof fa_list);
  section s[] = {{"FPHb", 0, NULL, body.p, body.len}};
  buf img = build((image){s, 1, NULL, {0, 0, 32}, NULL, 0, 0, 0});
  lw_doc *d = round_trip(img);
  uint32_t n = 0, nf = 0, ni = 0;
  const lw_record *r = records(d, &n);
  const lw_item *items = lw_rows(d, LW_T_ITEM, &ni);
  lw_rows(d, LW_T_FAULT, &nf);
  EXPECT(n == 2 && nf == 0 && ni == 2);
  EXPECT(r[0].shape == LW_RECORD_SHAPE_OBJECT && (r[0].flags & LW_RECORD_FLAG_UNCLOSED) && r[0].end == 2);
  EXPECT(r[1].shape == LW_RECORD_SHAPE_LIST && !(r[1].flags & LW_RECORD_FLAG_UNCLOSED) && r[1].end == 2);
  EXPECT(items[0].kind == LW_ITEM_KIND_NUMBER && items[0].value == 0x1f4);
  EXPECT(items[1].kind == LW_ITEM_KIND_NUMBER_FA && items[1].value == 3);
  lw_release(d);
  free(img.p);
  free(body.p);

  static const uint8_t bad_tag[] = {0x10, 0x19, 0x02, 0xfe, 0x01, 0xf4, 0xfd, 0x00, 0x01, 0x10, 0x19,
                                    0x02, 0xfe, 0x01, 0xf4, 0xf9, 0x00, 0x03, 0x08, 0x19};
  body = heap_body(bad_tag, sizeof bad_tag);
  s[0].payload = body.p;
  s[0].len = body.len;
  img = build((image){s, 1, NULL, {0, 0, 32}, NULL, 0, 0, 0});
  d = round_trip(img);
  r = records(d, &n);
  const lw_fault *f = lw_rows(d, LW_T_FAULT, &nf);
  const lw_heap *h = lw_rows(d, LW_T_HEAP, &ni);
  EXPECT(n == 1 && (r[0].flags & LW_RECORD_FLAG_UNCLOSED) && r[0].end == 1 && h[0].rest.len == 11);
  EXPECT(nf == 1 && f[0].reason == LW_FAULT_REASON_HEAP_ITEM_TAG && f[0].at == 4 + 9);
  lw_release(d);
  free(img.p);
  free(body.p);

  static const uint8_t mismatch[] = {0x10, 0x53, 0x01, 0xfd, 0x00, 0x01, 0x0a, 0x43};
  body = heap_body(mismatch, sizeof mismatch);
  s[0].payload = body.p;
  s[0].len = body.len;
  img = build((image){s, 1, NULL, {0, 0, 32}, NULL, 0, 0, 0});
  d = round_trip(img);
  f = lw_rows(d, LW_T_FAULT, &nf);
  EXPECT(nf == 1 && f[0].reason == LW_FAULT_REASON_HEAP_CLOSE_MISMATCH);
  lw_release(d);
  free(img.p);
  free(body.p);
}

static void c_heap(void) {
  static const uint8_t stream[] = {0x10, 0x01, 0x02, 0xfe, 0x00, 0x05, 0xfd, 0x04, 0x22, 0x14, 0x07, 0x01, 0xfd, 0x14,
                                   0x08, 0x01, 0xf8, 0x10, 0x03, 0x02, 0xfe, 0x00, 0x06, 0xf8, 0x08, 0x03, 0x08, 0x01};
  static const uint8_t shapes[] = {LW_RECORD_SHAPE_OBJECT, LW_RECORD_SHAPE_NUMBER, LW_RECORD_SHAPE_REFERENCE, LW_RECORD_SHAPE_REFERENCE, LW_RECORD_SHAPE_OBJECT};
  buf body = {0};
  be32(&body, sizeof stream + 2 * C_VALUES + 4);
  put(&body, stream, sizeof stream);
  for (uint8_t i = 1; i <= C_VALUES; i++) put(&body, (uint8_t[]){0, i}, 2);
  be32(&body, 2 * C_VALUES);
  section s[] = {{"BDHc", 0, NULL, body.p, body.len}};
  buf img = build((image){s, 1, NULL, {0, 0, 32}, NULL, 0, 0, 0});
  lw_doc *d = round_trip(img);
  uint32_t n = 0, nf = 0, nh = 0;
  const lw_record *r = records(d, &n);
  const lw_c_heap *h = lw_rows(d, LW_T_C_HEAP, &nh);
  const lw_fault *f = lw_rows(d, LW_T_FAULT, &nf);
  EXPECT(nh == 1 && nf == 1 && f[0].section == 0 && f[0].reason == LW_FAULT_REASON_OLDER_FORM_NOT_DERIVED);
  EXPECT(h[0].rest.len == 0 && h[0].values_count == C_VALUES);
  EXPECT(h[0].records_first == 0 && h[0].records_count == sizeof shapes && n == sizeof shapes);
  for (uint32_t i = 0; i < n && i < sizeof shapes; i++) EXPECT(r[i].shape == shapes[i]);
  EXPECT(r[0].flags == LW_RECORD_FLAG_BARE_OID && r[0].extent == 5 && r[0].end == 5);
  EXPECT(r[2].flags == LW_RECORD_FLAG_BARE_OID && r[3].flags == LW_RECORD_FLAG_VOID_OID && r[4].flags == LW_RECORD_FLAG_VOID_OID);
  lw_edit *e;
  lw_c_heap fewer = h[0];
  fewer.values_count--;
  EXPECT(lw_edit_begin(d, &e) == LW_STATUS_OK);
  EXPECT(lw_edit_table(e, LW_T_C_HEAP, &fewer, 1) == LW_STATUS_OK);
  lw_doc *edited = NULL;
  lw_refusal why;
  EXPECT(lw_edit_commit(e, &edited, &why) == LW_STATUS_INVALID_EDIT);
  EXPECT(why.rule == LW_RULE_C_HEAP_VALUES && why.table == LW_T_C_HEAP);
  lw_release(d);
  free(img.p);
  free(body.p);
}

static void nested_document(void) {
  section in_s[] = {{"STRG", 0, NULL, (const uint8_t *)"inner", 5}};
  buf inner = build((image){in_s, 1, NULL, {0, 0, 32}, NULL, 0, 0, 0});
  section out_s[] = {{"VINS", 0, NULL, (const uint8_t *)"\x00\x00\x00\x01", 4}, {"VINS", 1, NULL, inner.p, inner.len}};
  buf outer = build((image){out_s, 2, NULL, {0, 0, 32}, NULL, 0, 0, 0});
  lw_doc *d = round_trip(outer);
  lw_doc *nested = NULL;
  EXPECT(lw_open(d, 0, &nested) == LW_STATUS_BAD_ARGUMENT);
  EXPECT(lw_open(d, 2, &nested) == LW_STATUS_BAD_ARGUMENT);
  EXPECT(lw_open(NULL, 1, &nested) == LW_STATUS_BAD_ARGUMENT);
  EXPECT(lw_open(d, 1, &nested) == LW_STATUS_OK);
  uint32_t n = 0;
  size_t pool_len = 0;
  const lw_opaque *o = lw_rows(nested, LW_T_OPAQUE, &n);
  const uint8_t *pool = lw_pool(nested, &pool_len);
  EXPECT(n == 1 && o[0].bytes.len == 5 && memcmp(pool + o[0].bytes.at, "inner", 5) == 0);
  lw_release(d);
  free(inner.p);
  free(outer.p);
}

static void png_wrapper(void) {
  section s[] = {{"STRG", 0, NULL, (const uint8_t *)"png", 3}};
  buf img = build((image){s, 1, NULL, {0, 0, 32}, NULL, 0, 0, 0});
  buf png = {0};
  static const uint8_t sig[] = {0x89, 'P', 'N', 'G', '\r', '\n', 0x1a, '\n'};
  put(&png, sig, sizeof sig);
  uint8_t ihdr[13] = {0};
  const struct {
    const char *kind;
    const uint8_t *data;
    size_t len;
  } chunks[] = {{"IHDR", ihdr, sizeof ihdr}, {"niVI", img.p, img.len}, {"IEND", NULL, 0}};
  for (int i = 0; i < 3; i++) {
    be32(&png, (uint32_t)chunks[i].len);
    size_t at = png.len;
    put(&png, chunks[i].kind, 4);
    put(&png, chunks[i].data, chunks[i].len);
    be32(&png, (uint32_t)libdeflate_crc32(0, png.p + at, png.len - at));
  }
  lw_doc *d = NULL;
  EXPECT(lw_parse(png.p, png.len, &d) == LW_STATUS_OK);
  uint32_t n = 0;
  const lw_file *f = lw_rows(d, LW_T_FILE, &n);
  EXPECT(n == 1 && f[0].wrapper == LW_WRAPPER_PNG);
  size_t len = 0;
  uint8_t *back = emitted(d, LW_EMIT_FORM_INFLATED, &len);
  EXPECT(len == img.len && memcmp(back, img.p, len) == 0);
  free(back);
  lw_release(d);
  EXPECT(lw_parse(png.p, png.len - 13, &d) == LW_STATUS_TRUNCATED);
  png.p[png.len - 20] ^= 1;
  EXPECT(lw_parse(png.p, png.len, &d) == LW_STATUS_DAMAGED);
  EXPECT(lw_parse(sig, sizeof sig, &d) == LW_STATUS_NO_FILE_INSIDE);
  free(png.p);
  free(img.p);
}

static void edits(void) {
  buf forms = all_forms();
  buf body = heap_body(forms.p, forms.len);
  section s[] = {{"BDHb", 0, NULL, body.p, body.len}, {"STRG", 0, NULL, (const uint8_t *)"text", 4}};
  buf img = build((image){s, 2, NULL, {0, 0, 32}, NULL, 0, 0, 0});
  lw_doc *base = NULL;
  EXPECT(lw_parse(img.p, img.len, &base) == LW_STATUS_OK);
  uint32_t n = 0, ns = 0;
  const lw_record *base_recs = records(base, &n);
  lw_record *recs = malloc(n * sizeof *recs);
  memcpy(recs, base_recs, n * sizeof *recs);
  recs[1].value = 0x41;
  lw_edit *e = NULL;
  lw_doc *edited = NULL;
  lw_refusal refusal;
  EXPECT(lw_edit_begin(base, &e) == LW_STATUS_OK);
  EXPECT(lw_edit_table(e, LW_T_RECORD, recs, n) == LW_STATUS_OK);
  EXPECT(lw_edit_commit(e, &edited, &refusal) == LW_STATUS_OK);
  EXPECT(lw_rows(base, LW_T_SECTION, &ns) == lw_rows(edited, LW_T_SECTION, &ns));
  EXPECT(lw_rows(base, LW_T_RECORD, &ns) != lw_rows(edited, LW_T_RECORD, &ns));
  EXPECT(lw_pool(base, NULL) == lw_pool(edited, NULL));
  size_t len = 0;
  uint8_t *out = emitted(edited, LW_EMIT_FORM_INFLATED, &len);
  static const uint8_t probe[] = {0xfd, 0x00, 0x05, 0x24, 0x01};
  uint8_t *at = NULL;
  for (size_t i = 0; i + sizeof probe < len && !at; i++)
    if (memcmp(out + i, probe, sizeof probe) == 0) at = out + i;
  EXPECT(at && at[5] == 0x41);
  free(out);
  lw_release(edited);

  recs[1].value = 0x100;
  EXPECT(lw_edit_begin(base, &e) == LW_STATUS_OK);
  EXPECT(lw_edit_table(e, LW_T_RECORD, recs, n) == LW_STATUS_OK);
  EXPECT(lw_edit_commit(e, &edited, &refusal) == LW_STATUS_INVALID_EDIT);
  EXPECT(refusal.rule == LW_RULE_RECORD_FORM && refusal.row == 1 && refusal.table == LW_T_RECORD);

  recs[1].value = 0x41;
  uint32_t list = n;
  for (uint32_t i = 0; i < n && list == n; i++)
    if (recs[i].shape == LW_RECORD_SHAPE_LIST) list = i;
  EXPECT(list < n);
  if (list < n) {
    lw_record held = recs[list];
    recs[list].extent = 0;
    recs[list].flags = held.flags & ~LW_RECORD_FLAG_SHORT_LIST;
    EXPECT(lw_edit_begin(base, &e) == LW_STATUS_OK);
    EXPECT(lw_edit_table(e, LW_T_RECORD, recs, n) == LW_STATUS_OK);
    EXPECT(lw_edit_commit(e, &edited, &refusal) == LW_STATUS_INVALID_EDIT);
    EXPECT(refusal.rule == LW_RULE_RECORD_FORM && refusal.row == list && refusal.table == LW_T_RECORD);
    recs[list] = held;
  }

  recs[1].value = 0x41;
  recs[1].end = 5;
  EXPECT(lw_edit_begin(base, &e) == LW_STATUS_OK);
  EXPECT(lw_edit_table(e, LW_T_RECORD, recs, n) == LW_STATUS_OK);
  EXPECT(lw_edit_commit(e, &edited, &refusal) == LW_STATUS_INVALID_EDIT);
  EXPECT(refusal.rule == LW_RULE_RECORD_SCOPE);

  const lw_section *base_secs = lw_rows(base, LW_T_SECTION, &ns);
  lw_section *secs = malloc(ns * sizeof *secs);
  memcpy(secs, base_secs, ns * sizeof *secs);
  secs[1].data_order = 0;
  EXPECT(lw_edit_begin(base, &e) == LW_STATUS_OK);
  EXPECT(lw_edit_table(e, LW_T_SECTION, secs, ns) == LW_STATUS_OK);
  EXPECT(lw_edit_commit(e, &edited, &refusal) == LW_STATUS_INVALID_EDIT);
  EXPECT(refusal.rule == LW_RULE_DATA_ORDER);

  EXPECT(lw_edit_begin(base, &e) == LW_STATUS_OK);
  lw_span name = {0, 0};
  EXPECT(lw_edit_bytes(e, (const uint8_t *)"renamed", 7, &name) == LW_STATUS_OK);
  EXPECT(lw_edit_bytes(e, NULL, 1, &name) == LW_STATUS_BAD_ARGUMENT);
  secs[1].data_order = 1;
  secs[1].name = name;
  secs[1].name_order = 0;
  EXPECT(lw_edit_table(e, LW_T_SECTION, secs, ns) == LW_STATUS_OK);
  EXPECT(lw_edit_table(e, LW_T_FAULT, NULL, 0) == LW_STATUS_INVALID_EDIT);
  EXPECT(lw_edit_commit(e, &edited, &refusal) == LW_STATUS_OK);
  out = emitted(edited, LW_EMIT_FORM_INFLATED, &len);
  EXPECT(len > 8 && memcmp(out + len - 8, "\x07renamed", 8) == 0);
  free(out);
  lw_release(edited);
  free(secs);
  free(recs);
  lw_release(base);
  free(img.p);
  free(body.p);
  free(forms.p);
}

static void expect_refused(const lw_doc *base, const lw_record *recs, uint32_t n, const lw_item *items, uint32_t ni,
                           uint32_t row, uint16_t field, int line) {
  lw_edit *e = NULL;
  lw_doc *edited = NULL;
  lw_refusal refusal = {0, 0, 0, 0, 0};
  expect(lw_edit_begin(base, &e) == LW_STATUS_OK, "edit begins", line);
  expect(lw_edit_table(e, LW_T_RECORD, recs, n) == LW_STATUS_OK, "records replaced", line);
  expect(lw_edit_table(e, LW_T_ITEM, items, ni) == LW_STATUS_OK, "items replaced", line);
  lw_status st = lw_edit_commit(e, &edited, &refusal);
  if (st == LW_STATUS_OK) lw_release(edited);
  expect(st == LW_STATUS_INVALID_EDIT, "edit refused", line);
  expect(refusal.rule == LW_RULE_RECORD_FORM && refusal.table == LW_T_RECORD, "refused by record_form", line);
  expect(refusal.row == row, "refused at the row", line);
  expect(refusal.field_index == field, "refused at the field", line);
}

#define EXPECT_REFUSED(row, field) expect_refused(base, recs, n, items, ni, (row), (field), __LINE__)

static void misread_edits(void) {
  buf forms = all_forms();
  buf body = heap_body(forms.p, forms.len);
  section s[] = {{"BDHb", 0, NULL, body.p, body.len}};
  buf img = build((image){s, 1, NULL, {0, 0, 32}, NULL, 0, 0, 0});
  lw_doc *base = NULL;
  EXPECT(lw_parse(img.p, img.len, &base) == LW_STATUS_OK);
  uint32_t n = 0, base_items = 0;
  const lw_record *base_recs = records(base, &n);
  const lw_item *base_item_rows = lw_rows(base, LW_T_ITEM, &base_items);
  EXPECT(n > LONG_LIST_ROW && n > TOKEN_ROW + 1);
  lw_record *recs = malloc(n * sizeof *recs);
  memcpy(recs, base_recs, n * sizeof *recs);
  uint32_t ni = base_items + OBJECT_ITEMS;
  lw_item *items = malloc(ni * sizeof *items);
  memcpy(items, base_item_rows, base_items * sizeof *items);
  items[base_items] = (lw_item){1, LW_ITEM_KIND_NUMBER};
  items[base_items + 1] = (lw_item){5, LW_ITEM_KIND_OID};
  EXPECT(recs[LONG_LIST_ROW].shape == LW_RECORD_SHAPE_LIST && !(recs[LONG_LIST_ROW].flags & LW_RECORD_FLAG_SHORT_LIST));

  lw_record kept = recs[LONG_LIST_ROW];
  recs[LONG_LIST_ROW].extent = 0;
  EXPECT_REFUSED(LONG_LIST_ROW, FIELD_EXTENT);
  recs[LONG_LIST_ROW] = kept;

  lw_item first_item = items[kept.value];
  items[kept.value].kind = LW_ITEM_KIND_NUMBER_FA;
  EXPECT_REFUSED(LONG_LIST_ROW, FIELD_EXTENT);
  items[kept.value] = first_item;

  recs[LONG_LIST_ROW].value = base_items;
  recs[LONG_LIST_ROW].extent = OBJECT_ITEMS;
  EXPECT_REFUSED(LONG_LIST_ROW, FIELD_EXTENT);
  items[base_items + 1].kind = LW_ITEM_KIND_WIDE_OID;
  EXPECT_REFUSED(LONG_LIST_ROW, FIELD_EXTENT);
  recs[LONG_LIST_ROW] = kept;

  EXPECT(recs[REFERENCE_ROW].shape == LW_RECORD_SHAPE_REFERENCE && recs[TOKEN_ROW].shape == LW_RECORD_SHAPE_TOKEN);
  recs[REFERENCE_ROW].extent = 1;
  EXPECT_REFUSED(REFERENCE_ROW, FIELD_EXTENT);
  recs[REFERENCE_ROW].extent = 0;
  recs[TOKEN_ROW].extent = 1;
  EXPECT_REFUSED(TOKEN_ROW, FIELD_EXTENT);
  recs[TOKEN_ROW].extent = 0;

  lw_record after_token = recs[TOKEN_ROW + 1];
  recs[TOKEN_ROW + 1].id = TAG_NUMBER;
  EXPECT_REFUSED(TOKEN_ROW, FIELD_ID);
  recs[TOKEN_ROW + 1] = after_token;

  recs[PAGE_TWO_SCOPE_ROW - 1].id = (uint16_t)((recs[PAGE_TWO_SCOPE_ROW - 1].id & ~ID_BYTE_MASK) | TAG_OID);
  EXPECT_REFUSED(PAGE_TWO_SCOPE_ROW, FIELD_ID);

  free(items);
  free(recs);
  lw_release(base);
  free(img.p);
  free(body.p);
  free(forms.p);

  static const uint8_t marker_tail[] = {0x10, 0x53, 0x01, 0xfd, 0x00, 0x01, 0x02, 0xfe};
  body = heap_body(marker_tail, sizeof marker_tail);
  s[0].payload = body.p;
  s[0].len = body.len;
  img = build((image){s, 1, NULL, {0, 0, 32}, NULL, 0, 0, 0});
  base = round_trip(img);
  const lw_heap *h = lw_rows(base, LW_T_HEAP, &n);
  EXPECT(n == 1 && h[0].rest.len == sizeof marker_tail - 6);
  base_recs = records(base, &n);
  EXPECT(n == 1 && (base_recs[0].flags & LW_RECORD_FLAG_UNCLOSED));
  lw_record tail_recs[2] = {base_recs[0], {0}};
  tail_recs[0].end = 2;
  tail_recs[1] = (lw_record){.end = 2, .id = 0, .shape = LW_RECORD_SHAPE_TOKEN, .flags = 0, .value = 0, .extent = 0};
  lw_heap tail_heap = h[0];
  tail_heap.records_count = 2;
  for (int leads_pair = 1; leads_pair >= 0; leads_pair--) {
    tail_recs[1].shape = leads_pair ? LW_RECORD_SHAPE_TOKEN : LW_RECORD_SHAPE_NUMBER;
    lw_edit *e = NULL;
    lw_doc *edited = NULL;
    lw_refusal refusal = {0, 0, 0, 0, 0};
    EXPECT(lw_edit_begin(base, &e) == LW_STATUS_OK);
    EXPECT(lw_edit_table(e, LW_T_HEAP, &tail_heap, 1) == LW_STATUS_OK);
    EXPECT(lw_edit_table(e, LW_T_RECORD, tail_recs, 2) == LW_STATUS_OK);
    lw_status st = lw_edit_commit(e, &edited, &refusal);
    if (st == LW_STATUS_OK) lw_release(edited);
    EXPECT(st == (leads_pair ? LW_STATUS_INVALID_EDIT : LW_STATUS_OK));
    if (leads_pair) EXPECT(refusal.rule == LW_RULE_RECORD_FORM && refusal.row == 1 && refusal.field_index == FIELD_ID);
  }
  lw_release(base);
  free(img.p);
  free(body.p);
}

static void catalog(void) {
  uint32_t n = 0;
  const lw_rule_info *rules = lw_rows(NULL, LW_T_RULE_INFO, &n);
  size_t pool_len = 0;
  const uint8_t *pool = lw_pool(NULL, &pool_len);
  EXPECT(n == LW_RULE_C_HEAP_VALUES + 1 && pool && rules[LW_RULE_HEAP_LENGTH].name.len == strlen("heap_length") &&
         (uint64_t)rules[LW_RULE_HEAP_LENGTH].name.at + rules[LW_RULE_HEAP_LENGTH].name.len <= pool_len &&
         memcmp(pool + rules[LW_RULE_HEAP_LENGTH].name.at, "heap_length", strlen("heap_length")) == 0);
  EXPECT(lw_find(NULL, LW_T_RULE_INFO, LW_RULE_SECTION_GAP) == LW_RULE_SECTION_GAP);
  for (lw_table t = LW_T_TAG; t < LW_T_COUNT_; t++) {
    uint32_t rows = 0;
    EXPECT(lw_rows(NULL, t, &rows) != NULL && rows > 0);
  }
  const lw_tag *tags = lw_rows(NULL, LW_T_TAG, &n);
  const uint32_t vctp = (uint32_t)'V' << 24 | (uint32_t)'C' << 16 | (uint32_t)'T' << 8 | 'P';
  const uint32_t at = lw_find(NULL, LW_T_TAG, vctp);
  EXPECT(at < n && tags[at].body_table == LW_T_TYPE_POOL);
  const lw_class *classes = lw_rows(NULL, LW_T_CLASS, &n);
  EXPECT(n > 1 && lw_find(NULL, LW_T_CLASS, (uint64_t)classes[1].heap << 16 | classes[1].code) == 1);
  const lw_attribute *attributes = lw_rows(NULL, LW_T_ATTRIBUTE, &n);
  EXPECT(n > 1 && lw_find(NULL, LW_T_ATTRIBUTE, (uint64_t)attributes[1].id_space << 16 | attributes[1].id) == 1);
  const lw_enum_value *values = lw_rows(NULL, LW_T_ENUM_VALUE, &n);
  EXPECT(n > 0 && (uint64_t)values[n - 1].doc.at + values[n - 1].doc.len <= pool_len);
  int sentinels = 0;
  for (uint32_t i = 0; i < n; i++)
    if (values[i].type.len == strlen("lw_sentinel") && !memcmp(pool + values[i].type.at, "lw_sentinel", values[i].type.len))
      sentinels += (values[i].name.len == strlen("none") && !memcmp(pool + values[i].name.at, "none", 4) && values[i].value == LW_NONE) ||
                   values[i].value == LW_NO_TABLE;
  EXPECT(sentinels == 3);
}

static const lw_field *field_named(lw_table table, const char *name) {
  const lw_table_info *info = lw_describe(table);
  for (uint16_t i = 0; i < info->field_count; i++)
    if (!strcmp(info->fields[i].name, name)) return &info->fields[i];
  return NULL;
}

static void description(void) {
  const lw_field *what = field_named(LW_T_NODE, "what");
  EXPECT(what && what->selector && !strcmp(what->selector, "kind") && (what->flags & LW_FIELD_FLAG_NULLABLE) && what->case_count > 0);
  int primitive = 0, sub_vi = 0;
  for (uint16_t i = 0; what && i < what->case_count; i++) {
    primitive |= what->cases[i].value == LW_NODE_KIND_PRIMITIVE && what->cases[i].type == LW_FIELD_TYPE_CODE && what->cases[i].refers == LW_T_PRIMITIVE;
    sub_vi |= what->cases[i].value == LW_NODE_KIND_SUB_VI && what->cases[i].type == LW_FIELD_TYPE_ROW && what->cases[i].refers == LW_T_LINK;
  }
  EXPECT(primitive && sub_vi);
  const lw_field *row = field_named(LW_T_DEVIATION, "row");
  EXPECT(row && row->type == LW_FIELD_TYPE_ROW && row->refers == LW_NO_TABLE && !strcmp(row->selector, "table") && row->case_count == 0);
  const lw_field *code = field_named(LW_T_OBJECT, "class_code");
  EXPECT(code && code->type == LW_FIELD_TYPE_CODE && code->refers == LW_T_CLASS && !strcmp(code->selector, "heap"));
  EXPECT(field_named(LW_T_SECTION, "id")->is_key == 1 && field_named(LW_T_SECTION, "tag")->is_key == 2);
  EXPECT(field_named(LW_T_CLASS, "code")->is_key == 1 && field_named(LW_T_CLASS, "heap")->is_key == 2);
  EXPECT(field_named(LW_T_PRIMITIVE_TERMINAL, "id")->is_key == 0);
  EXPECT(field_named(LW_T_SECTION, "name")->refers == LW_T_UTF8_TEXT && field_named(LW_T_UTF8_TEXT, "utf8")->refers == LW_NO_TABLE);
  EXPECT(field_named(LW_T_SAVE_RECORD, "execution_system")->flags & LW_FIELD_FLAG_OPEN);
  EXPECT(lw_find(NULL, LW_T_PRIMITIVE_TERMINAL, 0) == LW_NONE && lw_find(NULL, LW_T_COUNT_, 0) == LW_NONE);
}

static void refused(void) {
  lw_doc *d = NULL;
  static const char *inputs[] = {"", "RSRC\n", "not a file at all, not at all, no"};
  for (int i = 0; i < 3; i++) EXPECT(lw_parse((const uint8_t *)inputs[i], strlen(inputs[i]), &d) == LW_STATUS_NOT_RSRC);
  EXPECT(lw_parse(NULL, 0, &d) == LW_STATUS_NOT_RSRC);
  EXPECT(lw_parse((const uint8_t *)"RSRC\r", 5, &d) == LW_STATUS_TRUNCATED);
  EXPECT(lw_parse((const uint8_t *)"R", 1, &d) == LW_STATUS_TRUNCATED);
  EXPECT(lw_parse((const uint8_t *)"RSRC\r\n", 6, &d) == LW_STATUS_TRUNCATED);
  EXPECT(lw_parse((const uint8_t *)"RSRC\r\n", 6, NULL) == LW_STATUS_BAD_ARGUMENT);
  EXPECT(lw_parse(NULL, 6, &d) == LW_STATUS_BAD_ARGUMENT);
  section s[] = {{"STRG", 0, NULL, (const uint8_t *)"cut", 3}};
  buf img = build((image){s, 1, NULL, {0, 0, 32}, NULL, 0, 0, 0});
  EXPECT(lw_parse(img.p, img.len - 1, &d) == LW_STATUS_TRUNCATED);
  EXPECT(lw_parse(img.p, img.len / 2, &d) == LW_STATUS_TRUNCATED);
  set_be32(img.p + 24, DATA_OFFSET + 1);
  EXPECT(lw_parse(img.p, img.len, &d) == LW_STATUS_DAMAGED);
  size_t len = 0;
  EXPECT(lw_emit(NULL, LW_EMIT_FORM_INFLATED, NULL, 0, &len) == LW_STATUS_BAD_ARGUMENT);
  set_be32(img.p + 24, DATA_OFFSET);
  EXPECT(lw_parse(img.p, img.len, &d) == LW_STATUS_OK);
  EXPECT(lw_emit(d, (lw_emit_form)2, NULL, 0, &len) == LW_STATUS_BAD_ARGUMENT);
  EXPECT(lw_emit(d, (lw_emit_form)-1, NULL, 0, &len) == LW_STATUS_BAD_ARGUMENT);
  EXPECT(lw_emit(d, LW_EMIT_FORM_INFLATED, NULL, 0, &len) == LW_STATUS_BUFFER_TOO_SMALL && len == img.len);
  EXPECT(lw_emit(d, LW_EMIT_FORM_INFLATED, NULL, len, &len) == LW_STATUS_BAD_ARGUMENT);
  uint8_t *out = malloc(len);
  EXPECT(out && lw_emit(d, LW_EMIT_FORM_INFLATED, out, len, NULL) == LW_STATUS_OK && memcmp(out, img.p, len) == 0);
  free(out);
  lw_edit *e = NULL;
  lw_span at;
  lw_doc *made = NULL;
  EXPECT(lw_edit_begin(NULL, &e) == LW_STATUS_BAD_ARGUMENT);
  EXPECT(lw_edit_begin(d, NULL) == LW_STATUS_BAD_ARGUMENT);
  EXPECT(lw_edit_bytes(NULL, (const uint8_t *)"x", 1, &at) == LW_STATUS_BAD_ARGUMENT);
  EXPECT(lw_edit_table(NULL, LW_T_WORD, NULL, 0) == LW_STATUS_BAD_ARGUMENT);
  EXPECT(lw_edit_commit(NULL, &made, NULL) == LW_STATUS_BAD_ARGUMENT);
  EXPECT(lw_edit_begin(d, &e) == LW_STATUS_OK);
  EXPECT(lw_edit_bytes(e, (const uint8_t *)"x", 1, NULL) == LW_STATUS_BAD_ARGUMENT);
  EXPECT(lw_edit_bytes(e, NULL, 1, &at) == LW_STATUS_BAD_ARGUMENT);
  EXPECT(lw_edit_table(e, LW_T_WORD, NULL, 1) == LW_STATUS_BAD_ARGUMENT);
  EXPECT(lw_edit_commit(e, NULL, NULL) == LW_STATUS_BAD_ARGUMENT);
  lw_release(d);
  free(img.p);
}

static uint16_t field_of(lw_table table, const char *name) {
  const lw_table_info *info = lw_describe(table);
  for (uint16_t i = 0; i < info->field_count; i++)
    if (!strcmp(info->fields[i].name, name)) return i;
  return LW_NO_FIELD;
}

static void declared_sections(void) {
  static const uint8_t titl[] = {3, 'a', 'b', 'c', 9};
  static const uint8_t strg[] = {0, 0, 0, 2, 'h', 'i', 0, 0};
  static const uint8_t muid[] = {0, 0, 0, 7, 0, 0, 0, 9, 1};
  static const uint8_t libn[] = {0, 0, 0, 2, 1, 'x', 2, 'y', 'z'};
  static const uint8_t vers[] = {0x08, 0x60, 0x80, 0x00, 0, 0, 3, '8', '.', '6', 0};
  static const uint8_t icon[128] = {1};
  section secs[] = {{"TITL", 0, NULL, titl, sizeof titl}, {"STRG", 0, NULL, strg, sizeof strg},
                    {"MUID", 0, NULL, muid, sizeof muid}, {"LIBN", 0, NULL, libn, sizeof libn},
                    {"vers", 0, NULL, vers, sizeof vers}, {"ICON", 0, NULL, icon, sizeof icon}};
  buf img = build((image){secs, 6, NULL, {0}, NULL, 0, 0, 0});
  lw_doc *d = NULL;
  EXPECT(lw_parse(img.p, img.len, &d) == LW_STATUS_OK);
  if (!d) return;
  uint32_t n = 0, nt = 0, nw = 0, nb = 0;
  const lw_section *s = lw_rows(d, LW_T_SECTION, &n);
  EXPECT(n == 6 && s[0].body_table == LW_T_TEXT_BLOCK && s[2].body_table == LW_T_NUMBER_BLOCK &&
         s[4].body_table == LW_T_VERSION && s[5].body_table == LW_T_ICON);
  const lw_text_block *tb = lw_rows(d, LW_T_TEXT_BLOCK, &nb);
  lw_rows(d, LW_T_TEXT, &nt);
  const lw_word *w = lw_rows(d, LW_T_WORD, &nw);
  size_t pool_len = 0;
  const uint8_t *pool = lw_pool(d, &pool_len);
  EXPECT(nb == 3 && tb[0].form == LW_TEXT_FORM_PASCAL && tb[0].text.len == 3 && memcmp(pool + tb[0].text.at, "abc", 3) == 0 &&
         tb[0].rest.len == 1);
  EXPECT(tb[1].form == LW_TEXT_FORM_COUNTED && tb[1].text.len == 2 && tb[1].slack == 2);
  EXPECT(tb[2].form == LW_TEXT_FORM_LIST && tb[2].texts_count == 2 && nt == 2);
  EXPECT(nw == 2 && w[0].value == 7 && w[1].value == 9);
  const lw_version *v = lw_rows(d, LW_T_VERSION, &n);
  EXPECT(n == 1 && v[0].version == 0x08608000u && v[0].version_text.len == 3);
  const lw_icon *ic = lw_rows(d, LW_T_ICON, &n);
  EXPECT(n == 1 && ic[0].depth == 1 && ic[0].pixels.len == sizeof icon);
  size_t len = 0;
  uint8_t *out = malloc(img.len);
  EXPECT(out && lw_emit(d, LW_EMIT_FORM_STORED, out, img.len, &len) == LW_STATUS_OK && len == img.len && memcmp(out, img.p, len) == 0);
  uint32_t ne = 0;
  const lw_extent *ex = lw_rows(d, LW_T_EXTENT, &ne);
  int marked = 0;
  for (uint32_t i = 0; i < ne; i++) marked += ex[i].table == LW_T_TEXT && ex[i].field_index == LW_NO_FIELD;
  EXPECT(marked == 2);
  static const char *const header_fields[] = {"format", "kind", "creator"};
  static const uint32_t header_lens[] = {2, 4, 4};
  for (uint32_t k = 0; k < 3; k++)
    EXPECT(k + 1 < ne && ex[k + 1].table == LW_T_FILE && ex[k + 1].field_index == field_of(LW_T_FILE, header_fields[k]) &&
           ex[k + 1].len == header_lens[k]);
  static const char *const version_fields[] = {"version", "region", "version_text"};
  static const uint32_t version_lens[] = {4, 2, 3};
  static const uint32_t version_skips[] = {0, 0, 1};
  uint32_t at = 0;
  while (at < ne && ex[at].table != LW_T_VERSION) at++;
  EXPECT(at + 3 < ne && ex[at].field_index == LW_NO_FIELD && ex[at].len == sizeof vers);
  for (uint32_t k = 0, pos = at < ne ? ex[at].at : 0; at + 3 < ne && k < 3; pos += version_lens[k], k++) {
    pos += version_skips[k];
    EXPECT(ex[at + 1 + k].table == LW_T_VERSION && ex[at + 1 + k].field_index == field_of(LW_T_VERSION, version_fields[k]) &&
           ex[at + 1 + k].at == pos && ex[at + 1 + k].len == version_lens[k]);
  }
  for (uint32_t k = at + 4; k < ne; k++) EXPECT(ex[k].table != LW_T_VERSION);
  uint32_t nc = 0;
  const lw_coverage *cov = lw_rows(d, LW_T_COVERAGE, &nc);
  static const uint32_t undecoded[] = {1, 0, 1, 0, 0, 0};
  const size_t lens[] = {sizeof titl, sizeof strg, sizeof muid, sizeof libn, sizeof vers, sizeof icon};
  EXPECT(nc == 6);
  for (uint32_t k = 0; k < nc && k < 6; k++)
    EXPECT(cov[k].section == k && cov[k].inflated_len == lens[k] && cov[k].undecoded == undecoded[k]);
  uint32_t no = 1, nl = 1, ns = 0, nd = 0;
  lw_rows(d, LW_T_OBJECT, &no);
  lw_rows(d, LW_T_LABEL, &nl);
  const lw_summary *sum = lw_rows(d, LW_T_SUMMARY, &ns);
  const lw_text *dt = lw_rows(d, LW_T_DERIVED_TEXT, &nd);
  EXPECT(no == 0 && nl == 0 && ns == 1 && sum[0].diagram == LW_NONE && sum[0].panel == LW_NONE &&
         sum[0].version_row == LW_NONE && sum[0].title.len == 3 && memcmp(pool + sum[0].title.at, "abc", 3) == 0);
  EXPECT(sum[0].libraries_first == 0 && sum[0].libraries_count == 2 && nd == 2 && dt[1].text.len == 2 &&
         memcmp(pool + dt[1].text.at, "yz", 2) == 0);
  EXPECT(sum[0].text_encoding == LW_TEXT_ENCODING_WINDOWS_1252 && sum[0].text_encoding_basis == LW_TEXT_ENCODING_BASIS_ASCII);
  lw_edit *e = NULL;
  lw_text_block rows[3];
  memcpy(rows, tb, sizeof rows);
  EXPECT(lw_edit_begin(d, &e) == LW_STATUS_OK);
  EXPECT(lw_edit_bytes(e, (const uint8_t *)"abcd", 4, &rows[0].text) == LW_STATUS_OK);
  EXPECT(lw_edit_table(e, LW_T_TEXT_BLOCK, rows, 3) == LW_STATUS_OK);
  lw_doc *edited = NULL;
  lw_refusal refusal;
  EXPECT(lw_edit_commit(e, &edited, &refusal) == LW_STATUS_OK);
  uint8_t *again = malloc(img.len + 8);
  lw_doc *reread = NULL;
  EXPECT(edited && again && lw_emit(edited, LW_EMIT_FORM_STORED, again, img.len + 8, &len) == LW_STATUS_OK &&
         lw_parse(again, len, &reread) == LW_STATUS_OK);
  if (reread) {
    const lw_text_block *tb2 = lw_rows(reread, LW_T_TEXT_BLOCK, &n);
    const uint8_t *pool2 = lw_pool(reread, &pool_len);
    EXPECT(n == 3 && tb2[0].text.len == 4 && memcmp(pool2 + tb2[0].text.at, "abcd", 4) == 0);
  }
  lw_release(reread);
  lw_release(edited);
  free(again);
  memcpy(rows, tb, sizeof rows);
  rows[0].section = 1;
  EXPECT(lw_edit_begin(d, &e) == LW_STATUS_OK);
  EXPECT(lw_edit_table(e, LW_T_TEXT_BLOCK, rows, 3) == LW_STATUS_OK);
  EXPECT(lw_edit_commit(e, &edited, &refusal) == LW_STATUS_INVALID_EDIT && refusal.rule == LW_RULE_SECTION_BODY &&
         refusal.table == LW_T_SECTION && refusal.row == 0);
  uint32_t nsec = 0;
  const lw_section *base_secs = lw_rows(d, LW_T_SECTION, &nsec);
  lw_section secs2[6];
  memcpy(secs2, base_secs, sizeof secs2);
  secs2[2].data_order = secs2[1].data_order;
  EXPECT(lw_edit_begin(d, &e) == LW_STATUS_OK);
  EXPECT(lw_edit_table(e, LW_T_TEXT_BLOCK, rows, 3) == LW_STATUS_OK);
  EXPECT(lw_edit_table(e, LW_T_SECTION, secs2, 6) == LW_STATUS_OK);
  EXPECT(lw_edit_commit(e, &edited, &refusal) == LW_STATUS_INVALID_EDIT && refusal.rule == LW_RULE_SECTION_BODY &&
         refusal.table == LW_T_SECTION && refusal.row == 0);
  memcpy(rows, tb, sizeof rows);
  rows[2].section = 1;
  EXPECT(lw_edit_begin(d, &e) == LW_STATUS_OK);
  EXPECT(lw_edit_table(e, LW_T_TEXT_BLOCK, rows, 3) == LW_STATUS_OK);
  EXPECT(lw_edit_table(e, LW_T_SECTION, secs2, 6) == LW_STATUS_OK);
  EXPECT(lw_edit_commit(e, &edited, &refusal) == LW_STATUS_INVALID_EDIT && refusal.rule == LW_RULE_DATA_ORDER &&
         refusal.table == LW_T_SECTION && refusal.row == 2);
  free(out);
  lw_release(d);
  free(img.p);
}

static void data_spaces(void) {
  static const uint8_t vers[] = {0x21, 0, 0x80, 0, 0, 0, 4, '2', '1', '.', '0', 0};
  static const uint8_t vctp[] = {0, 0, 0, 4, 0, 7, 0x40, 0x03, 0x00, 1, 'x', 0, 8, 0, 0x50, 0, 1, 0, 0,
                                 0, 25, 0, 0xf1, 0, 0, 0, 0, 0, 0, 0, 1, 4, 'N', 'a', 'm', 'e', 0, 12, 0, 0x30,
                                 0xff, 0xff, 0xff, 0xff, 0, 12, 0, 0x40, 0, 1, 0xff, 0xff, 0xff, 0xff, 0, 0,
                                 0, 2, 0, 0, 0, 1};
  static const uint8_t tm80[] = {0, 2, 0, 1, 0x20, 0, 0, 8};
  static const uint8_t dfds[] = {0, 0, 0, 0x2a};
  section secs[] = {{"vers", 0, NULL, vers, sizeof vers}, {"VCTP", 0, NULL, vctp, sizeof vctp},
                    {"TM80", 0, NULL, tm80, sizeof tm80}, {"DFDS", 0, NULL, dfds, sizeof dfds}};
  buf img = build((image){secs, 4, NULL, {0}, NULL, 0, 0, 0});
  lw_doc *d = round_trip(img);
  if (!d) return;
  uint32_t n = 0, nf = 0, ns = 0;
  const lw_section *s = lw_rows(d, LW_T_SECTION, &n);
  lw_rows(d, LW_T_FAULT, &nf);
  EXPECT(n == 4 && s[3].body_table == LW_T_DATA_SPACE && nf == 0);
  const lw_data_space *ds = lw_rows(d, LW_T_DATA_SPACE, &n);
  const lw_data_slot *slots = lw_rows(d, LW_T_DATA_SLOT, &ns);
  size_t pool_len = 0;
  const uint8_t *pool = lw_pool(d, &pool_len);
  EXPECT(n == 1 && ds[0].section == 3 && ds[0].slots_count == 1 && ds[0].rest.len == 0 && ns == 1);
  EXPECT(slots[0].entry == 0 && slots[0].rest.len == 0 && slots[0].value.len == sizeof dfds &&
         memcmp(pool + slots[0].value.at, dfds, sizeof dfds) == 0);
  uint32_t ne = 0;
  const lw_extent *ex = lw_rows(d, LW_T_EXTENT, &ne);
  int marked = 0;
  for (uint32_t i = 0; i < ne; i++)
    marked += ex[i].table == LW_T_DATA_SLOT && ex[i].row == 0 && ex[i].len == 4 &&
              (ex[i].field_index == LW_NO_FIELD || ex[i].field_index == field_of(LW_T_DATA_SLOT, "value"));
  EXPECT(marked == 2);
  lw_edit *e = NULL;
  lw_data_slot slot = slots[0];
  lw_doc *edited = NULL, *reread = NULL;
  lw_refusal refusal;
  size_t len = 0;
  uint8_t *again = malloc(img.len + 8);
  EXPECT(lw_edit_begin(d, &e) == LW_STATUS_OK);
  EXPECT(lw_edit_bytes(e, (const uint8_t *)"\0\0\0\x07", 4, &slot.value) == LW_STATUS_OK);
  EXPECT(lw_edit_table(e, LW_T_DATA_SLOT, &slot, 1) == LW_STATUS_OK);
  EXPECT(lw_edit_commit(e, &edited, &refusal) == LW_STATUS_OK);
  EXPECT(edited && again && lw_emit(edited, LW_EMIT_FORM_STORED, again, img.len + 8, &len) == LW_STATUS_OK &&
         lw_parse(again, len, &reread) == LW_STATUS_OK);
  if (reread) {
    const lw_data_slot *slots2 = lw_rows(reread, LW_T_DATA_SLOT, &ns);
    const uint8_t *pool2 = lw_pool(reread, &pool_len);
    EXPECT(ns == 1 && slots2[0].value.len == 4 && pool2[slots2[0].value.at + 3] == 7);
  }
  lw_release(reread);
  lw_release(edited);
  lw_data_space moved = ds[0];
  moved.section = 2;
  EXPECT(lw_edit_begin(d, &e) == LW_STATUS_OK);
  EXPECT(lw_edit_table(e, LW_T_DATA_SPACE, &moved, 1) == LW_STATUS_OK);
  EXPECT(lw_edit_commit(e, &edited, &refusal) == LW_STATUS_INVALID_EDIT && refusal.rule == LW_RULE_SECTION_BODY &&
         refusal.table == LW_T_SECTION && refusal.row == 3);
  free(again);
  lw_release(d);
  free(img.p);
}

static void data_space_stops(void) {
  static const uint8_t vers[] = {0x21, 0, 0x80, 0, 0, 0, 4, '2', '1', '.', '0', 0};
  static const uint8_t vctp[] = {0, 0, 0, 2, 0, 5, 0, 0x03, 0x00, 0, 4, 0, 0x53, 0, 2, 0, 0, 0, 1};
  static const uint8_t tm80[] = {0, 2, 0, 1, 0x20, 0, 0x20, 0};
  static const uint8_t dfds[] = {0, 0, 0, 0x2a, 0x08, 0, 0x80, 0, 0, 0, 0, 1, 0, 4, 0, 0x03, 0, 0, 0, 0};
  section secs[] = {{"vers", 0, NULL, vers, sizeof vers}, {"VCTP", 0, NULL, vctp, sizeof vctp},
                    {"TM80", 0, NULL, tm80, sizeof tm80}, {"DFDS", 0, NULL, dfds, sizeof dfds}};
  buf img = build((image){secs, 4, NULL, {0}, NULL, 0, 0, 0});
  lw_doc *d = round_trip(img);
  if (d) {
    uint32_t n = 0, nf = 0;
    const lw_section *s = lw_rows(d, LW_T_SECTION, &n);
    const lw_fault *f = lw_rows(d, LW_T_FAULT, &nf);
    EXPECT(n == 4 && s[3].body_table == LW_T_DATA_SPACE && nf == 1 && f[0].section == 3 &&
           f[0].reason == LW_FAULT_REASON_DATA_SPACE_STOPPED && f[0].at == DATA_SPACE_STOP);
  }
  lw_release(d);
  free(img.p);
}

static void utf8_texts(void) {
  static const uint8_t titl[] = {4, 'C', 'a', 'f', 0xe9};
  static const uint8_t strg[] = {0, 0, 0, 2, 'h', 'i'};
  section secs[] = {{"TITL", 0, NULL, titl, sizeof titl}, {"STRG", 0, NULL, strg, sizeof strg}};
  buf img = build((image){secs, 2, NULL, {0}, NULL, 0, 0, 0});
  lw_doc *d = NULL;
  EXPECT(lw_parse(img.p, img.len, &d) == LW_STATUS_OK);
  if (d) {
    size_t before = 0, after = 0;
    lw_pool(d, &before);
    uint32_t n = 0, ns = 0;
    const lw_summary *sum = lw_rows(d, LW_T_SUMMARY, &ns);
    const lw_utf8_text *t = lw_rows(d, LW_T_UTF8_TEXT, &n);
    const uint8_t *pool = lw_pool(d, &after);
    EXPECT(ns == 1 && sum[0].text_encoding == LW_TEXT_ENCODING_WINDOWS_1252 && sum[0].text_encoding_basis == LW_TEXT_ENCODING_BASIS_DETECTED);
    EXPECT(n == 1 && t[0].source.len == 4 && memcmp(pool + t[0].source.at, titl + 1, 4) == 0 && t[0].utf8.at == before &&
           after == before + 5 && t[0].utf8.len == 5 && memcmp(pool + t[0].utf8.at, "Caf\xc3\xa9", 5) == 0);
    EXPECT(lw_find(d, LW_T_UTF8_TEXT, (uint64_t)sum[0].title.at << 32 | sum[0].title.len) == 0);
    EXPECT(lw_find(d, LW_T_UTF8_TEXT, (uint64_t)sum[0].name.at << 32 | sum[0].name.len) == LW_NONE);
  }
  lw_release(d);
  free(img.p);
}

static void empty_tables(void) {
  static const uint8_t strg[] = {0, 0, 0, 2, 'h', 'i'};
  section secs[] = {{"STRG", 0, NULL, strg, sizeof strg}};
  buf img = build((image){secs, 1, NULL, {0, 0, 32}, NULL, 0, 0, 0});
  lw_doc *d = NULL;
  EXPECT(lw_parse(img.p, img.len, &d) == LW_STATUS_OK);
  for (lw_table t = 0; t < lw_table_count(); t++) {
    uint32_t n = LW_NONE;
    const void *rows = lw_rows(lw_describe(t)->layer == LW_LAYER_CATALOG ? NULL : d, t, &n);
    EXPECT((rows == NULL) == (n == 0));
  }
  uint32_t n = LW_NONE;
  EXPECT(lw_rows(d, LW_T_UTF8_TEXT, &n) == NULL && n == 0);
  lw_release(d);
  free(img.p);
}

static void bare_tag_store(void) {
  static const uint8_t vers[] = {0x08, 0x60, 0x80, 0, 0, 0, 3, '8', '.', '6', 0};
  static const uint8_t vits[] = {0, 0, 0, 1, 0, 0, 0, 2, 'a', 'b', 0x08, 0x60, 0x80, 0, 0, 0, 0, 1,
                                 0, 5, 0, 0x03, 0, 0, 1, 0, 0, 0, 0, 0, 9, 0, 0, 0, 0, 0xee};
  static const uint8_t bad[] = {0, 0, 0, 1, 0, 0, 0, 1, 'a', 0x07, 0x00, 0x80, 0, 0, 0, 0, 0};
  section secs[] = {{"VITS", 0, NULL, vits, sizeof vits}, {"vers", 0, NULL, vers, sizeof vers}};
  buf img = build((image){secs, 2, NULL, {0}, NULL, 0, 0, 0});
  lw_doc *d = round_trip(img);
  if (d) {
    uint32_t n = 0, ne = 0, nf = 0;
    const lw_section *s = lw_rows(d, LW_T_SECTION, &n);
    const lw_tag_store *ts = lw_rows(d, LW_T_TAG_STORE, &n);
    const lw_tag_entry *te = lw_rows(d, LW_T_TAG_ENTRY, &ne);
    lw_rows(d, LW_T_FAULT, &nf);
    EXPECT(s[0].body_table == LW_T_TAG_STORE && nf == 0);
    EXPECT(n == 1 && ts[0].value_framing == LW_TAG_VALUE_FRAMING_BARE && ts[0].entries_count == 1 && ts[0].rest.len == 1 && ne == 1);
    EXPECT(te[0].name.len == 2 && te[0].variant == 0 && te[0].value.len == 0);
    uint32_t nv = 0, np = 0;
    const lw_variant *v = lw_rows(d, LW_T_VARIANT, &nv);
    const lw_type_pool *p = lw_rows(d, LW_T_TYPE_POOL, &np);
    EXPECT(nv == 1 && te[0].variant == 0 && v[0].version == 0x08608000 && v[0].data.len == 4 && v[0].attributes_count == 0 &&
           v[0].pool < np && p[v[0].pool].grammar == LW_TYPE_GRAMMAR_VARIANT &&
           p[v[0].pool].types_count == 1 && p[v[0].pool].top_types_count == 1);
  }
  lw_release(d);
  free(img.p);
  secs[0] = (section){"VITS", 0, NULL, bad, sizeof bad};
  img = build((image){secs, 2, NULL, {0}, NULL, 0, 0, 0});
  d = NULL;
  EXPECT(lw_parse(img.p, img.len, &d) == LW_STATUS_OK);
  if (d) {
    uint32_t n = 0, nf = 0;
    const lw_section *s = lw_rows(d, LW_T_SECTION, &n);
    const lw_fault *f = lw_rows(d, LW_T_FAULT, &nf);
    EXPECT(s[0].body_table == LW_T_OPAQUE && nf == 1 && f[0].section == 0);
  }
  lw_release(d);
  free(img.p);
}

static void diagram_tables(void) {
  static const uint8_t heap[] = {
      0x10, 0x00, 0x02, 0xfe, 0x00, 0x7e, 0xfd, 0x00, 0x01, 0x10, 0x00, 0x02, 0xfe, 0x00, 0x2c, 0xfd, 0x00, 0x02,
      0x24, 0x4d, 0x01, 0x10, 0x56, 0x00, 0xfb, 0x10, 0x19, 0x00, 0xfb, 0x24, 0x1f, 0x05, 0x24, 0x23, 0x01,
      0x08, 0x19, 0x08, 0x56, 0x10, 0x00, 0x02, 0xfe, 0x00, 0x1b, 0xfd, 0x00, 0x03, 0x08, 0x00, 0x10, 0x00,
      0x02, 0xfe, 0x00, 0x1b, 0xfd, 0x00, 0x04, 0x08, 0x00, 0x08, 0x00, 0x10, 0x00, 0x02, 0xfe, 0x00, 0x13,
      0xfd, 0x00, 0x05, 0x10, 0x00, 0x02, 0xfe, 0x00, 0x4f, 0xfd, 0x00, 0x06, 0x08, 0x00, 0x26, 0x6c, 0x01,
      0x08, 0x00, 0x08, 0x00};
  buf body = heap_body(heap, sizeof heap);
  section s[] = {{"BDHb", 0, NULL, body.p, body.len}};
  buf img = build((image){s, 1, NULL, {0, 0, 32}, NULL, 0, 0, 0});
  lw_doc *d = round_trip(img);
  if (d) {
    uint32_t ns = 0, nf = 0, nr = 0, nk = 0, nw = 0;
    const lw_structure *st = lw_rows(d, LW_T_STRUCTURE, &ns);
    const lw_frame *fr = lw_rows(d, LW_T_FRAME, &nf);
    const lw_case_range *cr = lw_rows(d, LW_T_CASE_RANGE, &nr);
    const lw_constant *k = lw_rows(d, LW_T_CONSTANT, &nk);
    lw_rows(d, LW_T_DERIVED_WORD, &nw);
    EXPECT(ns == 1 && st[0].object == 1 && st[0].kind == LW_STRUCTURE_KIND_CASE && st[0].frames_first == 0 &&
           st[0].frames_count == 2 && st[0].shown == 1 && st[0].default_frame == 0);
    EXPECT(nf == 2 && fr[0].object == 2 && fr[0].structure == 0 && fr[0].ranges_count == 0 && fr[1].object == 3 &&
           fr[1].index == 1 && fr[1].ranges_first == 0 && fr[1].ranges_count == 1);
    EXPECT(nr == 1 && cr[0].low == 5 && cr[0].low_bound == LW_BOUND_SINGLE && cr[0].text_form == LW_CASE_TEXT_FORM_NUMBER);
    EXPECT(nk == 1 && k[0].object == 4 && k[0].kind == LW_CONSTANT_KIND_UNDECODED && k[0].integer == 0 &&
           nw == 0);
    uint32_t nn = 0, nt = 0, nwr = 0, ne = 0, ng = 0, nc = 0;
    const lw_node *nodes = lw_rows(d, LW_T_NODE, &nn);
    lw_rows(d, LW_T_TERMINAL, &nt);
    lw_rows(d, LW_T_WIRE, &nwr);
    lw_rows(d, LW_T_WIRE_END, &ne);
    lw_rows(d, LW_T_WIRE_SEGMENT, &ng);
    lw_rows(d, LW_T_CONTROL, &nc);
    EXPECT(nn == 2 && nodes[0].object == 1 && nodes[0].kind == LW_NODE_KIND_STRUCTURE && nodes[0].what == 0 &&
           nodes[0].frame == LW_NONE && nodes[1].object == 4 && nodes[1].kind == LW_NODE_KIND_CONSTANT &&
           nodes[1].what == 0 && nodes[1].frame == LW_NONE && nodes[1].terminals_count == 0);
    EXPECT(nt == 0 && nwr == 0 && ne == 0 && ng == 0 && nc == 0);
    uint32_t ndr = 1;
    lw_rows(d, LW_T_DRAW, &ndr);
    EXPECT(ndr == 0);
  }
  lw_release(d);
  free(img.p);
  free(body.p);
}

enum { CLASS_ROOT = 0x7e, CLASS_FRAME = 0x1b, CLASS_WIRE = 0x1d, CLASS_HOLDER = 0x15, CLASS_CONSTANT = 0x13 };
enum { TYPE_DESC_INDEX = 0x13a, CONST_VALUE = 0x26c, MAX_BYTE_LENGTH = 0xfd, HALF_MARKER = 0xff };

static void open_object(buf *b, uint16_t code, uint16_t oid) {
  const uint8_t r[] = {0x10, 0x01, 0x02, 0xfe, code >> 8, code & 0xff, 0xfd, oid >> 8, oid & 0xff};
  put(b, r, sizeof r);
}

static void close_object(buf *b) {
  const uint8_t r[] = {0x08, 0x01};
  put(b, r, sizeof r);
}

static void array_constant(buf *b, uint16_t oid, const uint8_t *value, size_t len) {
  open_object(b, CLASS_WIRE, oid);
  open_object(b, CLASS_HOLDER, oid + 1);
  open_object(b, CLASS_CONSTANT, oid + 2);
  const uint8_t index[] = {0x24 + (TYPE_DESC_INDEX >> 8), TYPE_DESC_INDEX & 0xff, 2};
  put(b, index, sizeof index);
  const uint8_t head[] = {0xc4 + (CONST_VALUE >> 8), CONST_VALUE & 0xff};
  put(b, head, sizeof head);
  if (len <= MAX_BYTE_LENGTH) {
    const uint8_t n = (uint8_t)len;
    put(b, &n, 1);
  } else {
    const uint8_t n[] = {HALF_MARKER, len >> 8, len & 0xff};
    put(b, n, sizeof n);
  }
  put(b, value, len);
  close_object(b);
  close_object(b);
  close_object(b);
}

static void rowless_arrays(void) {
  static const uint8_t vctp[] = {0, 0, 0, 2, 0, 5, 0x00, 0x05, 0x00, 0, 12, 0x00, 0x40, 0, 1, 0xff, 0xff, 0xff, 0xff, 0, 0,
                                 0, 2, 0, 0, 0, 1};
  static const uint8_t dthp[] = {0, 2, 0, 1};
  enum { MANY = LW_CONSTANT_ELEMENT_ROWS_MAX + 1 };
  static uint8_t big[4 + MANY];
  memset(big, 7, sizeof big);
  set_be32(big, MANY);
  static const uint8_t small[] = {0, 0, 0, 2, 1, 2};
  buf h = {0};
  open_object(&h, CLASS_ROOT, 1);
  open_object(&h, CLASS_FRAME, 2);
  array_constant(&h, 40, big, sizeof big);
  array_constant(&h, 44, small, sizeof small);
  close_object(&h);
  close_object(&h);
  buf body = heap_body(h.p, h.len);
  section s[] = {{"VCTP", 0, NULL, vctp, sizeof vctp}, {"DTHP", 0, NULL, dthp, sizeof dthp}, {"BDHb", 0, NULL, body.p, body.len}};
  buf img = build((image){s, 3, NULL, {0, 0, 32}, NULL, 0, 0, 0});
  lw_doc *d = round_trip(img);
  if (d) {
    uint32_t nk = 0;
    const lw_constant *k = lw_rows(d, LW_T_CONSTANT, &nk);
    EXPECT(nk == 4);
    EXPECT(k[0].kind == LW_CONSTANT_KIND_ARRAY && k[0].integer == MANY && k[0].elements_count == 0 && k[0].raw.len == sizeof big);
    EXPECT(k[1].kind == LW_CONSTANT_KIND_ARRAY && k[1].integer == 2 && k[1].elements_count == 2 &&
           k[k[1].elements_first + 1].integer == 2);
  }
  lw_release(d);
  free(img.p);
  free(body.p);
  free(h.p);
}

static void contracts(void) {
  lw_doc *d = (lw_doc *)&checks;
  EXPECT(lw_parse(NULL, 0, &d) == LW_STATUS_NOT_RSRC && d == NULL);
  d = (lw_doc *)&checks;
  EXPECT(lw_parse(NULL, 1, &d) == LW_STATUS_BAD_ARGUMENT && d == NULL);
  EXPECT(lw_parse((const uint8_t *)"RSRC", 4, NULL) == LW_STATUS_BAD_ARGUMENT);
  lw_retain(NULL);
  lw_release(NULL);
  lw_edit_abort(NULL);
  uint32_t n = 1;
  EXPECT(lw_rows(NULL, LW_T_SECTION, &n) == NULL && n == 0);
  n = 1;
  EXPECT(lw_rows(NULL, LW_T_COUNT_, &n) == NULL && n == 0);
  EXPECT(lw_find(NULL, LW_T_OBJECT, 0) == LW_NONE && lw_find(NULL, LW_T_NODE, 0) == LW_NONE);
  EXPECT(lw_describe(LW_T_COUNT_) == NULL && lw_table_count() == LW_T_COUNT_);
  section s[] = {{"STRG", 0, NULL, (const uint8_t *)"text", 4}};
  buf img = build((image){s, 1, NULL, {0, 0, 32}, NULL, 0, 0, 0});
  lw_doc *base = NULL;
  EXPECT(lw_parse(img.p, img.len, &base) == LW_STATUS_OK && base != NULL);
  lw_doc *inner = (lw_doc *)&checks;
  EXPECT(lw_open(base, 0, &inner) == LW_STATUS_BAD_ARGUMENT && inner == NULL);
  size_t len = 0;
  EXPECT(lw_emit(base, (lw_emit_form)7, NULL, 0, &len) == LW_STATUS_BAD_ARGUMENT);
  EXPECT(lw_emit(base, LW_EMIT_FORM_INFLATED, NULL, 0, &len) == LW_STATUS_BUFFER_TOO_SMALL && len == img.len);
  len = 0;
  EXPECT(lw_emit(base, LW_EMIT_FORM_INFLATED, NULL, img.len, &len) == LW_STATUS_BAD_ARGUMENT && len == img.len);
  EXPECT(lw_emit(NULL, LW_EMIT_FORM_INFLATED, NULL, 0, &len) == LW_STATUS_BAD_ARGUMENT);
  lw_edit *e = (lw_edit *)&checks;
  EXPECT(lw_edit_begin(NULL, &e) == LW_STATUS_BAD_ARGUMENT && e == NULL);
  EXPECT(lw_edit_begin(base, NULL) == LW_STATUS_BAD_ARGUMENT);
  EXPECT(lw_edit_begin(base, &e) == LW_STATUS_OK && e != NULL);
  const lw_opaque *o = lw_rows(base, LW_T_OPAQUE, &n);
  lw_opaque copy = o[0];
  lw_release(base);
  lw_span at = {7, 7};
  EXPECT(lw_edit_bytes(e, NULL, 1, &at) == LW_STATUS_BAD_ARGUMENT && at.at == 7 && at.len == 7);
  EXPECT(lw_edit_bytes(e, (const uint8_t *)"more", 4, NULL) == LW_STATUS_BAD_ARGUMENT);
  EXPECT(lw_edit_bytes(e, (const uint8_t *)"more", 4, &at) == LW_STATUS_OK && at.len == 4);
  EXPECT(lw_edit_table(e, LW_T_OBJECT, NULL, 0) == LW_STATUS_INVALID_EDIT);
  EXPECT(lw_edit_table(e, LW_T_TAG, NULL, 0) == LW_STATUS_INVALID_EDIT);
  EXPECT(lw_edit_table(e, LW_T_OPAQUE, NULL, 1) == LW_STATUS_BAD_ARGUMENT);
  EXPECT(lw_edit_table(e, LW_T_OPAQUE, &copy, 1) == LW_STATUS_OK);
  lw_doc *edited = (lw_doc *)&checks;
  EXPECT(lw_edit_commit(e, &edited, NULL) == LW_STATUS_OK && edited != NULL);
  size_t pool_len = 0;
  const uint8_t *pool = lw_pool(edited, &pool_len);
  const lw_opaque *eo = lw_rows(edited, LW_T_OPAQUE, &n);
  EXPECT(n == 1 && eo[0].bytes.len == 4 && memcmp(pool + eo[0].bytes.at, "text", 4) == 0 &&
         memcmp(pool + at.at, "more", 4) == 0);
  EXPECT(lw_edit_begin(edited, &e) == LW_STATUS_OK);
  lw_doc *refused = (lw_doc *)&checks;
  EXPECT(lw_edit_table(e, LW_T_FILE, NULL, 0) == LW_STATUS_OK);
  EXPECT(lw_edit_commit(e, &refused, NULL) == LW_STATUS_INVALID_EDIT && refused == NULL);
  EXPECT(lw_edit_begin(edited, &e) == LW_STATUS_OK);
  EXPECT(lw_edit_commit(e, NULL, NULL) == LW_STATUS_BAD_ARGUMENT);
  lw_retain(edited);
  lw_release(edited);
  lw_release(edited);
  free(img.p);
}

int main(void) {
  contracts();
  every_record_form();
  compressed_sections();
  container_deviations();
  framing_stops();
  c_heap();
  nested_document();
  png_wrapper();
  edits();
  misread_edits();
  catalog();
  description();
  refused();
  declared_sections();
  data_spaces();
  data_space_stops();
  utf8_texts();
  empty_tables();
  bare_tag_store();
  diagram_tables();
  rowless_arrays();
  printf("api checks %d  failures %d\n", checks, failures);
  return failures != 0;
}
