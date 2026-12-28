#!/bin/bash
# Unpack the Madeira IPA, give it our bundle ID, and sign it for the device.
# Fails unless the finished app really carries both memory entitlements.
#   --sdk 27.0   also relabel the SDK version (display fallback, see README)
source "$(dirname "$0")/common.sh"
SDK=""; [ "${1:-}" = "--sdk" ] && SDK="${2:?--sdk needs a version}"
ORIG=com.willfaust.madeora
[ -f "$IPA" ] || die "no IPA; run scripts/fetch.sh"

IFS=$'\t' read -r MAIN_PROFILE CERT < <("$ROOT/scripts/pick_profile.py" "$PROFILES" "$TEAM_ID" "$BUNDLE_ID" "$DEVICE_UDID" "$MEM" "$VA") \
  || die "no profile with both memory entitlements; run scripts/provision.sh"

step "Unpacking $(basename "$IPA")"
rm -rf "$ROOT/build/Payload"; mkdir -p "$ROOT/build"
unzip -q "$IPA" 'Payload/*' -d "$ROOT/build"
[ -d "$APP" ] || die "Madeira.app not found in the IPA"
WORK=$(mktemp -d); trap 'rm -rf "$WORK"' EXIT

step "Bundle ID $ORIG -> $BUNDLE_ID"
# The app finds its extensions and background tasks by this prefix, so all must match.
for plist in "$APP/Info.plist" "$APP"/PlugIns/*.appex/Info.plist; do
  id=$(plutil -extract CFBundleIdentifier raw "$plist")
  [[ "$id" == "$ORIG"* ]] || die "unexpected bundle ID $id in $plist"
  plutil -replace CFBundleIdentifier -string "$BUNDLE_ID${id#"$ORIG"}" "$plist"
done
# plutil inserts rather than overwrites inside arrays, so replace the whole array.
ids=$(plutil -extract BGTaskSchedulerPermittedIdentifiers json -o - "$APP/Info.plist")
plutil -replace BGTaskSchedulerPermittedIdentifiers -json "${ids//"$ORIG"/$BUNDLE_ID}" "$APP/Info.plist"

if [ -n "$SDK" ]; then
  step "Relabelling SDK version to $SDK"
  xcrun vtool -set-build-version ios 18.0 "$SDK" -replace -output "$WORK/Madeira" "$APP/Madeira"
  cat "$WORK/Madeira" > "$APP/Madeira"
fi

# Take only what the profile grants, with the App ID made concrete.
entitlements() { # profile bundle-id out [extra keys]
  security cms -D -i "$1" > "$WORK/profile.plist"
  /usr/bin/python3 - "$WORK/profile.plist" "$TEAM_ID" "$2" "$3" "${@:4}" <<'PY'
import plistlib, sys
src, team, bundle, out, *keys = sys.argv[1:]
granted = plistlib.load(open(src, "rb"))["Entitlements"]
e = {"application-identifier": f"{team}.{bundle}",
     "com.apple.developer.team-identifier": team, "get-task-allow": True}
for k in keys:
    if granted.get(k) is not True:
        sys.exit(f"ERROR: profile does not grant {k}")
    e[k] = True
plistlib.dump(e, open(out, "wb"))
PY
}
sign() { codesign --force --sign "$CERT" --timestamp=none "$@" 2>&1 | grep -v 'replacing existing signature' || true; }

step "Signing nested code"
# Loose dylibs (gl/, d3d12/) and frameworks first, then extensions, then the app.
find "$APP" -type f -name '*.dylib' -print0 | while IFS= read -r -d '' f; do sign "$f"; done
for f in "$APP"/Frameworks/*.framework; do sign "$f"; done
for x in "$APP"/PlugIns/*.appex; do
  id=$(plutil -extract CFBundleIdentifier raw "$x/Info.plist")
  IFS=$'\t' read -r p _ < <("$ROOT/scripts/pick_profile.py" "$PROFILES" "$TEAM_ID" "$id" "$DEVICE_UDID") || die "no profile for $id"
  cp "$p" "$x/embedded.mobileprovision"
  entitlements "$p" "$id" "$WORK/ext.plist"
  sign --entitlements "$WORK/ext.plist" --generate-entitlement-der "$x"
done

step "Signing Madeira.app"
cp "$MAIN_PROFILE" "$APP/embedded.mobileprovision"
entitlements "$MAIN_PROFILE" "$BUNDLE_ID" "$WORK/app.plist" "$MEM" "$VA"
sign --entitlements "$WORK/app.plist" --generate-entitlement-der "$APP"

"$ROOT/scripts/verify.sh"
