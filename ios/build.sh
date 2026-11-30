#!/usr/bin/env bash
#
# Build PCMxMaxGod.ipa on a macOS runner.
#
# Produces an UNSIGNED .ipa. That is deliberate: signing needs a certificate
# and a provisioning profile tied to a specific device UDID, which a CI runner
# does not have. An unsigned ipa can be installed by Sideloadly, AltStore or
# any resigning tool on the user's machine — which is where the signing
# identity actually lives.
#
# Usage:
#   ./build.sh                 # unsigned ipa in build/
#   ./build.sh --signed        # also try automatic signing if env is set
#
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUILD_DIR="$ROOT/build"
DERIVED="$BUILD_DIR/DerivedData"
APP_NAME="PCMxMaxGod"
SCHEME="PCMxMaxGod"

echo "==> toolchain"
xcodebuild -version
xcrun --sdk iphoneos --show-sdk-version

echo "==> generating project"
if ! command -v xcodegen >/dev/null 2>&1; then
    echo "xcodegen not found; installing via brew"
    brew install xcodegen
fi
cd "$ROOT"
xcodegen generate

mkdir -p "$BUILD_DIR"

echo "==> archiving (unsigned)"
xcodebuild \
    -project "$APP_NAME.xcodeproj" \
    -scheme "$SCHEME" \
    -configuration Release \
    -sdk iphoneos \
    -derivedDataPath "$DERIVED" \
    -archivePath "$BUILD_DIR/$APP_NAME.xcarchive" \
    CODE_SIGNING_REQUIRED=NO \
    CODE_SIGNING_ALLOWED=NO \
    CODE_SIGN_IDENTITY="" \
    CODE_SIGN_ENTITLEMENTS="" \
    ONLY_ACTIVE_ARCH=NO \
    ARCHS=arm64 \
    archive

echo "==> packaging ipa"
APP_PATH="$BUILD_DIR/$APP_NAME.xcarchive/Products/Applications/$APP_NAME.app"
if [ ! -d "$APP_PATH" ]; then
    echo "error: app bundle not found at $APP_PATH" >&2
    exit 1
fi

rm -rf "$BUILD_DIR/Payload"
mkdir -p "$BUILD_DIR/Payload"
cp -R "$APP_PATH" "$BUILD_DIR/Payload/"

# The extension lives inside PlugIns/ and is copied with the app bundle.

cd "$BUILD_DIR"
rm -f "$APP_NAME.ipa"
zip -qry "$APP_NAME.ipa" Payload

echo "==> result"
ls -lh "$BUILD_DIR/$APP_NAME.ipa"
echo
echo "Contents:"
unzip -l "$BUILD_DIR/$APP_NAME.ipa" | head -20
