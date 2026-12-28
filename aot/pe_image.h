// Loads a Windows x86-64 program into memory at its preferred address, without running it.
#pragma once
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fcntl.h>
#include <string>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>
#include <vector>

struct PEImage {
  struct Section {
    char Name[9];
    uint32_t VA, VSize, Raw, RawSize, Flags;
  };
  uint8_t* Base {};
  uint64_t PreferredBase {};
  uint32_t SizeOfImage {}, EntryRVA {}, PDataRVA {}, PDataSize {};
  std::vector<Section> Sections;
  char** Argv {}; // set to allow a restart
  bool Reserved {}; // the caller already holds the preferred address range for us

  const Section* Find(const char* Name) const {
    for (auto& S : Sections) {
      if (!strcmp(S.Name, Name)) return &S;
    }
    return nullptr;
  }
  template<typename T> T At(uint32_t RVA) const {
    T V;
    memcpy(&V, Base + RVA, sizeof(T));
    return V;
  }

  bool Load(const char* Path) {
    int fd = open(Path, O_RDONLY);
    if (fd < 0) return perror(Path), false;
    struct stat st;
    fstat(fd, &st);
    auto* F = (uint8_t*)mmap(nullptr, st.st_size, PROT_READ, MAP_PRIVATE, fd, 0);
    close(fd);
    if (F == MAP_FAILED) return perror("mmap file"), false;
    auto R32 = [&](size_t O) { uint32_t V; memcpy(&V, F + O, 4); return V; };
    auto R16 = [&](size_t O) { uint16_t V; memcpy(&V, F + O, 2); return V; };
    size_t PE = R32(0x3c), Opt = PE + 24;
    memcpy(&PreferredBase, F + Opt + 24, 8);
    EntryRVA = R32(Opt + 16);
    SizeOfImage = R32(Opt + 56);
    PDataRVA = R32(Opt + 112 + 3 * 8);
    PDataSize = R32(Opt + 112 + 3 * 8 + 4);
    // A hint, not MAP_FIXED: never overwrite something already mapped there.
    Base = (uint8_t*)mmap((void*)PreferredBase, SizeOfImage, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS | (Reserved ? MAP_FIXED : 0), -1, 0);
    if (Base == MAP_FAILED || (uint64_t)Base != PreferredBase) {
      // macOS places its own memory at random; when it lands here, start over with a new layout.
      int Try = getenv("AOT_TRY") ? atoi(getenv("AOT_TRY")) : 0;
      if (Try < 50 && Argv) { setenv("AOT_TRY", std::to_string(Try + 1).c_str(), 1); execv(Argv[0], Argv); }
      fprintf(stderr, "could not map the program at %#llx (got %p)\n", (unsigned long long)PreferredBase, Base);
      return false;
    }
    memcpy(Base, F, R32(Opt + 60));
    size_t SH = Opt + R16(PE + 20);
    for (int i = 0; i < R16(PE + 6); i++, SH += 40) {
      Section S {};
      memcpy(S.Name, F + SH, 8);
      S.VSize = R32(SH + 8), S.VA = R32(SH + 12), S.RawSize = R32(SH + 16), S.Raw = R32(SH + 20), S.Flags = R32(SH + 36);
      memcpy(Base + S.VA, F + S.Raw, std::min(S.RawSize, S.VSize));
      Sections.push_back(S);
    }
    munmap(F, st.st_size);
    return true;
  }

  struct Func { uint32_t Begin, End; bool Chained; };
  // The exception table lists every function that touches the stack.
  std::vector<Func> Functions() const {
    std::vector<Func> V;
    for (uint32_t O = 0; O + 12 <= PDataSize; O += 12) {
      Func F {At<uint32_t>(PDataRVA + O), At<uint32_t>(PDataRVA + O + 4), false};
      uint32_t U = At<uint32_t>(PDataRVA + O + 8);
      if (!F.Begin) continue;
      F.Chained = U && U < SizeOfImage && ((Base[U] >> 3) & 4);
      V.push_back(F);
    }
    return V;
  }
};
