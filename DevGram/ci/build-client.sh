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
    # Debug IPAs otherwise store all frameworks uncompressed, even for downloads.
    echo 'build --define=apple.compress_ipa=true' >> .bazelrc
fi
configuration="${DEVGRAM_CONFIGURATION:-DevGram/ci/simulator.json}"
if [[ "${GITHUB_ACTIONS:-}" == true ]]; then
    python3 - "$configuration" <<'PY'
import json, sys
from pathlib import Path
config = json.loads(Path(sys.argv[1]).read_text())
if str(config["api_id"]) != "0" or config["api_hash"] != "0" * 32:
    raise SystemExit("Public builds require the credential-free configuration")
PY
fi
python3 -u build-system/Make/Make.py build \
  --configurationPath="$configuration" \
  --xcodeManagedCodesigning --configuration="$config" \
  --buildNumber="${GITHUB_RUN_NUMBER:-1}"
mkdir -p build/devgram
ipa=bazel-bin/Telegram/Telegram.ipa
ditto -x -k "$ipa" "$stage"
app="$stage/Payload/Telegram.app"
python3 - "$app/Info.plist" "$configuration" "$platform" <<'PY'
import json, plistlib, sys
from pathlib import Path

plist = Path(sys.argv[1])
info = plistlib.loads(plist.read_bytes())
configuration = json.loads(Path(sys.argv[2]).read_text())
scheme = configuration["app_specific_url_scheme"]
if info.get("DevGramStandalone") is not True or (plist.parent / "DevGramAPI.plist").exists():
    raise SystemExit("Invalid standalone app configuration")
if info.get("DevGramLocalConfigurationVersion") != int(str(configuration["api_id"]) == "0"):
    raise SystemExit("Unexpected local configuration mode")
platform = "iPhoneOS" if sys.argv[3] == "IOS" else "iPhoneSimulator"
if info.get("CFBundleDisplayName") != "DevGram" or info.get("CFBundleIdentifier") != "org.devgram.messenger":
    raise SystemExit("Incorrect DevGram app identity")
if platform not in info.get("CFBundleSupportedPlatforms", []):
    raise SystemExit("Incorrect platform for " + platform)
schemes = {s for entry in info.get("CFBundleURLTypes", []) for s in entry["CFBundleURLSchemes"]}
if not {scheme, "tg"}.issubset(schemes):
    raise SystemExit("Missing app or Telegram URL scheme")
print("Verified DevGram", info["CFBundleShortVersionString"], platform, sorted(schemes))
PY
xcrun lipo "$app/Telegram" -verify_arch arm64
xcrun vtool -show-build "$app/Telegram" | grep -Ei "platform[[:space:]]+$platform[[:space:]]*$"
if [[ "$platform" == IOS ]]; then
    test ! -e "$app/embedded.mobileprovision"
    output=build/devgram/DevGram-unsigned-arm64.ipa
    cp "$ipa" "$output"
else
    output=build/devgram/DevGram-simulator-arm64.zip
    ditto -c -k --keepParent "$app" "$output"
fi
shasum -a 256 "$output"
