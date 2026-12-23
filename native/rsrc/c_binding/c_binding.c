#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "labwright_rsrc.h"

static int checks, failures;

static void expect(int ok, const char *what, int line) {
  checks++;
  if (!ok) {
    failures++;
    fprintf(stderr, "FAIL line %d: %s\n", line, what);
  }
}

#define EXPECT(x) expect((x), #x, __LINE__)
#define ROWS(doc, table, type, n) ((const type *)rows_of((doc), (table), sizeof(type), (n), __LINE__))

enum { TAG_STRG = 0x53545247u, TAG_VCTP = 0x56435450u };

typedef struct bytes {
  uint8_t *p;
  size_t len;
} bytes;

static bytes load(const char *path) {
  bytes b = {0};
  FILE *f = fopen(path, "rb");
  if (!f || fseek(f, 0, SEEK_END) != 0) exit(2);
  b.len = (size_t)ftell(f);
  rewind(f);
  b.p = malloc(b.len ? b.len : 1);
  if (!b.p || fread(b.p, 1, b.len, f) != b.len) exit(2);
  fclose(f);
  return b;
}

static const void *rows_of(const lw_doc *doc, lw_table table, size_t size, uint32_t *n, int line) {
  expect(lw_row_size(table) == size, "lw_row_size is the size of the row struct", line);
  *n = LW_NONE;
  const void *rows = lw_rows(doc, table, n);
  expect((rows == NULL) == (*n == 0), "lw_rows gives null exactly when the table is empty", line);
  return rows;
}

static lw_doc *parsed(bytes b) {
  lw_doc *d = NULL;
  EXPECT(lw_parse(b.p, b.len, &d) == LW_STATUS_OK && d != NULL);
  return d;
}

static int is_text(const lw_doc *d, lw_span s, const char *want) {
  size_t len = 0;
  const uint8_t *pool = lw_pool(d, &len);
  return (uint64_t)s.at + s.len <= len && s.len == strlen(want) && memcmp(pool + s.at, want, s.len) == 0;
}

static bytes emitted(const lw_doc *d, lw_emit_form form) {
  bytes b = {0};
  EXPECT(lw_emit(d, form, NULL, 0, &b.len) == LW_STATUS_BUFFER_TOO_SMALL);
  b.p = malloc(b.len);
  size_t len = 0;
  EXPECT(b.p && lw_emit(d, form, b.p, b.len, &len) == LW_STATUS_OK && len == b.len);
  return b;
}

static void emits(const lw_doc *d, lw_emit_form form, bytes want) {
  bytes b = emitted(d, form);
  EXPECT(b.len == want.len && memcmp(b.p, want.p, b.len) == 0);
  free(b.p);
}

static void minimal(bytes file) {
  lw_doc *d = parsed(file);
  uint32_t n = 0;
  const lw_section *s = ROWS(d, LW_T_SECTION, lw_section, &n);
  EXPECT(n == 2 && s[0].body_table == LW_T_VERSION && s[1].body_table == LW_T_TEXT_BLOCK && is_text(d, s[1].name, "a name"));
  EXPECT(lw_find(d, LW_T_SECTION, (uint64_t)TAG_STRG << 32) == 1 && lw_find(d, LW_T_SECTION, 0) == LW_NONE);
  const lw_version *v = ROWS(d, LW_T_VERSION, lw_version, &n);
  EXPECT(n == 1 && is_text(d, v[0].version_text, "8.6"));
  const lw_text_block *t = ROWS(d, LW_T_TEXT_BLOCK, lw_text_block, &n);
  EXPECT(n == 1 && t[0].form == LW_TEXT_FORM_COUNTED && is_text(d, t[0].text, "hi"));
  ROWS(d, LW_T_FAULT, lw_fault, &n);
  EXPECT(n == 0);
  ROWS(d, LW_T_OBJECT, lw_object, &n);
  EXPECT(n == 0);
  const lw_coverage *c = ROWS(d, LW_T_COVERAGE, lw_coverage, &n);
  EXPECT(n == 2 && c[1].section == 1 && c[1].inflated_len == 6);
  emits(d, LW_EMIT_FORM_INFLATED, file);
  emits(d, LW_EMIT_FORM_STORED, file);
  lw_release(d);
}

static void compressed(bytes file) {
  lw_doc *d = parsed(file);
  uint32_t n = 0;
  const lw_section *s = ROWS(d, LW_T_SECTION, lw_section, &n);
  EXPECT(n == 1 && s[0].compressed == 1);
  emits(d, LW_EMIT_FORM_STORED, file);
  bytes inflated = emitted(d, LW_EMIT_FORM_INFLATED);
  EXPECT(inflated.len > file.len);
  lw_doc *again = parsed(inflated);
  s = ROWS(again, LW_T_SECTION, lw_section, &n);
  EXPECT(n == 1 && s[0].compressed == 0);
  const lw_text_block *t = ROWS(again, LW_T_TEXT_BLOCK, lw_text_block, &n);
  EXPECT(n == 1 && is_text(again, t[0].text, "inflated text inflated text inflated text"));
  emits(again, LW_EMIT_FORM_INFLATED, inflated);
  free(inflated.p);
  lw_release(again);
  lw_release(d);
}

static void heap(bytes file) {
  lw_doc *d = parsed(file);
  uint32_t n = 0;
  const lw_record *r = ROWS(d, LW_T_RECORD, lw_record, &n);
  EXPECT(n == 3 && r[0].shape == LW_RECORD_SHAPE_OBJECT && r[0].end == 3 && r[1].shape == LW_RECORD_SHAPE_NUMBER &&
         r[1].value == 0x7f && r[2].shape == LW_RECORD_SHAPE_BYTES && r[2].extent == 2);
  const lw_heap *h = ROWS(d, LW_T_HEAP, lw_heap, &n);
  EXPECT(n == 1 && h[0].records_first == 0 && h[0].records_count == 3);
  const lw_object *o = ROWS(d, LW_T_OBJECT, lw_object, &n);
  EXPECT(n == 1 && o[0].oid == 5 && o[0].class_code == 0x123 && o[0].parent == LW_NONE);
  EXPECT(lw_find(d, LW_T_OBJECT, 5) == 0);
  emits(d, LW_EMIT_FORM_INFLATED, file);
  lw_release(d);
}

static void nested(bytes file, bytes inner_file) {
  lw_doc *d = parsed(file);
  uint32_t n = 0;
  const lw_section *s = ROWS(d, LW_T_SECTION, lw_section, &n);
  EXPECT(n == 1 && s[0].body_table == LW_T_FILE);
  lw_doc *inner = (lw_doc *)&checks;
  EXPECT(lw_open(d, 1, &inner) == LW_STATUS_BAD_ARGUMENT && inner == NULL);
  EXPECT(lw_open(NULL, 0, &inner) == LW_STATUS_BAD_ARGUMENT);
  EXPECT(lw_open(d, 0, &inner) == LW_STATUS_OK && inner != NULL);
  lw_retain(inner);
  lw_release(d);
  const lw_version *v = ROWS(inner, LW_T_VERSION, lw_version, &n);
  EXPECT(n == 1 && is_text(inner, v[0].version_text, "8.6"));
  emits(inner, LW_EMIT_FORM_STORED, inner_file);
  lw_release(inner);
}

static void refused(bytes file) {
  lw_doc *d = (lw_doc *)&checks;
  EXPECT(lw_parse((const uint8_t *)"not a file", 10, &d) == LW_STATUS_NOT_RSRC && d == NULL);
  EXPECT(lw_parse(file.p, file.len - 1, &d) == LW_STATUS_TRUNCATED && d == NULL);
  EXPECT(lw_parse(file.p, file.len, NULL) == LW_STATUS_BAD_ARGUMENT);
  EXPECT(lw_parse(NULL, 1, &d) == LW_STATUS_BAD_ARGUMENT);
  EXPECT(lw_parse_png(file.p, file.len, &d) == LW_STATUS_NOT_RSRC && d == NULL);
  EXPECT(lw_parse_png(NULL, 1, &d) == LW_STATUS_BAD_ARGUMENT);
  size_t len = 0;
  EXPECT(lw_emit(NULL, LW_EMIT_FORM_INFLATED, NULL, 0, &len) == LW_STATUS_BAD_ARGUMENT);
  d = parsed(file);
  EXPECT(lw_emit(d, (lw_emit_form)7, NULL, 0, &len) == LW_STATUS_BAD_ARGUMENT);
  EXPECT(lw_emit(d, LW_EMIT_FORM_INFLATED, NULL, file.len, &len) == LW_STATUS_BAD_ARGUMENT);
  lw_release(d);
  lw_retain(NULL);
  lw_release(NULL);
}

static void catalog(void) {
  EXPECT(lw_table_count() == LW_T_COUNT_ && lw_row_size(LW_T_COUNT_) == 0);
  uint32_t n = 0;
  const lw_tag *tags = ROWS(NULL, LW_T_TAG, lw_tag, &n);
  uint32_t at = lw_find(NULL, LW_T_TAG, TAG_VCTP);
  EXPECT(n > 0 && at < n && tags[at].body_table == LW_T_TYPE_POOL);
  EXPECT(lw_rows(NULL, LW_T_SECTION, &n) == NULL && n == 0);
  size_t len = 0;
  EXPECT(lw_pool(NULL, &len) != NULL && len > 0);
}

static bytes fixture(int argc, char **argv, const char *name) {
  for (int i = 1; i + 1 < argc; i += 2)
    if (strcmp(argv[i], name) == 0) return load(argv[i + 1]);
  fprintf(stderr, "usage: %s NAME PATH..., with the fixture %s among them\n", argv[0], name);
  exit(2);
}

int main(int argc, char **argv) {
  bytes minimal_file = fixture(argc, argv, "minimal"), compressed_file = fixture(argc, argv, "compressed"),
        heap_file = fixture(argc, argv, "heap"), nested_file = fixture(argc, argv, "nested");
  minimal(minimal_file);
  compressed(compressed_file);
  heap(heap_file);
  nested(nested_file, minimal_file);
  refused(minimal_file);
  catalog();
  free(minimal_file.p);
  free(compressed_file.p);
  free(heap_file.p);
  free(nested_file.p);
  printf("c binding checks %d  failures %d\n", checks, failures);
  return failures != 0;
}
