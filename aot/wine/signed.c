#include <dlfcn.h>
#include <fcntl.h>
#include <mach/mach.h>
#include <stdlib.h>
#include <sys/mman.h>
#include <unistd.h>
#include <stdio.h>
#include <string.h>
#include "signed.h"
#include "dlls.h"
#if __has_include("x64.h")
#include "x64.h"      // fixed addresses for the program's own libraries (aot/x64slots.py)
#define X64_MODS 1
#endif

extern const char dll_text[];
#define NSEG (sizeof dll_segs / sizeof dll_segs[0])

static int remap(uint64_t at, uint64_t size, const char* from, int overwrite) {
  vm_address_t a = at;
  vm_prot_t cur = 0, max = 0;
  kern_return_t kr = vm_remap(mach_task_self(), &a, size, 0, VM_FLAGS_FIXED | (overwrite ? VM_FLAGS_OVERWRITE : 0),
                              mach_task_self(), (vm_address_t)from, FALSE, &cur, &max, VM_INHERIT_NONE);
  if (kr || !(cur & VM_PROT_EXECUTE)) {
    fprintf(stderr, "[signed] cannot map code at %llx: %d\n", at, kr);
    return 1;
  }
  return 0;
}

// Code pages belonging to module m: inside its image, or the patch stubs after it.
static int code(int m, int stubs, int overwrite) {
  uint64_t lo = dll_mods[m].va + (stubs ? dll_mods[m].image : 0);
  uint64_t hi = stubs ? (m + 1 < DLL_COUNT ? dll_mods[m + 1].va : DLL_ARENA + DLL_ARENA_SIZE)
                      : dll_mods[m].va + dll_mods[m].image;
  for (size_t i = 0; i < NSEG; i++) {
    if (dll_segs[i].kind != 1 || dll_segs[i].va < lo || dll_segs[i].va >= hi) continue;
    if (remap(dll_segs[i].va, dll_segs[i].size, dll_text + dll_segs[i].off, overwrite)) return 1;
  }
  return 0;
}

#ifdef AOT_WANTED   // x64 builds: addresses for the emulator to translate up front (aot/starts.py)
extern const char want_start[], want_end[];
#endif

// Windows programs expect to sit here. Held from the first moment, so nothing else (the big
// code libraries above all) can take it, and let go when Wine loads the first .exe.
static const struct { uint64_t at, size; } program[] = {{0x140000000ull, 0xa000000}, {0x150000000ull, 0x100000}};
static int program_held;
// The emulator puts its dispatcher just past the Windows area. Held until the emulator is loading.
static const uint64_t disp_at = 0x178000000ull, disp_size = 0x100000;
static int disp_held;
static uint64_t (*tables)[4];     // translated code: index, entries, code, size
static int ntables;
static uint64_t* recording;
static char recording_path[1024];

void signed_finish(void) {
  if (recording) truncate(recording_path, recording[0]);
}

#ifdef X64_MODS
static char x64_held[sizeof x64_mods / sizeof x64_mods[0]];
#endif

// Steam's wrapper around the game unpacks its own checking code into a block of this size. It runs
// unchanged; it only gets the same address each launch, so that its translation can be signed too.
// The emulator compares a fingerprint of the unpacked code and won't use the translation if it differs.
#ifndef AOT_ANON_HASH
#define AOT_ANON_HASH 0
#endif
static const uint64_t anon_at = 0x7150000000ull, anon_size = 0x38000;
static int anon_held;
uint64_t signed_anon(size_t size) {
  if (!anon_held || size != anon_size) return 0;
  anon_held = 0;
  vm_deallocate(mach_task_self(), anon_at, anon_size);
  fprintf(stderr, "[signed] unpacked code goes to %llx\n", anon_at);
  return anon_at;
}

int signed_trim(void) {
  char path[1024];
  snprintf(path, sizeof path, "%s/Documents/blocks.new", getenv("HOME"));
  uint64_t used = 0;
  int fd = open(path, O_RDWR);
  if (fd < 0 || read(fd, &used, 8) != 8) return 1;
  return used < (uint64_t)lseek(fd, 0, SEEK_END) ? ftruncate(fd, used) != 0 : 0;
}

int signed_init(void) {
#ifdef AOT_WANTED
  for (int i = 0; i < 2; i++) {
    vm_address_t a = program[i].at;
    if (!vm_allocate(mach_task_self(), &a, program[i].size, VM_FLAGS_FIXED)) {
      vm_protect(mach_task_self(), a, program[i].size, FALSE, VM_PROT_NONE);
      program_held |= 1 << i;
      continue;
    }
    vm_size_t n = 0;
    vm_region_basic_info_data_64_t info;
    mach_msg_type_number_t c = VM_REGION_BASIC_INFO_COUNT_64;
    mach_port_t obj;
    vm_region_64(mach_task_self(), &a, &n, VM_REGION_BASIC_INFO_64, (vm_region_info_t)&info, &c, &obj);
    fprintf(stderr, "[signed] program address range %d is taken by %lx+%lx prot %d\n", i, (long)a, (long)n, info.protection);
    return 1;   // the game would load elsewhere, where none of its signed code fits: start over
  }
  // Every fixed address is taken now, before the recording file and the code libraries are mapped:
  // the system chooses where those go, and would sometimes choose one of these.
  // The whole Windows area is held while those are mapped (stubs sit between the images too).
  vm_address_t arena = DLL_ARENA;
  if (vm_allocate(mach_task_self(), &arena, DLL_ARENA_SIZE, VM_FLAGS_FIXED)) {
    fprintf(stderr, "[signed] the Windows address area is taken\n");
    return 1;
  }
  vm_address_t d = disp_at;
  if (!vm_allocate(mach_task_self(), &d, disp_size, VM_FLAGS_FIXED)) disp_held = 1;
  else fprintf(stderr, "[signed] the dispatcher address is taken\n");
#ifdef X64_MODS
  vm_address_t u = anon_at;
  if (!vm_allocate(mach_task_self(), &u, anon_size, VM_FLAGS_FIXED)) vm_protect(mach_task_self(), u, anon_size, FALSE, VM_PROT_NONE), anon_held = 1;
  for (size_t m = 0; m < sizeof x64_mods / sizeof x64_mods[0]; m++) {
    vm_address_t a = x64_mods[m].va;
    if (vm_allocate(mach_task_self(), &a, x64_mods[m].size, VM_FLAGS_FIXED)) fprintf(stderr, "[signed] address of %s is taken\n", x64_mods[m].name);
    else vm_protect(mach_task_self(), a, x64_mods[m].size, FALSE, VM_PROT_NONE), x64_held[m] = 1;
  }
#endif
  // The emulator needs 2 GB in one piece, reserved after this. The large files mapped below are placed
  // at random and sometimes left no hole that big: hold one, and give it back when they are in place.
  vm_address_t room = 0;
  const vm_size_t room_size = 0x80010000;
  if (vm_allocate(mach_task_self(), &room, room_size, VM_FLAGS_ANYWHERE)) room = 0, fprintf(stderr, "[signed] no room to hold for the emulator\n");
  // Windows puts its own pages at 0x7170000000 and up (shared data, thread and process blocks), and
  // Wine then reserves 0x7200000000 for itself, over whatever is there. The libraries below are large
  // enough to land in either by chance: hold both until they are in place.
  struct { vm_address_t at; vm_size_t size; } later[] = {{0x7170000000ull, 0x90000000ull}, {0x7200000000ull, 0x1ffff0000ull}};
  for (int i = 0; i < 2; i++)
    if (vm_allocate(mach_task_self(), &later[i].at, later[i].size, VM_FLAGS_FIXED))
      fprintf(stderr, "[signed] the address %llx that Windows needs later is taken\n", (unsigned long long)later[i].at), later[i].size = 0;
  // The emulator reads this page: recording file, its size, and up to two lists of addresses.
  vm_address_t w = 0x1787fc000ull;
  if (vm_allocate(mach_task_self(), &w, 0x4000, VM_FLAGS_FIXED)) return 1;
  uint64_t* head = (uint64_t*)w;
  char path[1024];
  snprintf(path, sizeof path, "%s/Documents/blocks.new", getenv("HOME"));
  int fd = open(path, O_RDWR | O_CREAT | O_TRUNC, 0644);
  const size_t cap = AOT_WANTED;
  if (fd < 0 || ftruncate(fd, cap)) { perror("[signed] recording file"); return 1; }
  uint64_t* f = mmap(NULL, cap, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
  close(fd);
  if (f == MAP_FAILED) { perror("[signed] recording map"); return 1; }
  f[0] = 32;
  recording = f, strcpy(recording_path, path);
  head[0] = (uint64_t)f, head[1] = cap, head[2] = (uint64_t)want_start;
  // A second list can be sent to the phone without reinstalling the app.
  snprintf(path, sizeof path, "%s/Documents/want.bin", getenv("HOME"));
  if ((fd = open(path, O_RDONLY)) >= 0) {
    off_t n = lseek(fd, 0, SEEK_END);
    void* l = n >= 16 ? mmap(NULL, n, PROT_READ, MAP_PRIVATE, fd, 0) : MAP_FAILED;
    if (l != MAP_FAILED) head[3] = (uint64_t)l, fprintf(stderr, "[signed] extra list: %llu addresses\n", *(uint64_t*)l);
    close(fd);
  }
  // Translated code recorded on earlier runs (aot/record.py): one signed library per recording.
  tables = (void*)(head + 5);
  static uint64_t* slots[16][2];
  for (int i = 0; i < 16; i++) {
    snprintf(path, sizeof path, "@executable_path/blocks%d.dylib", i);
    void* h = dlopen(path, RTLD_NOW);
    if (!h) {   // past the last one, or no room for it this launch: then start over, not without it
      const char* e = dlerror();
      if (e && strstr(e, "no such file") && i) break;
      fprintf(stderr, "[signed] %s\n", e);
      return 1;
    }
    const char *t = dlsym(h, "blk_text"), *te = dlsym(h, "blk_end"), *x = dlsym(h, "blk_index"), *xe = dlsym(h, "blk_index_end");
    if (!t || !te || !x || !xe) return 1;
    tables[i][0] = (uint64_t)x, tables[i][1] = (xe - x) / 16, tables[i][2] = (uint64_t)t, tables[i][3] = te - t;
    slots[i][0] = dlsym(h, "blk_slots"), slots[i][1] = dlsym(h, "blk_slots_end");
    if (!slots[i][0] || (const char*)slots[i][0] != te) return 1;
    head[4] = ntables = i + 1;
    fprintf(stderr, "[signed] library %d: %llu addresses, %llu MB, code at %p\n", i, tables[i][1], tables[i][3] >> 20, (void*)t);
  }
  // Jumps from one library into another go through slots (aot/link.cpp): library << 40 | offset, now addresses.
  for (int i = 0; i < ntables; i++) {
    uint64_t* e = slots[i][1];
    for (uint64_t* s = slots[i][0]; s < e; s++) {
      uint64_t to = *s >> 40, off = *s & 0xffffffffffull;
      if (to >= (uint64_t)ntables || off >= tables[to][3]) { fprintf(stderr, "[signed] library %d: bad slot\n", i); return 1; }
      *s = tables[to][2] + off;
    }
  }
#endif
#ifdef X64_MODS
  uint64_t* fingerprint = head + 5 + 16 * 4;
  fingerprint[0] = anon_at, fingerprint[1] = anon_size, fingerprint[2] = AOT_ANON_HASH;
#endif
  if (room) vm_deallocate(mach_task_self(), room, room_size), fprintf(stderr, "[signed] left 2 GB for the emulator at %lx\n", (long)room);
  for (int i = 0; i < 2; i++)
    if (later[i].size) vm_deallocate(mach_task_self(), later[i].at, later[i].size);
  // Hold just the images until Wine asks for each; the stubs can go in now.
  vm_deallocate(mach_task_self(), arena, DLL_ARENA_SIZE);
  for (int m = 0; m < DLL_COUNT; m++) {
    vm_address_t a = dll_mods[m].va;
    if (vm_allocate(mach_task_self(), &a, dll_mods[m].image, VM_FLAGS_FIXED)) {
      fprintf(stderr, "[signed] address of %s is taken\n", dll_mods[m].name);
      return 1;
    }
    if (code(m, 1, 0)) return 1;
  }
  return 0;
}

uint64_t signed_module(const uint16_t* path, size_t chars) {
  size_t start = chars;
  while (start && path[start - 1] != '\\') start--;
  // A program can ship its own copy of a Windows library (the game has its own dbghelp.dll): one that
  // has a fixed address and isn't in system32 is that copy, not Wine's.
  int own = 0;
#ifdef X64_MODS
  int system = 0;
  for (size_t at = 0; at + 8 <= chars; at++) {
    size_t i = 0;
    while (i < 8 && (path[at + i] | 0x20) == ("system32"[i] | 0x20)) i++;
    system |= i == 8;
  }
  for (size_t m = 0; m < sizeof x64_mods / sizeof x64_mods[0] && !system; m++) {
    size_t i = 0;
    while (start + i < chars && x64_mods[m].name[i] && (path[start + i] | 0x20) == (x64_mods[m].name[i] | 0x20)) i++;
    own |= start + i == chars && !x64_mods[m].name[i];
  }
#endif
  for (int m = 0; m < DLL_COUNT && !own; m++) {
    size_t i = 0;
    while (start + i < chars && dll_mods[m].name[i] && (path[start + i] | 0x20) == (dll_mods[m].name[i] | 0x20)) i++;
    if (start + i == chars && !dll_mods[m].name[i]) {
      vm_deallocate(mach_task_self(), dll_mods[m].va, dll_mods[m].image);
      if (disp_held && !strcmp(dll_mods[m].name, "xtajit64.dll"))
        vm_deallocate(mach_task_self(), disp_at, disp_size), disp_held = 0;
      fprintf(stderr, "[signed] %s wants %llx\n", dll_mods[m].name, dll_mods[m].va);
      return dll_mods[m].va;
    }
  }
#ifdef X64_MODS
  for (size_t m = 0; m < sizeof x64_mods / sizeof x64_mods[0]; m++) {
    size_t i = 0;
    while (start + i < chars && x64_mods[m].name[i] && (path[start + i] | 0x20) == (x64_mods[m].name[i] | 0x20)) i++;
    if (start + i == chars && !x64_mods[m].name[i]) {
      if (!x64_held[m]) break;      // a second copy goes wherever there is room
      x64_held[m] = 0;
      vm_deallocate(mach_task_self(), x64_mods[m].va, x64_mods[m].size);
      fprintf(stderr, "[signed] %s wants %llx\n", x64_mods[m].name, x64_mods[m].va);
      return x64_mods[m].va;
    }
  }
#endif
  if (program_held && chars > 4 && path[chars - 4] == '.' && (path[chars - 3] | 0x20) == 'e') {
    for (int i = 0; i < 2; i++)
      if (program_held >> i & 1) vm_deallocate(mach_task_self(), program[i].at, program[i].size);
    program_held = 0;
    fprintf(stderr, "[signed] program address range released\n");
    return 0;
  }
  fprintf(stderr, "[signed] no signed code for %.*s characters of image path\n", (int)(chars - start), "????????????????????????????????");
  return 0;
}

void signed_apply(void* base) {
  for (int m = 0; m < DLL_COUNT; m++)
    if ((uint64_t)base == dll_mods[m].va && !code(m, 0, 1)) fprintf(stderr, "[signed] %s runs signed code\n", dll_mods[m].name);
}

// Code that was generated on an earlier run and signed in: when the same bytes show up
// again and ask to run, map the signed copy over them.
extern const char dyn_text[], dyn_end[];
static uint64_t swapped[64];
static int nswapped;

int signed_dynamic(void* base, size_t size) {
  uint64_t a = (uint64_t)base;
  if ((a | size) & 0x3fff || !size) return 0;
  size_t hit = 0;
  for (uint64_t p = a; p < a + size; p += 0x4000)
    for (const char* q = dyn_text; q < dyn_end; q += 0x4000)
      if (!memcmp((void*)p, q, 0x4000) && nswapped < 64 && !remap(p, 0x4000, q, 1)) {
        swapped[nswapped++] = p;
        fprintf(stderr, "[signed] generated code at %llx runs signed\n", p);
        hit += 0x4000;
        break;
      }
  if (!hit) fprintf(stderr, "[signed] no signed copy of the code at %llx (%zx)\n", a, size);
  return hit == size;
}

int signed_contains(const void* p, size_t n) {
  uint64_t a = (uint64_t)p;
  for (int i = 0; i < nswapped; i++)
    if (a < swapped[i] + 0x4000 && a + n > swapped[i]) return 1;
  for (int i = 0; i < ntables; i++)
    if (a < tables[i][2] + tables[i][3] && a + n > tables[i][2]) return 1;
  if (a < DLL_ARENA || a >= DLL_ARENA + DLL_ARENA_SIZE) return 0;
  for (size_t i = 0; i < NSEG; i++)
    if (dll_segs[i].kind == 1 && a < dll_segs[i].va + dll_segs[i].size && a + n > dll_segs[i].va) return 1;
  return 0;
}

void signed_teb_key(pthread_key_t* key) {
  pthread_key_t k, extra[600];
  int n = 0;
  while (n < 600 && !pthread_key_create(&k, NULL)) {
    if (k == DLL_TEB_KEY) break;
    extra[n++] = k;
  }
  while (n) pthread_key_delete(extra[--n]);
  if (k != DLL_TEB_KEY) fprintf(stderr, "[signed] thread slot %d unavailable\n", DLL_TEB_KEY);
  *key = k;
}
