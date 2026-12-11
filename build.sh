#!/bin/zsh
# Builds BarTouch.app: ./build.sh  (build and launch: ./build.sh run)
#
# ./build.sh dist builds a universal, hardened-runtime build and zips it. For a notarized release also set
#   SIGN_IDENTITY="Developer ID Application: …"   and   NOTARY_PROFILE=<notarytool keychain profile>
set -e
cd "$(dirname "$0")"

FLAGS=(-c release)
[[ "$1" == "dist" ]] && FLAGS+=(--arch arm64 --arch x86_64)

swift build $FLAGS
BIN="$(swift build $FLAGS --show-bin-path)/BarTouch"

APP=build/BarTouch.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/BarTouch"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

# The version comes from the latest git tag (v1.2.3); without tags Info.plist is used as is.
if VERSION=$(git describe --tags --abbrev=0 2>/dev/null); then
    /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString ${VERSION#v}" \
        -c "Set :CFBundleVersion $(git rev-list --count HEAD)" "$APP/Contents/Info.plist"
fi

# Sign with a stable local certificate if present, so macOS keeps permissions (Bluetooth, Automation)
# across builds. Create it once with: ./make-signing-cert.sh
IDENTITY="${SIGN_IDENTITY:-BarTouch Local Signing}"
if ! security find-certificate -c "$IDENTITY" >/dev/null 2>&1; then
    echo "Warning: '$IDENTITY' not found, signing ad-hoc; macOS will ask for permissions again after each build."
    IDENTITY="-"
fi
SIGN=(--force --sign "$IDENTITY")
[[ "$1" == "dist" ]] && SIGN+=(--options runtime --entitlements BarTouch.entitlements)
codesign $SIGN "$APP" >/dev/null

echo "Built: $APP"

if [[ "$1" == "dist" ]]; then
    ZIP=build/BarTouch.zip
    ditto -c -k --keepParent "$APP" "$ZIP"
    if [[ -n "$NOTARY_PROFILE" ]]; then
        xcrun notarytool submit "$ZIP" --keychain-profile "$NOTARY_PROFILE" --wait
        xcrun stapler staple "$APP"
        ditto -c -k --keepParent "$APP" "$ZIP"
    else
        echo "NOTARY_PROFILE not set: the zip is not notarized."
    fi
    echo "Packaged: $ZIP"
elif [[ "$1" == "run" ]]; then
    pkill -x BarTouch 2>/dev/null || true
    open "$APP"
fi
