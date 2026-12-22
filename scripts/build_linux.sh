#!/bin/bash
# Builds the unsigned IPA on Linux in a container. Needs podman, python3, zip and an xtool
# folder with the iOS SDK installed, see README. Usage: build_linux.sh <tools folder>
set -euo pipefail
cd "$(dirname "$0")/.."
tools=$(realpath "$1")
python3 scripts/check_strings.py
python3 scripts/prepare_linux.py
podman run --rm --ulimit nofile=65536:65536 -v "$tools/xtool:/xtool:ro" -v "$tools/home:/root" -v "$PWD:/src" -w /src \
    docker.io/library/swift:6.4.4-noble /xtool/squashfs-root/AppRun dev build -c release
rm -rf build/Payload build/flightfriend-unsigned.ipa
mkdir -p build/Payload
cp -R xtool/Flightfriend.app build/Payload/
(cd build && zip -qry flightfriend-unsigned.ipa Payload)
ls -lh build/flightfriend-unsigned.ipa
