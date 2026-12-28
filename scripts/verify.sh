#!/bin/bash
# Check the signed app: signatures, matching IDs, both memory entitlements, device in profile.
source "$(dirname "$0")/common.sh"
step "Verifying $APP"
# Files that vanish after unpacking usually mean security software quarantined them.
missing=$(comm -23 <(unzip -Z1 "$IPA" 'Payload/*' | grep -v '/$' | sort) <(cd "$ROOT/build" && find Payload -type f | sort))
if [ -n "$missing" ]; then
  echo "$missing" | sed 's/^/  missing: /' | head -10
  die "$(echo "$missing" | wc -l | tr -d ' ') files from the IPA are gone from build/. See 'Blocked' in README.md"
fi
codesign --verify --deep --strict "$APP" || die "signature check failed"
unsigned=0
while IFS= read -r -d '' f; do
  file -b "$f" | grep -q 'Mach-O' || continue
  codesign --verify --strict "$f" 2>/dev/null || { echo "unsigned: ${f#"$APP"/}"; unsigned=1; continue; }
  codesign -dv "$f" 2>&1 | grep -q "TeamIdentifier=$TEAM_ID" || { echo "wrong team: ${f#"$APP"/}"; unsigned=1; }
done < <(find "$APP" -type f \( -name '*.dylib' -o -perm +111 \) -print0)
[ $unsigned = 0 ] || die "some code is not signed by team $TEAM_ID"
ent=$(codesign -d --entitlements - --xml "$APP" 2>/dev/null)
for k in "$MEM" "$VA" get-task-allow; do
  [ "$(printf %s "$ent" | plutil -extract "${k//./\\.}" raw - 2>/dev/null)" = true ] || die "missing entitlement $k"
  echo "  ok  $k"
done
security cms -D -i "$APP/embedded.mobileprovision" | grep -q "$DEVICE_UDID" || die "device not in profile"
echo "  ok  profile covers $DEVICE_UDID"
for x in "$APP" "$APP"/PlugIns/*.appex; do echo "  ok  $(plutil -extract CFBundleIdentifier raw "$x/Info.plist")"; done
! plutil -extract BGTaskSchedulerPermittedIdentifiers json -o - "$APP/Info.plist" | grep -q com.willfaust || die "background task IDs were not renamed"
echo "  ok  background task IDs"
