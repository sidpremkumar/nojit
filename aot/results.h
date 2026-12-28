#pragma once
#include <algorithm>
#include <cstdint>
enum { R_NONE, R_DONE, R_FAULT, R_BADJUMP, R_TIMEOUT, R_THREAD, R_RUNTIME, R_MISSING, R_FPE, R_TRAP, R_ILL, R_CRASH, R_SKIPPED, R_COUNT };
static const char* StatusName[] = {"none", "finished", "fault", "bad-jump", "timeout", "needs-tls", "needs-help", "missing", "div-error", "trap", "illegal", "crash", "skipped"};
struct Result { uint32_t Status, Emulated; uint64_t Addr, Gpr, Xmm, Mem, Rax, Xmm0; };
