#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
case "${1:-}" in
    simulator) config=debug_sim_arm64; platform=IOSSIMULATOR ;;
    unsigned-device) config=debug_arm64; platform=IOS ;;
    *) echo "Use build-client.sh simulator or build-client.sh unsigned-device" >&2; exit 2 ;;
esac
[[ "$(uname -m)" == arm64 && "$(uname -s)" == Darwin ]] || { echo "Use a macOS arm64 host"; exit 1; }
python3 - <<'PY'
import json,subprocess
from pathlib import Path
v=json.loads(Path("versions.json").read_text())
xcode=subprocess.check_output(["xcodebuild","-version"],text=True).splitlines()[0]
if xcode != "Xcode "+v["xcode"]:
    raise SystemExit("Expected Xcode "+v["xcode"]+", got "+xcode)
PY
# Make.py build has no --disableProvisioningProfiles flag (only generateProject does).
# Use the repository-specific bazelrc for this invocation and restore it afterwards.
stage=$(mktemp -d)
cp .bazelrc "$stage/bazelrc"
trap 'cp "$stage/bazelrc" .bazelrc; rm -rf "$stage"' EXIT
cat >> .bazelrc <<'BAZEL'

build --//Telegram:disableProvisioningProfiles
build --//Telegram:disableExtensions
build --jobs=3
build --copt=-g0
build --host_copt=-g0
BAZEL
if [[ "$platform" == IOS ]]; then
    # This pinned version still tries to package an absent profile when signing is
    # deferred. Use a disposable module override, leaving the checkout untouched.
    mkdir "$stage/rules_apple"
    git -C build-system/bazel-rules/rules_apple archive HEAD | tar -xf - -C "$stage/rules_apple"
    (cd "$stage/rules_apple" && git apply -) < DevGram/ci/deferred-signing.patch
    printf 'build --override_module=rules_apple="%s"\n' "$stage/rules_apple" >> .bazelrc
    echo 'build --features=disable_legacy_signing' >> .bazelrc
fi
python3 -u build-system/Make/Make.py build \
  --configurationPath="${DEVGRAM_CONFIGURATION:-DevGram/ci/simulator.json}" \
  --xcodeManagedCodesigning --configuration="$config" \
  --buildNumber="${GITHUB_RUN_NUMBER:-1}"
mkdir -p build/devgram
ipa=bazel-bin/Telegram/Telegram.ipa
ditto -x -k "$ipa" "$stage"
app="$stage/Payload/Telegram.app"
test "$(plutil -extract CFBundleDisplayName raw "$app/Info.plist")" = DevGram
test "$(plutil -extract CFBundleIdentifier raw "$app/Info.plist")" = org.devgram.messenger
xcrun lipo "$app/Telegram" -verify_arch arm64
xcrun vtool -show-build "$app/Telegram" | grep -Ei "platform[[:space:]]+$platform[[:space:]]*$"
if [[ "$platform" == IOS ]]; then
    test "$(plutil -extract CFBundleSupportedPlatforms.0 raw "$app/Info.plist")" = iPhoneOS
    test ! -e "$app/embedded.mobileprovision"
    output=build/devgram/DevGram-unsigned-arm64.ipa
    cp "$ipa" "$output"
else
    output=build/devgram/DevGram-simulator-arm64.zip
    ditto -c -k --keepParent "$app" "$output"
fi
shasum -a 256 "$output"
