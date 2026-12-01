#include <stddef.h>
#include <stdint.h>

extern void *__libc_malloc(size_t size);
extern void *__libc_calloc(size_t count, size_t size);
extern void *__libc_realloc(void *block, size_t size);
extern void __libc_free(void *block);

static int tracking;
static int64_t fail_at;
static int64_t calls;
static int64_t live;

void lw_oom_track(int64_t failing_call) {
  fail_at = failing_call;
  calls = 0;
  live = 0;
  tracking = 1;
}

void lw_oom_stop(void) { tracking = 0; }

void lw_oom_resume(void) { tracking = 1; }

int64_t lw_oom_calls(void) { return calls; }

int64_t lw_oom_live(void) { return live; }

static int refused(void) {
  if (!tracking) return 0;
  calls++;
  return calls == fail_at;
}

void *malloc(size_t size) {
  if (refused()) return NULL;
  void *block = __libc_malloc(size);
  if (tracking && block != NULL) live++;
  return block;
}

void *calloc(size_t count, size_t size) {
  if (refused()) return NULL;
  void *block = __libc_calloc(count, size);
  if (tracking && block != NULL) live++;
  return block;
}

void *realloc(void *block, size_t size) {
  if (refused()) return NULL;
  void *moved = __libc_realloc(block, size);
  if (tracking && block == NULL && moved != NULL) live++;
  if (tracking && block != NULL && size == 0) live--;
  return moved;
}

void free(void *block) {
  if (tracking && block != NULL) live--;
  __libc_free(block);
}
