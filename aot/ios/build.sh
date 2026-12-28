#!/bin/bash
# Builds and signs the iPhone test app into build/aot/ios/AotTest.app.
# It contains translated game code: it is for your own phone only and must not be shared.
set -eu
cd "$(dirname "$0")"; ROOT=../..; O=$ROOT/build/aot; D=$O/pal; APP=$O/ios/AotTest.app
source $ROOT/local.env
BID=${TEST_APP_ID:-com.example.aottest}
rm -rf "$APP"; mkdir -p "$APP"
xcrun -sdk iphoneos clang++ -target arm64-apple-ios18.0 -std=gnu++20 -fobjc-arc -O2 -w -I"$D" -I.. -Wa,-I"$D" \
  app.mm ../enter_arm64.S -framework UIKit -framework Foundation -Wl,-segprot,__GAME,rx,rx -o "$APP/AotTest"
cp "$O/sample.bin" "$O/twin.res" "$O/bench.bin" "$APP/"
cat > "$APP/Info.plist" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>AotTest</string>
<key>CFBundleIdentifier</key><string>$BID</string>
<key>CFBundleName</key><string>AOT Test</string>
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
cat > "$O/ios/entitlements.plist" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>application-identifier</key><string>$TEAM_ID.$BID</string>
<key>com.apple.developer.team-identifier</key><string>$TEAM_ID</string>
<key>get-task-allow</key><true/>
</dict></plist>
PL
codesign -f -s "$CERT" --entitlements "$O/ios/entitlements.plist" "$APP"
codesign --verify "$APP" && echo "built and signed: $(du -sh "$APP" | cut -f1)"
