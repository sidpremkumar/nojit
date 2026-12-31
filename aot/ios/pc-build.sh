#!/bin/bash
# Builds and signs the full x64 app: Windows' graphics libraries, Madeira's emulator and
# translated code recorded on earlier runs, into build/pg/PcApp.app. No JIT needed.
#   GAME=id       the game's folder under games/ (default palworld): names, paths and build folders come from its game.env
#   SIM=1         build for the iOS Simulator instead, into build/sim/PcApp.app
#   EXE=path      the x64 program to run (default: aot/wine/scene.c, which only clears the screen unless run with ARGS=tri)
#   STARTS=file   its starting points, if already known
#   EXTRA="a.dll" libraries it loads by name while running
set -eu
cd "$(dirname "$0")"; ROOT=$(cd ../.. && pwd); source $ROOT/aot/game.sh.inc; O=$ROOT/$GAME_BUILD; SDK=iphoneos; TGT=arm64-apple-ios18.0
[ -z "${SIM:-}" ] || { O=$ROOT/$GAME_BUILD_SIM; SDK=iphonesimulator; TGT=arm64-apple-ios18.0-simulator; }
APP=$O/PcApp.app
# A library built for the phone, marked for the simulator when building for that.
lib() { if [ -z "${SIM:-}" ]; then echo "$1"; else
  local t="$O/simlibs/$(basename "$1")"; [ "$t" -nt "$1" ] || python3 $ROOT/aot/retag.py "$1" "$t" >&2; echo "$t"; fi; }
source $ROOT/local.env
# APP_ID=<bundle id>: sign as an App ID whose profile grants the memory permissions (without them a
# phone app cannot hold the translated code). Old phone only: on the Duo that ID is the real Madeira.
BID=${APP_ID:-${TEST_APP_ID:-com.example.aottest}}
V=$ROOT/vendor/madeira-src; M=$V/app/Madeira
W=$V/wine/build-arm64ec; B=$(echo $V/toolchains/llvm-mingw-*-universal/bin)
rm -rf "$APP" "$O/obj" "$O/pe"; mkdir -p "$APP" "$O/obj" "$O/pe" "$O/rec" "$O/simlibs"
if [ -z "${EXE:-}" ]; then
  EXE=$O/scene.exe
  $B/x86_64-w64-mingw32-clang -O2 -Wl,--image-base=0x150000000 ../wine/scene.c -ld3d11 -ldxgi -ldxguid -ld3dcompiler_47 -lgdi32 -luser32 -o "$EXE"
fi
python3 $ROOT/aot/closure.py "$EXE" "$O/pe" ntdll.dll apisetschema.dll imm32.dll uxtheme.dll cryptbase.dll ${EXTRA:-}
ls "$O"/pe/* | xargs -P 12 -n 4 $B/llvm-strip
$B/llvm-strip -o "$O/pe/xtajit64.dll" ${FEXDLL:-$ROOT/build/ec/libarm64ecfex.dll}
( cd $ROOT && python3 aot/dll_convert.py "$B/llvm-objdump" $O/pe $O/dll $(ls $O/pe | grep -v apisetschema) )
P=$(python3 $ROOT/aot/prune.py "$O"); [ -z "$P" ] || echo "$P"     # recorded jumps into a rebuilt or moved library are wrong
case $P in *"recorded values"*)     # and so are values recorded for one: lay the libraries out again without them
  ( cd $ROOT && python3 aot/dll_convert.py "$B/llvm-objdump" $O/pe $O/dll $(ls $O/pe | grep -v apisetschema) );;
esac
if [ -n "${STARTS:-}" ]; then cp "$STARTS" "$O/starts32.bin"   # found on an earlier run of the coverage tool
else $ROOT/build/aot/coverage "$EXE" 0 8 /dev/null "$O/starts32.bin" > "$O/coverage.log" 2>&1; fi
python3 $ROOT/aot/missing.py "$O" "$O/missing.bin"   # where recorded code leads that isn't recorded itself
python3 $ROOT/aot/starts.py "$EXE" "$O/pe" "$O/dll/dlls.h" "$O/want.bin" 0 "$O/starts32.bin" ${X64STARTS:-} ${X64STARTS:+"$O/missing.bin"} $([ -f "$O/inside.bin" ] && echo "$O/inside.bin")
rm -f "$O/libntdll_unix.a"
xcrun -sdk $SDK libtool -static -o "$O/libntdll_unix.a" $V/build/ntdll-unix/obj/*.o $V/build/win32u-unix/obj/*.o 2>/dev/null
[ -z "${SIM:-}" ] || { python3 $ROOT/aot/retag.py "$O/libntdll_unix.a" "$O/simlibs/ntdll.a"; mv "$O/simlibs/ntdll.a" "$O/libntdll_unix.a"; }
CC="xcrun -sdk $SDK clang -target $TGT -O2"
[ -z "${X64DIR:-}" ] || python3 $ROOT/aot/x64slots.py "$X64DIR" "$O/dll/x64.h"   # the program's own libraries
$CC -DAOT_WANTED=${RECORD_MB:-256}ull*1048576 -DAOT_ANON_HASH=0x$(cat "$O/unpacked.txt" 2>/dev/null || echo 0)ull -I"$O/dll" -c ../wine/signed.c -o "$O/obj/signed.o"
touch "$O/dyn.bin"       # the emulator's generated page, recorded on an earlier run
printf '.section __TEXT,__dyncode,regular,pure_instructions\n.p2align 14\n.globl _dyn_text, _dyn_end\n_dyn_text:\n.incbin "%s"\n_dyn_end:\n.section __DATA,__const\n.p2align 3\n.globl _want_start, _want_end\n_want_start:\n.incbin "%s"\n_want_end:\n' "$O/dyn.bin" "$O/want.bin" > "$O/dyn.S"
$CC -c "$O/dyn.S" -o "$O/obj/dyn.o"
sed "s/aarch64-windows/arm64ec-windows/g" gfx_app.mm > "$O/app.mm"
game_config_h "$O/GameConfig.generated.h"     # the game's names and paths for it, from games/$GAME/game.env
# Madeira's Steam sign-in sheet (Swift)
SW=$M/SwiftSteam
GATE=$ROOT/build/steam/gate${SIM:+-sim}.o
MENU=$ROOT/aot/menu; source "$MENU/files.sh"      # and the start screen, settings and Steam Cloud
if [ ! -f "$GATE" ] || [ -n "$(find "${SWIFT_FILES[@]}" "$MENU/files.sh" -newer "$GATE")" ]; then
  xcrun -sdk $SDK swiftc -target $TGT -O -wmo -parse-as-library -module-name SteamGate -c "${SWIFT_FILES[@]}" -o "$GATE.new" && mv "$GATE.new" "$GATE"
fi
cp "$GATE" "$O/obj/gate.o"
$CC -c ../wine/gfx_stubs.c -o "$O/obj/stubs.o"
[ -z "${SIM:-}" ] || $CC -fobjc-arc -c sim_stubs.m -o "$O/obj/sim_stubs.o"
for f in Winios/Winios.m Winios/WiniosCursor.c Winios/WiniosGamepad.c Winios/WiniosGL.m Winios/MetalBackgroundGate.m IOSDisplayShim.m PadOutput.m; do
  $CC -fobjc-arc -w ${SIM:+-include sim_compat.h} -I$M -I$M/Winios -c $M/$f -o "$O/obj/$(basename ${f%.*}).o"
done
# Text drawing. With build/freetype (static FreeType and what it needs, see README) Windows has
# fonts; without it there is no text at all, so message boxes are invisible.
FT=$ROOT/build/freetype; FT_LIBS=""
if [ -f $FT/libfreetype.a ]; then
  for l in libfreetype libpng16 libbrotlidec libbrotlicommon; do FT_LIBS="$FT_LIBS $(lib $FT/$l.a)"; done
  FT_LIBS="$FT_LIBS -lbz2"
  $CC -w -fvisibility=hidden -fno-strict-aliasing -include $V/build/win32u-unix/config_ios.h \
    -include $V/build/ntdll-unix/shims/wine_ios_exit.h -I$V/build/win32u-unix -I$W/include -I$V/build/ntdll-unix/shims -I$W/dlls/win32u \
    -I$V/wine/dlls/win32u -I$V/wine/include -D__WINESRC__ -D_WIN32U_ -D_ACRTIMP= -DWINBASEAPI= -DWINE_UNIX_LIB -DWINE_IOS=1 \
    -USONAME_LIBFREETYPE -UHAVE_FT2BUILD_H -I"${FREETYPE_INCLUDE:-/opt/homebrew/opt/freetype/include/freetype2}" \
    -c $V/build/win32u-unix/freetype_ios.c -o "$O/obj/freetype.o"
else
[ -f $V/build/win32u-unix/obj/freetype.o ] || $CC -w -fvisibility=hidden -fno-strict-aliasing -include $V/build/win32u-unix/config_ios.h \
  -include $V/build/ntdll-unix/shims/wine_ios_exit.h -I$V/build/win32u-unix -I$W/include -I$V/build/ntdll-unix/shims -I$W/dlls/win32u \
  -I$V/wine/dlls/win32u -I$V/wine/include -D__WINESRC__ -D_WIN32U_ -D_ACRTIMP= -DWINBASEAPI= -DWINE_UNIX_LIB -DWINE_IOS=1 \
  -USONAME_LIBFREETYPE -UHAVE_FT2BUILD_H -c $V/wine/dlls/win32u/freetype.c -o "$O/obj/freetype.o"
fi
LLVM=$V/toolchains/llvm-ios-build/lib
if ls $LLVM/libLLVM*.a >/dev/null 2>&1; then LLVM_LIBS=$(for l in $LLVM/libLLVM*.a; do lib "$l"; done); else
  LLVM_LIBS=""   # shaders cannot be compiled; every use stops with a message
  nm -gu $V/app/libdxmt_unix.a 2>/dev/null | grep -o '__Z[A-Za-z]*4llvm.*' | sort -u > "$O/llvm-need.txt"
  nm -gU $V/app/libdxmt_unix.a 2>/dev/null | awk '{print $3}' | sort -u | comm -23 "$O/llvm-need.txt" - |
    awk 'BEGIN{print ".text\n.p2align 2"} {print ".globl " $0 "\n" $0 ":"} END{print " b _shader_compiler_missing"}' > "$O/llvm_stubs.S"
  $CC -c "$O/llvm_stubs.S" -o "$O/obj/llvm_stubs.o"
fi
$CC -c "$M/PrefixExtractor.c" -o "$O/obj/prefix.o"
$CC -c "$O/dll/blobs.S" -o "$O/obj/blobs.o"
FW=""; for f in Foundation UIKit ReplayKit Security CoreFoundation Network SystemConfiguration AudioToolbox AVFoundation CoreAudio CoreMIDI Metal QuartzCore CoreGraphics VideoToolbox CoreMedia CoreVideo IOSurface CoreText GameController IOKit OpenGLES ImageIO CoreHaptics $([ -n "${SIM:-}" ] || echo MetalFX) MetalPerformanceShaders; do FW="$FW -framework $f"; done
SIMLINK=""
if [ -n "${SIM:-}" ]; then   # the simulator wants the app's identity inside the program, for the Keychain
  printf '<?xml version="1.0" encoding="UTF-8"?>\n<plist version="1.0"><dict><key>application-identifier</key><string>%s.%s</string></dict></plist>\n' "$TEAM_ID" "$BID" > "$O/sim-ident.plist"
  SIMLINK="-Wl,-sectcreate,__TEXT,__entitlements,$O/sim-ident.plist"
fi
xcrun -sdk $SDK clang++ -target $TGT $SIMLINK -std=gnu++20 -fobjc-arc -O2 -I"$M" -I"$O/dll" -I. \
  "$O/app.mm" "$O"/obj/*.o "$(lib $V/app/libdxmt_unix.a)" $LLVM_LIBS $FT_LIBS -Wl,-force_load,"$O/libntdll_unix.a" -Wl,-force_load,"$(lib $M/libwineserver.a)" \
  "$(lib $M/libgnutls.a)" "$(lib $M/libnettle.a)" "$(lib $M/libhogweed.a)" "$(lib $M/libgmp.a)" -lresolv -liconv -lz -lsqlite3 $FW -L"$(xcrun -sdk $SDK --show-sdk-path)/usr/lib/swift" -L"$(dirname "$(xcrun -f swiftc)")/../lib/swift/$SDK" -Wl,-rpath,/usr/lib/swift -o "$APP/AotTest"
[ -n "${SIM:-}" ] && { PROFILE=""; CERT=-; } || IFS=$'\t' read -r PROFILE CERT < <($ROOT/scripts/pick_profile.py "$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles" "$TEAM_ID" "$BID" "$DEVICE_UDID")
# Translated code, one library per recording. Unchanged ones are reused.
for l in "$O"/rec/*.dylib; do [ -e "${l%.dylib}.rec" ] || rm -f "$l"; done
stale=""; bases=""
for r in "$O"/rec/*.rec; do
  [ -e "$r" ] || continue
  l="${r%.rec}.dylib"; bases="$bases ${r%.rec}"
  if [ ! -e "$l" ] || [ "$r" -nt "$l" ] || [ "$O/unaligned.json" -nt "$l" ] || [ "$O/direct.json" -nt "$l" ] || [ $ROOT/aot/record.py -nt "$l" ] || [ $ROOT/aot/faster.py -nt "$l" ] || [ $ROOT/aot/faster.S -nt "$l" ] || [ $ROOT/aot/link.cpp -nt "$l" ]; then stale=1; fi
done
if [ -n "$stale" ]; then
  # Jumps lead from one library into another, so they are all laid out together, then joined (aot/link.cpp).
  jobs=""; for b in $bases; do python3 $ROOT/aot/record.py --library $b.rec $b & jobs="$jobs $!"; done
  for j in $jobs; do wait $j; done
  xcrun clang++ -std=c++20 -O2 $ROOT/aot/link.cpp -o "$O/link"
  "$O/link" 0x7150000000 0x38000 $bases     # where code a program unpacks goes (anon_at, aot/wine/signed.c)
  one() { local b=$1 l=$1.dylib sum
    # Signing again would change the file and send it all to the phone: only when its content did.
    sum=$( (echo slots; cat $b.code $b.index $b.slots) | shasum | cut -c1-40)
    if [ -e "$l" ] && [ "$(cat $b.sum 2>/dev/null)" = "$sum" ]; then touch "$l"; else
      # The slots directly after the code: the linker tool counted on that distance.
      printf '.section __TEXT,__blkcode,regular,pure_instructions\n.p2align 14\n.globl _blk_text, _blk_end\n_blk_text:\n.incbin "%s.code"\n_blk_end:\n.section __SLOTS,__slots\n.p2align 14\n.globl _blk_slots, _blk_slots_end\n_blk_slots:\n.incbin "%s.slots"\n_blk_slots_end:\n.quad 0\n.section __INDEX,__index\n.p2align 14\n.globl _blk_index, _blk_index_end\n_blk_index:\n.incbin "%s.index"\n_blk_index_end:\n' $b $b $b > $b.S
      $CC -dynamiclib -nostdlib -lSystem $b.S -Wl,-segprot,__SLOTS,rw-,rw- -Wl,-segprot,__INDEX,r--,r-- -install_name "@executable_path/$(basename $l)" -o "$l.tmp"
      nm "$l.tmp" | awk '{a[$3]=$1} END{print a["_blk_text"], a["_blk_end"], a["_blk_slots"]}' | { read t e s; [ -n "$s" ] && [ "$e" = "$s" ]; } || { echo "$b: the slots are not where the code expects them"; return 1; }
      codesign -f -s "$CERT" "$l.tmp" 2>/dev/null && mv "$l.tmp" "$l" && echo "$sum" > $b.sum || return 1
    fi
    rm -f $b.code $b.index $b.slots $b.S; }
  jobs=""; for b in $bases; do one $b & jobs="$jobs $!"; done
  for j in $jobs; do wait $j; done
fi
n=0; for b in $bases; do cp -c $b.dylib "$APP/blocks$n.dylib"; n=$((n+1)); done
mkdir -p "$APP/arm64ec-windows"; # Only the DLLs that have signed code: nothing else could run.
for d in $(sed -n 's/^{0x[0-9a-f]*ull,"\([^"]*\)",0x[0-9a-f]*ull},$/\1/p' "$O/dll/dlls.h"); do
  [ -f "$O/pe/$d" ] && cp "$O/pe/$d" "$APP/arm64ec-windows/"; done
cp "$O/pe/apisetschema.dll" "$APP/arm64ec-windows/"   # data only, no code
cp -R "$M/nls" "$APP/nls"; cp "$M/prefix-template.tar.gz" "$APP/"
cp "$V/app/Madeira/cacert.pem" "$APP/"   # the trusted roots: iOS does not let an app list its own
[ -n "${ONPHONE:-}" ] || cp "$EXE" "$APP/scene.exe"   # ONPHONE=1: the program is already on the phone (start it with ARGS)
bash "$MENU/art.sh"; cp "$ROOT/$GAME_ART"/app/* "$APP/"
cat > "$APP/Info.plist" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>AotTest</string>
<key>CFBundleIdentifier</key><string>$BID</string>
<key>CFBundleName</key><string>$GAME_NAME</string>
<key>CFBundleDisplayName</key><string>$GAME_NAME</string>
<key>CFBundleIcons</key><dict><key>CFBundlePrimaryIcon</key><dict><key>CFBundleIconFiles</key><array><string>Icon</string></array></dict></dict>
<key>CFBundleIcons~ipad</key><dict><key>CFBundlePrimaryIcon</key><dict><key>CFBundleIconFiles</key><array><string>Icon</string><string>IconPad</string></array></dict></dict>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1</string>
<key>CFBundleVersion</key><string>1</string>
<key>MinimumOSVersion</key><string>18.0</string>
<key>LSRequiresIPhoneOS</key><true/>
$([ "${GAME_MODE:-1}" = 0 ] || echo "<key>GCSupportsGameMode</key><true/><key>LSSupportsGameMode</key><true/>")
<key>LSApplicationCategoryType</key><string>public.app-category.games</string>
<key>CFBundleSupportedPlatforms</key><array><string>$([ -n "${SIM:-}" ] && echo iPhoneSimulator || echo iPhoneOS)</string></array>
<key>DTPlatformName</key><string>$SDK</string>
<key>UIDeviceFamily</key><array><integer>1</integer><integer>2</integer></array>
<key>UILaunchScreen</key><dict/>
<key>UISupportedInterfaceOrientations</key><array><string>UIInterfaceOrientationPortrait</string><string>UIInterfaceOrientationLandscapeLeft</string><string>UIInterfaceOrientationLandscapeRight</string></array>
<key>UISupportedInterfaceOrientations~ipad</key><array><string>UIInterfaceOrientationPortrait</string><string>UIInterfaceOrientationPortraitUpsideDown</string><string>UIInterfaceOrientationLandscapeLeft</string><string>UIInterfaceOrientationLandscapeRight</string></array>
<key>GCSupportsControllerUserInteraction</key><true/><key>GCSupportedGameControllers</key><array><dict><key>ProfileName</key><string>ExtendedGamepad</string></dict></array>
<key>UIApplicationSceneManifest</key><dict><key>UIApplicationSupportsMultipleScenes</key><false/></dict>
</dict></plist>
PL
if [ -n "${SIM:-}" ]; then codesign -f -s - "$APP"; else
cp "$PROFILE" "$APP/embedded.mobileprovision"
# The memory permissions and sustained execution (a steady performance level in place of bursts, iOS 17+), when the profile grants them.
GRANTED=$(security cms -D -i "$PROFILE" | python3 -I -c 'import sys,plistlib
e = plistlib.loads(sys.stdin.buffer.read())["Entitlements"]
for k in ("com.apple.developer.kernel.increased-memory-limit", "com.apple.developer.kernel.extended-virtual-addressing", "com.apple.developer.sustained-execution"):
    if e.get(k): print("<key>%s</key><true/>" % k)')
cat > "$O/entitlements.plist" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>application-identifier</key><string>$TEAM_ID.$BID</string>
<key>com.apple.developer.team-identifier</key><string>$TEAM_ID</string>
<key>get-task-allow</key><true/>
$GRANTED
</dict></plist>
PL
codesign -f -s "$CERT" --generate-entitlement-der --entitlements "$O/entitlements.plist" "$APP"
fi
codesign --verify "$APP" && echo "built and signed: $(du -sh "$APP" | cut -f1)"
