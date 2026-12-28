#!/bin/bash
# Builds both runners around a translated program folder: build-run.sh ../build/aot/pal
set -eu
cd "$(dirname "$0")"; D="$1"; O="$D/.."
clang++ -std=gnu++20 -O2 -w -arch arm64 -I"$D" -Wa,-I"$D" run.cpp enter_arm64.S -Wl,-segprot,__GAME,rx,rx -Wl,-image_base,0x300000000 -o "$O/run-arm64"
# Hardened runtime with no exceptions: macOS then refuses all new code, the rule every normal iPhone app lives under.
codesign -f -s - -o runtime,hard,kill "$O/run-arm64"
clang++ -std=gnu++20 -O2 -w -arch x86_64 run.cpp enter_x64.S -o "$O/run-x64"
codesign -d --entitlements - -v "$O/run-arm64" 2>&1 | grep -E 'flags|entitle|allow' || true
ls -la "$O/run-arm64" "$O/run-x64"
