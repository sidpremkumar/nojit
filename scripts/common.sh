# shellcheck shell=bash disable=SC2034
# Sourced by the other scripts.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
[ -f "$ROOT/local.env" ] || { echo "Missing local.env: copy local.env.example and fill it in." >&2; exit 1; }
source "$ROOT/local.env"
IPA="$ROOT/vendor/Madeira-$MADEIRA_VERSION.ipa"
APP="$ROOT/build/Payload/Madeira.app"
PROFILES="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
MEM=com.apple.developer.kernel.increased-memory-limit
VA=com.apple.developer.kernel.extended-virtual-addressing
die() { echo "ERROR: $*" >&2; exit 1; }
step() { printf '\n==> %s\n' "$*"; }
