#define LWN_ASSERT_LAYOUT
#include "labwright_rsrc_next.h"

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

static void walk(const lwn_object *o, const lwn_object *owner, counts *n);

static void walk_value(lwn_value v, const lwn_object *owner, counts *n) {
  switch (v.kind) {
    case LWN_VALUE_KIND_OBJECT:
      walk(v.as.object, owner, n);
      break;
    case LWN_VALUE_KIND_LIST:
      for (size_t i = 0; i < v.as.list->items.len; i++) walk_value(v.as.list->items.ptr[i].value, owner, n);
      break;
    case LWN_VALUE_KIND_RECORD:
      for (size_t i = 0; i < v.as.record->rest.len; i++) walk_value(v.as.record->rest.ptr[i].value, owner, n);
      break;
    default:
      break;
  }
}

static void walk(const lwn_object *o, const lwn_object *owner, counts *n) {
  n->objects++;
  EXPECT((owner == NULL) == (o->owner == NULL));
  for (size_t i = 0; i < o->rest.len; i++) walk_value(o->rest.ptr[i].value, o, n);
  switch (o->kind) {
    case LWN_KIND_FRAME:
      for (size_t i = 0; i < o->as.frame->objects.len; i++) walk(o->as.frame->objects.ptr[i], o, n);
      for (size_t i = 0; i < o->as.frame->signals.len; i++) walk(o->as.frame->signals.ptr[i], o, n);
      break;
    case LWN_KIND_WIRE:
      n->wires++;
      n->segments += o->as.wire->segments.len;
      for (size_t i = 0; i < o->as.wire->ends.len; i++) EXPECT(o->as.wire->ends.ptr[i].segment < o->as.wire->segments.len);
      break;
    case LWN_KIND_PRIMITIVE:
    case LWN_KIND_NODE:
    case LWN_KIND_SUB_VI:
      n->nodes++;
      for (size_t i = 0; i < o->as.node->terminals.len; i++) {
        const lwn_object *t = o->as.node->terminals.ptr[i];
        n->terminals++;
        EXPECT(t->kind == LWN_KIND_TERMINAL_HOLDER);
        EXPECT(t->as.terminal_holder->index == i);
      }
      break;
    case LWN_KIND_STRUCTURE:
    case LWN_KIND_LOOP:
    case LWN_KIND_FLAT_SEQUENCE:
    case LWN_KIND_CASE_STRUCTURE:
      n->nodes++;
      for (size_t i = 0; i < o->as.structure->frames.len; i++) walk(o->as.structure->frames.ptr[i], o, n);
      break;
    default:
      break;
  }
}

static void check_file(const char *path) {
  bytes b = load(path);
  const lwn_doc *doc = NULL;
  EXPECT(lwn_parse(b.p, b.len, &doc) == LWN_STATUS_OK && doc != NULL);
  if (!doc) return;
  counts n = {0};
  if (doc->block_diagram) walk(doc->block_diagram->root, NULL, &n);
  uint8_t *inflated = NULL, *stored = NULL, *again = NULL;
  size_t inflated_len = 0, stored_len = 0, again_len = 0;
  EXPECT(lwn_emit(doc, LWN_DOC_FORM_INFLATED, &inflated, &inflated_len) == LWN_STATUS_OK && inflated_len > 0);
  EXPECT(lwn_emit(doc, LWN_DOC_FORM_STORED, &stored, &stored_len) == LWN_STATUS_OK && stored_len > 0);
  const lwn_doc *reparsed = NULL;
  EXPECT(lwn_parse(stored, stored_len, &reparsed) == LWN_STATUS_OK);
  if (reparsed) {
    EXPECT(lwn_emit(reparsed, LWN_DOC_FORM_INFLATED, &again, &again_len) == LWN_STATUS_OK);
    EXPECT(again_len == inflated_len && memcmp(again, inflated, inflated_len) == 0);
    EXPECT(reparsed->name.len == doc->name.len && memcmp(reparsed->name.ptr, doc->name.ptr, doc->name.len) == 0);
  }
  if (n.objects != 0)
    printf("%s: %.*s, %zu objects, %zu nodes, %zu terminals, %zu wires, %zu segments, %zu bytes\n", path, (int)doc->name.len,
         (const char *)doc->name.ptr, n.objects, n.nodes, n.terminals, n.wires, n.segments, inflated_len);
  lwn_bytes_free(inflated);
  lwn_bytes_free(stored);
  lwn_bytes_free(again);
  lwn_free(reparsed);
  lwn_free(doc);
  free(b.p);
}

int main(int argc, char **argv) {
  EXPECT(lwn_abi_version() == LWN_ABI_VERSION);
  const lwn_doc *none = (const lwn_doc *)1;
  EXPECT(lwn_parse((const uint8_t *)"not a file", 10, &none) == LWN_STATUS_NOT_RSRC && none == NULL);
  lwn_free(NULL);
  lwn_bytes_free(NULL);
  const lwn_catalog *catalog = lwn_get_catalog();
  EXPECT(catalog->primitive_side == 32);
  EXPECT(catalog->primitives.len > 0 && catalog->primitives.ptr[0].id < catalog->primitives.ptr[1].id);
  size_t frames = 0;
  for (size_t i = 0; i < catalog->kinds.len; i++) {
    if (catalog->kinds.ptr[i].kind == LWN_KIND_FRAME) frames += catalog->kinds.ptr[i].classes.len;
  }
  EXPECT(frames > 0);
  for (int i = 1; i < argc; i++) check_file(argv[i]);
  if (failures != 0) fprintf(stderr, "c_binding_next: %d of %d checks failed\n", failures, checks);
  return failures != 0;
}
