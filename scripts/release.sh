#!/bin/bash
# Builds the app and packs it as dist/ShiftSwitch-<version>-macOS.zip, ready to attach to a
# GitHub release. dist/SHA256SUMS.txt gets the archive's checksum.
set -euo pipefail
cd "$(dirname "$0")/.."

./build.sh
VERSION=$(scripts/version.sh)

rm -rf dist
mkdir -p dist
ARCHIVE="dist/ShiftSwitch-$VERSION-macOS.zip"
ditto -c -k --sequesterRsrc --keepParent ShiftSwitch.app "$ARCHIVE"

echo "Release archive: $PWD/$ARCHIVE"
shasum -a 256 "$ARCHIVE" | tee dist/SHA256SUMS.txt
