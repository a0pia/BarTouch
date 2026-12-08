#!/bin/zsh
# Builds BarTouch.app: ./build.sh  (build and launch: ./build.sh run)
set -e
cd "$(dirname "$0")"

swift build -c release

APP=build/BarTouch.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/BarTouch "$APP/Contents/MacOS/BarTouch"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
# Sign with a stable local certificate if present, so macOS keeps permissions (Bluetooth, Automation)
# across builds. Create it once with: ./make-signing-cert.sh
IDENTITY="BarTouch Local Signing"
if security find-certificate -c "$IDENTITY" >/dev/null 2>&1; then
    codesign --force --sign "$IDENTITY" "$APP" >/dev/null
else
    echo "Warning: '$IDENTITY' not found, signing ad-hoc; macOS will ask for permissions again after each build."
    codesign --force --sign - "$APP" >/dev/null
fi

echo "Built: $APP"

if [[ "$1" == "run" ]]; then
    pkill -x BarTouch 2>/dev/null || true
    open "$APP"
fi
