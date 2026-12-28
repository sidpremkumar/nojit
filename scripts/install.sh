#!/bin/bash
# Wait for the phone, check it is ready, install the signed app and confirm it is there.
source "$(dirname "$0")/common.sh"
[ -f "$APP/embedded.mobileprovision" ] || die "nothing signed yet; run scripts/resign.sh"
"$ROOT/scripts/verify.sh"
J=$(mktemp); trap 'rm -f "$J"' EXIT

step "Looking for the phone (plug it in and unlock it)"
for ((i = 0; i < 60; i++)); do
  xcrun devicectl device info details --device "$DEVICE_UDID" --timeout 10 --json-output "$J" >/dev/null 2>&1 && break
  [ $i = 59 ] && die "phone not reachable; check the cable, unlock it, tap Trust"
  sleep 3
done
jq -r '.result | "  \(.hardwareProperties.marketingName // .hardwareProperties.productType)  iOS \(.deviceProperties.osVersionNumber)  Developer Mode: \(.deviceProperties.developerModeStatus)"' "$J"
[ "$(jq -r .result.deviceProperties.developerModeStatus "$J")" = enabled ] \
  || die "turn on Settings > Privacy & Security > Developer Mode, restart the phone, run this again"

step "Installing (about 1.6 GB)"
xcrun devicectl device install app --device "$DEVICE_UDID" "$APP"

step "Checking"
xcrun devicectl device info apps --device "$DEVICE_UDID" --bundle-id "$BUNDLE_ID" --json-output "$J" >/dev/null
jq -e '.result.apps | length > 0' "$J" >/dev/null || die "install reported success but the app is not listed"
jq -r '.result.apps[] | "  installed: \(.name) \(.version) (\(.bundleIdentifier))"' "$J"
echo; echo "Next: README.md, 'On the phone'."
