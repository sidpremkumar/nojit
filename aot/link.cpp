// Joins translated pieces of code directly to each other, before they are signed.
//
// FEX leaves a small stub for every jump or call to a known address: "b +8; br T; ldr T, linker; blr T", then
// host address, guest address, distance from the stub to the jump. With JIT the first use rewrites the jump. Signed
// code cannot be rewritten, so every use went through the linker and its one lock. Here each is resolved now:
//   target within 128 MB, same library   the jump itself goes there
//   target further away, same library    the stub becomes  adrp T; add T; br T
//   target in another library            the stub becomes  adrp T; ldr T, [slot]; br T   (the app fills the slots)
//
// usage: link <unpacked at> <unpacked size> <base>...   each base has .code and .index; writes base.slots.
// A slot is library number << 40 | offset of the target in that library's code.
#include <algorithm>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <string>
#include <thread>
#include <unordered_map>
#include <vector>
#include <fcntl.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>
struct Entry { uint64_t Rip, Off; };
struct Lib { std::string Base; uint8_t* Code; size_t Size; const Entry* Index; size_t Count; bool Target, Backup; };
static void* Map(const std::string& P, size_t& N, bool W) {
  int F = open(P.c_str(), W ? O_RDWR : O_RDONLY); struct stat S;
  if (F < 0 || fstat(F, &S)) { perror(P.c_str()); exit(1); }
  N = S.st_size; if (!N) return nullptr;
  void* M = mmap(nullptr, N, W ? PROT_READ | PROT_WRITE : PROT_READ, MAP_SHARED, F, 0); close(F);
  if (M == MAP_FAILED) { perror("mmap"); exit(1); }
  return M;
}
static bool Find(const Lib& L, uint64_t Rip, uint64_t& Off) {
  auto* E = std::lower_bound(L.Index, L.Index + L.Count, Rip, [](const Entry& A, uint64_t R) { return A.Rip < R; });
  if (E == L.Index + L.Count || E->Rip != Rip) return false;
  Off = E->Off; return true;
}
int main(int C, char** V) {
  if (C < 4) return 2;
  const uint64_t UAt = strtoull(V[1], 0, 0), USize = strtoull(V[2], 0, 0);
  std::vector<Lib> L;
  for (int i = 3; i < C; i++) {
    Lib X; X.Base = V[i]; size_t N; X.Code = (uint8_t*)Map(X.Base + ".code", X.Size, true);
    X.Index = (const Entry*)Map(X.Base + ".index", N, false); X.Count = N / 16;
    X.Target = X.Base.substr(X.Base.rfind('/') + 1) != "new"; X.Backup = X.Base.ends_with("/zold");   // grows every round: linking to it would change all the others
    L.push_back(X);
  }
  std::vector<std::string> Out(L.size()); std::vector<int> Bad(L.size()); std::vector<std::thread> T;
  for (size_t n = 0; n < L.size(); n++) T.emplace_back([&, n] {
    Lib& M = L[n]; std::vector<uint64_t> Slots; std::unordered_map<uint64_t, uint64_t> SlotOf;
    size_t Direct = 0, Far = 0, Cross = 0, None = 0, Odd = 0;
    for (uint64_t P = 0; P + 40 <= M.Size; P += 4) {
      uint32_t* I = (uint32_t*)(M.Code + P);
      if (I[0] != 0x14000002 || (I[1] & 0xfffffc1f) != 0xd61f0000 || (I[3] & 0xfffffc1f) != 0xd63f0000) continue;
      const uint32_t Reg = I[1] >> 5 & 31; uint64_t Rip; int64_t Back;
      __builtin_memcpy(&Rip, I + 6, 8); __builtin_memcpy(&Back, I + 8, 8);
      const uint64_t At = P + Back;
      if (At >= M.Size || At & 3) { Odd++; continue; }
      uint32_t* J = (uint32_t*)(M.Code + At); const uint32_t Op = *J & 0xfc000000;
      if ((Op != 0x14000000 && Op != 0x94000000) || At + ((int64_t)((uint64_t)*J << 38) >> 36) != P) { Odd++; continue; }
      if (Rip - UAt < USize) { None++; continue; }   // unpacked code: only entered through the check of its bytes
      uint64_t Off;
      // From the backup (aot/merge.py) back into the current translation wherever that can be entered.
      const bool Leave = M.Backup && [&] { uint64_t O; for (auto& X : L) if (X.Target && !X.Backup && Find(X, Rip, O)) return true; return false; }();
      if (!Leave && Find(M, Rip, Off)) {
        const int64_t D = (int64_t)Off - (int64_t)At;
        if (D >= -(1ll << 27) && D < (1ll << 27)) { *J = Op | ((uint32_t)(D >> 2) & 0x3ffffff); Direct++; continue; }
        const int64_t Pg = ((int64_t)(Off >> 12) - (int64_t)(P >> 12));
        const uint32_t Br = I[1];
        I[0] = 0x90000000 | (uint32_t)(Pg & 3) << 29 | (uint32_t)(Pg >> 2 & 0x7ffff) << 5 | Reg;
        I[1] = 0x91000000 | (uint32_t)(Off & 0xfff) << 10 | Reg << 5 | Reg; I[2] = Br; Far++; continue;
      }
      bool Done = false;
      for (size_t m = 0; m < L.size() && !Done; m++) {
        if (m == n || !L[m].Target || !Find(L[m], Rip, Off)) continue;
        auto [S, New] = SlotOf.try_emplace(Rip, Slots.size()); if (New) Slots.push_back((uint64_t)m << 40 | Off);
        const uint64_t SAt = M.Size + S->second * 8;    // the slots follow the code, which fills whole pages (pc-build.sh checks)
        const int64_t Pg = ((int64_t)(SAt >> 12) - (int64_t)(P >> 12)); const uint32_t Br = I[1];
        I[0] = 0x90000000 | (uint32_t)(Pg & 3) << 29 | (uint32_t)(Pg >> 2 & 0x7ffff) << 5 | Reg;
        I[1] = 0xf9400000 | (uint32_t)((SAt & 0xfff) >> 3) << 10 | Reg << 5 | Reg; I[2] = Br; Cross++; Done = true;
      }
      if (!Done) None++;
    }
    FILE* F = fopen((M.Base + ".slots").c_str(), "wb"); fwrite(Slots.data(), 8, Slots.size(), F); fclose(F);
    char B[256]; snprintf(B, sizeof B, "%s: %zu direct, %zu far, %zu to other libraries (%zu slots), %zu left, %zu odd\n",
      M.Base.substr(M.Base.rfind('/') + 1).c_str(), Direct, Far, Cross, Slots.size(), None, Odd); Out[n] = B;
  });
  for (auto& t : T) t.join();
  for (auto& s : Out) fputs(s.c_str(), stdout);
}
