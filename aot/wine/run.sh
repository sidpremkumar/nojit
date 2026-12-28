#!/bin/bash
# Installs the Wine test app on the phone, runs it and fetches its log.
cd "$(dirname "$0")/../.."
source local.env
ID=${TEST_APP_ID:-com.example.aottest}
[ "${1:-}" = noinstall ] || xcrun devicectl device install app --device "$DEVICE_UDID" build/wine/WineTest.app >/dev/null 2>&1 || exit 1
xcrun devicectl device process launch --terminate-existing --device "$DEVICE_UDID" $ID 2>&1 | grep -i -E "error|launched"
sleep ${WAIT:-12}
rm -f build/wine/wine-log.txt
xcrun devicectl device copy from --device "$DEVICE_UDID" --domain-type appDataContainer --domain-identifier $ID --source Documents/wine-log.txt --destination build/wine/wine-log.txt >/dev/null 2>&1
wc -l build/wine/wine-log.txt
