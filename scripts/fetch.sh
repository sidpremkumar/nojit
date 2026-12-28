#!/bin/bash
# Download the Madeira release named in local.env and check its published SHA-256.
source "$(dirname "$0")/common.sh"
mkdir -p "$ROOT/vendor"; cd "$ROOT/vendor"
[ -f "$IPA" ] || gh release download "v$MADEIRA_VERSION" --repo willfaust/Madeira --pattern "Madeira-$MADEIRA_VERSION.ipa" --clobber
want=$(gh release view "v$MADEIRA_VERSION" --repo willfaust/Madeira --json assets \
  --jq ".assets[] | select(.name==\"Madeira-$MADEIRA_VERSION.ipa\") | .digest")
got="sha256:$(shasum -a 256 "$IPA" | cut -d' ' -f1)"
[ "$want" = "$got" ] || die "checksum mismatch for $IPA: expected $want, got $got"
echo "OK: $(basename "$IPA") $got"
