#!/bin/bash
# Copy Madeira's logs off the phone into logs/<timestamp>/.
source "$(dirname "$0")/common.sh"
OUT="$ROOT/logs/$(date +%Y-%m-%d_%H%M%S)"; mkdir -p "$OUT"
pull() { xcrun devicectl device copy from --device "$DEVICE_UDID" --domain-type appDataContainer \
  --domain-identifier "$BUNDLE_ID" --source "$1" --destination "$OUT/$2"; }
pull Documents/madeira-log.txt madeira-log.txt || die "could not read the current log"
pull Documents/madeira-log.prev.txt madeira-log.prev.txt || echo "(no previous log)"
pull Documents/logs sessions || echo "(no per-game logs yet)"
echo "Saved to $OUT"
