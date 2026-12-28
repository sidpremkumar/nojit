#!/bin/bash
# The real game: build, run on the phone, record new code, repeat. The game's files are already on the phone.
# usage: game.sh [rounds]
cd "$(dirname "$0")/../.."
G='Program Files (x86)/Steam/steamapps/common/Palworld/Pal/Binaries/Win64'
export O=build/pg; [ -z "${SIM:-}" ] || O=build/sim   # SIM=1: the iOS Simulator
export O BUILD=aot/ios/pc-build.sh ONPHONE=1 RECORD_MB=${RECORD_MB:-900} WATCH=${WATCH:-120} LIMIT=${LIMIT:-500}
export EXE="$PWD/local/madeira-data/Documents/wine/drive_c/$G/Palworld-Win64-Shipping.exe" STARTS=$PWD/build/aot/cov/starts.bin
export X64STARTS=$PWD/build/aot/x64starts.bin
export X64DIR="$PWD/local/madeira-data/Documents/wine/drive_c/Program Files (x86)/Steam"
export EXTRA="$(ls build/ec/game/pe | grep -v xtajit | tr '\n' ' ') steamhost.dll imagehlp.dll mswsock.dll psapi.dll secur32.dll version.dll dhcpcsvc.dll dhcpcsvc6.dll wbemprox.dll rsaenh.dll cabinet.dll comdlg32.dll cryptnet.dll cryptsp.dll dbghelp.dll dinput8.dll mlang.dll mpr.dll msimg32.dll netapi32.dll urlmon.dll userenv.dll windowscodecs.dll wininet.dll wintrust.dll avrt.dll qwave.dll credui.dll cryptui.dll dxva2.dll dwrite.dll esent.dll usp10.dll wevtapi.dll wtsapi32.dll mmdevapi.dll xaudio2_9.dll x3daudio1_7.dll mf.dll concrt140.dll wsock32.dll ${EXTRA:-}"
export ARGS="C:\\${G//\//\\}\\Palworld-Win64-Shipping.exe"
# Valve's client runs in the game's process (aot/steam). ARG2=check: load it, but do not sign in.
export ARG2=${ARG2:-}
bash aot/steam/build.sh || exit 1
[ -z "${BUILD_ONLY:-}" ] || exec bash $BUILD
exec bash aot/ios/x64-record.sh ${1:-1}
