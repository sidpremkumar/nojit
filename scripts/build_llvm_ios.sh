#!/bin/bash
# Builds the LLVM 15.0.7 libraries Madeira's shader compiler links, for iPhone.
# Same settings as vendor/madeira-src/build/llvm-ios, but from the release
# tarballs in toolchains/llvm-15.0.7-dl, and only the libraries that are used.
set -euo pipefail
T="$(cd "$(dirname "$0")/../vendor/madeira-src/toolchains" && pwd)"
S=$T/llvm-15.0.7-src
if [ ! -d "$S/llvm" ]; then
  mkdir -p "$S/llvm" "$S/cmake"
  tar -xJf "$T/llvm-15.0.7-dl/llvm-15.0.7.src.tar.xz" -C "$S/llvm" --strip-components 1
  tar -xJf "$T/llvm-15.0.7-dl/cmake-15.0.7.src.tar.xz" -C "$S/cmake" --strip-components 1
fi
OFF="-DCMAKE_BUILD_TYPE=Release -DLLVM_INCLUDE_TESTS=OFF -DLLVM_INCLUDE_BENCHMARKS=OFF -DLLVM_INCLUDE_EXAMPLES=OFF -DLLVM_ENABLE_ZLIB=OFF -DLLVM_ENABLE_ZSTD=OFF -DLLVM_ENABLE_TERMINFO=OFF -DLLVM_ENABLE_LIBXML2=OFF -Wno-dev"
cmake -G Ninja -S "$S/llvm" -B "$T/llvm-host-build" $OFF -DLLVM_TARGETS_TO_BUILD=AArch64
ninja -C "$T/llvm-host-build" -j 14 llvm-tblgen
cmake -G Ninja -S "$S/llvm" -B "$T/llvm-ios-build" $OFF -DLLVM_TARGETS_TO_BUILD= \
  -DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_OSX_SYSROOT=iphoneos -DCMAKE_OSX_DEPLOYMENT_TARGET=17.0 \
  -DLLVM_HOST_TRIPLE=arm64-apple-ios17.0 -DLLVM_DEFAULT_TARGET_TRIPLE=arm64-apple-ios17.0 -DLLVM_TARGET_ARCH=host \
  -DLLVM_BUILD_TOOLS=OFF -DLLVM_INCLUDE_TOOLS=OFF -DLLVM_TABLEGEN="$T/llvm-host-build/bin/llvm-tblgen" -DCMAKE_MACOSX_BUNDLE=OFF -DTERMINFO_LIB=TERMINFO_LIB-NOTFOUND
ninja -C "$T/llvm-ios-build" -j 14 LLVMPasses LLVMBitWriter LLVMBitReader LLVMCore LLVMSupport
ls "$T"/llvm-ios-build/lib/libLLVM*.a | wc -l
