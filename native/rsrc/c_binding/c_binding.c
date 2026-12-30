#define LW_ASSERT_LAYOUT
#include "labwright_rsrc.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int checks, failures;

static void expect(int ok, const char *what, int line) {
  checks++;
  if (!ok) {
    failures++;
    fprintf(stderr, "FAIL line %d: %s\n", line, what);
  }
}

#define EXPECT(x) expect((x), #x, __LINE__)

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

typedef struct counts {
  size_t objects, nodes, terminals, wires, segments;
} counts;

static void walk(const lw_object *o, const lw_object *owner, counts *n);

static void walk_value(lw_value v, const lw_object *owner, counts *n) {
  switch (v.kind) {
    case LW_VALUE_KIND_OBJECT:
      walk(v.as.object, owner, n);
      break;
    case LW_VALUE_KIND_LIST:
      for (size_t i = 0; i < v.as.list->items.len; i++) walk_value(v.as.list->items.ptr[i].value, owner, n);
      break;
    case LW_VALUE_KIND_RECORD:
      for (size_t i = 0; i < v.as.record->rest.len; i++) walk_value(v.as.record->rest.ptr[i].value, owner, n);
      break;
    default:
      break;
  }
}

static void walk(const lw_object *o, const lw_object *owner, counts *n) {
  n->objects++;
  EXPECT((owner == NULL) == (o->owner == NULL));
  for (size_t i = 0; i < o->rest.len; i++) walk_value(o->rest.ptr[i].value, o, n);
  switch (o->kind) {
    case LW_OBJECT_KIND_FRAME:
      for (size_t i = 0; i < o->as.frame->objects.len; i++) walk(o->as.frame->objects.ptr[i], o, n);
      for (size_t i = 0; i < o->as.frame->signals.len; i++) walk(o->as.frame->signals.ptr[i], o, n);
      break;
    case LW_OBJECT_KIND_WIRE:
      n->wires++;
      n->segments += o->as.wire->segments.len;
      for (size_t i = 0; i < o->as.wire->ends.len; i++) EXPECT(o->as.wire->ends.ptr[i].segment < o->as.wire->segments.len);
      break;
    case LW_OBJECT_KIND_PRIMITIVE:
    case LW_OBJECT_KIND_NODE:
    case LW_OBJECT_KIND_SUB_VI:
      n->nodes++;
      for (size_t i = 0; i < o->as.node->terminals.len; i++) {
        const lw_object *t = o->as.node->terminals.ptr[i];
        n->terminals++;
        EXPECT(t->kind == LW_OBJECT_KIND_TERMINAL_HOLDER);
        EXPECT(t->as.terminal_holder->index == i);
      }
      break;
    case LW_OBJECT_KIND_STRUCTURE:
    case LW_OBJECT_KIND_LOOP:
    case LW_OBJECT_KIND_FLAT_SEQUENCE:
    case LW_OBJECT_KIND_CASE_STRUCTURE:
      n->nodes++;
      for (size_t i = 0; i < o->as.structure->frames.len; i++) walk(o->as.structure->frames.ptr[i], o, n);
      break;
    default:
      break;
  }
}

static lw_doc_source source_of(const char *path) {
  size_t n = strlen(path);
  return n >= 4 && strcmp(path + n - 4, ".png") == 0 ? LW_DOC_SOURCE_SNIPPET : LW_DOC_SOURCE_RSRC;
}

static const lw_vi *vi_of(const lw_doc *doc) {
  return doc->kind == LW_DOC_KIND_VI || doc->kind == LW_DOC_KIND_CONTROL ? doc->as.vi : NULL;
}

static lw_slice_u8 name_of(const lw_doc *doc) {
  const lw_vi *vi = vi_of(doc);
  return vi ? vi->name : (lw_slice_u8){0};
}

static void check_file(const char *path) {
  bytes b = load(path);
  const lw_doc *doc = NULL;
  EXPECT(lw_parse(b.p, b.len, source_of(path), &doc) == LW_STATUS_OK && doc != NULL);
  if (!doc) return;
  counts n = {0};
  const lw_vi *vi = vi_of(doc);
  if (vi && vi->block_diagram.root) walk(vi->block_diagram.root, NULL, &n);
  uint8_t *inflated = NULL, *stored = NULL, *again = NULL;
  size_t inflated_len = 0, stored_len = 0, again_len = 0;
  EXPECT(lw_emit(doc, LW_DOC_FORM_INFLATED, &inflated, &inflated_len) == LW_STATUS_OK && inflated_len > 0);
  EXPECT(lw_emit(doc, LW_DOC_FORM_STORED, &stored, &stored_len) == LW_STATUS_OK && stored_len > 0);
  const lw_doc *reparsed = NULL;
  EXPECT(lw_parse(stored, stored_len, LW_DOC_SOURCE_RSRC, &reparsed) == LW_STATUS_OK);
  if (reparsed) {
    EXPECT(lw_emit(reparsed, LW_DOC_FORM_INFLATED, &again, &again_len) == LW_STATUS_OK);
    EXPECT(again_len == inflated_len && memcmp(again, inflated, inflated_len) == 0);
    lw_slice_u8 again_name = name_of(reparsed), name = name_of(doc);
    EXPECT(again_name.len == name.len && (name.len == 0 || memcmp(again_name.ptr, name.ptr, name.len) == 0));
  }
  if (n.objects != 0)
    printf("%s: %.*s, %zu objects, %zu nodes, %zu terminals, %zu wires, %zu segments, %zu bytes\n", path, (int)vi->name.len,
         (const char *)vi->name.ptr, n.objects, n.nodes, n.terminals, n.wires, n.segments, inflated_len);
  lw_bytes_free(inflated);
  lw_bytes_free(stored);
  lw_bytes_free(again);
  lw_free(reparsed);
  lw_free(doc);
  free(b.p);
}

int main(int argc, char **argv) {
  EXPECT(lw_abi_version() == LW_ABI_VERSION);
  const lw_doc *none = (const lw_doc *)1;
  EXPECT(lw_parse((const uint8_t *)"not a file", 10, LW_DOC_SOURCE_RSRC, &none) == LW_STATUS_NOT_RSRC && none == NULL);
  lw_free(NULL);
  lw_bytes_free(NULL);
  static const uint8_t pool[] = {0, 0, 0, 1, 0, 4, 0, 0, 0, 1, 0, 0};
  const lw_flattened *value = NULL;
  EXPECT(lw_parse_flattened(pool, sizeof pool, LW_FLATTENED_KIND_TYPE_POOL, 0x20008000u, &value) == LW_STATUS_OK && value != NULL);
  if (value) {
    const lw_flattened_type_pool *types = &value->as.type_pool;
    EXPECT(value->kind == LW_FLATTENED_KIND_TYPE_POOL && types->version && types->version->major == 20);
    EXPECT(types->types.len == 1 && types->top.len == 1 && types->top.ptr[0] == &types->types.ptr[0]);
    uint8_t *out = NULL;
    size_t out_len = 0;
    EXPECT(lw_emit_flattened(value, &out, &out_len) == LW_STATUS_OK && out_len == sizeof pool && memcmp(out, pool, sizeof pool) == 0);
    lw_bytes_free(out);
  }
  lw_free(value);
  const lw_flattened *no_value = (const lw_flattened *)1;
  EXPECT(lw_parse_flattened(pool, 3, LW_FLATTENED_KIND_VARIANT, 0, &no_value) == LW_STATUS_NOT_FLATTENED && no_value == NULL);
  const lw_catalog *catalog = lw_get_catalog();
  EXPECT(catalog->primitive_side == 32);
  EXPECT(catalog->primitives.len > 0 && catalog->primitives.ptr[0].id < catalog->primitives.ptr[1].id);
  size_t frames = 0;
  for (size_t i = 0; i < catalog->kinds.len; i++) {
    if (catalog->kinds.ptr[i].kind == LW_OBJECT_KIND_FRAME) frames += catalog->kinds.ptr[i].classes.len;
  }
  EXPECT(frames > 0);
  for (int i = 1; i < argc; i++) check_file(argv[i]);
  if (failures != 0) fprintf(stderr, "c_binding: %d of %d checks failed\n", failures, checks);
  return failures != 0;
}
