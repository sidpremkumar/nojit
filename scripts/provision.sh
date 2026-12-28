#!/bin/bash
# Get a development profile for BUNDLE_ID that grants both memory entitlements.
# Builds the empty Stub app with automatic signing; Xcode registers the App ID
# in the team and saves the profile.
source "$(dirname "$0")/common.sh"
step "Asking Apple for a profile for $BUNDLE_ID (team $TEAM_ID)"
xcodebuild -project "$ROOT/provisioning/Stub.xcodeproj" -target Stub -configuration Debug -sdk iphoneos \
  -allowProvisioningUpdates DEVELOPMENT_TEAM="$TEAM_ID" PRODUCT_BUNDLE_IDENTIFIER="$BUNDLE_ID" \
  SYMROOT="$ROOT/build/stub" OBJROOT="$ROOT/build/stub-obj" -quiet build
"$ROOT/scripts/pick_profile.py" "$PROFILES" "$TEAM_ID" "$BUNDLE_ID" "$DEVICE_UDID" "$MEM" "$VA"
