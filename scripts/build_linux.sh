#!/bin/bash
# Builds the unsigned IPA on Linux in a container. Needs podman, python3, zip and an xtool
# folder with the iOS SDK installed, see README. Usage: build_linux.sh <tools folder>
set -euo pipefail
cd "$(dirname "$0")/.."
tools=$(realpath "$1")
python3 scripts/check_strings.py
sdk=$(python3 -c 'import json, sys; print(json.load(open(sys.argv[1]))["Version"])' \
    "$tools/home/.swiftpm/swift-sdks/darwin.artifactbundle/Developer/Platforms/iPhoneOS.platform/Developer/SDKs/iPhoneOS.sdk/SDKSettings.json")
python3 scripts/prepare_linux.py "$sdk"
podman run --rm -e IOS_SDK_VERSION="$sdk" --ulimit nofile=65536:65536 -v "$tools/xtool:/xtool:ro" -v "$tools/home:/root" -v "$PWD:/src" -w /src \
    docker.io/library/swift:6.4.4-noble /xtool/squashfs-root/AppRun dev build -c release
python3 scripts/check_sdk.py xtool/Flightfriend.app/Flightfriend "$sdk"
rm -rf build/Payload build/flightfriend-unsigned.ipa
mkdir -p build/Payload
cp -R xtool/Flightfriend.app build/Payload/
(cd build && zip -qry flightfriend-unsigned.ipa Payload)
ls -lh build/flightfriend-unsigned.ipa
