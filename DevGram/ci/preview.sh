#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
out="$PWD/build/preview"
app="$out/DevGramPreview.app"
mkdir -p "$app"
sdk=$(xcrun --sdk iphonesimulator --show-sdk-path)
xcrun --sdk iphonesimulator swiftc -sdk "$sdk" -target arm64-apple-ios15.0-simulator -swift-version 5 \
  -warnings-as-errors -parse-as-library submodules/SettingsUI/Sources/DevGram/*.swift \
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
codesign --force --sign - "$app"
ditto -c -k --keepParent "$app" "$out/DevGramPreview.zip"
xcrun simctl list runtimes
device=$(xcrun simctl list devices available -j | python3 -c '
import json,sys
devices=[d for k,v in json.load(sys.stdin)["devices"].items() if ".iOS-" in k for d in v if d["name"].startswith("iPhone")]
if not devices: sys.exit("No iOS simulator runtime")
print(next((d for d in devices if d["name"]=="iPhone 18 Pro"), devices[0])["udid"])')
xcrun simctl bootstatus "$device" -b
xcrun simctl install "$device" "$app"
# Expect a single launch zoom settling within a second. Header, list and toolbar should
# settle together without clipping or overshoot. Both themes must keep readable labels.
record() {
  local mode="$1" key="$2"
  shift 2
  xcrun simctl ui "$device" appearance "$mode"
  xcrun simctl io "$device" recordVideo --codec=h264 --force "$out/$key.mp4" > "$out/$key.log" 2>&1 &
  local rec=$!
  for ((i=0;i<100;i++)); do
    if grep -q 'Recording started' "$out/$key.log"; then break; fi
    sleep 0.1
  done
  xcrun simctl launch "$device" org.devgram.preview "$@"
  sleep 4
  xcrun simctl io "$device" screenshot "$out/$key.png"
  kill -INT "$rec"
  wait "$rec" || test -s "$out/$key.mp4"
  xcrun simctl terminate "$device" org.devgram.preview
  sleep 1
}
record light light
record dark dark
record dark editor --editor
