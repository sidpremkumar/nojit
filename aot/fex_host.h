// Runs the FEX translator as an ordinary Mac program that only WRITES code, never executes it.
#pragma once
#include <FEXCore/HLE/SourcecodeResolver.h>
#include "Interface/Context/Context.h"
#include "Interface/Core/Frontend.h"
#include "Interface/Core/LookupCache.h"
#include "Interface/Core/SharedCodeBufferManager.h"
#include <FEXCore/Config/Config.h>
#include <FEXCore/Core/CodeCache.h>
#include <FEXCore/Core/Context.h>
#include <FEXCore/Core/CoreState.h>
#include <FEXCore/Core/HostFeatures.h>
#include <FEXCore/Core/SignalDelegator.h>
#include <FEXCore/Debug/InternalThreadState.h>
#include <FEXCore/HLE/SyscallHandler.h>
#include <FEXCore/Utils/AllocatorHooks.h>
#include <FEXCore/Utils/LogManager.h>
#include <sys/mman.h>

struct AotSyscalls final : FEXCore::HLE::SyscallHandler, FEXCore::Allocator::FEXAllocOperators {
  FEXCore::ExecutableFileInfo Info;
  uint64_t Base {}, Size {};
  void HandleSyscall(FEXCore::Core::CpuStateFrame*) override {}
  std::optional<FEXCore::ExecutableFileSectionInfo> LookupExecutableFileSection(FEXCore::Core::InternalThreadState*, uint64_t A) override {
    if (A < Base || A >= Base + Size) return std::nullopt;
    return FEXCore::ExecutableFileSectionInfo {Info, Base, Base, Base + Size};
  }
  FEXCore::HLE::ExecutableRangeInfo QueryGuestExecutableRange(FEXCore::Core::InternalThreadState*, uint64_t) override {
    return {Base, Size, true};
  }
};
struct AotSignals final : FEXCore::SignalDelegator, FEXCore::Allocator::FEXAllocOperators {};

// Asking macOS for executable memory would need JIT rights. The translator only needs to write.
inline void* NoExecMmap(void* A, size_t L, int P, int F, int fd, off_t O) { return ::mmap(A, L, P & ~PROT_EXEC, F, fd, O); }

struct FexHost {
  fextl::unique_ptr<FEXCore::Context::Context> CTX;
  AotSyscalls Sys;
  AotSignals Sig;
  FEXCore::Core::InternalThreadState* Thread {};
  FEXCore::Core::CPUState::gdt_segment gdt[32] {};

  FEXCore::Context::ContextImpl& Impl() { return *static_cast<FEXCore::Context::ContextImpl*>(CTX.get()); }

  bool Init(uint64_t Base, uint64_t Size, bool Multiblock = true, bool TSO = true) {
    using namespace FEXCore;
    Allocator::mmap = NoExecMmap;
    LogMan::Msg::InstallHandler([](LogMan::DebugLevels L, const char* M) { if (L <= LogMan::ERROR && getenv("AOT_LOG")) fprintf(stderr, "[fex] %s\n", M); });
    LogMan::Throw::InstallHandler([](const char* M) { fprintf(stderr, "[fex assert] %s\n", M); });
    Config::Initialize();
    Config::ReloadMetaLayer();
    Config::Set(Config::CONFIG_IS64BIT_MODE, "1");
    Config::Set(Config::CONFIG_MULTIBLOCK, Multiblock ? "1" : "0");
    Config::Set(Config::CONFIG_TSOENABLED, TSO ? "1" : "0");
    HostFeatures HF {};
    HF.DCacheLineLog2 = 4;
    HF.SupportsAES = HF.SupportsCRC = HF.SupportsAtomics = HF.SupportsRCPC = HF.SupportsSHA = true;
    HF.SupportsPMULL_128Bit = HF.SupportsFCMA = HF.SupportsFlagM = HF.SupportsFlagM2 = HF.SupportsAFP = true;
    HF.ProcessFeatures.SupportsAVX = true;
    HF.ProcessFeatures.Is64BitMode = true;
    HF.ProcessFeatures.HostType = HostFeatures::HostTypeEnum::Linux;
    CTX = Context::Context::CreateNewContext(HF);
    CTX->GetCodeCache().InitiateCacheGeneration();
    Sys.Base = Base, Sys.Size = Size;
    CTX->SetSignalDelegator(&Sig);
    CTX->SetSyscallHandler(&Sys);
    if (!CTX->InitCore()) return false;
    Thread = CTX->CreateThread();
    auto& S = Thread->CurrentFrame->State;
    S.segment_arrays[Core::CPUState::SEGMENT_ARRAY_INDEX_GDT] = &gdt[0];
    S.segment_arrays[Core::CPUState::SEGMENT_ARRAY_INDEX_LDT] = &gdt[0];
    S.cs_idx = Core::CPUState::DEFAULT_USER_CS << 3;
    auto GDT = Core::CPUState::GetSegmentFromIndex(S, S.cs_idx);
    Core::CPUState::SetGDTBase(GDT, 0);
    Core::CPUState::SetGDTLimit(GDT, 0xFFFFFU);
    GDT->L = 1, GDT->D = 0;
    return true;
  }
};
