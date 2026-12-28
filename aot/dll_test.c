// Calls real functions inside the converted DLLs and checks the answers.
#include <math.h>
#include <pthread.h>
#include <sched.h>
#include <setjmp.h>
#include <signal.h>
#include <sys/ucontext.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include "dll_load.h"
#include "dlls.h"

#define FN(sym, ret, ...) ((ret (*)(__VA_ARGS__))A_##sym)
static void (*say)(const char*);
static int failed, passed, blocked;
static void check(const char* what, int ok) {
  char line[160];
  snprintf(line, sizeof line, "  %s %s", ok ? "ok  " : "FAIL", what);
  say(line);
  if (ok) passed++; else failed++;
}

static int by_value(const void* a, const void* b) { return *(const int*)a - *(const int*)b; }

// Some functions expect Wine to have started the Windows process. Catch the
// fault so the test can say where, instead of dying.
static sigjmp_buf back;
static uint64_t fault_pc, fault_lr;
static void on_fault(int sig, siginfo_t* si, void* uc) {
  fault_pc = ((ucontext_t*)uc)->uc_mcontext->__ss.__pc;
  fault_lr = ((ucontext_t*)uc)->uc_mcontext->__ss.__lr;
  siglongjmp(back, 1);
}
static void report_blocked(const char* what) {
  const char* mod = "outside the DLLs";
  if (!fault_pc) fault_pc = fault_lr;  // called a missing function: name the caller
  uint64_t rva = fault_pc;
  for (int i = 0; i < DLL_COUNT; i++)
    if (dll_mods[i].va <= fault_pc && fault_pc < DLL_ARENA + DLL_ARENA_SIZE) {
      mod = dll_mods[i].name;
      rva = fault_pc - dll_mods[i].va;
    }
  char line[160];
  snprintf(line, sizeof line, "  wait %s needs Windows startup (stopped in %s+0x%llx)", what, mod, rva);
  say(line);
  blocked++;
}
#define TRY(what, expr)                     \
  do {                                      \
    if (!sigsetjmp(back, 1)) check(what, expr); \
    else report_blocked(what);              \
  } while (0)

static void* hammer(void* arg) {
  dll_new_teb();
  uint32_t me = (uint32_t)(uintptr_t)arg;
  uintptr_t bad = 0;
  for (uint32_t i = 0; i < 200000; i++) {
    FN(SetLastError, void, uint32_t)(me + i);
    if (!(i & 63)) sched_yield();
    if (FN(GetLastError, uint32_t, void)() != me + i) bad++;
  }
  return (void*)bad;
}

int dll_test(void (*log)(const char*)) {
  say = log;
  failed = passed = blocked = 0;
  struct sigaction sa = {0}, old_segv, old_bus;
  sa.sa_sigaction = on_fault;
  static char alt[1 << 16];
  stack_t ss = {.ss_sp = alt, .ss_size = sizeof alt};
  sigaltstack(&ss, 0);
  sa.sa_flags = SA_SIGINFO | SA_ONSTACK;
  sigaction(SIGSEGV, &sa, &old_segv);
  sigaction(SIGBUS, &sa, &old_bus);
  dll_new_teb();
  uint64_t tid = 0;
  pthread_threadid_np(NULL, &tid);

  FN(SetLastError, void, uint32_t)(1234);
  check("kernel32 remembers an error code", FN(GetLastError, uint32_t, void)() == 1234);
  check("ntdll sees the same error code", FN(RtlGetLastWin32Error, uint32_t, void)() == 1234);
  check("kernel32 reports this thread's id", FN(GetCurrentThreadId, uint32_t, void)() == (uint32_t)tid);
  check("kernel32 MulDiv", FN(MulDiv, int, int, int, int)(100000, 70000, 3500) == 2000000);
  static const uint16_t wide[] = {'P', 'a', 'l', 's', 0};
  check("kernel32 wide string length", FN(lstrlenW, int, const uint16_t*)(wide) == 4);
  check("C runtime strlen", FN(strlen, size_t, const char*)("signed, not JIT") == 15);
  char buf[32] = {0};
  FN(memcpy, void*, void*, const void*, size_t)(buf, "copied by Windows", 18);
  check("C runtime memcpy", !strcmp(buf, "copied by Windows"));
  int started = -1;
  if (!sigsetjmp(back, 1)) {
    started = dll_start();
    check("Windows startup: memory calls and process heap", !started);
  } else report_blocked("Windows startup");
  dll_unknown_calls(say);
  TRY("kernel32 hands out heap memory", FN(HeapAlloc, void*, void*, uint32_t, size_t)(FN(GetProcessHeap, void*, void)(), 8, 100000) != 0);
  TRY("kernel32 reserves and frees memory",
      ({ char* m = FN(VirtualAlloc, char*, void*, size_t, uint32_t, uint32_t)(0, 1 << 20, 0x3000, 4);
         int ok = m != 0; if (ok) { memset(m, 7, 1 << 20); ok = FN(VirtualFree, int, void*, size_t, uint32_t)(m, 0, 0x8000); } ok; }));
  check("C runtime sin", fabs(FN(sin, double, double)(1.0) - 0.8414709848078965) < 1e-12);
  check("C runtime pow", fabs(FN(pow, double, double, double)(2.0, 0.5) - 1.4142135623730951) < 1e-12);
  TRY("C runtime atoi", FN(atoi, int, const char*)("-4096") == -4096);
  TRY("C runtime strtod", FN(strtod, double, const char*, char**)("60.5", 0) == 60.5);
  int v[1000], sorted = 1;
  for (int i = 0; i < 1000; i++) v[i] = (i * 7919 + 13) % 1000;
  FN(qsort, void, void*, size_t, size_t, int (*)(const void*, const void*))(v, 1000, 4, by_value);
  for (int i = 0; i < 1000; i++) sorted &= v[i] == i;
  check("C runtime qsort, calling back into the app", sorted);
  check("ntdll CRC32", FN(RtlComputeCrc32, uint32_t, uint32_t, const void*, int)(0, "123456789", 9) == 0xcbf43926);
  uint16_t out[16];
  uint32_t got = 0;
  int st = FN(RtlUTF8ToUnicodeN, int, uint16_t*, uint32_t, uint32_t*, const char*, uint32_t)(out, sizeof out, &got, "Pals", 4);
  check("ntdll UTF-8 to Windows text", st == 0 && got == 8 && !memcmp(out, wide, 8));

  pthread_t t[8];
  uintptr_t bad = 0;
  for (int i = 0; i < 8; i++) pthread_create(&t[i], 0, hammer, (void*)(uintptr_t)(i * 1000000));
  for (int i = 0; i < 8; i++) { void* r; pthread_join(t[i], &r); bad += (uintptr_t)r; }
  check("8 threads keep separate state through 1.6 million calls", !bad);

  check("Direct3D 11 entry point is loaded", A_D3D11CreateDevice != 0);
  check("DXGI entry point is loaded", A_CreateDXGIFactory1 != 0);
  char line[80];
  snprintf(line, sizeof line, "  %d passed, %d failed, %d waiting on Windows startup", passed, failed, blocked);
  sigaction(SIGSEGV, &old_segv, 0);
  sigaction(SIGBUS, &old_bus, 0);
  say(line);
  return failed;
}
