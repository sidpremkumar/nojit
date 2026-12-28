#!/bin/bash
# Builds the ahead-of-time tools. FEX must already be built for the Mac in $B (see README).
set -eu
cd "$(dirname "$0")"
F="$PWD/../vendor/madeira-src/FEX"; B="${FEX_MAC_BUILD:-$PWD/../build/fex-mac}"
O="${OUT:-$PWD/../build/aot}"; mkdir -p "$O"
INC="-I$B/FEXCore/Source -I$F/FEXCore/Source -I$F/Source -I$B/generated -I$F/FEXCore/Source/IncludePrivate -I$F/FEXCore/include -I$B/include -I$F/External/fmt/include -I$F/FEXHeaderUtils -I$F/CodeEmitter -I$F/External/cephes/include -I$F/External/SoftFloat-3e/include -I$F/External/unordered_dense/include -isystem /opt/homebrew/include"
DEF='-DARCHITECTURE_arm64=1 -DFEXCORE_HAS_PRESERVE_ALL_ATTR=1 -DFEXCORE_PRESERVE_ALL_ATTR=__attribute__((preserve_all)) -DFEX_HAS_PRESERVE_ALL_ATTR=1 -DFEX_PRESERVE_ALL_ATTR=__attribute__((preserve_all)) -DJIT_ARM64 -DHAS_PROGRAM_INVOCATION_NAME= -D_LARGEFILE64_SOURCE'
for t in "$@"; do
  clang++ -std=gnu++20 -O2 -flto=thin -fno-exceptions -fwrapv -fno-strict-aliasing -w -march=armv8-a+crc -mcpu=apple-m1 $DEF $INC "$t.cpp" -o "$O/$t" \
    "$B/FEXCore/Source/libFEXCore.a" "$B/FEXCore/Source/libFEXCore_Base.a" "$B/FEXCore/Source/libJemallocLibs.a" "$B/External/fmt/libfmt.a" "$B/External/cephes/libcephes_128bit.a" "$B/External/SoftFloat-3e/libsoftfloat_3e.a" -L/opt/homebrew/lib -lxxhash
done
