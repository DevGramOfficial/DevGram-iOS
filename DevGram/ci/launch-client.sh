#!/bin/bash
set -euo pipefail
out="$PWD/build/launch"
mkdir -p "$out"
ditto -x -k DevGram-simulator-arm64.zip "$out"
app="$out/Telegram.app"
bundle=$(plutil -extract CFBundleIdentifier raw "$app/Info.plist")
test "$bundle" = org.devgram.messenger
device=$(xcrun simctl list devices available -j | python3 -c '
import json,sys
devices=[d for k,v in json.load(sys.stdin)["devices"].items() if ".iOS-" in k for d in v if d["name"].startswith("iPhone")]
if not devices: sys.exit("No iOS simulator runtime")
print(next((d for d in devices if d["name"]=="iPhone 18 Pro"), devices[0])["udid"])')
echo "Booting $device"
xcrun simctl bootstatus "$device" -b
xcrun simctl install "$device" "$app"
# Expect the DevGram icon to move up from center as the title, two lines of copy
# and Explore button settle within a second. No clipped text, extra dots, blank
# logo, second launch or phone input on the credential-free build.
xcrun simctl io "$device" recordVideo --codec=h264 --force "$out/launch.mp4" > "$out/launch.log" 2>&1 &
rec=$!
stop_recording() {
    kill -INT "$rec" 2>/dev/null || true
    wait "$rec" || true
}
trap stop_recording EXIT
for ((i=0;i<300;i++)); do
    if grep -q 'Recording started' "$out/launch.log"; then break; fi
    sleep 0.1
done
grep -q 'Recording started' "$out/launch.log" || { cat "$out/launch.log"; exit 1; }
xcrun simctl launch "$device" "$bundle"
sleep 15
xcrun simctl io "$device" screenshot "$out/launch.png"
stop_recording
trap - EXIT
test -s "$out/launch.mp4"
# terminate returns an error if the process has already crashed.
xcrun simctl terminate "$device" "$bundle"
