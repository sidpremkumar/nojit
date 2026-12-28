// The smallest "Windows startup": answers the memory system calls that signed
// ntdll makes and creates the process heap. It does not start the C runtime,
// which also needs the registry, files and language tables.
// A stopgap to prove the path; the real thing is Wine's Unix side.
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>
#include "dll_load.h"
#include "dlls.h"

#define PG 0x4000ull
#define GRAIN 0x10000ull  // Windows hands out memory in 64K units
#define NOT_IMPLEMENTED 0xc0000002u
#define NO_MEMORY 0xc0000017u

static struct { uint64_t base, size; } regions[4096];
static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
__attribute__((used)) static void* table[1024];
__attribute__((used)) static uint64_t current_call;
static uint64_t unknown_calls[64];
static int unknown_count;

static int host_prot(uint32_t p) {
  if (p & 0x01) return PROT_NONE;
  if (p & (0x04 | 0x08)) return PROT_READ | PROT_WRITE;
  return PROT_READ;  // never executable: all code is already signed in
}

static uint32_t allocate(void* proc, uint64_t* base, uint64_t zero_bits, uint64_t* size, uint32_t type, uint32_t protect) {
  uint64_t at = *base, len = *size, result = 0;
  if (!len) return 0xc000000du;
  if (!at || (type & 0x2000)) {  // reserve
    len = (len + PG - 1) & ~(PG - 1);
    char* raw = mmap(0, len + GRAIN, PROT_NONE, MAP_PRIVATE | MAP_ANON, -1, 0);
    if (raw == MAP_FAILED) return NO_MEMORY;
    char* start = (char*)(((uint64_t)raw + GRAIN - 1) & ~(GRAIN - 1));
    if (start != raw) munmap(raw, start - raw);
    munmap(start + len, raw + GRAIN - start);
    result = (uint64_t)start;
    pthread_mutex_lock(&lock);
    for (int i = 0; i < 4096; i++)
      if (!regions[i].base) { regions[i].base = result; regions[i].size = len; break; }
    pthread_mutex_unlock(&lock);
  } else {
    result = at & ~(PG - 1);
    len = ((at + len + PG - 1) & ~(PG - 1)) - result;
  }
  if ((type & 0x1000) && mprotect((void*)result, len, host_prot(protect))) return NO_MEMORY;
  *base = result;
  *size = len;
  return 0;
}

static uint32_t release(void* proc, uint64_t* base, uint64_t* size, uint32_t type) {
  if (type & 0x8000) {
    uint32_t st = 0xc000009fu;
    pthread_mutex_lock(&lock);
    for (int i = 0; i < 4096; i++)
      if (regions[i].base == *base) {
        munmap((void*)regions[i].base, regions[i].size);
        *size = regions[i].size;
        regions[i].base = 0;
        st = 0;
        break;
      }
    pthread_mutex_unlock(&lock);
    return st;
  }
  // Decommit only whole host pages, so neighbours keep their contents.
  uint64_t a = (*base + PG - 1) & ~(PG - 1), b = (*base + *size) & ~(PG - 1);
  if (b > a) mmap((void*)a, b - a, PROT_NONE, MAP_FIXED | MAP_PRIVATE | MAP_ANON, -1, 0);
  return 0;
}

static uint32_t protect_mem(void* proc, uint64_t* base, uint64_t* size, uint32_t prot, uint32_t* old) {
  uint64_t a = *base & ~(PG - 1), b = (*base + *size + PG - 1) & ~(PG - 1);
  if (old) *old = 0x04;
  if (mprotect((void*)a, b - a, host_prot(prot))) return 0xc000000du;
  *base = a;
  *size = b - a;
  return 0;
}

static uint32_t query_system(uint32_t cls, void* buf, uint32_t len, uint32_t* ret) {
  if (cls != 0 || len < 0x40) return NOT_IMPLEMENTED;  // SystemBasicInformation
  uint32_t* u = buf;
  uint64_t* q = buf;
  memset(buf, 0, 0x40);
  u[2] = 4096;            // page size
  u[3] = 0x100000;        // physical pages
  u[6] = GRAIN;           // allocation granularity
  q[4] = 0x10000;         // lowest user address
  q[5] = 0x7ffffffeffff;  // highest
  q[6] = (1ull << sysconf(_SC_NPROCESSORS_ONLN)) - 1;
  ((uint8_t*)buf)[0x38] = sysconf(_SC_NPROCESSORS_ONLN);
  if (ret) *ret = 0x40;
  return 0;
}

static int unix_calls;
// Calls into Wine's Unix side, which this stopgap does not have.
static uint32_t unix_call(uint64_t handle, uint32_t code, void* args) {
  unix_calls++;
  return NOT_IMPLEMENTED;
}

static uint32_t unknown(void) {
  uint64_t id = current_call;
  for (int i = 0; i < unknown_count; i++)
    if (unknown_calls[i] == id) return NOT_IMPLEMENTED;
  if (unknown_count < 64) unknown_calls[unknown_count++] = id;
  return NOT_IMPLEMENTED;
}


// The thunks do `mov x8,#id; mov x9,x30; blr dispatcher`: jump to the handler
// and let it return straight to the thunk's caller.
__attribute__((naked)) static void dispatcher(void) {
  __asm__("adrp x16, _table@PAGE\n add x16, x16, _table@PAGEOFF\n"
          "ldr x16, [x16, x8, lsl #3]\n mov x30, x9\n"
          "adrp x17, _current_call@PAGE\n str x8, [x17, _current_call@PAGEOFF]\n br x16\n");
}

void dll_unknown_calls(void (*log)(const char*)) {
  if (unix_calls) {
    char line[64];
    snprintf(line, sizeof line, "  %d calls into Wine's Unix side went unanswered", unix_calls);
    log(line);
  }
  for (int i = 0; i < unknown_count; i++) {
    char line[64];
    snprintf(line, sizeof line, "  unanswered system call 0x%llx", unknown_calls[i]);
    log(line);
  }
}

// Returns 0 once the heap exists and the C runtime has started.
int dll_start(void) {
  for (int i = 0; i < 1024; i++) table[i] = (void*)unknown;
  table[SYS_NtAllocateVirtualMemory] = (void*)allocate;
  table[SYS_NtFreeVirtualMemory] = (void*)release;
  table[SYS_NtProtectVirtualMemory] = (void*)protect_mem;
  table[SYS_NtQuerySystemInformation] = (void*)query_system;
  *(void**)A___wine_syscall_dispatcher = (void*)dispatcher;
  *(void**)A___wine_unix_call_dispatcher = (void*)unix_call;

  static uint16_t cmdline[] = {'g', 'a', 'm', 'e', 0}, env[] = {0, 0};
  static unsigned char params[0x800];
  static struct { uint32_t bits; uint32_t pad; void* buffer; } tls_bitmap;
  unsigned char* peb = dll_peb();
  struct { uint16_t len, max; uint32_t pad; void* p; } str = {8, 10, 0, cmdline};
  memcpy(params + 0x60, &str, 16);
  memcpy(params + 0x70, &str, 16);
  void* envp = env;
  memcpy(params + 0x80, &envp, 8);
  void* pp = params;
  memcpy(peb + 0x20, &pp, 8);
  tls_bitmap.bits = 64;
  tls_bitmap.buffer = peb + 0x80;
  void* tb = &tls_bitmap;
  memcpy(peb + 0x78, &tb, 8);
  // Locks Windows creates at startup: {debug, count -1, recursion, owner, event, spin}.
  static struct { void* debug; int32_t count, recursion; void *owner, *event; uint64_t spin; } peb_lock, loader_lock;
  peb_lock.count = loader_lock.count = -1;
  void *pl = &peb_lock, *ll = &loader_lock;
  memcpy(peb + 0x38, &pl, 8);
  memcpy(peb + 0x110, &ll, 8);
  uint32_t cpus = sysconf(_SC_NPROCESSORS_ONLN);
  memcpy(peb + 0xb8, &cpus, 4);

  void* heap = ((void* (*)(uint32_t, void*, size_t, size_t, void*, void*))A_RtlCreateHeap)(2, 0, 0, 0, 0, 0);
  if (!heap) return 1;
  memcpy(peb + 0x30, &heap, 8);
  return 0;
}
