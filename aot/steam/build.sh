#!/bin/bash
# Builds the Steam host (host.c + Madeira Dock's sign-in code) as a Windows library, if anything changed.
set -eu
cd "$(dirname "$0")"; ROOT=$(cd ../.. && pwd); OUT=$ROOT/build/steam; mkdir -p "$OUT"
[ -f "$OUT/steamhost.dll" ] && [ -z "$(find . -name '*.[ch]' -newer "$OUT/steamhost.dll")" ] && exit 0
B=$(echo "$ROOT"/vendor/madeira-src/toolchains/llvm-mingw-*-universal/bin)
# 16 KB sections: code and data never share one of the phone's memory pages.
"$B/arm64ec-w64-mingw32-clang" -std=gnu11 -O2 -Wall -Wno-cast-function-type -shared -static -s -Wl,--section-alignment,0x4000 -Wl,--no-insert-timestamp \
  -o "$OUT/steamhost.dll" host.c dock/{auth,client_layout,session,validation}.c -ladvapi32 -lbcrypt
