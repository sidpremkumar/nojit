// Runs every function in the game with made-up inputs and records what it did.
// Built twice: arm64 (translated code, no right to create code) and x86_64 (the original instructions).
#include "pe_image.h"
#include <atomic>
#include <map>
#include <pthread.h>
#include <pthread/qos.h>
#include <mutex>
#include <signal.h>
#include <sys/time.h>
#include <sys/ucontext.h>
#include <sys/wait.h>
#include <time.h>
#include "results.h"
#ifdef __arm64__
#include "layout.h"
extern "C" { void aot_enter(void*); void aot_abort(); void aot_looptop(); void aot_linker(); void aot_nohelper(); extern const uint8_t aot_code[], aot_code_end[], aot_frame[], aot_tables[]; }
#else
extern "C" { void x64_enter(void*); void x64_abort(); void x64_exit(); extern void* x64_cur; }
#endif

// The accuracy check keeps test memory far from everything. The phone twin must use addresses a phone has.
#ifndef AOT_ARENA
#define AOT_ARENA 0x500000000000ull
#define AOT_TEB 0x666600000000ull
#endif
constexpr uint64_t ARENA = AOT_ARENA, DATA = 0x10000, STACK = 0x40000, RETPAGE = 0x510000000000, TEB = AOT_TEB, TEBSIZE = 0x8000;
constexpr size_t GRAN = 0x4000;
static PEImage Img;
static uint8_t* Pristine;      // unchanged copy of the program's data
static std::vector<uint32_t> Dirty;
static uint8_t* Arena = (uint8_t*)ARENA;
static uint8_t FreshArena[DATA];

static uint64_t Rng;
static uint64_t Next() { Rng ^= Rng << 13, Rng ^= Rng >> 7, Rng ^= Rng << 17; return Rng; }
static uint64_t Mix(uint64_t H, const void* D, size_t N) {
  const uint64_t* P = (const uint64_t*)D;
  for (size_t i = 0; i < N / 8; i++) H = (H ^ P[i]) * 0x9FB21C651E98DF25ull, H ^= H >> 32;
  return H;
}

struct Regs { uint64_t G[16]; uint8_t X[16][16]; uint64_t RIP, HostSP; };
static Regs R;
static volatile sig_atomic_t Running, Ticks;
static int MaxTicks;
static volatile int Status;
static volatile uint64_t FaultAddr;
static uint64_t Emulated;

#ifdef __arm64__
static uint8_t* Frame;
static uint8_t StartFrame[FRAME_SIZE];
// Loads/stores with ordering must be aligned on arm64. x86 allows any address, so finish those by hand.
static bool EmulateUnaligned(ucontext_t* U) {
  auto& S = U->uc_mcontext->__ss;
  uint32_t I;
  memcpy(&I, (void*)S.__pc, 4);
  uint32_t Rt = I & 31, Rn = (I >> 5) & 31, Size = I >> 30;
  auto Get = [&](uint32_t r) -> uint64_t { return r == 31 ? 0 : r == 30 ? S.__lr : r == 29 ? S.__fp : S.__x[r]; };
  uint64_t Addr = Rn == 31 ? S.__sp : Get(Rn);
  bool Load;
  if ((I & 0x3FFFFC00) == 0x38BFC000 || (I & 0x3FFFFC00) == 0x08DFFC00) Load = true;       // ldapr, ldar
  else if ((I & 0x3FFFFC00) == 0x089FFC00) Load = false;                                    // stlr
  else if ((I & 0x3FE00C00) == 0x19400000 || (I & 0x3FE00C00) == 0x19000000) {              // ldapur, stlur
    Load = I & (1 << 22), Addr += (int64_t)(int32_t)(I << 11) >> 23;
  } else return false;
  uint64_t V = 0;
  // Touching memory here may fault for real; that is reported like any other fault.
  if (Load) {
    memcpy(&V, (void*)Addr, 1u << Size);
    if (Rt != 31) { if (Rt == 30) S.__lr = V; else if (Rt == 29) S.__fp = V; else S.__x[Rt] = V; }
  } else V = Get(Rt), memcpy((void*)Addr, &V, 1u << Size);
  S.__pc += 4;
  Emulated++;
  return true;
}
#endif

static void Leave(ucontext_t* U) {
#ifdef __arm64__
  auto& S = U->uc_mcontext->__ss;
  S.__x[28] = (uint64_t)Frame;
  S.__pc = (uint64_t)aot_abort;
#else
  U->uc_mcontext->__ss.__rip = (uint64_t)x64_abort;
#endif
}

static void HandleSignal(int Sig, siginfo_t* Info, void* Ctx) {
  auto* U = (ucontext_t*)Ctx;
  if (Sig == SIGALRM) {
    if (Running && ++Ticks >= MaxTicks) Status = R_TIMEOUT, Leave(U);
    return;
  }
  uint64_t A = (uint64_t)Info->si_addr;
#ifdef __arm64__
  uint64_t PC = U->uc_mcontext->__ss.__pc;
  if (Sig == SIGBUS && Running && EmulateUnaligned(U)) return;
#else
  uint64_t PC = U->uc_mcontext->__ss.__rip;
#endif
  // First write to a page of the program's data: allow it and remember to undo it.
  if ((Sig == SIGSEGV || Sig == SIGBUS) && Running && A - (uint64_t)Img.Base < Img.SizeOfImage && PC != A) {
    uint32_t Pg = (A - (uint64_t)Img.Base) & ~(GRAN - 1);
    bool Known = false;
    for (uint32_t D : Dirty) Known |= D == Pg;
    auto T = Img.Find(".text");
    bool Code = Pg + GRAN > T->VA && Pg < T->VA + T->VSize;
    if (!Known && !Code) {
      Dirty.push_back(Pg);
      mprotect(Img.Base + Pg, GRAN, PROT_READ | PROT_WRITE);
      return;
    }
  }
  if (!Running) {
    signal(Sig, SIG_DFL);
    return;
  }
  FaultAddr = A;
  Status = Sig == SIGFPE ? R_FPE : Sig == SIGTRAP ? R_TRAP : Sig == SIGILL ? R_ILL : PC == A ? R_BADJUMP : R_FAULT;
  if (A - TEB < 0x10000) Status = R_THREAD;                      // wants Windows' per-thread block
#ifdef __arm64__
  if (PC < 0x1000 || PC == (uint64_t)aot_nohelper) Status = R_RUNTIME, FaultAddr = 0;   // wants a helper this small runner does not have
#endif
  Leave(U);
}

#ifdef __arm64__
static void OnSignal(int Sig, siginfo_t* Info, void* Ctx) { HandleSignal(Sig, Info, Ctx); }
#else
extern "C" { uint64_t x64_hostgs, x64_guestgs = TEB; extern uint64_t x64_nowgs; void x64_setgs(uint64_t); }
// Windows and macOS keep different things behind the same register, so swap it around every signal.
__attribute__((no_stack_protector)) static void OnSignal(int Sig, siginfo_t* Info, void* Ctx) {
  uint64_t Was = x64_nowgs;                                         // put back exactly what was interrupted
  x64_setgs(x64_hostgs);
  HandleSignal(Sig, Info, Ctx);
  if (Running && ((ucontext_t*)Ctx)->uc_mcontext->__ss.__rip != (uint64_t)x64_abort) x64_setgs(Was);
}
#endif
static void ResetTeb();
static void OneCase(uint32_t RVA, uint32_t Seed, Result& Out, bool Print) {
  Rng = (uint64_t(RVA) << 20 | Seed) * 0x9E3779B97F4A7C15ull | 1;
  for (int i = 0; i < 4; i++) Next();
  // Memory full of plausible values: pointers back into it, small numbers and ordinary floats.
  uint64_t* M = (uint64_t*)Arena;
  for (size_t i = 0; i < DATA / 8; i++) {
    uint64_t V = Next();
    switch (V & 7) {
    case 0: case 1: case 2: M[i] = ARENA + ((V >> 8) % (DATA / 2) & ~15ull); break;
    case 3: M[i] = 0; break;
    case 4: M[i] = (V >> 8) & 0xFF; break;
    case 5: case 6: { float F[2] = {float(int(V >> 8 & 0xFFFF) - 32768) / 64.f, float(V >> 32 & 0xFF) / 32.f}; memcpy(&M[i], F, 8); break; }
    default: M[i] = (V >> 8 & 0xF) | (V >> 8 & 0xF0000);  // small numbers only: nothing that could be a mapped address
    }
  }
  memset(Arena + DATA, 0, STACK);
  memset(&R, 0, sizeof(R));
  for (int i = 0; i < 16; i++) R.G[i] = ARENA + (Next() % (DATA / 2) & ~15ull);
  // Windows passes the first four arguments in rcx, rdx, r8, r9. Vary pointers and small numbers.
  if (Seed & 1) R.G[2] = Next() & 0x3F;
  if (Seed & 2) R.G[8] = Next() & 0x3F, R.G[9] = Next() & 0xFF;
  for (int i = 0; i < 16; i++) { float F[4]; for (float& f : F) f = float(int(Next() & 0xFFFFF) - 0x80000) / 1024.f; memcpy(R.X[i], F, 16); }
  uint64_t SP = ARENA + DATA + STACK - 0x2000;
  R.G[4] = SP - 8;                                                   // as if just called
  uint64_t Ret = RETPAGE;
  memcpy((void*)(SP - 8), &Ret, 8);
  for (int i = 0; i < 8; i++) { uint64_t V = i & 1 ? ARENA + 0x100 * i : i; memcpy((void*)(SP + 0x20 + i * 8), &V, 8); }
  ResetTeb();
  Status = R_DONE, FaultAddr = 0, Ticks = 0, Emulated = 0;

#ifdef __arm64__
  memcpy(Frame, aot_frame, FRAME_SIZE);
  auto Set = [&](size_t O, uint64_t V) { memcpy(Frame + O, &V, 8); };
  static uint8_t* L1 = (uint8_t*)mmap(nullptr, 1 << 20, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
  static uint8_t* CR = (uint8_t*)mmap(nullptr, 8 << 20, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
  static bool Primed;
  if (!Primed) {
    Primed = true;
    for (uint64_t i = 0; i < (1 << 16); i++) ((uint64_t*)L1)[2 * i + 1] = i + 1;   // an address that belongs in the next entry
    for (size_t i = 0; i < (8 << 20) / 8; i++) ((uint64_t*)CR)[i] = 0x8000000000000001ull;
  }
  for (size_t O = OFF_PTRS; O + 8 <= OFF_NVC; O += 8) {
    uint64_t V;
    memcpy(&V, Frame + O, 8);
    if (!V) Set(O, (uint64_t)aot_nohelper);
  }
  Set(OFF_L1PTR, (uint64_t)L1), Set(OFF_L1MASK, ((1 << 16) - 1) << 4), Set(OFF_CALLRET, (uint64_t)CR + (4 << 20));
  Set(OFF_LOOPTOP, (uint64_t)aot_looptop), Set(OFF_LINKER, (uint64_t)aot_linker), Set(OFF_GS, TEB), Set(OFF_FS, TEB);
  for (int i = 0; i < NUM_NVC; i++) Set(OFF_NVCPTRS + i * 8, (uint64_t)Frame + OFF_NVC + i * 16);
  for (int i = 0; i < NUM_IDX; i++) Set(OFF_IDXPTRS + i * 8, (uint64_t)aot_tables + i * 4096);
  uint32_t MX = 0x1f80;
  memcpy(Frame + OFF_MXCSR, &MX, 4);
  memcpy(Frame + OFF_GREGS, R.G, 128), memcpy(Frame + OFF_XMM, R.X, 256);
  Set(OFF_RIP, GUEST_BASE + RVA);
  memcpy(StartFrame, Frame, FRAME_SIZE);
  Running = 1;
  aot_enter(Frame);
  Running = 0;
  memcpy(R.G, Frame + OFF_GREGS, 128), memcpy(R.X, Frame + OFF_XMM, 256);
  if (Status == R_DONE) {
    uint64_t RIP;
    memcpy(&RIP, Frame + OFF_RIP, 8);
    if (RIP != RETPAGE) {
      auto T = Img.Find(".text");
      uint64_t O = RIP - GUEST_BASE;
      Status = O >= T->VA && O < T->VA + T->VSize ? R_MISSING : R_BADJUMP, FaultAddr = RIP;
      if (RIP < 0x1000 && false) Status = R_RUNTIME;
    }
  }
#else
  R.RIP = (uint64_t)Img.Base + RVA;
  x64_hostgs = (uint64_t)pthread_self() + 224;                      // where macOS points it
  Running = 1;
  x64_enter(&R);
  Running = 0;
#endif
  uint64_t Mem = Mix(Mix(1, Arena, DATA), (void*)TEB, TEBSIZE);
  std::sort(Dirty.begin(), Dirty.end());
  for (uint32_t D : Dirty) {
    Mem = Mix(Mem + D, Img.Base + D, GRAN);
    memcpy(Img.Base + D, Pristine + D, GRAN);
    mprotect(Img.Base + D, GRAN, PROT_READ);
  }
  Dirty.clear();
  if (Print) {
    static const char* N[] = {"rax","rcx","rdx","rbx","rsp","rbp","rsi","rdi","r8","r9","r10","r11","r12","r13","r14","r15"};
    printf("status %s addr %#llx mem %016llx\n", StatusName[Status], (unsigned long long)FaultAddr, (unsigned long long)Mem);
    for (int i = 0; i < 16; i++) printf("%-3s %016llx  xmm%-2d %016llx%016llx\n", N[i], R.G[i], i, ((uint64_t*)R.X[i])[1], ((uint64_t*)R.X[i])[0]);
  }
  Out = {(uint32_t)Status, (uint32_t)Emulated, FaultAddr, Mix(2, R.G, 128), Mix(3, R.X, 256), Mem, R.G[0], *(uint64_t*)R.X[0]};
}

#ifdef __arm64__
static uint64_t NowNs() { timespec T; clock_gettime(CLOCK_MONOTONIC, &T); return T.tv_sec * 1000000000ull + T.tv_nsec; }
// Undoes writes to the program's data.
static void RestoreImage() {
  for (uint32_t D : Dirty) memcpy(Img.Base + D, Pristine + D, GRAN), mprotect(Img.Base + D, GRAN, PROT_READ);
  Dirty.clear();
}
// Re-enters a function N times and returns the nanoseconds spent in those runs only, or 0 if it cannot be timed cleanly.
// Setup, restoring and the first write faults all happen outside the clock. Check mixes in what the last run produced.
static uint64_t TimeCase(uint32_t RVA, uint32_t Seed, int N, uint64_t* Check) {
  Result X;
  OneCase(RVA, Seed, X, false);
  if (X.Status != R_DONE) return 0;
  auto Once = [&] {
    memcpy(Frame, StartFrame, OFF_HOSTSP);                             // only the guest registers and flags
    Ticks = 0, Status = R_DONE, Running = 1;
    aot_enter(Frame);
    Running = 0;
    return Status == R_DONE;
  };
  uint64_t Ns = 0, Helped = Emulated;
  if (Once() && Emulated == Helped) {                                  // one untimed run; skip code that needs the runner's help
    uint64_t T0 = NowNs();
    int i = 0;
    while (i < N && Once()) i++;
    if (i == N && Emulated == Helped) Ns = NowNs() - T0;
    if (Ns && Check) *Check = Mix(Mix(*Check, Frame + OFF_GREGS, 128), Frame + OFF_XMM, 256);
  }
  RestoreImage();
  return Ns;
}
struct BenchItem { uint32_t RVA, Seed; };
// Runs the same list over and over. Rate = whole rounds per second of time spent in translated code.
template<typename F> static void Bench(const std::vector<BenchItem>& L, int Seconds, F Report) {
  pthread_set_qos_class_self_np(QOS_CLASS_USER_INTERACTIVE, 0);
  for (int S = 0; S < Seconds; S++) {
    uint64_t T0 = NowNs(), Inside = 0, Check = 0;
    double Rounds = 0;
    size_t Timed = 0;
    do {
      uint64_t C = 1;
      Timed = 0;
      for (auto& I : L)
        if (uint64_t Ns = TimeCase(I.RVA, I.Seed, 512, &C)) Inside += Ns, Timed++;
      if (!Rounds) Check = C;
      Rounds++;
    } while (NowNs() - T0 < 1000000000ull);
    Report(S, Rounds * 1e9 / double(Inside), Timed, Check, 100.0 * Inside / (NowNs() - T0));
  }
}
#endif

// A minimal Windows thread block: self pointer, and thread-local storage that starts as zeros.
static void ResetTeb() {
  memset((void*)TEB, 0, TEBSIZE);
  auto P = [](size_t O, uint64_t V) { memcpy((void*)(TEB + O), &V, 8); };
  P(0x30, TEB), P(0x58, TEB + 0x2000), P(0x08, ARENA + DATA + STACK), P(0x10, ARENA + DATA);
  for (int i = 0; i < 64; i++) P(0x2000 + i * 8, TEB + 0x4000);
}

static void Setup() {
  auto Fix = [](uint64_t A, size_t N, int P) { void* Got = mmap((void*)A, N, P, MAP_PRIVATE | MAP_ANONYMOUS | (Img.Reserved ? MAP_FIXED : 0), -1, 0); if (Got != (void*)A) fprintf(stderr, "address %#llx is taken (got %p)\n", (unsigned long long)A, Got), exit(1); };
  Fix(ARENA, DATA + STACK, PROT_READ | PROT_WRITE);
  Fix(TEB, TEBSIZE, PROT_READ | PROT_WRITE);
  Pristine = (uint8_t*)mmap(nullptr, Img.SizeOfImage, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
  memcpy(Pristine, Img.Base, Img.SizeOfImage);
  mprotect(Img.Base, Img.SizeOfImage, PROT_READ);
#ifdef __arm64__
  Frame = (uint8_t*)mmap(nullptr, GRAN, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
#else
  auto T = Img.Find(".text");
  uint32_t A = T->VA & ~0xFFFu, B = (T->VA + T->VSize + 0xFFF) & ~0xFFFu;
  if (mprotect(Img.Base + A, B - A, PROT_READ | PROT_EXEC)) perror("exec"), exit(1);
  Fix(RETPAGE, 0x4000, PROT_READ | PROT_WRITE);
  uint8_t J[14] = {0xFF, 0x25, 0, 0, 0, 0};
  uint64_t X = (uint64_t)x64_exit;
  memcpy(J + 6, &X, 8), memcpy((void*)RETPAGE, J, 14);
  mprotect((void*)RETPAGE, 0x4000, PROT_READ | PROT_EXEC);
#endif
  static uint8_t Alt[1 << 17];
  stack_t SS {.ss_sp = Alt, .ss_size = sizeof(Alt)};
  sigaltstack(&SS, nullptr);
  struct sigaction SA {};
  SA.sa_sigaction = OnSignal, SA.sa_flags = SA_SIGINFO | SA_ONSTACK | SA_NODEFER;
  for (int S : {SIGSEGV, SIGBUS, SIGILL, SIGTRAP, SIGFPE, SIGALRM, SIGSYS}) sigaction(S, &SA, nullptr);
}

#ifndef AOT_IOS
int main(int argc, char** argv) {
  if (argc < 4) return fprintf(stderr, "usage: run program.exe starts.bin results.bin [seeds] [jobs] | run program.exe one RVA SEED\n"), 1;
  Img.Argv = argv;
#ifdef __arm64__
  // Prove the process really cannot create code, as on an iPhone.
  // Really try: a child process writes one instruction and calls it, by both routes.
  bool Exec = false;
  for (int Way = 0; Way < 2; Way++) {
    pid_t p = fork();
    if (!p) {
      void* P = mmap(nullptr, GRAN, PROT_READ | PROT_WRITE | (Way ? PROT_EXEC : 0), MAP_PRIVATE | MAP_ANONYMOUS | (Way ? MAP_JIT : 0), -1, 0);
      if (P == MAP_FAILED) _exit(1);
      if (Way) pthread_jit_write_protect_np(0);
      *(uint32_t*)P = 0xd65f03c0;
      if (Way) pthread_jit_write_protect_np(1);
      else if (mprotect(P, GRAN, PROT_READ | PROT_EXEC)) _exit(1);
      __builtin___clear_cache((char*)P, (char*)P + 4);
      ((void (*)())P)();
      _exit(0);
    }
    int St;
    waitpid(p, &St, 0);
    bool Ran = WIFEXITED(St) && WEXITSTATUS(St) == 0;
    if (getenv("AOT_VERBOSE")) printf("new code, route %d: %s (%#x)\n", Way + 1, Ran ? "ALLOWED" : "blocked", St);
    Exec |= Ran;
  }
  if (Exec && !getenv("AOT_ALLOW_EXEC")) return fprintf(stderr, "this process is allowed to create code; the test would prove nothing\n"), 1;
#endif
  if (!Img.Load(argv[1])) return 1;
  bool One = !strcmp(argv[2], "one");
#ifdef __arm64__
  MaxTicks = 40;
#else
  MaxTicks = 150;
#endif
  itimerval Tv {{0, 5000}, {0, 5000}};
  if (One) {
    Setup();
    setitimer(ITIMER_REAL, &Tv, nullptr);
    Result X;
    OneCase(strtoul(argv[3], nullptr, 0), argc > 4 ? atoi(argv[4]) : 0, X, true);
    return 0;
  }
#ifdef __arm64__
  printf("creating code is blocked in this process: yes\n");
  if (!strcmp(argv[2], "pick") || !strcmp(argv[2], "bench")) {
    Setup();
    setitimer(ITIMER_REAL, &Tv, nullptr);
    FILE* In = fopen(argv[3], "rb");
    if (!In) return perror(argv[3]), 1;
    if (!strcmp(argv[2], "bench")) {                                   // bench list seconds
      std::vector<BenchItem> L;
      BenchItem I;
      while (fread(&I, sizeof(I), 1, In) == 1) L.push_back(I);
      Bench(L, atoi(argv[4]), [](int S, double R, size_t T, uint64_t C, double Pct) { printf("second %d: %.2f rounds/s, %zu functions, work %016llx, %.0f%% of the clock in translated code\n", S + 1, R, T, (unsigned long long)C, Pct); fflush(stdout); });
      return 0;
    }
    // pick starts results out: the functions that do the most work and can be repeated.
    std::vector<uint32_t> Starts;
    uint32_t V;
    while (fread(&V, 4, 1, In) == 1) Starts.push_back(V);
    FILE* Rs = fopen(argv[4], "rb");
    std::vector<std::pair<double, BenchItem>> Timed;
    Result X;
    for (size_t K = 0; fread(&X, sizeof(X), 1, Rs) == 1; K++) {
      if (X.Status != R_DONE || (K & 3)) continue;                     // one seed per function
      double Ns = TimeCase(Starts[K / 4], K & 3, 16, nullptr) / 16.0;
      if (Ns > 100 && Ns < 100000) Timed.push_back({Ns, {Starts[K / 4], uint32_t(K & 3)}});   // skips clock-waiting loops
    }
    std::sort(Timed.begin(), Timed.end(), [](auto& A, auto& B) { return A.first > B.first; });
    FILE* Out = fopen(argv[5], "wb");
    size_t Keep = std::min<size_t>(Timed.size(), 200);
    for (size_t i = 0; i < Keep; i++) fwrite(&Timed[i].second, sizeof(BenchItem), 1, Out);
    printf("picked %zu of %zu repeatable functions; slowest %.0f ns, fastest kept %.0f ns\n", Keep, Timed.size(), Keep ? Timed[0].first : 0, Keep ? Timed[Keep - 1].first : 0);
    return 0;
  }
#endif
  std::vector<uint32_t> Starts;
  FILE* F = fopen(argv[2], "rb");
  uint32_t V;
  while (fread(&V, 4, 1, F) == 1) Starts.push_back(V);
  fclose(F);
  int Seeds = argc > 4 ? atoi(argv[4]) : 4, Jobs = argc > 5 ? atoi(argv[5]) : 12;
  size_t N = Starts.size() * Seeds;
  int fd = open(argv[3], O_RDWR | O_CREAT, 0644);
  ftruncate(fd, N * sizeof(Result));
  auto* Res = (Result*)mmap(nullptr, N * sizeof(Result), PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
#ifdef __arm64__
  memset(Res, 0, N * sizeof(Result));
#else
  // Second run: skip what the translated side could not finish, for reasons that say nothing about the translation.
  const char* Other = getenv("OTHER");
  int fd2 = Other ? open(Other, O_RDONLY) : -1;
  if (fd2 < 0 || lseek(fd2, 0, SEEK_END) != off_t(N * sizeof(Result))) return fprintf(stderr, "OTHER must name the translated side's results for the same starts and seeds\n"), 1;
  auto* Oth = (const Result*)mmap(nullptr, N * sizeof(Result), PROT_READ, MAP_SHARED, fd2, 0);
  memset(Res, 0, N * sizeof(Result));
#endif
  struct Sh { std::atomic<size_t> Next; std::atomic<size_t> Cur[64], End[64]; std::atomic<uint32_t> Crashes; };
  auto* S = (Sh*)mmap(nullptr, sizeof(Sh), PROT_READ | PROT_WRITE, MAP_SHARED | MAP_ANONYMOUS, -1, 0);
  std::map<pid_t, int> Kids;
  auto Spawn = [&](int Id) {
    fflush(stdout);
    pid_t p = fork();
    if (p) { Kids[p] = Id; return; }
    Setup();
    setitimer(ITIMER_REAL, &Tv, nullptr);
    for (;;) {
      if (S->Cur[Id] >= S->End[Id]) { size_t A = S->Next.fetch_add(512); if (A >= N) _exit(0); S->End[Id] = std::min(A + 512, N), S->Cur[Id] = A; }
      size_t K = S->Cur[Id];
      uint32_t RVA = Starts[K / Seeds];
#ifndef __arm64__
      uint32_t O = Oth[K].Status;
      if (O != R_DONE && O != R_FAULT && O != R_BADJUMP) { Res[K].Status = R_SKIPPED; S->Cur[Id]++; continue; }
#endif
      Result X;
      Res[K].Status = R_CRASH;
      OneCase(RVA, K % Seeds, X, false);
      Res[K] = X;
      S->Cur[Id]++;
    }
  };
  const uint32_t MaxCrashes = getenv("AOT_MAX_CRASH") ? atoi(getenv("AOT_MAX_CRASH")) : 100;
  timespec A, B;
  clock_gettime(CLOCK_MONOTONIC, &A);
  for (int i = 0; i < Jobs; i++) Spawn(i);
  while (!Kids.empty()) {
    int St;
    pid_t p = wait(&St);
    int Id = Kids[p];
    Kids.erase(p);
    if (WIFSIGNALED(St) || WEXITSTATUS(St)) { S->Cur[Id]++; if (++S->Crashes <= MaxCrashes) Spawn(Id);
      else {                                                         // Each crash costs the whole system real memory: give up early.
        for (auto& K : Kids) kill(K.first, SIGKILL);
        while (wait(nullptr) > 0) {}
        fprintf(stderr, "stopped: more than %u crashes\n", MaxCrashes);
        return 2;
      }
    }
  }
  clock_gettime(CLOCK_MONOTONIC, &B);
  size_t C[R_COUNT] {};
  for (size_t i = 0; i < N; i++) C[Res[i].Status]++;
  printf("%zu runs of %zu functions in %.1f s, runner restarts %u\n", N, Starts.size(), (B.tv_sec - A.tv_sec) + (B.tv_nsec - A.tv_nsec) / 1e9, S->Crashes.load());
  for (int i = 0; i < R_COUNT; i++) if (C[i]) printf("  %-10s %zu\n", StatusName[i], C[i]);
}
#endif // AOT_IOS
