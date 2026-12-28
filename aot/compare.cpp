// Compares what the translated code did with what the original code did.
#include "results.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <map>
#include <set>
#include <vector>
template<typename T> static std::vector<T> Load(const char* P) {
  FILE* F = fopen(P, "rb");
  if (!F) perror(P), exit(1);
  fseek(F, 0, SEEK_END);
  std::vector<T> V(ftell(F) / sizeof(T));
  rewind(F);
  fread(V.data(), sizeof(T), V.size(), F);
  fclose(F);
  return V;
}
int main(int argc, char** argv) {
  auto S = Load<uint32_t>(argv[1]);
  auto A = Load<Result>(argv[2]), B = Load<Result>(argv[3]);
  size_t Seeds = A.size() / S.size(), Same = 0, SameFault = 0, Unal = 0;
  std::map<std::string, size_t> Diff;
  std::map<std::string, std::vector<size_t>> Ex;
  std::set<uint32_t> Finished, Any, Bad;
  for (size_t i = 0; i < A.size(); i++) {
    auto &X = A[i], &Y = B[i];
    uint32_t R = S[i / Seeds];
    if (Y.Status == R_SKIPPED) continue;
    if (Y.Status == R_CRASH || Y.Status == R_TIMEOUT) { Diff[std::string("(original side could not finish: ") + StatusName[Y.Status] + ")"]++; continue; }
    if (X.Emulated) Unal++;
    std::string D;
    if (X.Status != Y.Status) D = std::string(StatusName[X.Status]) + " vs " + StatusName[Y.Status];
    else if (X.Status == R_DONE) {
      if (X.Gpr != Y.Gpr) D += X.Rax != Y.Rax ? "integer result " : "other integer registers ";
      if (X.Xmm != Y.Xmm) D += X.Xmm0 != Y.Xmm0 ? "float result " : "other float registers ";
      if (X.Mem != Y.Mem) D += "memory ";
    } else if (X.Status == R_BADJUMP && X.Addr != Y.Addr) D = "stopped at a different jump";
    else if (X.Mem != Y.Mem) D = "fault: memory";
    if (D.empty()) { if (X.Status == R_DONE) Same++, Finished.insert(R); else SameFault++; Any.insert(R); }
    else { Diff[D]++, Bad.insert(R); if (Ex[D].size() < 400) Ex[D].push_back(i); }
  }
  size_t Df = 0;
  for (auto& [K, V] : Diff) if (K[0] != '(') Df += V;
  printf("runs compared            %zu\n", Same + SameFault + Df);
  printf("identical, ran to the end %zu\n", Same);
  printf("identical, stopped early  %zu\n", SameFault);
  printf("different                %zu (%.4f%%)\n", Df, 100.0 * Df / (Same + SameFault + Df));
  for (uint32_t R : Bad) Finished.erase(R), Any.erase(R);
  printf("functions: %zu tested to the end with no difference, %zu more partly tested, %zu with a difference\n", Finished.size(), Any.size() - Finished.size(), Bad.size());
  printf("runs that needed unaligned-access help: %zu\n", Unal);
  for (auto& [K, V] : Diff) {
    printf("  %-46s %zu   e.g.", K.c_str(), V);
    for (size_t j = 0; j < Ex[K].size(); j += Ex[K].size() / 4 + 1) printf(" %#x/%zu", S[Ex[K][j] / Seeds], Ex[K][j] % Seeds);
    puts("");
  }
}
