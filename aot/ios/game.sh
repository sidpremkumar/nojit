#!/bin/bash
# The real game: build, run on the phone, record new code, repeat. The game's files are already on the phone.
# usage: [GAME=<id>] game.sh [rounds]      GAME: a folder under games/ (default palworld); its game.env names the program
cd "$(dirname "$0")/../.."
source aot/game.sh.inc || exit 1
export O=$GAME_BUILD; [ -z "${SIM:-}" ] || O=$GAME_BUILD_SIM   # SIM=1: the iOS Simulator
mkdir -p "$O"
export O BUILD=aot/ios/pc-build.sh ONPHONE=1 RECORD_MB=${RECORD_MB:-900} WATCH=${WATCH:-120} LIMIT=${LIMIT:-500}
export EXE="$PWD/local/madeira-data/Documents/wine/drive_c/$GAME_EXE_REL" STARTS=$PWD/$GAME_STARTS
[ -f "$STARTS" ] || unset STARTS      # not found yet (a new game): the build looks for the starting points itself
export X64STARTS=$PWD/$GAME_X64STARTS
[ -f "$X64STARTS" ] || unset X64STARTS      # aot/x64starts.sh writes it; without it the build takes only the program's own starting points
export X64DIR="$PWD/local/madeira-data/Documents/wine/drive_c/Program Files (x86)/Steam"
# The game's own list (EXTRA_DLLS, and every name in EXTRA_DLL_DIR), the Steam host, and EXTRA="a.dll b.dll" for more.
export EXTRA="$([ -z "$EXTRA_DLL_DIR" ] || ls "$EXTRA_DLL_DIR" | grep -v xtajit | tr '\n' ' ') steamhost.dll $EXTRA_DLLS ${EXTRA:-}"
export ARGS="$GAME_EXE_WIN"
# Valve's client runs in the game's process (aot/steam). ARG2=check: load it, but do not sign in.
export ARG2=${ARG2:-}
bash aot/steam/build.sh || exit 1
[ -z "${BUILD_ONLY:-}" ] || exec bash $BUILD
exec bash aot/ios/x64-record.sh ${1:-1}
