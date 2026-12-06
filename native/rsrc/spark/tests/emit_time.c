#define _XOPEN_SOURCE 700
#include <ftw.h>
#include <inttypes.h>
#include <stdio.h>
#include <stdlib.h>
#include <time.h>

#include "labwright_rsrc.h"

enum { open_files = 32, rounds = 3 };

static double parse_seconds, emit_seconds;
static uint64_t files, parsed, emitted, emitted_bytes, failed;

static double seconds_between(const struct timespec *a, const struct timespec *b) {
  return (double)(b->tv_sec - a->tv_sec) + (double)(b->tv_nsec - a->tv_nsec) / 1e9;
}

static uint8_t *read_file(const char *path, size_t *len) {
  FILE *f = fopen(path, "rb");
  if (!f) return NULL;
  fseek(f, 0, SEEK_END);
  long size = ftell(f);
  fseek(f, 0, SEEK_SET);
  uint8_t *bytes = malloc(size > 0 ? (size_t)size : 1);
  if (bytes && fread(bytes, 1, (size_t)size, f) != (size_t)size) {
    free(bytes);
    bytes = NULL;
  }
  fclose(f);
  *len = (size_t)size;
  return bytes;
}

static int visit(const char *path, const struct stat *st, int type, struct FTW *ftw) {
  (void)st;
  (void)ftw;
  if (type != FTW_F) return 0;
  size_t len = 0;
  uint8_t *bytes = read_file(path, &len);
  if (!bytes) return 0;
  files++;
  lw_doc *doc = NULL;
  struct timespec t0, t1;
  clock_gettime(CLOCK_MONOTONIC, &t0);
  lw_status st_parse = lw_parse(bytes, len, &doc);
  clock_gettime(CLOCK_MONOTONIC, &t1);
  parse_seconds += seconds_between(&t0, &t1);
  free(bytes);
  if (st_parse != LW_OK) return 0;
  parsed++;
  size_t need = 0;
  if (lw_emit(doc, LW_EMIT_INFLATED, NULL, 0, &need) != LW_BUFFER_TOO_SMALL && need != 0) {
    failed++;
    lw_release(doc);
    return 0;
  }
  uint8_t *out = malloc(need ? need : 1);
  for (int r = 0; r < rounds && out; r++) {
    size_t got = 0;
    clock_gettime(CLOCK_MONOTONIC, &t0);
    lw_status st_emit = lw_emit(doc, LW_EMIT_INFLATED, out, need, &got);
    clock_gettime(CLOCK_MONOTONIC, &t1);
    emit_seconds += seconds_between(&t0, &t1);
    if (st_emit != LW_OK || got != need) {
      failed++;
      break;
    }
    emitted++;
    emitted_bytes += got;
  }
  free(out);
  lw_release(doc);
  return 0;
}

int main(int argc, char **argv) {
  if (argc != 2) {
    fprintf(stderr, "usage: %s CORPUS_DIR\n", argv[0]);
    return 2;
  }
  if (nftw(argv[1], visit, open_files, FTW_PHYS) != 0) return 1;
  printf("files %" PRIu64 "  parsed %" PRIu64 "  emits %" PRIu64 " (%d per document)  bytes %" PRIu64 "  failed %" PRIu64 "\n",
         files, parsed, emitted, rounds, emitted_bytes, failed);
  printf("parse time %.3f s  emit time %.3f s\n", parse_seconds, emit_seconds);
  return failed != 0;
}
