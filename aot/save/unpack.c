// Unpacks a Palworld save with the game's own decompressor, from your own copy of the game (nothing of the game is in here).
//   unpack <Palworld-Win64-Shipping.exe> <RVA of OodleLZ_Decompress> <in.sav> <out.gvas>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>
static uint8_t* load(const char* p, size_t* n) {
  int f = open(p, O_RDONLY); struct stat s; if (f < 0 || fstat(f, &s)) { perror(p); exit(1); }
  *n = s.st_size; void* m = mmap(0, *n, PROT_READ, MAP_PRIVATE, f, 0); if (m == MAP_FAILED) exit(1); return m;
}
#include <signal.h>
#include <sys/ucontext.h>
static void crash(int n, siginfo_t* i, void* c) {
  ucontext_t* u = c; fprintf(stderr, "signal %d at %llx, reading %p, rsp %llx\n", n, u->uc_mcontext->__ss.__rip, i->si_addr, u->uc_mcontext->__ss.__rsp); _exit(1);
}
typedef int64_t (__attribute__((ms_abi)) *dec_t)(const void*, int64_t, void*, int64_t, int, int, int, void*, int64_t, void*, void*, void*, int64_t, int);
// Windows functions the decompressor may call. Any other one prints its name and stops.
#define W __attribute__((ms_abi))
static W void* w_memcpy(void* d, const void* s, size_t n) { return memmove(d, s, n); }
static W void* w_memset(void* d, int v, size_t n) { return memset(d, v, n); }
static W int w_memcmp(const void* a, const void* b, size_t n) { return memcmp(a, b, n); }
static W void w_missing(const char* name) { fprintf(stderr, "needs %s\n", name); _exit(1); }
static void imports(uint8_t* m, uint8_t* pe) {
  uint8_t* t = mmap(0, 1 << 20, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON, -1, 0); size_t k = 0;
  for (uint32_t* d = (uint32_t*)(m + *(uint32_t*)(pe + 24 + 112 + 8)); d[4]; d += 5)
    for (uint64_t* a = (uint64_t*)(m + d[4]); *a; a++) {
      if (*a >> 63) continue;
      const char* n = (char*)m + *a + 2; void* f = !strcmp(n, "memcpy") || !strcmp(n, "memmove") ? (void*)w_memcpy : !strcmp(n, "memset") ? (void*)w_memset : !strcmp(n, "memcmp") ? (void*)w_memcmp : 0;
      if (!f) { // mov rcx, name; mov rax, w_missing; and rsp, -16; sub rsp, 40; jmp rax
        if (k + 40 > 1 << 20) continue;
        uint8_t* q = t + k; k += 40; memcpy(q, "\x48\xb9", 2); memcpy(q + 2, &n, 8); memcpy(q + 10, "\x48\xb8", 2);
        void* g = w_missing; memcpy(q + 12, &g, 8); memcpy(q + 20, "\x48\x83\xe4\xf0\x48\x83\xec\x28\xff\xd0", 10); f = q;
      }
      *a = (uint64_t)f;
    }
  mprotect(t, 1 << 20, PROT_READ | PROT_EXEC);
}
int main(int c, char** v) {
  if (c != 5) return 2;
  struct sigaction a = {.sa_sigaction = crash, .sa_flags = SA_SIGINFO}; sigaction(SIGSEGV, &a, 0); sigaction(SIGBUS, &a, 0);
  size_t n, sn; uint8_t *e = load(v[1], &n), *s = load(v[3], &sn);
  uint8_t* pe = e + *(uint32_t*)(e + 0x3c); int ns = *(uint16_t*)(pe + 6); uint8_t* sec = pe + 24 + *(uint16_t*)(pe + 20);
  uint64_t base = *(uint64_t*)(pe + 48); uint32_t size = *(uint32_t*)(pe + 80);
  uint8_t* m = mmap((void*)base, (size + 0xfff) & ~0xfffu, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON, -1, 0);
  if (m != (void*)base) { fprintf(stderr, "address %llx is taken\n", base); return 1; }
  for (int i = 0; i < ns; i++) { uint32_t* h = (uint32_t*)(sec + 40 * i + 8); memcpy(m + h[1], e + h[3], h[2] < h[0] || !h[0] ? h[2] : h[0]); }
  imports(m, pe);
  uint32_t* t = (uint32_t*)(sec + 8);
  if (mprotect(m + 0x1000, (t[0] + 0xfff) & ~0xfffu, PROT_READ | PROT_EXEC)) { perror("mprotect"); return 1; }
  uint32_t u = *(uint32_t*)s, p = *(uint32_t*)(s + 4); if (memcmp(s + 8, "PlM", 3) || p + 12 > sn) { fprintf(stderr, "not a PlM save\n"); return 1; }
  uint8_t* o = calloc(1, u + 256); size_t wn = 8 << 20; void* w = calloc(1, wn);
  int64_t r = ((dec_t)(base + strtoull(v[2], 0, 16)))(s + 12, p, o, u, 1, 0, 0, 0, 0, 0, 0, w, wn, 3);
  fprintf(stderr, "unpacked %lld of %u, starts %.4s\n", r, u, o); if (r != u) return 1;
  FILE* f = fopen(v[4], "wb"); fwrite(o, 1, u, f); return fclose(f);
}
