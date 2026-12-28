#!/bin/bash
# Builds and signs the DLL test app into build/dll/DllTest.app (run aot/dll-test.sh first).
# It reuses the test app's bundle ID, so installing it replaces the speed test app.
set -eu
cd "$(dirname "$0")"; ROOT=../..; O=$ROOT/build/dll; APP=$O/DllTest.app
source $ROOT/local.env
BID=${TEST_APP_ID:-com.example.aottest}
rm -rf "$APP"; mkdir -p "$APP" "$O/obj"
for f in dll_load dll_sys dll_test; do
  xcrun -sdk iphoneos clang -target arm64-apple-ios18.0 -O2 -I.. -I"$O" -c ../$f.c -o "$O/obj/$f.o"
done
xcrun -sdk iphoneos clang -target arm64-apple-ios18.0 -c "$O/blobs.S" -o "$O/obj/blobs.o"
xcrun -sdk iphoneos clang++ -target arm64-apple-ios18.0 -std=gnu++20 -fobjc-arc -O2 \
  dll_app.mm "$O"/obj/*.o -framework UIKit -framework Foundation -o "$APP/AotTest"
cat > "$APP/Info.plist" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>AotTest</string>
<key>CFBundleIdentifier</key><string>$BID</string>
<key>CFBundleName</key><string>DLL Test</string>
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
