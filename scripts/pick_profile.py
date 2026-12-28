#!/usr/bin/env python3
"""Print the newest valid development profile that covers a bundle ID and device.

usage: pick_profile.py DIR TEAM BUNDLE_ID UDID [REQUIRED_ENTITLEMENT ...]
Prints: path <TAB> signing certificate SHA-1 (one that is in the keychain).
An exact App ID beats the team wildcard.
"""
import datetime, hashlib, pathlib, plistlib, re, subprocess, sys

folder, team, bundle, udid, *required = sys.argv[1:]
identities = set(re.findall(r"\b[0-9A-F]{40}\b", subprocess.run(
    ["security", "find-identity", "-v", "-p", "codesigning"], capture_output=True, text=True).stdout))
now = datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None)
found = []
for path in pathlib.Path(folder).glob("*.mobileprovision"):
    raw = subprocess.run(["security", "cms", "-D", "-i", str(path)], capture_output=True).stdout
    if not raw:
        continue
    p = plistlib.loads(raw)
    e = p["Entitlements"]
    app = e.get("application-identifier")
    certs = [hashlib.sha1(c).hexdigest().upper() for c in p["DeveloperCertificates"]]
    usable = [c for c in certs if c in identities]
    if (app in (f"{team}.{bundle}", f"{team}.*") and p["ExpirationDate"] > now and usable
            and udid in p.get("ProvisionedDevices", []) and e.get("get-task-allow")
            and all(e.get(k) for k in required)):
        found.append((not app.endswith("*"), p["CreationDate"], str(path), usable[0]))
if not found:
    sys.exit(f"ERROR: no usable profile for {bundle} on {udid}"
             + (f" granting {', '.join(required)}" if required else ""))
print("\t".join(max(found)[2:]))
