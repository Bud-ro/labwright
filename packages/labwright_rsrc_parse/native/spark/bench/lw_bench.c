#define _XOPEN_SOURCE 700
#include <dlfcn.h>
#include <ftw.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <sys/resource.h>
#include <time.h>

#include "labwright_rsrc.h"

#define LW_BENCH_MAX_OPEN_DIRECTORIES 32
#define LW_BENCH_BYTES_PER_KIB 1024.0
#define LW_BENCH_BYTES_PER_MB 1e6
#define LW_BENCH_NANOSECONDS_PER_SECOND 1e9

typedef lw_status (*lw_parse_fn)(const uint8_t *, size_t, uint32_t, lw_doc **, uint64_t *);
typedef void (*lw_free_fn)(void *);

typedef struct lw_file {
  uint8_t *bytes;
  size_t length;
} lw_file;

static const char *const extensions[] = {".vi", ".ctl", ".vim", ".vit", ".ctt"};
static lw_file *files;
static size_t file_count;
static size_t file_capacity;
static size_t total_bytes;

static int is_vi(const char *path) {
  const size_t length = strlen(path);
  for (size_t i = 0; i < sizeof extensions / sizeof extensions[0]; i++) {
    const size_t extension = strlen(extensions[i]);
    if (length >= extension && strcasecmp(path + length - extension, extensions[i]) == 0) return 1;
  }
  return 0;
}

static int load(const char *path, const struct stat *status, int kind, struct FTW *walk) {
  (void)status;
  (void)walk;
  if (kind != FTW_F || !is_vi(path)) return 0;
  FILE *stream = fopen(path, "rb");
  if (stream == NULL) return 1;
  if (fseek(stream, 0, SEEK_END) != 0) return 1;
  const long length = ftell(stream);
  if (length < 0 || fseek(stream, 0, SEEK_SET) != 0) return 1;
  uint8_t *bytes = malloc(length != 0 ? (size_t)length : 1);
  if (bytes == NULL || fread(bytes, 1, (size_t)length, stream) != (size_t)length) return 1;
  fclose(stream);
  if (file_count == file_capacity) {
    file_capacity = file_capacity != 0 ? 2 * file_capacity : 1024;
    files = realloc(files, file_capacity * sizeof *files);
    if (files == NULL) return 1;
  }
  files[file_count++] = (lw_file){bytes, (size_t)length};
  total_bytes += (size_t)length;
  return 0;
}

int main(int argc, char **argv) {
  if (argc < 3) {
    fprintf(stderr, "usage: lw-bench <library> <directory> [passes] [flags]\n");
    return 2;
  }
  const unsigned long passes = argc > 3 ? strtoul(argv[3], NULL, 10) : 1;
  const uint32_t flags = argc > 4 ? (uint32_t)strtoul(argv[4], NULL, 10) : LW_PARSE_HEAPS;
  void *library = dlopen(argv[1], RTLD_NOW);
  if (library == NULL) {
    fprintf(stderr, "%s\n", dlerror());
    return 1;
  }
  const lw_parse_fn parse = (lw_parse_fn)dlsym(library, "lw_parse");
  const lw_free_fn release = (lw_free_fn)dlsym(library, "lw_free");
  if (parse == NULL || release == NULL) return 1;
  if (nftw(argv[2], load, LW_BENCH_MAX_OPEN_DIRECTORIES, FTW_PHYS) != 0) return 1;

  size_t failures = 0;
  size_t objects = 0;
  struct timespec start;
  struct timespec finish;
  clock_gettime(CLOCK_MONOTONIC, &start);
  for (unsigned long pass = 0; pass < passes; pass++) {
    for (size_t i = 0; i < file_count; i++) {
      lw_doc *doc = NULL;
      const lw_status status = parse(files[i].bytes, files[i].length, flags, &doc, NULL);
      if (status == LW_OUT_OF_MEMORY) return 1;
      if (status != LW_OK) {
        failures++;
        continue;
      }
      objects += doc->column_len[LW_OBJECT_OID];
      release(doc);
    }
  }
  clock_gettime(CLOCK_MONOTONIC, &finish);
  const double seconds = (double)(finish.tv_sec - start.tv_sec) +
                         (double)(finish.tv_nsec - start.tv_nsec) / LW_BENCH_NANOSECONDS_PER_SECOND;
  const double megabytes = (double)total_bytes * (double)passes / LW_BENCH_BYTES_PER_MB;
  struct rusage usage;
  getrusage(RUSAGE_SELF, &usage);
  printf("files=%zu passes=%lu bytes=%zu failures=%zu objects=%zu seconds=%.3f mb_per_s=%.1f max_rss_mb=%.0f\n",
         file_count, passes, total_bytes, failures, objects, seconds, megabytes / seconds,
         (double)usage.ru_maxrss * LW_BENCH_BYTES_PER_KIB / LW_BENCH_BYTES_PER_MB);
  return 0;
}
