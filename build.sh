#!/bin/bash
# Build the unsigned MuseAccounts IPA on a macOS runner (GitHub Actions).
# No codesigning, no Mac project file — plain swiftc + actool, same pattern
# as the account-atlas iOS build.
#
# Usage: ./build.sh [VERSION] [BUILD]
#   VERSION defaults to 0.1.0, BUILD defaults to 1.
# Outputs: ./MuseAccounts.ipa
# Exits non-zero if MinimumOSVersion is not 15.0.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"

VERSION="${1:-0.1.0}"
BUILD="${2:-1}"
APP_NAME="MuseAccounts"
APP_DIR="$ROOT/build/$APP_NAME.app"
PAYLOAD_DIR="$ROOT/build/Payload"
IPA="$ROOT/MuseAccounts.ipa"

rm -rf "$ROOT/build" "$IPA"
mkdir -p "$APP_DIR" "$PAYLOAD_DIR"

# ---------------------------------------------------------------- Xcode pick
# Prefer Xcode 16.x when present (it still supports the iOS 15 deployment
# target); fall back to whatever the runner has selected by default.
# DEVELOPER_DIR is used instead of sudo xcode-select.
#
# Pick the Xcode 16.x whose iPhoneOS SDK matches an installed simulator
# runtime. actool needs the matching runtime; Xcode 16.0's iOS 18.0 SDK
# (build 22A3362) has no runtime on this runner, so actool fails with
# "No simulator runtime version ... available to use with iphonesimulator
# SDK version". Fall back to the newest Xcode 16.x when nothing matches.
XCODE16=""
NEWEST16=""
RUNTIMES="$(xcrun simctl list runtimes 2>/dev/null | grep -oE '\([0-9A-Z]+\)' | tr -d '()' | sort -u || true)"
echo "Installed simulator runtime builds: $(echo "$RUNTIMES" | tr '\n' ' ')"
for cand in /Applications/Xcode_16*.app /Applications/Xcode16*.app; do
    if [ -d "$cand" ]; then
        NEWEST16="$cand"
        SDKBUILD="$(/usr/libexec/PlistBuddy -c 'Print :DTSDKBuild' "$cand/Contents/Developer/Platforms/iPhoneOS.platform/Developer/SDKs/iPhoneOS.sdk/SDKSettings.plist" 2>/dev/null || true)"
        echo "Xcode candidate: $cand (iPhoneOS SDK build ${SDKBUILD:-unknown})"
        if [ -n "$SDKBUILD" ] && printf '%s\n' "$RUNTIMES" | grep -qx "$SDKBUILD"; then
            XCODE16="$cand"
        fi
    fi
done
if [ -z "$XCODE16" ]; then
    XCODE16="$NEWEST16"
    echo "No Xcode 16.x with a matching simulator runtime; using newest: $XCODE16"
fi
if [ -n "$XCODE16" ]; then
    export DEVELOPER_DIR="$XCODE16/Contents/Developer"
    echo "Using Xcode 16: $XCODE16"
else
    echo "No Xcode 16 found; using default developer dir:"
    xcode-select -p || true
fi
xcodebuild -version || true
xcrun --find swiftc
SDK="$(xcrun --sdk iphoneos --show-sdk-path)"
echo "iPhoneOS SDK: $SDK"
xcrun --sdk iphoneos --show-sdk-version || true

# ------------------------------------------------------------ Compile Swift
echo "Compiling Swift sources (target arm64-apple-ios15.0)..."
xcrun -sdk iphoneos swiftc \
    -parse-as-library -O -swift-version 5 \
    -target arm64-apple-ios15.0 \
    -sdk "$SDK" \
    -framework SwiftUI -framework WebKit -framework UIKit \
    native/*.swift \
    -o "$APP_DIR/$APP_NAME"

echo "Binary:"
lipo -info "$APP_DIR/$APP_NAME"
# Show the embedded minimum OS version (LC_BUILD_VERSION minos).
otool -l "$APP_DIR/$APP_NAME" | grep -A3 LC_BUILD_VERSION | head -8 || true

# ------------------------------------------------------------- Compile assets
echo "Compiling asset catalog (minimum-deployment-target 15.0)..."
# NOTE: --sdk belongs to xcrun, not actool (actool rejects it with
# "Unknown argument '--sdk'"). Without an explicit SDK, actool resolves
# the iphonesimulator SDK on this runner and fails with "No simulator
# runtime version ... available to use with iphonesimulator SDK version"
# (the runner has no iOS 18.0 simulator runtime). This is an unsigned IPA
# for a real iPhone, so the iphoneos (device) SDK is the right one.
xcrun --sdk "$SDK" actool \
    --output-format human-readable-text --notices --warnings \
    --export-dependency-info "$ROOT/build/asset_dependencies" \
    --output-partial-info-plist "$ROOT/build/asset_partial.plist" \
    --app-icon AppIcon --accent-color AccentColor \
    --minimum-deployment-target 15.0 \
    --platform iphoneos --target-device iphone --target-device ipad \
    --compile "$APP_DIR" ios/Assets.xcassets

# --------------------------------------------------------------- Info.plist
sed -e "s/__VERSION__/$VERSION/g" -e "s/__BUILD__/$BUILD/g" \
    ios/Info.plist > "$APP_DIR/Info.plist"
/usr/libexec/PlistBuddy -c "Merge $ROOT/build/asset_partial.plist" "$APP_DIR/Info.plist"

# PkgInfo: APPL + four placeholder chars.
printf 'APPL????' > "$APP_DIR/PkgInfo"

# -------------------------------------------------------------- Verify .app
MIN_OS="$(/usr/libexec/PlistBuddy -c 'Print :MinimumOSVersion' "$APP_DIR/Info.plist")"
echo "MinimumOSVersion in Info.plist: $MIN_OS"
if [ "$MIN_OS" != "15.0" ]; then
    echo "ERROR: expected MinimumOSVersion 15.0, got $MIN_OS" >&2
    exit 1
fi
echo "Bundle id: $(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP_DIR/Info.plist")"
echo "Display name: $(/usr/libexec/PlistBuddy -c 'Print :CFBundleDisplayName' "$APP_DIR/Info.plist")"
echo "Version: $(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP_DIR/Info.plist") ($(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$APP_DIR/Info.plist"))"
ls -la "$APP_DIR"

# ------------------------------------------------------------------- Zip IPA
# Info.plist goes into the zip FIRST: some sideload/sign tools scan the
# zip's local headers and only find the plist if it is at the front.
mv "$APP_DIR" "$PAYLOAD_DIR/"
cd "$PAYLOAD_DIR"
zip -q -r "$IPA" "$APP_NAME.app/Info.plist"
zip -q -r "$IPA" "$APP_NAME.app" -x "$APP_NAME.app/Info.plist"
cd "$ROOT"

echo "IPA written: $IPA"
ls -la "$IPA"
unzip -l "$IPA" | head -20

# Final check: the plist inside the IPA must still say 15.0.
TMP="$(mktemp -d)"
unzip -q -o "$IPA" "Payload/$APP_NAME.app/Info.plist" -d "$TMP"
IPA_MIN_OS="$(/usr/libexec/PlistBuddy -c 'Print :MinimumOSVersion' "$TMP/Payload/$APP_NAME.app/Info.plist")"
rm -rf "$TMP"
echo "MinimumOSVersion inside IPA: $IPA_MIN_OS"
if [ "$IPA_MIN_OS" != "15.0" ]; then
    echo "ERROR: IPA declares MinimumOSVersion $IPA_MIN_OS, expected 15.0" >&2
    exit 1
fi

echo "BUILD OK: $IPA (MinimumOSVersion 15.0)"
