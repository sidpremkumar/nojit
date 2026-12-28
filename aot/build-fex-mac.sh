#!/bin/bash
# Builds the FEX translator core as native Mac libraries in build/fex-mac (about a minute).
set -eu
cd "$(dirname "$0")/.."
cmake -G Ninja -S vendor/madeira-src/FEX -B build/fex-mac -DCMAKE_SYSTEM_PROCESSOR=arm64 -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_DISABLE_FIND_PACKAGE_fmt=ON -DCMAKE_DISABLE_FIND_PACKAGE_range-v3=ON -DCMAKE_DISABLE_FIND_PACKAGE_unordered_dense=ON \
  -DBUILD_TESTING=OFF -DBUILD_THUNKS=OFF -DBUILD_FEXCONFIG=OFF -DBUILD_FEX_LINUX_TESTS=OFF -DENABLE_FEX_ALLOCATOR=OFF -DENABLE_ASSERTIONS=OFF \
  -DENABLE_CLANG_THUNKS=ON -DENABLE_CCACHE=OFF -DTUNE_CPU=apple-m1
cmake --build build/fex-mac --target FEXCore FEXCore_Base JemallocLibs fmt cephes_128bit softfloat_3e
