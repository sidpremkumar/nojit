#!/bin/bash
# Builds and signs the Wine start-up test app into build/wine/WineTest.app.
# Needs Madeira's wineserver and ntdll libraries built. Same bundle ID as the other test apps.
set -eu
cd "$(dirname "$0")"; ROOT=$(cd ../.. && pwd); O=$ROOT/build/wine; APP=$O/WineTest.app
source $ROOT/local.env
BID=${TEST_APP_ID:-com.example.aottest}
V=$ROOT/vendor/madeira-src; M=$V/app/Madeira
rm -rf "$APP" "$O/obj" "$O/pe"; mkdir -p "$APP" "$O/obj" "$O/pe"
# Madeira's ready-made DLLs number system calls differently from the Wine source
# the Unix side is built from, so build the core three from that same source.
( export PATH="/opt/homebrew/opt/bison/bin:$(echo $V/toolchains/llvm-mingw-*-universal/bin):$PATH"
  make -C $V/wine/build-macos -j8 dlls/ntdll/aarch64-windows/ntdll.dll \
    dlls/kernel32/aarch64-windows/kernel32.dll dlls/kernelbase/aarch64-windows/kernelbase.dll > "$O/pe-make.log" 2>&1 )
cp $M/aarch64-windows/* "$O/pe/"
for d in ntdll kernel32 kernelbase; do
  $(echo $V/toolchains/llvm-mingw-*-universal/bin)/llvm-strip -o "$O/pe/$d.dll" $V/wine/build-macos/dlls/$d/aarch64-windows/$d.dll
done
$(echo $V/toolchains/llvm-mingw-*-universal/bin)/aarch64-w64-mingw32-clang -O2 -nostdlib -Wl,--entry=start -Wl,--subsystem,console \
  -Wl,--section-alignment,0x10000 ../wine/hello.c -lkernel32 -o "$O/hello.exe" 2>/dev/null
( cd $ROOT && python3 aot/dll_convert.py "$(echo $V/toolchains/llvm-mingw-*-universal/bin/llvm-objdump)" $O/pe $O/dll \
    ntdll.dll kernel32.dll $O/hello.exe )
rm -f "$O/libntdll_unix.a"
xcrun -sdk iphoneos libtool -static -o "$O/libntdll_unix.a" $V/build/ntdll-unix/obj/*.o 2>/dev/null
CC="xcrun -sdk iphoneos clang -target arm64-apple-ios18.0 -O2"
$CC -I"$O/dll" -c ../wine/signed.c -o "$O/obj/signed.o"
$CC -c ../wine/stubs.c -o "$O/obj/stubs.o"
$CC -c "$M/PrefixExtractor.c" -o "$O/obj/prefix.o"
$CC -c "$O/dll/blobs.S" -o "$O/obj/blobs.o"
FW=""; for f in Foundation UIKit Security CoreFoundation Network SystemConfiguration AudioToolbox AVFoundation CoreAudio CoreMIDI Metal QuartzCore CoreGraphics VideoToolbox CoreMedia CoreVideo IOSurface CoreText GameController IOKit; do FW="$FW -framework $f"; done
xcrun -sdk iphoneos clang++ -target arm64-apple-ios18.0 -std=gnu++20 -fobjc-arc -O2 -I"$M" -I"$O/dll" \
  wine_app.mm "$O"/obj/*.o -Wl,-force_load,"$O/libntdll_unix.a" -Wl,-force_load,"$M/libwineserver.a" \
  $M/libgnutls.a $M/libnettle.a $M/libhogweed.a $M/libgmp.a -lresolv -liconv -lz $FW -o "$APP/AotTest"
mkdir -p "$APP/aarch64-windows"; cp "$O"/pe/* "$APP/aarch64-windows/"
cp -R "$M/nls" "$APP/nls"; cp "$M/prefix-template.tar.gz" "$O/hello.exe" "$APP/"
cat > "$APP/Info.plist" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>AotTest</string>
<key>CFBundleIdentifier</key><string>$BID</string>
<key>CFBundleName</key><string>Wine Test</string>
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
