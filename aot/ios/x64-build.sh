#!/bin/bash
# Builds and signs the Wine start-up test app into build/wine/WineTest.app.
# Needs Madeira's wineserver and ntdll libraries built. Same bundle ID as the other test apps.
set -eu
cd "$(dirname "$0")"; ROOT=$(cd ../.. && pwd); O=$ROOT/build/ec; APP=$O/EcTest.app
source $ROOT/local.env
BID=${TEST_APP_ID:-com.example.aottest}
V=$ROOT/vendor/madeira-src; M=$V/app/Madeira
W=$V/wine/build-arm64ec; B=$(echo $V/toolchains/llvm-mingw-*-universal/bin)
rm -rf "$APP" "$O/obj" "$O/pe"; mkdir -p "$APP" "$O/obj" "$O/pe"
# ARM64EC Windows files from the matching source (make in wine/build-arm64ec) and
# Madeira's emulator, FEX (xtajit64.dll). The test program is plain x64.
for f in $W/dlls/*/arm64ec-windows/{ntdll,kernel32,kernelbase,ucrtbase}.dll $W/dlls/apisetschema/arm64ec-windows/apisetschema.dll; do
  [ -f $f ] && $B/llvm-strip -o "$O/pe/$(basename $f)" $f; done
[ -f $O/libarm64ecfex.dll ] || { echo "relink FEX first"; exit 1; }
$B/llvm-strip -o "$O/pe/xtajit64.dll" $O/libarm64ecfex.dll
$B/x86_64-w64-mingw32-clang -O2 -nostdlib -Wl,--entry=start -Wl,--subsystem,console ${PROGFLAGS:-} ${PROG:-../wine/hello.c} -lkernel32 -o "$O/hello.exe"
( cd $ROOT && python3 aot/dll_convert.py "$B/llvm-objdump" $O/pe $O/dll ntdll.dll kernel32.dll xtajit64.dll )
# The pieces below don't depend on each other, so they are built at the same time.
rm -f "$O/libntdll_unix.a"
pids=""; bg() { "$@" & pids="$pids $!"; }
bg xcrun -sdk iphoneos libtool -static -o "$O/libntdll_unix.a" $V/build/ntdll-unix/obj/*.o 2>/dev/null
sed "s/aarch64-windows/arm64ec-windows/g" wine_app.mm > "$O/ec_app.mm"
CC="xcrun -sdk iphoneos clang -target arm64-apple-ios18.0 -O2"
CXX="xcrun -sdk iphoneos clang++ -target arm64-apple-ios18.0 -std=gnu++20 -fobjc-arc -O2"
bg $CC -DAOT_WANTED=${RECORD_MB:-32}ull*1048576 -I"$O/dll" -c ../wine/signed.c -o "$O/obj/signed.o"
touch "$O/dyn.bin"       # generated code recorded from earlier runs (aot/record.py)
printf '.section __TEXT,__dyncode,regular,pure_instructions\n.p2align 14\n.globl _dyn_text, _dyn_end\n_dyn_text:\n.incbin "%s"\n_dyn_end:\n' "$O/dyn.bin" > "$O/dyn.S"
bg $CC -c "$O/dyn.S" -o "$O/obj/dyn.o"
python3 $ROOT/aot/starts.py "$O/hello.exe" "$O/pe" "$O/dll/dlls.h" "$O/want.bin"
printf '.section __DATA,__const\n.p2align 3\n.globl _want_start, _want_end\n_want_start:\n.incbin "%s"\n_want_end:\n' "$O/want.bin" > "$O/want.S"
bg $CC -c "$O/want.S" -o "$O/obj/want.o"
bg $CC -c ../wine/stubs.c -o "$O/obj/stubs.o"
bg $CC -c "$M/PrefixExtractor.c" -o "$O/obj/prefix.o"
bg $CC -c "$O/dll/blobs.S" -o "$O/obj/blobs.o"
bg $CXX -I"$M" -I"$O/dll" -I. -c "$O/ec_app.mm" -o "$O/obj/ec_app.o"
for p in $pids; do wait $p; done
FW=""; for f in Foundation UIKit Security CoreFoundation Network SystemConfiguration AudioToolbox AVFoundation CoreAudio CoreMIDI Metal QuartzCore CoreGraphics VideoToolbox CoreMedia CoreVideo IOSurface CoreText GameController IOKit; do FW="$FW -framework $f"; done
$CXX "$O"/obj/*.o -Wl,-force_load,"$O/libntdll_unix.a" -Wl,-force_load,"$M/libwineserver.a" \
  $M/libgnutls.a $M/libnettle.a $M/libhogweed.a $M/libgmp.a -lresolv -liconv -lz $FW -o "$APP/AotTest"
IFS=$'\t' read -r PROFILE CERT < <($ROOT/scripts/pick_profile.py "$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles" "$TEAM_ID" "$BID" "$DEVICE_UDID")
# Translated code, one library per recording. Unchanged ones are reused.
n=0
for r in "$O"/rec/*.rec; do
  [ -e "$r" ] || continue
  l="${r%.rec}.dylib"
  if [ ! -e "$l" ] || [ "$r" -nt "$l" ]; then
    python3 $ROOT/aot/record.py --library "$r" "${r%.rec}"
    printf '.section __TEXT,__blkcode,regular,pure_instructions\n.p2align 14\n.globl _blk_text, _blk_end\n_blk_text:\n.incbin "%s.code"\n_blk_end:\n.section __TEXT,__const\n.p2align 4\n.globl _blk_index, _blk_index_end\n_blk_index:\n.incbin "%s.index"\n_blk_index_end:\n' "${r%.rec}" "${r%.rec}" > "${r%.rec}.S"
    $CC -dynamiclib -nostdlib -lSystem "${r%.rec}.S" -install_name "@executable_path/$(basename $l)" -o "$l"
    codesign -f -s "$CERT" "$l" 2>/dev/null
    rm -f "${r%.rec}.code" "${r%.rec}.index"
  fi
  cp -c "$l" "$APP/blocks$n.dylib"; n=$((n+1))
done
mkdir -p "$APP/arm64ec-windows"; cp "$O"/pe/* "$APP/arm64ec-windows/"
cp -R "$M/nls" "$APP/nls"; cp "$M/prefix-template.tar.gz" "$O/hello.exe" "$APP/"
cat > "$APP/Info.plist" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>AotTest</string>
<key>CFBundleIdentifier</key><string>$BID</string>
<key>CFBundleName</key><string>x64 Test</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1</string>
<key>CFBundleVersion</key><string>1</string>
<key>MinimumOSVersion</key><string>18.0</string>
<key>LSRequiresIPhoneOS</key><true/>
<key>CFBundleSupportedPlatforms</key><array><string>iPhoneOS</string></array>
<key>DTPlatformName</key><string>iphoneos</string>
<key>UIDeviceFamily</key><array><integer>1</integer><integer>2</integer></array>
<key>UILaunchScreen</key><dict/>
<key>UIApplicationSceneManifest</key><dict><key>UIApplicationSupportsMultipleScenes</key><false/></dict>
</dict></plist>
PL
cp "$PROFILE" "$APP/embedded.mobileprovision"
cat > "$O/entitlements.plist" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>application-identifier</key><string>$TEAM_ID.$BID</string>
<key>com.apple.developer.team-identifier</key><string>$TEAM_ID</string>
<key>get-task-allow</key><true/>
</dict></plist>
PL
codesign -f -s "$CERT" --entitlements "$O/entitlements.plist" "$APP"
codesign --verify "$APP" && echo "built and signed: $(du -sh "$APP" | cut -f1)"
