#!/bin/bash
# Builds ShiftSwitch.app next to this script.
#
# The app is ad-hoc signed, with the signature's designated requirement pinned to the bundle
# identifier instead of the default binary hash — that is what lets the Input Monitoring permission
# survive a rebuild. A permission record left over from an older build makes macOS deny the app
# without asking again ("Failed to match existing code requirement" in the tccd log); clear it with
# `tccutil reset ListenEvent com.vinnineo.ShiftSwitch` and the next launch asks for it afresh.
#
# Start the app with `open ShiftSwitch.app` (or from Finder), not by running the binary inside the
# bundle: otherwise macOS attributes the permission request to the terminal instead of the app.
set -euo pipefail
cd "$(dirname "$0")"

APP="ShiftSwitch.app"
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Versions/A/Frameworks/LaunchServices.framework/Versions/A/Support/lsregister
rm -rf "$APP" build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" build

echo "Compiling…"
# One universal binary: Apple Silicon and Intel from the same source.
for ARCH in arm64 x86_64; do
    swiftc -O -target "$ARCH-apple-macosx13.0" src/*.swift -o "build/ShiftSwitch-$ARCH"
done
lipo -create build/ShiftSwitch-arm64 build/ShiftSwitch-x86_64 -output "$APP/Contents/MacOS/ShiftSwitch"
cp Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
codesign --force --sign - -r="designated => identifier com.vinnineo.ShiftSwitch" "$APP"
codesign --verify --strict --verbose=1 "$APP"
# A rebuilt bundle is a stranger to LaunchServices until it is re-registered, and an unknown bundle
# gets no permission prompt.
"$LSREGISTER" -f "$APP"

echo "Running tests…"
# The updater tests install onto a copy of the app built just above, hence the order.
swiftc src/ComboTracker.swift src/UpdateChecker.swift tests/main.swift -o build/LogicTests
SHIFT_SWITCH_APP="$PWD/$APP" build/LogicTests

echo "Built $PWD/$APP ($(lipo -archs "$APP/Contents/MacOS/ShiftSwitch"))"
