#include <mach/mach.h>
#include <pthread.h>
#include <sys/mman.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include "dll_load.h"
#include "dlls.h"

extern const char dll_text[], dll_data[];
static pthread_key_t teb_key;
static unsigned char peb[0x4000];

int dll_load(void) {
  vm_address_t arena = DLL_ARENA;
  kern_return_t kr = vm_allocate(mach_task_self(), &arena, DLL_ARENA_SIZE, VM_FLAGS_FIXED);
  if (kr) { fprintf(stderr, "cannot reserve DLL arena: %d\n", kr); return 1; }
  for (size_t i = 0; i < sizeof dll_segs / sizeof dll_segs[0]; i++) {
    vm_address_t at = dll_segs[i].va;
    size_t size = dll_segs[i].size;
    if (dll_segs[i].kind == 1) {
      // Share the signed pages at the DLL's address: no JIT, no writable code.
      vm_prot_t cur = 0, max = 0;
      kr = vm_remap(mach_task_self(), &at, size, 0, VM_FLAGS_FIXED | VM_FLAGS_OVERWRITE,
                    mach_task_self(), (vm_address_t)(dll_text + dll_segs[i].off), FALSE, &cur, &max,
                    VM_INHERIT_NONE);
      if (kr || !(cur & VM_PROT_EXECUTE)) { fprintf(stderr, "remap %zx: %d prot %d\n", (size_t)at, kr, cur); return 1; }
    } else {
      if (mmap((void*)at, size, PROT_READ | PROT_WRITE, MAP_FIXED | MAP_PRIVATE | MAP_ANON, -1, 0) == MAP_FAILED) return 1;
      memcpy((void*)at, dll_data + dll_segs[i].off, size);
      if (dll_segs[i].kind == 0 && mprotect((void*)at, size, PROT_READ)) return 1;
    }
  }
  // Windows code reads the TEB from a fixed thread slot; claim that slot.
  pthread_key_t k, extra[600];
  int n = 0;
  while (n < 600 && !pthread_key_create(&k, NULL)) {
    if (k == DLL_TEB_KEY) { teb_key = k; break; }
    extra[n++] = k;
  }
  while (n) pthread_key_delete(extra[--n]);
  if (teb_key != DLL_TEB_KEY) { fprintf(stderr, "thread slot %d unavailable\n", DLL_TEB_KEY); return 1; }
  return 0;
}

unsigned char* dll_peb(void) { return peb; }

void* dll_new_teb(void) {
  unsigned char* teb = calloc(1, 0x4000);
  uint64_t tid = 0, pid = getpid();
  pthread_threadid_np(NULL, &tid);
  uint64_t top = (uint64_t)pthread_get_stackaddr_np(pthread_self());
  uint64_t low = top - pthread_get_stacksize_np(pthread_self());
  memcpy(teb + 0x08, &top, 8);
  memcpy(teb + 0x10, &low, 8);
  uint64_t self = (uint64_t)teb, p = (uint64_t)peb;
  memcpy(teb + 0x30, &self, 8);
  memcpy(teb + 0x40, &pid, 8);
  memcpy(teb + 0x48, &tid, 8);
  memcpy(teb + 0x60, &p, 8);
  pthread_setspecific(teb_key, teb);
  return teb;
}
