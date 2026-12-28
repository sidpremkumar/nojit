// Translates a whole Windows program into finished arm64 code: linked, position independent, never patched at run time.
//
// Output folder:
//   code.bin     the code, ready to be placed in an app's signed code section
//   lookup.bin   hash table: original address -> translated address (used by indirect calls)
//   entries.bin  the program's functions, as sorted 4-byte offsets
//   frame.bin    initial per-thread state (constants the code reads)
//   tables.bin   shuffle tables the per-thread state points at
//   layout.h     offsets the runner needs
#include "pe_image.h"
#include "fex_host.h"
#include "Interface/Core/JIT/Relocations.h"
#include <algorithm>
#include <map>
#include <string>
#include <unordered_map>
#include <time.h>

using namespace FEXCore;
static void Write(const std::string& P, const void* D, size_t N) {
  FILE* F = fopen(P.c_str(), "wb");
  if (!F || fwrite(D, 1, N, F) != N) { perror(P.c_str()); exit(1); }
  fclose(F);
}

int main(int argc, char** argv) {
  if (argc < 4) return fprintf(stderr, "usage: translate program.exe starts.bin outdir\n"), 1;
  PEImage Img;
  Img.Argv = argv;
  if (!Img.Load(argv[1])) return 1;
  std::vector<uint32_t> Starts;
  {
    FILE* F = fopen(argv[2], "rb");
    if (!F) return perror(argv[2]), 1;
    uint32_t V;
    while (fread(&V, 4, 1, F) == 1) Starts.push_back(V);
    fclose(F);
  }
  std::string Out = std::string(argv[3]) + "/";
  mkdir(argv[3], 0755);
  const uint64_t Base = (uint64_t)Img.Base;

  FexHost H;
  if (!H.Init(Base, Img.SizeOfImage)) return 1;

  std::vector<uint32_t> Code;                          // finished code, 4-byte words
  std::unordered_map<uint32_t, uint32_t> Map;          // original offset -> byte offset in Code
  Map.reserve(4'000'000);
  struct Link { uint32_t Thunk; uint64_t Target; };
  std::vector<Link> Links;
  uint64_t Failed = 0, OtherReloc = 0, Thunks = 0, Insts = 0;
  timespec T0, T1;
  clock_gettime(CLOCK_MONOTONIC, &T0);

  for (uint32_t RVA : Starts) {
    if (Map.count(RVA)) continue;
    auto Buf = H.Impl().GetLatest();
    size_t Before = Buf->AllocatedSpaceUsed();
    if (Before > 64u << 20) {
      H.CTX->ClearCodeCache(H.Thread);
      Buf = H.Impl().GetLatest(), Before = Buf->AllocatedSpaceUsed();
    }
    H.CTX->CompileRIP(H.Thread, Base + RVA);
    if (!H.Thread->LookupCache->FindBlock(H.Thread, Base + RVA)) { Failed++; continue; }
    if (H.Impl().GetLatest() != Buf) { fprintf(stderr, "buffer moved unexpectedly\n"); return 1; }
    size_t After = Buf->AllocatedSpaceUsed();
    // Relocation offsets are from the start of the block just compiled.
    auto Rel = H.Thread->CPUBackend->TakeRelocations(0);
    if (After == Before) continue;
    uint32_t OutOff = Code.size() * 4;
    uint8_t* HB = Buf->GetBufferBase();
    Code.insert(Code.end(), (uint32_t*)(HB + Before), (uint32_t*)(HB + After));
    auto* BI = H.Thread->FrontendDecoder->GetDecodedBlockInfo();
    for (auto& B : BI->Blocks) Insts += B.NumInstructions;
    for (uint64_t E : BI->EntryPoints) {
      auto P = H.Thread->LookupCache->FindBlock(H.Thread, E);
      if (P >= (uintptr_t)HB + Before && P < (uintptr_t)HB + After) Map.emplace(uint32_t(E - Base), OutOff + uint32_t(P - (uintptr_t)HB - Before));
    }
    for (auto& R : Rel) {
      uint64_t O = R.Header.Offset;
      if (O >= After - Before) { fprintf(stderr, "relocation outside its block\n"); return 1; }
      switch (R.Header.Type) {
      case CPU::RelocationTypes::RELOC_GUEST_RIP_LITERAL: {
        // Either a jump thunk (b +8; br x0; ...; HostCode; GuestRIP) or the block's own address in its tail.
        uint32_t W = (OutOff + O) / 4;
        if (O >= 0x18 && Code[W - 6] == 0x14000002 && Code[W - 5] == 0xd61f0000) {
          uint64_t G;
          memcpy(&G, &Code[W], 8);
          if (G - Base > Img.SizeOfImage) OtherReloc++;
          Links.push_back({(W - 6) * 4, G}), Thunks++;
        }
        break;
      }
      case CPU::RelocationTypes::RELOC_GUEST_RIP_MOVE:            // the program stays at its preferred address
      case CPU::RelocationTypes::RELOC_NAMED_SYMBOL_LITERAL: break; // only used by thunks, which are all replaced below
      default: OtherReloc++;
      }
    }
  }
  clock_gettime(CLOCK_MONOTONIC, &T1);

  // Static linking. Every jump that FEX would patch while the game runs is settled here instead.
  uint64_t Direct = 0, Far = 0, Unresolved = 0;
  const uint32_t LinkerSlot = offsetof(Core::CpuStateFrame, Pointers.ExitFunctionLinker);
  for (auto& L : Links) {
    uint32_t* T = &Code[L.Thunk / 4];
    int64_t CallerOff;
    memcpy(&CallerOff, &T[8], 8);
    auto It = L.Target - Base < Img.SizeOfImage ? Map.find(uint32_t(L.Target - Base)) : Map.end();
    if (It == Map.end()) {
      // Not translated ahead of time: hand the address to the runner.
      T[0] = 0x10000080;                                       // adr x0, #0x10 (this record)
      T[1] = 0xf9400381 | (LinkerSlot / 8) << 10;              // ldr x1, [x28, #slot]
      T[2] = 0xd61f0020;                                       // br x1
      Unresolved++;
      continue;
    }
    auto Branch = [&](uint32_t FromByte, uint32_t Op) -> bool {
      int64_t D = (int64_t)It->second - FromByte;
      if (D < -(128ll << 20) || D >= (128ll << 20)) return false;
      Code[FromByte / 4] = Op | ((D >> 2) & 0x3ffffff);
      return true;
    };
    uint32_t Caller = L.Thunk + CallerOff, Op = Code[Caller / 4] & 0xfc000000;
    if ((Op == 0x14000000 || Op == 0x94000000) && Branch(Caller, Op)) Direct++;
    if (!Branch(L.Thunk, 0x14000000)) {
      int64_t D = ((int64_t)It->second >> 12) - ((int64_t)L.Thunk >> 12);   // adrp x0; add x0; br x0
      T[0] = 0x90000000 | (D & 3) << 29 | ((D >> 2) & 0x7ffff) << 5;
      T[1] = 0x91000000 | (It->second & 0xfff) << 10;
      T[2] = 0xd61f0000;
      Far++;
    }
  }

  uint32_t Bits = 1;
  while ((1ull << Bits) < Map.size() * 2) Bits++;
  std::vector<uint64_t> Hash(1ull << Bits, 0);
  for (auto [G, O] : Map) {
    uint32_t I = (G * 0x9E3779B1u) >> (32 - Bits);
    while (Hash[I]) I = (I + 1) & ((1u << Bits) - 1);
    Hash[I] = (uint64_t)O << 32 | G;
  }

  // Per-thread state: keep constants, drop every pointer into this process.
  auto* F = H.Thread->CurrentFrame;
  std::vector<uint8_t> Frame((uint8_t*)F, (uint8_t*)F + sizeof(*F)), Tables;
  auto* N = (Core::CpuStateFrame*)Frame.data();
  auto Consts = F->Pointers;
  memset(&N->Pointers, 0, sizeof(N->Pointers));
  memcpy(N->Pointers.NamedVectorConstants, Consts.NamedVectorConstants, sizeof(Consts.NamedVectorConstants));
  N->Thread = nullptr;
  // Indexed shuffle tables: 256 entries of 16 bytes (the two dot-product masks have 256 as well).
  for (uint64_t P : Consts.IndexedNamedVectorConstantPointers) Tables.insert(Tables.end(), (uint8_t*)P, (uint8_t*)P + 4096);

  std::sort(Starts.begin(), Starts.end());
  Write(Out + "code.bin", Code.data(), Code.size() * 4);
  Write(Out + "lookup.bin", Hash.data(), Hash.size() * 8);
  Write(Out + "entries.bin", Starts.data(), Starts.size() * 4);
  Write(Out + "frame.bin", Frame.data(), Frame.size());
  Write(Out + "tables.bin", Tables.data(), Tables.size());
  FILE* L = fopen((Out + "layout.h").c_str(), "w");
  auto Def = [&](const char* K, uint64_t V) { fprintf(L, "#define %s %#llx\n", K, (unsigned long long)V); };
#define OFF(f) offsetof(Core::CpuStateFrame, f)
  Def("OFF_RIP", OFF(State.rip)), Def("OFF_GREGS", OFF(State.gregs)), Def("OFF_XMM", OFF(State.xmm.sse.data)), Def("OFF_PF", OFF(State.pf_raw));
  Def("OFF_NZCV", OFF(State.flags[24])), Def("OFF_MXCSR", OFF(State.mxcsr)), Def("OFF_L1PTR", OFF(State.L1Pointer)), Def("OFF_L1MASK", OFF(State.L1Mask));
  Def("OFF_CALLRET", OFF(State.callret_sp)), Def("OFF_GS", OFF(State.gs_cached)), Def("OFF_FS", OFF(State.fs_cached));
  Def("OFF_HOSTSP", OFF(ReturningStackLocation)), Def("OFF_LOOPTOP", OFF(Pointers.DispatcherLoopTop)), Def("OFF_LINKER", LinkerSlot);
  Def("OFF_PTRS", OFF(Pointers)), Def("OFF_NVCPTRS", OFF(Pointers.NamedVectorConstantPointers)), Def("OFF_NVC", OFF(Pointers.NamedVectorConstants)), Def("NUM_NVC", IR::NamedVectorConstant::NAMED_VECTOR_CONST_POOL_MAX);
  Def("OFF_IDXPTRS", OFF(Pointers.IndexedNamedVectorConstantPointers)), Def("NUM_IDX", IR::IndexNamedVectorConstant::INDEXED_NAMED_VECTOR_MAX);
  Def("FRAME_SIZE", sizeof(Core::CpuStateFrame)), Def("HASH_BITS", Bits), Def("HASH_SHIFT", 32 - Bits), Def("HASH_MASK", (1u << Bits) - 1);
  Def("GUEST_BASE", Base), Def("GUEST_SIZE", Img.SizeOfImage), Def("CODE_SIZE", Code.size() * 4);
  fclose(L);
  printf("translated %zu starts into %.1f MB, %zu addresses, %llu instructions, %.1f s\n", Starts.size(), Code.size() * 4 / 1e6, Map.size(), Insts,
         (T1.tv_sec - T0.tv_sec) + (T1.tv_nsec - T0.tv_nsec) / 1e9);
  printf("jumps %llu: linked directly %llu, long-range %llu, left to the runner %llu\n", Thunks, Direct, Far, Unresolved);
  printf("failed %llu, unexpected relocations %llu\n", Failed, OtherReloc);
}
