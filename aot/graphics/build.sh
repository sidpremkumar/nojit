#!/bin/bash
# Build the graphics layer (DXMT: Direct3D 11 -> Metal), both halves, into build/dxmt.
#   build.sh            compile and check only
#   build.sh install    also put the results where aot/ios/game.sh picks them up
# The file lists follow DXMT's own meson files and Madeira's build/dxmt-ios/build.sh; neither meson
# nor DXMT's nested submodules are needed (the headers come from the toolchain and our Wine build).
set -euo pipefail
R=$(cd "$(dirname "$0")/../.." && pwd); V=$R/vendor/madeira-src; D=$V/dxmt; S=$D/src; O=$R/build/dxmt
B=$(echo $V/toolchains/llvm-mingw-*-universal/bin); W=$V/wine/build-arm64ec; M=$V/app/Madeira
rm -rf "$O/gen" "$O/win" "$O/ios" "$O/dx"; mkdir -p "$O/gen" "$O/win" "$O/ios" "$O/dx" "$O/out"
JOBS=$(( $(sysctl -n hw.ncpu) - 2 ))

# generated headers
metal() { xcrun -sdk macosx metal -std=metal3.1 --target=air64-apple-macos14.0 -o "$O/gen/$2.air" -c "$1"; }
for n in air_msad air_samplepos air_tessellation; do
  metal $S/airconv/shaders/$n.metal $n; xxd -n $n -i "$O/gen/$n.air" "$O/gen/$n.h"; done
metal $S/dxmt/dxmt_command.metal dxmt_command
xcrun -sdk macosx metallib -o "$O/gen/dxmt_command.metallib" "$O/gen/dxmt_command.air"
xxd -n dxmt_command -i "$O/gen/dxmt_command.metallib" "$O/gen/dxmt_command.h"
sed "s/@VCS_TAG@/$(git -C $D describe --always)/" $D/version.h.in > "$O/gen/version.h"

list() { awk -v q="'" -v v="$2" '$0 ~ "^"v" *=" {on=1} on {while (match($0, q"[^"q"]*"q)) {print substr($0,RSTART+1,RLENGTH-2); $0=substr($0,RSTART+RLENGTH)}} on && /\]/ {exit}' "$S/$1/meson.build"; }
JL=$O/jobs.txt; : > "$JL"
job() { echo "$1" >> "$JL"; }    # one shell command per line

# Windows half
INC="-I$O/gen -I$D/include -I$D/libs -I$S/util -I$S/airconv -I$S/winemetal -I$S/dxmt -I$S/dxgi"
WARN="-Wno-missing-field-initializers -Wno-unused-parameter -Wno-unused-private-field -Wno-microsoft-exception-spec -Wno-extern-c-compat -Wno-unused-const-variable -Wno-missing-braces -Wno-cast-function-type"
PE="-O3 -DNDEBUG -fblocks -DNOMINMAX -D_WIN32_WINNT=0xa00 -DDXMT_IOS=1 -DDXMT_PAGE_SIZE=4096 $WARN $INC"
pe() { local dir=$1 grp=$2 f; shift 2; mkdir -p "$O/win/$grp"
  for f in "$@"; do local o="$O/win/$grp/$(echo ${f%.*} | tr '/.' '__').o"
    case $f in *.c) job "$B/arm64ec-w64-mingw32-clang $PE -I$dir -c $dir/$f -o $o";;
      *) job "$B/arm64ec-w64-mingw32-clang++ -std=c++20 $PE -I$dir -c $dir/$f -o $o";; esac; done; }
UTIL=$(awk "/^if dxmt_madeira/{exit} {print}" $S/util/meson.build | grep -v '#' | grep -o "'[^']*\.cp*'" | tr -d "'")
pe $S/util util $UTIL wsi_monitor_headless.cpp wsi_window_headless.cpp wsi_platform_win32.cpp
pe $D/libs/DXBCParser parser DXBCUtils.cpp BlobContainer.cpp ShaderBinary.cpp
pe $S/winemetal winemetal $(list winemetal winemetal_src)
pe $S/dxmt dxmt $(list dxmt dxmt_src)
pe $S/dxgi dxgi $(list dxgi dxgi_src)
pe $S/d3d11 d3d11 $(list d3d11 d3d11_src) $(list d3d11 d3d10_src)
for n in dxgi d3d11; do job "cd $S/$n && $B/arm64ec-w64-mingw32-windres -i version.rc -o $O/win/$n/res.o"; done

# phone half
for h in $V/toolchains/llvm-mingw-*-universal/generic-w64-mingw32/include/{d3d,dxgi}*.h; do cp "$h" "$O/dx/"; done
# the shader converter wants only the D3D9 types; the full header needs a real windows.h
printf '#pragma once\n#include <windows.h>\n#ifndef __MSABI_LONG\n#define __MSABI_LONG(x) x\n#endif\n#include <d3d9types.h>\n#include <d3d9caps.h>\n' > "$O/dx/d3d9.h"
LL=$V/toolchains/llvm-ios-build; LS=$V/toolchains/llvm-15.0.7-src/llvm
IOS="xcrun -sdk iphoneos clang++ -arch arm64 -miphoneos-version-min=18.0 -fblocks -O2"; IOSC=${IOS/clang++/clang}
I1="-I$D/include -I$D/libs -I$S/winemetal -I$S/airconv"; I2="-I$D/include/native/windows -I$O/dx"
AIR="-D_FILE_OFFSET_BITS=64 -D__STDC_CONSTANT_MACROS -D__STDC_FORMAT_MACROS -D__STDC_LIMIT_MACROS"
for f in winemetal_unix cache; do job "$IOSC -x objective-c $I1 -c $S/winemetal/unix/$f.c -o $O/ios/$f.o"; done
for f in $(awk '/^airconv_cli_src/{exit} {print}' $S/airconv/meson.build | grep -o "'[^']*\.cpp'" | tr -d "'"); do
  job "$IOS -w -std=c++20 -fno-exceptions -fno-rtti $I1 $I2 -I$O/gen -I$LL/include -I$LS/include $AIR -c $S/airconv/$f -o $O/ios/$(basename $f .cpp).o"; done
for f in BlobContainer DXBCUtils ShaderBinary; do
  job "$IOS -w -std=c++20 -fno-rtti $I1 $I2 $AIR -c $D/libs/DXBCParser/$f.cpp -o $O/ios/dxbc_$f.o"; done
ID=$(find $S/airconv $D/libs -type f | LC_ALL=C sort | xargs shasum -a 256 | shasum -a 256 | cut -c1-16)
T=$V/madeira-d3d12; MSC=$T/third_party/metal-shader-converter/include
job "$IOS -std=c++20 -fobjc-arc -x objective-c++ -DIR_PRIVATE_IMPLEMENTATION -I$MSC -c $T/tests/native/msc_canary.mm -o $O/ios/msc_canary.o"
job "$IOS -std=c++20 -fobjc-arc -x objective-c++ -I$MSC -I$T/src $I1 $I2 -DMADEIRA_IR_CONVERTER_ID='\"$ID\"' -c $T/src/unix/madeira_ir_unix.mm -o $O/ios/madeira_ir_unix.o"
for f in madeira_sm5_ia madeira_ags; do job "$IOS -w -std=c++20 -fno-exceptions -fno-rtti $I1 $I2 -I$LL/include -I$LS/include $AIR -I$T/src -c $T/src/unix/$f.cpp -o $O/ios/$f.o"; done
job "$IOSC -std=c11 -c $T/src/unix/madeira_sc_pack.c -o $O/ios/madeira_sc_pack.o"

echo "$(wc -l < "$JL" | tr -d ' ') files to compile"
export ERR=$O/err; rm -rf "$ERR"; mkdir -p "$ERR"
tr '\n' '\0' < "$JL" | xargs -0 -P $JOBS -n 1 bash -c 'e=$ERR/$$; if bash -c "$1" 2>"$e"; then rm -f "$e"; else mv "$e" "$e.failed"; fi' _
F=$(ls "$ERR" | grep -c failed || true)
if [ "$F" != 0 ]; then echo "$F failed"; grep -h "error:" "$ERR"/*.failed | sort | uniq -c | sort -rn | head -20; exit 1; fi

# link the Windows half
L="-shared -static -O2 -Wl,--file-alignment=4096"; X="$O/out"; CC=$B/arm64ec-w64-mingw32-clang
$CC $L "$O"/win/winemetal/*.o -lmingwex $W/libs/winecrt0/arm64ec-windows/libwinecrt0.a $W/dlls/ntdll/arm64ec-windows/libntdll.a \
  $W/dlls/dbghelp/arm64ec-windows/libdbghelp.a -Wl,--out-implib,$O/win/libwinemetal.a -o $X/winemetal.dll
$CC++ $L "$O"/win/{dxgi,dxmt,util}/*.o $S/dxgi/dxgi.def $O/win/libwinemetal.a -lntdll -lgdi32 -luser32 -ladvapi32 -Wl,--out-implib,$O/win/libdxgi.a -o $X/dxgi.dll
$CC++ $L "$O"/win/{d3d11,parser,dxmt,util}/*.o $S/d3d11/d3d11.def $O/win/libdxgi.a $O/win/libwinemetal.a -ldxguid -lntdll -lgdi32 -luser32 -ladvapi32 -o $X/d3d11.dll
for n in winemetal dxgi d3d11; do $B/arm64ec-w64-mingw32-strip --strip-debug $X/$n.dll; $W/tools/winebuild/winebuild --builtin $X/$n.dll; done
rm -f $X/libdxmt_unix.a; xcrun -sdk iphoneos ar rcs $X/libdxmt_unix.a "$O"/ios/*.o
ls -la $X | awk 'NR>3{print $5,$9}'

# every name the shipped d3d9/d3d12 take from winemetal must still be there
$B/llvm-objdump -p $X/winemetal.dll | awk '/Ordinal +RVA +Name/{on=1;next} on&&NF>=3{print $3}' | sort -u > $O/have.txt
for n in d3d9 d3d12; do $B/llvm-objdump -p $M/arm64ec-windows/$n.dll | awk '/DLL Name/{on=/winemetal/} on&&NF==2&&$1~/^[0-9]+$/{print $2}' | sort -u | comm -23 - $O/have.txt | sed "s/^/$n needs a missing name: /"; done
[ "${1:-}" = install ] || exit 0
mkdir -p $O/before; [ -e $O/before/d3d11.dll ] || cp -p $M/arm64ec-windows/{d3d11,dxgi,winemetal}.dll $V/app/libdxmt_unix.a $O/before/
for n in winemetal dxgi d3d11; do cp $X/$n.dll $M/arm64ec-windows/$n.dll; done; cp $X/libdxmt_unix.a $V/app/libdxmt_unix.a
echo "installed (the earlier files are in build/dxmt/before)"
