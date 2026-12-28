#!/bin/bash
# Save Madeira's current settings, then send local/backup/madeira.cfg to the phone and check it arrived.
# Close Madeira on the phone first.
source "$(dirname "$0")/common.sh"
NEW="$ROOT/local/backup/madeira.cfg"
OLD="$ROOT/local/backup/madeira.cfg.phone-$(date +%Y-%m-%d_%H%M%S)"
CHECK="$(mktemp -d)/madeira.cfg"
ARGS=(--device "$DEVICE_UDID" --domain-type appDataContainer --domain-identifier "$BUNDLE_ID")
[ -s "$NEW" ] || die "missing $NEW"
xcrun devicectl device copy from "${ARGS[@]}" --source Documents/madeira.cfg --destination "$OLD" || die "could not read the phone (plugged in and unlocked?)"
xcrun devicectl device copy to "${ARGS[@]}" --source "$NEW" --destination Documents/madeira.cfg || die "could not write to the phone"
xcrun devicectl device copy from "${ARGS[@]}" --source Documents/madeira.cfg --destination "$CHECK" || die "could not read it back"
cmp "$NEW" "$CHECK" || die "the file on the phone does not match"
echo "Settings are on the phone. Previous copy: $OLD"
