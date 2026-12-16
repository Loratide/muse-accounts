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
# Pick an Xcode whose iPhoneOS SDK matches an installed simulator
# runtime. actool needs the matching runtime; Xcode 16.0's iOS 18.0 SDK
# (build 22A3362) has no runtime on this runner, so actool fails with
# "No simulator runtime version ... available to use with iphonesimulator
# SDK version". Runtimes installed here are iOS 18.5/18.6 and 26.x, so an
# Xcode 26.x (iOS 26 SDK) matches; Xcode 16.x is the fallback.
# DEVELOPER_DIR is used instead of sudo xcode-select.
sdk_version_of() {
    # $1 = Xcode.app path; prints the iPhoneOS SDK version, e.g. 26.0.
    { ls "$1/Contents/Developer/Platforms/iPhoneOS.platform/Developer/SDKs/" 2>/dev/null \
        | grep -E '^iPhoneOS[0-9]+\.[0-9]+\.sdk$' | head -1 \
        | sed -E 's/^iPhoneOS([0-9.]+)\.sdk$/\1/'; } || true
}
# Installed simulator runtimes, by iOS version. Sources: .simruntime
# bundles (system + user) and `simctl list runtimes`. Guarded with
# || true: any of these may be absent on the runner, and with
# `set -euo pipefail` an unguarded failure kills the whole build.
RUNTIME_VERSIONS="$({ ls /Library/Developer/CoreSimulator/Profiles/Runtimes/ 2>/dev/null; ls ~/Library/Developer/CoreSimulator/Profiles/Runtimes/ 2>/dev/null; xcrun simctl list runtimes 2>/dev/null; } | sed -E -n 's/^iOS ([0-9.]+)\.simruntime$/\1/p; s/.*iOS ([0-9.]+) \([0-9A-Z]+\).*/\1/p' | sort -u || true)"
echo "Installed simulator runtimes: $(echo "$RUNTIME_VERSIONS" | tr '\n' ' ')"
XCODE_PICK=""
# Newest first: 26.x, then 16.x. First candidate is the fallback.
for cand in /Applications/Xcode_26.app /Applications/Xcode_16.4.app /Applications/Xcode_16.3.app /Applications/Xcode_16.2.app /Applications/Xcode_16.1.app /Applications/Xcode_16.0.0.app /Applications/Xcode_16.app; do
    [ -d "$cand" ] || continue
    V="$(sdk_version_of "$cand")"
    echo "Xcode candidate: $cand (iPhoneOS SDK ${V:-unknown})"
    if [ -z "$XCODE_PICK" ]; then XCODE_PICK="$cand"; fi
    if [ -n "$V" ] && printf '%s\n' "$RUNTIME_VERSIONS" | grep -qx "$V"; then
        XCODE_PICK="$cand"
        break
    fi
done
if [ -n "$XCODE_PICK" ]; then
    export DEVELOPER_DIR="$XCODE_PICK/Contents/Developer"
    echo "Using Xcode: $XCODE_PICK"
else
    echo "No Xcode 16/26 found; using default developer dir:"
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
# Zip from build/ (not from inside Payload/): entries must carry the
# Payload/ prefix the IPA format requires. Zipping from inside Payload/
# drops it, and the plist check below then fails with
# "caution: filename not matched: Payload/MuseAccounts.app/Info.plist".
cd "$ROOT/build"
zip -q -r "$IPA" "Payload/$APP_NAME.app/Info.plist"
zip -q -r "$IPA" "Payload/$APP_NAME.app" -x "Payload/$APP_NAME.app/Info.plist"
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
