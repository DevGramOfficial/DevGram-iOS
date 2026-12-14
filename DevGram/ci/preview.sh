#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
out="$PWD/build/preview"
app="$out/DevGramPreview.app"
if [[ "${1:-all}" != record ]]; then
mkdir -p "$app"
sdk=$(xcrun --sdk iphonesimulator --show-sdk-path)
xcrun --sdk iphonesimulator swiftc -sdk "$sdk" -target arm64-apple-ios15.0-simulator -swift-version 5 \
  -warnings-as-errors -DDEVGRAM_PREVIEW -parse-as-library submodules/SettingsUI/Sources/DevGram/*.swift \
  submodules/Camera/Sources/DevGramRoundVideo.swift DevGram/Tests/SimulatorHost.swift -o "$app/DevGramPreview"
python3 - "$app" <<'PY'
import plistlib,sys
from pathlib import Path
with (Path(sys.argv[1])/"Info.plist").open("wb") as file:
    plistlib.dump(dict(CFBundleIdentifier="org.devgram.preview", CFBundleName="DevGramPreview",
        CFBundleDisplayName="DevGram Preview", CFBundleExecutable="DevGramPreview", CFBundleVersion="1",
        CFBundleShortVersionString="1.0", CFBundlePackageType="APPL", CFBundleInfoDictionaryVersion="6.0",
        CFBundleSupportedPlatforms=["iPhoneSimulator"], MinimumOSVersion="15.0", UIDeviceFamily=[1,2],
        LSRequiresIPhoneOS=True, UILaunchScreen={}), file)
PY
# Use actual tall simulator screenshots to test thumbnail clipping without a network dependency.
cp DevGram/Tests/Previews/dark.png "$app/preview1.png"
cp DevGram/Tests/Previews/light.png "$app/preview2.png"
cp DevGram/Tests/Previews/editor.png "$app/preview3.png"
cp DevGram/Tests/Previews/light.png "$app/preview4.png"
codesign --force --sign - "$app"
ditto -c -k --keepParent "$app" "$out/DevGramPreview.zip"
fi
if [[ "${1:-all}" == compile ]]; then exit 0; fi
test -x "$app/DevGramPreview"
xcrun simctl list runtimes
device=$(xcrun simctl list devices available -j | python3 -c '
import json,sys
devices=[d for k,v in json.load(sys.stdin)["devices"].items() if ".iOS-" in k for d in v if d["name"].startswith("iPhone")]
if not devices: sys.exit("No iOS simulator runtime")
print(next((d for d in devices if d["name"]=="iPhone 18 Pro"), devices[0])["udid"])')
echo "Booting $device"
xcrun simctl bootstatus "$device" -b
xcrun simctl install "$device" "$app"
evidence="$(xcrun simctl get_app_container "$device" org.devgram.preview data)/Documents"
rm -f "$evidence"/qa-{pending,cancelled,page,timeout,image-1,image-2,image-3,image-4}
# Expect a single launch zoom settling within a second. Header, list and toolbar should
# settle together without clipping or overshoot. Both themes must keep readable labels.
record() {
  local mode="$1" key="$2"
  shift 2
  echo "Recording $key"
  xcrun simctl ui "$device" appearance "$mode"
  xcrun simctl io "$device" recordVideo --codec=h264 --force "$out/$key.mp4" > "$out/$key.log" 2>&1 &
  local rec=$!
  for ((i=0;i<300;i++)); do
    if grep -q 'Recording started' "$out/$key.log"; then break; fi
    sleep 0.1
  done
  if ! grep -q 'Recording started' "$out/$key.log"; then
    cat "$out/$key.log"
    kill -INT "$rec" 2>/dev/null || true
    exit 1
  fi
  xcrun simctl launch "$device" org.devgram.preview "$@"
  case "$key" in
    # Allow for the index request and a full transfer of the visible thumbnails.
    # Slow previews should settle into the same row bounds as their placeholders.
    live) sleep 55 ;;
    workshop|close) sleep 8 ;;
    *) sleep 4 ;;
  esac
  xcrun simctl io "$device" screenshot "$out/$key.png"
  kill -INT "$rec"
  wait "$rec" || test -s "$out/$key.mp4"
  xcrun simctl terminate "$device" org.devgram.preview
  sleep 1
}
record light light
record dark dark
record dark editor --editor
# The public Workshop should retain its search and filters while loading. Check that
# titles, authors, preview artwork and counters stay inside their rows after loading.
# The second preview should recover from a timeout without displacing its neighbors.
record light workshop --workshop --fixture
test -e "$evidence/qa-page"
test -e "$evidence/qa-timeout"
for i in 1 2 3; do test -e "$evidence/qa-image-$i"; done
# Expect one transition back to the settings card and no Workshop error flash.
record light close --close-workshop --fixture
test -e "$evidence/qa-pending"
test -e "$evidence/qa-cancelled"
# In another process the fixture is not registered, so a service outage stays visible for diagnosis.
record light live --workshop
