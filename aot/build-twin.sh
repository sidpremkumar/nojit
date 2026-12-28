#!/bin/bash
# Builds run-twin: the Mac copy of exactly what the iPhone test app runs (same test memory addresses).
set -eu
cd "$(dirname "$0")"; D=../build/aot/pal; O=../build/aot
clang++ -std=gnu++20 -O2 -w -arch arm64 -DAOT_ARENA=0x150000000ull -DAOT_TEB=0x150080000ull -I"$D" -Wa,-I"$D" run.cpp enter_arm64.S -Wl,-segprot,__GAME,rx,rx -o "$O/run-twin"
codesign -f -s - -o runtime,hard,kill "$O/run-twin" 2>/dev/null
