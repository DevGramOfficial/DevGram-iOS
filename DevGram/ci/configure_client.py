#!/usr/bin/env python3
"""Prepare a private DevGram archive before signing. No network or user login."""

import argparse
import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import tempfile
import zipfile


def api_pair(identifier, api_hash):
    """Keep only the application parameters consumed by BuildConfig."""
    identifier = str(identifier)
    if not re.fullmatch(r"[1-9][0-9]{0,9}", identifier) or int(identifier) > 2**31 - 1:
        raise ValueError("Invalid application ID")
    if (not isinstance(api_hash, str) or not re.fullmatch(r"[0-9a-fA-F]{32}", api_hash)
            or api_hash == "0" * 32):
        raise ValueError("Invalid application hash")
    return {"api_id": identifier, "api_hash": api_hash.lower()}


def read_configuration(path):
    text = path.read_text(encoding="utf-8-sig")
    if path.suffix == ".properties":
        values = {}
        for line in text.splitlines():
            key, sep, value = line.partition("=")
            key = key.strip()
            if sep and key in ("APP_ID", "APP_HASH"):
                if key in values:
                    raise ValueError("Ambiguous application configuration")
                values[key] = value.strip()
        return api_pair(values.get("APP_ID"), values.get("APP_HASH"))
    data = json.loads(text)
    if not isinstance(data, dict):
        raise ValueError("Expected a JSON object")
    return api_pair(data.get("api_id"), data.get("api_hash"))


def check_template(archive, device):
    root = "Payload/Telegram.app/" if device else "Telegram.app/"
    platform = "iPhoneOS" if device else "iPhoneSimulator"
    names = archive.namelist()
    if len(set(name.casefold() for name in names)) != len(names):
        raise ValueError("Duplicate archive entry")
    if any(name.startswith("/") or ".." in name.split("/") or "\\" in name for name in names):
        raise ValueError("Invalid archive path")
    if device and any(name.startswith(root + "_CodeSignature/") or
                      name == root + "embedded.mobileprovision" for name in names):
        raise ValueError("Use the original unsigned device archive")
    if any(name.casefold().endswith("/devgramapi.plist") for name in names):
        raise ValueError("Already configured")
    info = plistlib.loads(archive.read(root + "Info.plist"))
    if (info.get("CFBundleIdentifier") != "org.devgram.messenger" or
            info.get("CFBundleExecutable") != "Telegram" or
            root + "Telegram" not in names or
            info.get("CFBundleSupportedPlatforms") != [platform] or
            info.get("DevGramStandalone") is not True or
            info.get("DevGramLocalConfigurationVersion") != 1):
        raise ValueError("Expected a compatible standalone DevGram build")
    return root + "DevGramAPI.plist"


def configure(source, destination, configuration):
    """Append one signed-at-install resource, preserving native code and file modes."""
    if source.suffix not in (".ipa", ".zip") or source.suffix != destination.suffix:
        raise ValueError("Use .ipa for device or .zip for simulator for both paths")
    if destination.exists():
        raise FileExistsError("Output already exists")
    payload = plistlib.dumps(configuration, fmt=plistlib.FMT_BINARY)
    with tempfile.TemporaryDirectory(dir=destination.parent) as temp:
        staged = Path(temp) / "app"
        shutil.copyfile(source, staged)
        staged.chmod(0o600)
        with zipfile.ZipFile(staged) as archive:
            path = check_template(archive, source.suffix == ".ipa")
        with zipfile.ZipFile(staged, "a") as archive:
            resource = zipfile.ZipInfo(path)
            resource.create_system = 3
            resource.external_attr = 0o100644 << 16
            archive.writestr(resource, payload)
        with zipfile.ZipFile(staged) as archive:
            if archive.testzip() is not None or archive.read(path) != payload:
                raise ValueError("Archive verification failed")
        # Publish only a complete private file and never replace an existing one.
        os.link(staged, destination)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("destination", type=Path)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--configuration", type=Path, help="Local app JSON or DevGram gradle.properties")
    mode.add_argument("--simulator-fixture", action="store_true", help="Synthetic values for UI tests only")
    args = parser.parse_args()
    try:
        if args.simulator_fixture:
            if args.source.suffix != ".zip":
                parser.error("The fixture is only for the simulator")
            configuration = api_pair(2**31 - 1, "0" * 31 + "1")
        else:
            if os.environ.get("GITHUB_ACTIONS") == "true":
                parser.error("Use a local machine for private configuration")
            configuration = read_configuration(args.configuration)
        configure(args.source, args.destination, configuration)
    except (ValueError, KeyError, OSError, zipfile.BadZipFile, plistlib.InvalidFileException):
        parser.error("Check the original standalone archive, application configuration and unused output path")
    print("Verified configured archive. Keep it private and sign before use.")


if __name__ == "__main__":
    main()
