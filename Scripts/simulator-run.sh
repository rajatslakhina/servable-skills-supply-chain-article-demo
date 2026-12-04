#!/usr/bin/env bash
# Builds Demo.xcodeproj, launches both screens on a fresh iOS Simulator device,
# checks the app is still running after each launch, saves screenshots to
# Demo/Screenshots (or $SHOTS), and deletes the device. Used locally and in CI.
#
# Usage: Scripts/simulator-run.sh [Debug|Release]   (default Debug)
set -euo pipefail

cd "$(dirname "$0")/.."
CONFIG="${1:-Debug}"
BUNDLE_ID="com.rajatlakhina.SkillSupplyChainDemo"
SHOTS="${SHOTS:-Demo/Screenshots}"
DEVICE_NAME="SkillSupplyChain-$CONFIG-$(date +%s)"

RUNTIME=$(xcrun simctl list runtimes available -j \
  | python3 -c '
import json, re, sys
r = [x for x in json.load(sys.stdin)["runtimes"] if x["platform"] == "iOS"]
general = [x for x in r if re.search(r"\.iOS-\d+(-\d+)*$", x["identifier"])]
print((general or r)[-1]["identifier"])')
DEVICE_TYPE=$(xcrun simctl list devicetypes -j | python3 -c '
import json, re, sys
best = None
for d in json.load(sys.stdin)["devicetypes"]:
    m = re.fullmatch(r"iPhone (\d+) Pro", d["name"])
    if m and (best is None or int(m.group(1)) > best[0]):
        best = (int(m.group(1)), d["identifier"])
print(best[1] if best else "com.apple.CoreSimulator.SimDeviceType.iPhone-16-Pro")')
UDID=$(xcrun simctl create "$DEVICE_NAME" "$DEVICE_TYPE" "$RUNTIME")
echo "Created $DEVICE_NAME ($UDID) type=$DEVICE_TYPE runtime=$RUNTIME"
trap 'xcrun simctl shutdown "$UDID" >/dev/null 2>&1 || true; xcrun simctl delete "$UDID" >/dev/null 2>&1 || true; echo "Deleted $UDID"' EXIT

rm -rf build
xcodebuild -project Demo.xcodeproj -scheme Demo -configuration "$CONFIG" \
  -destination "id=$UDID" -derivedDataPath build CODE_SIGNING_ALLOWED=NO build > build-xcodebuild.log 2>&1 \
  || { grep -E "error:" build-xcodebuild.log; exit 1; }
grep "\*\* BUILD" build-xcodebuild.log
APP="build/Build/Products/$CONFIG-iphonesimulator/Demo.app"

xcrun simctl boot "$UDID"
xcrun simctl bootstatus "$UDID" -b >/dev/null
xcrun simctl status_bar "$UDID" override --time 9:41 --batteryState charged --batteryLevel 100 || true
xcrun simctl install "$UDID" "$APP"
mkdir -p "$SHOTS"

run_screen() {
  local screen="$1"
  xcrun simctl terminate "$UDID" "$BUNDLE_ID" >/dev/null 2>&1 || true
  xcrun simctl launch "$UDID" "$BUNDLE_ID" -screen "$screen"
  sleep 5
  local services
  services=$(xcrun simctl spawn "$UDID" launchctl list)   # captured first: grep -q on a pipe can SIGPIPE launchctl
  if ! grep -q "$BUNDLE_ID" <<<"$services"; then
    echo "App is not running after launching screen '$screen'" >&2
    exit 1
  fi
  echo "Running after launch: screen=$screen config=$CONFIG"
  xcrun simctl io "$UDID" screenshot "$SHOTS/$screen.png"
}

run_screen audit
run_screen rules
echo "Screenshots: $SHOTS"
