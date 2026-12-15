#!/bin/bash
# Manual UI check on disposable GitHub simulators only. No account is used.
set -euo pipefail
test "${GITHUB_ACTIONS:-}" = true
out="$PWD/build/walkthrough"
tmp=$(mktemp -d)
mkdir -p "$out"
# Use exactly the simulator interaction binary shipped by XcodeBuildMCP.
curl -fsSL --retry 2 -o "$tmp/mcp.tgz" https://registry.npmjs.org/xcodebuildmcp/-/xcodebuildmcp-2.7.0.tgz
echo "648856847fa599a1e4e3d9bd0f2b204ee14928d4e8700d461be803d1960d07d4  $tmp/mcp.tgz" | shasum -a 256 -c -
tar -xzf "$tmp/mcp.tgz" -C "$tmp" package/bundled
axe() {
  DYLD_FRAMEWORK_PATH="$tmp/package/bundled/Frameworks" "$tmp/package/bundled/axe" "$@" --udid "$device"
}
if test "${DEVGRAM_TEST_SCREEN:-preview}" = sign-in; then
  # Synthetic app settings only. Re-sign the simulator bundle after adding its resource.
  python3 DevGram/ci/configure_client.py DevGram-simulator-arm64.zip "$tmp/test.zip" --simulator-fixture
  ditto -x -k "$tmp/test.zip" "$tmp"
  app="$tmp/Telegram.app"
  bundle=org.devgram.messenger
  codesign --force --sign - --preserve-metadata=entitlements,identifier "$app"
  codesign --verify "$app"
elif test -f DevGramPreview.zip; then
  ditto -x -k DevGramPreview.zip "$tmp"
  app="$tmp/DevGramPreview.app"
  bundle=org.devgram.preview
else
  ditto -x -k DevGram-simulator-arm64.zip "$tmp"
  app="$tmp/Telegram.app"
  bundle=org.devgram.messenger
fi
test "$(plutil -extract CFBundleIdentifier raw "$app/Info.plist")" = "$bundle"

# Wait for the labelled element before any tap. Save the last tree on failure.
wait_for() {
  local text=$1
  echo "Waiting for $text"
  for i in {1..12}; do
    # The simulator can briefly return no accessibility tree during a push or
    # sheet transition. Retry the observation only, never replay a tap.
    if axe describe-ui > "$tmp/tree.json" && test -s "$tmp/tree.json"; then
      cp "$tmp/tree.json" "$out/$family-tree.json"
      if python3 -c 'import json,sys; print(json.dumps(json.load(sys.stdin), ensure_ascii=False))' < "$tmp/tree.json" | grep -Fqi -- "$text"; then
        return 0
      fi
    fi
    sleep 1
  done
  echo "Missing element $text"
  xcrun simctl io "$device" screenshot "$out/$family-error.png"
  return 1
}
tap() {
  wait_for "$1"
  axe tap --label "$1"
  sleep 2
}
stop_video() {
  if test -n "${rec:-}"; then
    kill -INT "$rec" 2>/dev/null || true
    wait "$rec" || true
    rec=
  fi
}
trap 'stop_video; rm -rf "$tmp"' EXIT

open_sign_in() {
  # A single tap should take the welcome screen to the native country and
  # phone fields. The keyboard must leave both fields visible. Stop there.
  xcrun simctl launch "$device" "$bundle" --ui-test -AppleLanguages "(en)"
  wait_for 'Start Messaging'
  sleep 1
  xcrun simctl io "$device" screenshot "$out/$family-welcome.png"
  if grep -Fq 'Auth.Welcome.StartButton' "$out/$family-tree.json"; then
    axe tap --id Auth.Welcome.StartButton
  else
    axe tap --label 'Start Messaging'
  fi
  sleep 2
  wait_for 'Auth.PhoneEntry.PhoneNumberField'
  grep -Fq 'Auth.PhoneEntry.CountryCodeField' "$out/$family-tree.json"
  xcrun simctl io "$device" screenshot "$out/$family-phone.png"
}

open_preview() {
  if test "$bundle" = org.devgram.messenger; then
    xcrun simctl launch "$device" "$bundle" -AppleLanguages "($lang)"
    wait_for "$explore"
    sleep 1
    xcrun simctl io "$device" screenshot "$out/$family-welcome.png"
    if grep -Fq 'Auth.Welcome.StartButton' "$out/$family-tree.json"; then
      axe tap --id Auth.Welcome.StartButton
    else
      axe tap --label "$explore"
    fi
    sleep 1
    wait_for "$guest"
  else
    xcrun simctl launch "$device" "$bundle" --fixture
  fi
  wait_for "$workshop"
}

# Expect a single centered welcome icon and a single sheet rising from the bottom.
# The editor should push horizontally, and Save should return to the recolored card.
# On relaunch the same palette should be visible before opening the Workshop.
for family in iPhone iPad; do
  device=$(xcrun simctl list devices available -j | python3 -c '
import json,sys
ds = [d for k,v in json.load(sys.stdin)["devices"].items() if ".iOS-" in k for d in v
      if d["name"].startswith(sys.argv[1]) and d["state"] == "Shutdown"]
print(next((d for d in ds if d["name"] == "iPhone 18 Pro"), ds[0])["udid"])' "$family")
  echo "Testing $family $device"
  xcrun simctl bootstatus "$device" -b
  xcrun simctl install "$device" "$app"
  if test "$family" = iPad || test "$bundle" = org.devgram.preview; then
    lang=ru; explore="Посмотреть DevGram"; guest="Предпросмотр без входа"
    done_button=Готово
    editor=Оформление; color="Цвет 3"; save=Сохранить; workshop=Мастерская; frames=Рамки
  else
    lang=en; explore="Explore DevGram"; guest="Preview without sign-in"
    done_button=Done
    editor=Appearance; color="Color 3"; save=Save; workshop=Workshop; frames=Frames
  fi
  if test "$family" = iPad; then
    xcrun simctl ui "$device" appearance dark
  else
    xcrun simctl ui "$device" appearance light
  fi
  xcrun simctl io "$device" recordVideo --codec=h264 --force "$out/$family.mp4" > "$out/$family.log" 2>&1 &
  rec=$!
  for ((i=0;i<300;i++)); do
    if grep -q 'Recording started' "$out/$family.log"; then break; fi
    sleep 0.1
  done
  grep -q 'Recording started' "$out/$family.log"
  if test "${DEVGRAM_TEST_SCREEN:-preview}" = sign-in; then
    open_sign_in
    stop_video
    xcrun simctl terminate "$device" "$bundle"
    xcrun simctl shutdown "$device"
    continue
  fi
  open_preview
  xcrun simctl io "$device" screenshot "$out/$family-start.png"
  tap "$editor"
  tap "$color"
  wait_for 008C80
  xcrun simctl io "$device" screenshot "$out/$family-editor.png"
  tap "$save"
  wait_for "$workshop"
  if test "$bundle" = org.devgram.messenger; then
    tap "$done_button"
    wait_for "$explore"
  fi
  xcrun simctl terminate "$device" "$bundle"
  sleep 1
  open_preview
  xcrun simctl io "$device" screenshot "$out/$family-restored.png"
  tap "$editor"
  wait_for 008C80
  wait_for 003E52
  tap "$save"
  tap "$workshop"
  wait_for "$frames"
  sleep 6
  xcrun simctl io "$device" screenshot "$out/$family-workshop.png"
  stop_video
  xcrun simctl terminate "$device" "$bundle"
  xcrun simctl shutdown "$device"
done
