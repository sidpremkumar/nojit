#!/bin/bash
# Builds and signs the graphics test app into build/gfx/GfxTest.app.
# Needs Madeira's wineserver, ntdll-unix and win32u-unix built, and Wine's Windows
# DLLs (make in wine/build-macos). Same bundle ID as the other test apps.
# Launched with "tri" it draws a triangle; that needs LLVM 15 for iOS in toolchains/llvm-ios-build.
set -eu
cd "$(dirname "$0")"; ROOT=$(cd ../.. && pwd); O=$ROOT/build/gfx; APP=$O/GfxTest.app
source $ROOT/local.env
BID=${TEST_APP_ID:-com.example.aottest}
V=$ROOT/vendor/madeira-src; M=$V/app/Madeira
W=$V/wine/build-macos; B=$(echo $V/toolchains/llvm-mingw-*-universal/bin)
rm -rf "$APP" "$O/obj" "$O/pe"; mkdir -p "$APP" "$O/obj" "$O/pe"
# Every Wine DLL comes from the source the Unix side is built from, because the
# system call numbers must match. DXMT's three talk to its own library only.
cp $M/aarch64-windows/{d3d11,dxgi,winemetal}.dll "$O/pe/"
ls $W/dlls/*/aarch64-windows/*.{dll,drv} | grep -v -E '/(d3d11|dxgi|winemetal)\.dll$' | \
  xargs -P 12 -I{} sh -c '"$1/llvm-strip" -o "$2/$(basename "$3")" "$3"' _ "$B" "$O/pe" {}
$B/aarch64-w64-mingw32-clang -O2 -Wl,--section-alignment,0x10000 ../wine/scene.c -ld3d11 -ldxgi -ldxguid -ld3dcompiler_47 -lgdi32 -luser32 -o "$O/scene.exe"
( cd $ROOT && python3 aot/dll_convert.py "$B/llvm-objdump" $O/pe $O/dll ntdll.dll kernel32.dll winemetal.dll $O/scene.exe )
rm -f "$O/libntdll_unix.a"
xcrun -sdk iphoneos libtool -static -o "$O/libntdll_unix.a" $V/build/ntdll-unix/obj/*.o $V/build/win32u-unix/obj/*.o 2>/dev/null
CC="xcrun -sdk iphoneos clang -target arm64-apple-ios18.0 -O2"
$CC -I"$O/dll" -c ../wine/signed.c -o "$O/obj/signed.o"
$CC -c ../wine/gfx_stubs.c -o "$O/obj/stubs.o"
for f in Winios/Winios.m Winios/WiniosCursor.c Winios/WiniosGamepad.c Winios/WiniosGL.m Winios/MetalBackgroundGate.m IOSDisplayShim.m PadOutput.m; do
  $CC -fobjc-arc -w -I$M -I$M/Winios -c $M/$f -o "$O/obj/$(basename ${f%.*}).o"
done
# Text drawing without FreeType: no fonts, but everything else works.
[ -f $V/build/win32u-unix/obj/freetype.o ] || $CC -w -fvisibility=hidden -fno-strict-aliasing -include $V/build/win32u-unix/config_ios.h \
  -include $V/build/ntdll-unix/shims/wine_ios_exit.h -I$V/build/win32u-unix -I$W/include -I$V/build/ntdll-unix/shims -I$W/dlls/win32u \
  -I$V/wine/dlls/win32u -I$V/wine/include -D__WINESRC__ -D_WIN32U_ -D_ACRTIMP= -DWINBASEAPI= -DWINE_UNIX_LIB -DWINE_IOS=1 \
  -USONAME_LIBFREETYPE -UHAVE_FT2BUILD_H -c $V/wine/dlls/win32u/freetype.c -o "$O/obj/freetype.o"
LLVM=$V/toolchains/llvm-ios-build/lib
if ls $LLVM/libLLVM*.a >/dev/null 2>&1; then LLVM_LIBS=$(ls $LLVM/libLLVM*.a); else
  LLVM_LIBS=""   # shaders cannot be compiled; every use stops with a message
  nm -gu $V/app/libdxmt_unix.a 2>/dev/null | grep -o '__Z[A-Za-z]*4llvm.*' | sort -u > "$O/llvm-need.txt"
  nm -gU $V/app/libdxmt_unix.a 2>/dev/null | awk '{print $3}' | sort -u | comm -23 "$O/llvm-need.txt" - |
    awk 'BEGIN{print ".text\n.p2align 2"} {print ".globl " $0 "\n" $0 ":"} END{print " b _shader_compiler_missing"}' > "$O/llvm_stubs.S"
  $CC -c "$O/llvm_stubs.S" -o "$O/obj/llvm_stubs.o"
fi
$CC -c "$M/PrefixExtractor.c" -o "$O/obj/prefix.o"
$CC -c "$O/dll/blobs.S" -o "$O/obj/blobs.o"
FW=""; for f in Foundation UIKit Security CoreFoundation Network SystemConfiguration AudioToolbox AVFoundation CoreAudio CoreMIDI Metal QuartzCore CoreGraphics VideoToolbox CoreMedia CoreVideo IOSurface CoreText GameController IOKit OpenGLES ImageIO CoreHaptics MetalFX MetalPerformanceShaders; do FW="$FW -framework $f"; done
source $ROOT/aot/game.sh.inc; game_config_h "$O/GameConfig.generated.h"   # gfx_app.mm takes the game's names from it (games/$GAME/game.env)
xcrun -sdk iphoneos clang++ -target arm64-apple-ios18.0 -std=gnu++20 -fobjc-arc -O2 -I"$M" -I"$O/dll" -I"$O" \
  gfx_app.mm "$O"/obj/*.o $V/app/libdxmt_unix.a $LLVM_LIBS -Wl,-force_load,"$O/libntdll_unix.a" -Wl,-force_load,"$M/libwineserver.a" \
  $M/libgnutls.a $M/libnettle.a $M/libhogweed.a $M/libgmp.a -lresolv -liconv -lz -lsqlite3 $FW -o "$APP/AotTest"
mkdir -p "$APP/aarch64-windows"; # Only the DLLs that have signed code: nothing else could run.
for d in $(sed -n 's/^{0x[0-9a-f]*ull,"\([^"]*\)",0x[0-9a-f]*ull},$/\1/p' "$O/dll/dlls.h"); do
  [ -f "$O/pe/$d" ] && cp "$O/pe/$d" "$APP/aarch64-windows/"; done
cp "$O/pe/apisetschema.dll" "$APP/aarch64-windows/"   # data only, no code
cp -R "$M/nls" "$APP/nls"; cp "$M/prefix-template.tar.gz" "$O/scene.exe" "$APP/"
cat > "$APP/Info.plist" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>AotTest</string>
<key>CFBundleIdentifier</key><string>$BID</string>
<key>CFBundleName</key><string>Graphics Test</string>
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
IFS=$'\t' read -r PROFILE CERT < <($ROOT/scripts/pick_profile.py "$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles" "$TEAM_ID" "$BID" "$DEVICE_UDID")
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
