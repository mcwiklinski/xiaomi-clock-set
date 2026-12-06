#!/usr/bin/env bash
# Builds Xiaomi Clock Set (release version) and installs it on your iPhone (over cable or Wi-Fi).
# Running from Xcode instead gives the debug version, with the 12:34 test button.
#
# With a free Apple ID the app stops opening after 7 days. Run this script again to renew it;
# saved data in the app is kept.
#
# Usage:
#   scripts/install.sh              # installs on the first paired iPhone found
#   scripts/install.sh <device>     # a specific device: name, UDID or identifier
#
# The very first install is easiest from Xcode (Run button), because Xcode then walks you
# through Developer Mode and trusting the developer certificate. See README.md.
set -euo pipefail

cd "$(dirname "$0")/.."

DERIVED="build/DerivedData"
CONFIGURATION="Release"
APP="$DERIVED/Build/Products/$CONFIGURATION-iphoneos/ClockSetter.app"

# Team and bundle ID come from Config/Signing.xcconfig + Config/Local.xcconfig.
SETTINGS="$(xcodebuild -showBuildSettings -project ClockSetter.xcodeproj -scheme ClockSetter \
  -configuration "$CONFIGURATION" -destination 'generic/platform=iOS' 2>/dev/null)"
setting() { awk -v key="$1" '$1 == key && $2 == "=" { $1 = ""; $2 = ""; sub(/^ +/, ""); print; exit }' <<<"$SETTINGS"; }
TEAM="$(setting DEVELOPMENT_TEAM)"
BUNDLE_ID="$(setting PRODUCT_BUNDLE_IDENTIFIER)"
if [[ -z "$TEAM" ]]; then
  echo "No signing team set. Copy Config/Local.xcconfig.example to Config/Local.xcconfig and fill it in." >&2
  exit 1
fi

echo "==> Building $BUNDLE_ID"
xcodebuild \
  -project ClockSetter.xcodeproj \
  -scheme ClockSetter \
  -configuration "$CONFIGURATION" \
  -destination 'generic/platform=iOS' \
  -derivedDataPath "$DERIVED" \
  -allowProvisioningUpdates \
  -quiet \
  build

DEVICE="${1:-}"
if [[ -z "$DEVICE" ]]; then
  JSON="$(mktemp)"
  trap 'rm -f "$JSON"' EXIT
  xcrun devicectl list devices --json-output "$JSON" >/dev/null
  DEVICE="$(python3 -I - "$JSON" <<'PY'
import json, sys
devices = json.load(open(sys.argv[1]))["result"]["devices"]
for d in devices:
    hw = d.get("hardwareProperties", {})
    paired = d.get("connectionProperties", {}).get("pairingState") == "paired"
    physical = hw.get("reality") == "physical"   # devicectl also lists simulators
    if hw.get("platform") == "iOS" and hw.get("deviceType") == "iPhone" and physical and paired:
        print(d["identifier"])
        break
PY
)"
  if [[ -z "$DEVICE" ]]; then
    echo "No paired iPhone found. Connect it by cable (or enable 'Connect via network' in Xcode's Devices window) and try again." >&2
    exit 1
  fi
fi

echo "==> Installing on $DEVICE"
xcrun devicectl device install app --device "$DEVICE" "$APP"

echo "==> Launching"
xcrun devicectl device process launch --device "$DEVICE" "$BUNDLE_ID" >/dev/null \
  || echo "Installed, but could not launch it (is the phone locked?). Open Xiaomi Clock Set on the phone."

echo "Done."
