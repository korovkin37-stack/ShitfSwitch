#!/bin/bash
# Prints the app version from Info.plist — the one place the version lives.
set -euo pipefail
cd "$(dirname "$0")/.."
/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Info.plist
