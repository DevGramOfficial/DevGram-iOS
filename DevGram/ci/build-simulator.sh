#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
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
backup=$(mktemp)
cp .bazelrc "$backup"
trap 'cp "$backup" .bazelrc; rm -f "$backup"' EXIT
cat >> .bazelrc <<'BAZEL'

build --//Telegram:disableProvisioningProfiles
build --//Telegram:disableExtensions
build --jobs=3
build --copt=-g0
build --host_copt=-g0
BAZEL
python3 -u build-system/Make/Make.py build \
  --configurationPath="${DEVGRAM_CONFIGURATION:-DevGram/ci/simulator.json}" \
  --xcodeManagedCodesigning --configuration=debug_sim_arm64 \
  --buildNumber="${GITHUB_RUN_NUMBER:-1}"
mkdir -p build/devgram
ditto -x -k bazel-bin/Telegram/Telegram.ipa build/devgram
app=build/devgram/Payload/Telegram.app
test "$(plutil -extract CFBundleDisplayName raw "$app/Info.plist")" = DevGram
test "$(plutil -extract CFBundleIdentifier raw "$app/Info.plist")" = org.devgram.messenger
xcrun vtool -show-build "$app/Telegram" | grep -i 'platform IOSSIMULATOR'
ditto -c -k --keepParent "$app" build/devgram/DevGram-simulator-arm64.zip
shasum -a 256 build/devgram/DevGram-simulator-arm64.zip
