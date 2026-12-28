// Translates every function in a Windows program ahead of time and reports how far it gets.
#include "pe_image.h"
#include "fex_host.h"
#include <algorithm>
#include <map>
#include <set>
#include <sys/wait.h>
#include <time.h>

struct Shared {
  std::atomic<uint64_t> Next, Entries, Failed, Blocks, Insts, Host, Restarts;
  std::atomic<uint64_t> Status[16];
  std::atomic<uint32_t> NBad;
  struct { uint32_t Entry, At, Status; } Bad[4096];
  std::atomic<uint32_t> CrashEntry[64];
};
static Shared* Sh;
static std::atomic<uint8_t>* Seen;   // per guest byte: 1 = translated
static std::atomic<uint8_t>* Ind;    // per guest byte: 1 = an indirect jump sits here
static std::atomic<uint8_t>* Target; // per guest byte: 1 = something calls or jumps here
static PEImage Img;

static void Worker(int Id, const std::vector<uint32_t>& Work) {
  auto* H = new FexHost;
  if (!H->Init((uint64_t)Img.Base, Img.SizeOfImage)) _exit(3);
  fextl::set<uint64_t> Ext;
  uint64_t Table = 0;
  H->CTX->ConfigureAOTGen(H->Thread, &Ext, 0);
  auto Text = Img.Find(".text");
  for (;;) {
    uint64_t I = Sh->Next.fetch_add(64);
    if (I >= Work.size()) break;
    for (uint64_t K = I; K < std::min<uint64_t>(I + 64, Work.size()); K++) {
      uint32_t RVA = Work[K];
      Sh->CrashEntry[Id] = RVA;
      auto Buf = H->Impl().GetLatest();
      size_t Before = Buf->AllocatedSpaceUsed();
      if (Before > 96u << 20) {
        H->CTX->ClearCodeCache(H->Thread);
        (void)H->Thread->CPUBackend->TakeRelocations((uint64_t)Img.Base);
        Buf = H->Impl().GetLatest(), Before = Buf->AllocatedSpaceUsed();
      }
      uint64_t RIP = (uint64_t)Img.Base + RVA;
      if (H->Thread->LookupCache->FindBlock(H->Thread, RIP)) { Sh->Entries++; continue; }
      H->CTX->CompileRIP(H->Thread, RIP);
      if (!H->Thread->LookupCache->FindBlock(H->Thread, RIP)) { Sh->Failed++; continue; }
      Sh->Entries++;
      auto After = H->Impl().GetLatest()->AllocatedSpaceUsed();
      if (After > Before) Sh->Host += After - Before;
      auto* BI = H->Thread->FrontendDecoder->GetDecodedBlockInfo();
      for (auto& B : BI->Blocks) {
        Sh->Blocks++, Sh->Insts += B.NumInstructions, Sh->Status[(int)B.BlockStatus]++;
        uint64_t O = B.Entry - (uint64_t)Img.Base;
        for (uint64_t P = O; P < O + B.Size && P < Img.SizeOfImage; P++) Seen[P].store(1, std::memory_order_relaxed);
        for (uint64_t k = 0; k < B.NumInstructions; k++) {
          uint64_t PC = B.DecodedInstructions[k].PC, Len = B.DecodedInstructions[k].InstSize;
          uint32_t R = PC - (uint64_t)Img.Base;
          const uint8_t* C = Img.Base + R;
          int32_t D;
          uint64_t T = 0;
          if (C[0] == 0xE8 && Len == 5) memcpy(&D, C + 1, 4), T = PC + Len + D;                                       // call
          else if ((C[0] & 0xF8) == 0x48 && C[1] == 0x8D && (C[2] & 0xC7) == 5 && Len == 7) memcpy(&D, C + 3, 4), T = PC + Len + D; // lea
          else if ((C[0] == 0xFF && (C[1] & 0xF8) == 0xE0) || (C[0] == 0x41 && C[1] == 0xFF && (C[2] & 0xF8) == 0xE0)) Ind[R] = 1;
          if (T && C[0] != 0xE8) {
            // Clang and GCC switch tables hold offsets from the table itself. A real one yields code addresses near the lea.
            uint32_t TR = T - (uint64_t)Img.Base;
            size_t N = 0;
            if (!(TR & 3) && TR + 8 < Img.SizeOfImage) {
              auto Ok = [&](uint32_t K) {
                if (TR + K * 4 + 4 > Img.SizeOfImage) return false;
                int64_t V = int64_t(TR) + Img.At<int32_t>(TR + K * 4);
                return Img.At<int32_t>(TR + K * 4) && V >= Text->VA && V < Text->VA + Text->VSize && std::abs(V - int64_t(R)) < 0x30000;
              };
              while (N < 2048 && Ok(N)) N++;
              if (N >= 3) for (size_t K = 0; K < N; K++) Ext.insert(T + (int64_t)Img.At<int32_t>(TR + K * 4)), Table++;
            }
            if (N >= 3) T = 0;
          }
          if (T) Ext.insert(T);
        }
        if ((int)B.BlockStatus) {
          uint32_t N = Sh->NBad++;
          if (N < 4096) Sh->Bad[N] = {RVA, (uint32_t)(O + B.Size), (uint32_t)B.BlockStatus};
        }
      }
      for (uint64_t T : Ext) {
        uint64_t O = T - (uint64_t)Img.Base;
        if (O >= Text->VA && O < Text->VA + Text->VSize) Target[O].store(1, std::memory_order_relaxed);
      }
      Ext.clear();
    }
  }
  _exit(0);
}

static void Run(const std::vector<uint32_t>& Work, int Jobs, const char* Name) {
  Sh->Next = 0;
  timespec A, B;
  clock_gettime(CLOCK_MONOTONIC, &A);
  std::map<pid_t, int> P;
  auto Spawn = [&](int i) { fflush(stdout); pid_t p = fork(); if (!p) Worker(i, Work); P[p] = i; };
  for (int i = 0; i < Jobs; i++) Spawn(i);
  while (!P.empty()) {
    int St; pid_t p = wait(&St); int Id = P[p]; P.erase(p);
    if (WIFSIGNALED(St) || WEXITSTATUS(St)) {
      fprintf(stderr, "worker %d stopped (%#x) while translating %#x\n", Id, St, Sh->CrashEntry[Id].load());
      if (++Sh->Restarts < 200) Spawn(Id);
    }
  }
  clock_gettime(CLOCK_MONOTONIC, &B);
  printf("  %-34s %8zu starts  %.1f s\n", Name, Work.size(), (B.tv_sec - A.tv_sec) + (B.tv_nsec - A.tv_nsec) / 1e9);
}

int main(int argc, char** argv) {
  Img.Argv = argv;
  if (argc < 2 || !Img.Load(argv[1])) return 1;
  size_t Limit = argc > 2 ? atol(argv[2]) : 0;
  int Jobs = argc > 3 ? atoi(argv[3]) : 12;
  auto Map = [](size_t N) { return ::mmap(nullptr, N, PROT_READ | PROT_WRITE, MAP_SHARED | MAP_ANONYMOUS, -1, 0); };
  Sh = (Shared*)Map(sizeof(Shared));
  Seen = (std::atomic<uint8_t>*)Map(Img.SizeOfImage);
  Target = (std::atomic<uint8_t>*)Map(Img.SizeOfImage);
  Ind = (std::atomic<uint8_t>*)Map(Img.SizeOfImage);
  auto Text = Img.Find(".text");
  auto InText = [&](uint32_t R) { return R >= Text->VA && R < Text->VA + Text->VSize; };

  auto Fn = Img.Functions();
  std::set<uint32_t> Done;
  std::vector<uint32_t> W;
  std::vector<PEImage::Func> Ranges;
  size_t Chained = 0;
  for (auto& F : Fn) {
    if (!InText(F.Begin)) continue;
    Ranges.push_back(F);
    if (F.Chained) { Chained++; continue; }
    if (Done.insert(F.Begin).second) W.push_back(F.Begin);
  }
  std::sort(Ranges.begin(), Ranges.end(), [](auto& a, auto& b) { return a.Begin < b.Begin; });
  // Function pointers stored in data (virtual tables and callbacks) are all in the relocation list.
  size_t Ptrs = 0;
  if (auto RS = Img.Find(".reloc"))
    for (uint32_t O = RS->VA; O + 8 < RS->VA + RS->VSize;) {
      uint32_t Page = Img.At<uint32_t>(O), Sz = Img.At<uint32_t>(O + 4);
      if (Sz < 8) break;
      for (uint32_t K = O + 8; K + 2 <= O + Sz; K += 2) {
        uint16_t E = Img.At<uint16_t>(K);
        if (E >> 12 != 10) continue;
        uint64_t V = Img.At<uint64_t>(Page + (E & 0xfff)) - Img.PreferredBase;
        if (V < Img.SizeOfImage && InText(V) && Done.insert(V).second) W.push_back(V), Ptrs++;
      }
      O += Sz;
    }
  printf("extra functions found through stored pointers: %zu\n", Ptrs);
  if (Limit && W.size() > Limit) { std::vector<uint32_t> S; for (size_t i = 0; i < Limit; i++) S.push_back(W[i * W.size() / Limit]); W = S; }
  printf("listed functions: %zu (plus %zu continuation pieces)\n", W.size() - Ptrs, Chained);
  Run(W, Jobs, "pass 1: functions");
  std::vector<uint32_t> Order = W;

  size_t Swept = 0;
  auto IsPad = [&](uint32_t R) { return Img.Base[R] == 0xCC || Img.Base[R] == 0x90 || !Img.Base[R] || Img.Base[R] == 0x66; };
  for (int Pass = 2; Pass < 40 && !Limit; Pass++) {
    std::vector<uint32_t> N;
    for (uint32_t R = Text->VA; R < Text->VA + Text->VSize; R++)
      if (Target[R] && !Done.count(R)) { Done.insert(R); N.push_back(R); }
    size_t Direct = N.size();
    // Switch statements jump through tables of 4-byte offsets that point back into the same function.
    auto Owner = [&](uint32_t R) -> int {
      auto It = std::upper_bound(Ranges.begin(), Ranges.end(), R, [](uint32_t v, auto& f) { return v < f.Begin; });
      if (It == Ranges.begin()) return -1;
      --It;
      return R < It->End ? int(It - Ranges.begin()) : -1;
    };
    if (Pass >= 2) {
      std::vector<uint32_t> Jumps;
      for (uint32_t R = Text->VA; R < Text->VA + Text->VSize; R++) if (Ind[R]) Jumps.push_back(R);
      auto HasJump = [&](uint32_t A) {
        auto It = std::lower_bound(Jumps.begin(), Jumps.end(), A > 0x8000 ? A - 0x8000 : 0);
        return It != Jumps.end() && *It < A + 0x8000;
      };
      for (const char* SN : {".text", ".rdata"}) {
        auto S = Img.Find(SN);
        for (uint32_t R = S->VA; R + 8 <= S->VA + S->VSize; R += 4) {
          if (Seen[R]) continue;
          uint32_t A = Img.At<uint32_t>(R), B = Img.At<uint32_t>(R + 4);
          uint32_t PA = R >= S->VA + 4 ? Img.At<uint32_t>(R - 4) : 0;
          if (!InText(A)) continue;
          int O = Owner(A);
          if (O < 0) continue;
          bool Near = (InText(B) && std::abs((int64_t)B - A) < 0x20000) || (InText(PA) && std::abs((int64_t)PA - A) < 0x20000);
          // The exception table itself is made of begin/end pairs: skip exact function starts.
          if (!Near || A == Ranges[O].Begin || Seen[A] || !HasJump(A)) continue;
          if (Done.insert(A).second) N.push_back(A);
        }
      }
    }
    if (N.empty()) {
      // Last resort: code after padding that begins like a function but that nothing visibly points at.
      for (uint32_t R = (Text->VA + 15) & ~15u; R < Text->VA + Text->VSize; R += 16) {
        if (Seen[R] || IsPad(R) || Done.count(R) || !(Seen[R - 1] || IsPad(R - 1))) continue;
        const uint8_t* C = Img.Base + R;
        bool Start = (C[0] >= 0x50 && C[0] <= 0x57) || (C[0] == 0x41 && C[1] >= 0x50 && C[1] <= 0x57) || (C[0] & 0xF8) == 0x48 || C[0] == 0xC5 || C[0] == 0xF3 || C[0] == 0x0F || C[0] == 0x31 || C[0] == 0x33 || C[0] == 0x8B || C[0] == 0xB8;
        if (Start) Done.insert(R), N.push_back(R);
      }
      if (N.empty()) break;
      Swept += N.size();
      Direct = 0;
    }
    char Name[64];
    snprintf(Name, 64, "pass %d: %zu direct, %zu other", Pass, Direct, N.size() - Direct);
    Run(N, Jobs, Name);
    Order.insert(Order.end(), N.begin(), N.end());
  }

  uint64_t TextSeen = 0, Pad = 0, InFn = 0, FnSeen = 0;
  std::vector<bool> IsFn(Img.SizeOfImage);
  for (auto& F : Ranges) for (uint32_t R = F.Begin; R < F.End; R++) IsFn[R] = true;
  std::map<uint32_t, int> Gaps;
  for (uint32_t R = Text->VA; R < Text->VA + Text->VSize; R++) {
    bool S = Seen[R];
    TextSeen += S;
    if (!S && !IsFn[R] && (Img.Base[R] == 0xCC || Img.Base[R] == 0x90 || !Img.Base[R])) Pad++;
    if (IsFn[R]) InFn++, FnSeen += S;
  }
  printf("\nentry points translated   %llu   failed %llu   crashes %llu\n", Sh->Entries.load(), Sh->Failed.load(), Sh->Restarts.load());
  printf("starts found only by scanning: %zu\n", Swept);
  printf("blocks %llu   x86 instructions %llu\n", Sh->Blocks.load(), Sh->Insts.load());
  printf("code section              %.1f MB, translated %.2f%%, padding %.2f%%\n", Text->VSize / 1e6, 100.0 * TextSeen / Text->VSize, 100.0 * Pad / Text->VSize);
  printf("neither code nor padding  %.2f MB (switch tables, constants, unreached code)\n", (Text->VSize - TextSeen - Pad) / 1e6);
  printf("bytes inside functions    %.1f MB, translated %.3f%%\n", InFn / 1e6, 100.0 * FnSeen / InFn);
  printf("iPhone code produced      %.1f MB (%.2fx)\n", Sh->Host / 1e6, (double)Sh->Host / std::max<uint64_t>(1, TextSeen));
  const char* SN[] = {"ok", "invalid", "no-exec", "partial", "bad-reloc", "unimplemented"};
  for (int i = 0; i < 6; i++) if (Sh->Status[i]) printf("  blocks %-14s %llu\n", SN[i], Sh->Status[i].load());
  if (argc > 5) {
    // Functions first, then everything found later, so shared code is translated as part of its function.
    FILE* O = fopen(argv[5], "wb");
    for (uint32_t R : Order) fwrite(&R, 4, 1, O);
    fclose(O);
  }
  if (argc > 4) {
    FILE* O = fopen(argv[4], "w");
    for (uint32_t i = 0; i < std::min<uint32_t>(Sh->NBad, 4096); i++) {
      auto& B = Sh->Bad[i];
      fprintf(O, "bad entry=%#x at=%#x status=%u bytes=", B.Entry, B.At, B.Status);
      for (int k = 0; k < 12; k++) fprintf(O, "%02x ", Img.Base[B.At + k]);
      fprintf(O, "\n");
    }
    uint32_t G = 0;
    for (auto& F : Ranges) for (uint32_t R = F.Begin; R < F.End; R++) {
      if (Seen[R]) continue;
      uint32_t E = R; while (E < F.End && !Seen[E]) E++;
      if (G++ < 200000) fprintf(O, "gap fn=%#x-%#x at=%#x len=%u\n", F.Begin, F.End, R, E - R);
      R = E;
    }
    for (uint32_t R = Text->VA; R < Text->VA + Text->VSize; R++) {
      if (Seen[R] || IsFn[R] || Img.Base[R] == 0xCC) continue;
      uint32_t E = R; while (E < Text->VA + Text->VSize && !Seen[E] && !IsFn[E]) E++;
      if (E - R >= 4) { fprintf(O, "out at=%#x len=%u ", R, E - R); for (int k = 0; k < 16; k++) fprintf(O, "%02x", Img.Base[R + k]); fprintf(O, "\n"); }
      R = E;
    }
    fclose(O);
  }
}
