#!/usr/bin/env bash
set -euo pipefail

# DevSweep Release, Notarization & DMG Packaging Script
# Usage:
#   DEVELOPMENT_TEAM="XXXXXXXXXX" \
#   SIGNING_IDENTITY="Developer ID Application: Your Name (XXXXXXXXXX)" \
#   NOTARY_PROFILE="devsweep-notary" \
#   ./Scripts/release.sh

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="${VERSION:-0.1.0}"
BUILD_DIR="${BUILD_DIR:-/tmp/devsweep-release}"
ARCHIVE_PATH="$BUILD_DIR/DevSweep.xcarchive"
EXPORT_DIR="$BUILD_DIR/export"
APP_PATH="$EXPORT_DIR/DevSweep.app"
DMG_PATH="$BUILD_DIR/DevSweep-${VERSION}.dmg"

if [[ -z "${DEVELOPMENT_TEAM:-}" || -z "${SIGNING_IDENTITY:-}" ]]; then
  echo "Error: set DEVELOPMENT_TEAM and SIGNING_IDENTITY before running."
  echo "Example:"
  echo "  DEVELOPMENT_TEAM=ABCDE12345 SIGNING_IDENTITY='Developer ID Application: Name (ABCDE12345)' NOTARY_PROFILE=devsweep-notary ./Scripts/release.sh"
  exit 1
fi

rm -rf "$BUILD_DIR"
mkdir -p "$EXPORT_DIR"

echo "==> 1. Running DevSweepKit tests..."
swift test --package-path "$ROOT_DIR/Packages/DevSweepKit" --scratch-path "$BUILD_DIR/spm"

echo "==> 2. Regenerating Xcode project..."
(cd "$ROOT_DIR" && xcodegen generate)

echo "==> 3. Archiving signed Release build..."
xcodebuild archive \
  -project "$ROOT_DIR/DevSweep.xcodeproj" \
  -scheme DevSweep \
  -configuration Release \
  -archivePath "$ARCHIVE_PATH" \
  -derivedDataPath "$BUILD_DIR/dd" \
  DEVELOPMENT_TEAM="$DEVELOPMENT_TEAM" \
  CODE_SIGN_STYLE=Manual \
  CODE_SIGN_IDENTITY="$SIGNING_IDENTITY" \
  OTHER_CODE_SIGN_FLAGS="--timestamp --options=runtime"

echo "==> 4. Exporting DevSweep.app..."
cp -R "$ARCHIVE_PATH/Products/Applications/DevSweep.app" "$APP_PATH"
xattr -cr "$APP_PATH"

echo "==> 4b. Signing embedded Sparkle.framework helpers, widget extension, and app (inside-out)..."
SPARKLE_VER="$APP_PATH/Contents/Frameworks/Sparkle.framework/Versions/B"
if [[ -d "$SPARKLE_VER" ]]; then
  codesign --force --options runtime --timestamp --sign "$SIGNING_IDENTITY" "$SPARKLE_VER/XPCServices/Installer.xpc"
  codesign --force --options runtime --timestamp --sign "$SIGNING_IDENTITY" "$SPARKLE_VER/XPCServices/Downloader.xpc"
  codesign --force --options runtime --timestamp --sign "$SIGNING_IDENTITY" "$SPARKLE_VER/Autoupdate"
  codesign --force --options runtime --timestamp --sign "$SIGNING_IDENTITY" "$SPARKLE_VER/Updater.app"
  codesign --force --options runtime --timestamp --sign "$SIGNING_IDENTITY" "$APP_PATH/Contents/Frameworks/Sparkle.framework"
fi

if [[ -d "$APP_PATH/Contents/PlugIns/DevSweepWidgets.appex" ]]; then
  codesign --force --options runtime --timestamp \
    --entitlements "$ROOT_DIR/DevSweepWidgets/DevSweepWidgets.entitlements" \
    --sign "$SIGNING_IDENTITY" \
    "$APP_PATH/Contents/PlugIns/DevSweepWidgets.appex"
fi

codesign --force --options runtime --timestamp \
  --entitlements "$ROOT_DIR/DevSweep/DevSweep.entitlements" \
  --sign "$SIGNING_IDENTITY" \
  "$APP_PATH"

echo "==> 5. Verifying code signature..."
codesign --verify --deep --strict --verbose=2 "$APP_PATH"

echo "==> 6. Creating DMG..."
STAGING="$BUILD_DIR/dmg-staging"
mkdir -p "$STAGING"
cp -R "$APP_PATH" "$STAGING/"
ln -s /Applications "$STAGING/Applications"
hdiutil create -volname "DevSweep" -srcfolder "$STAGING" -ov -format UDZO "$DMG_PATH"
codesign --force --timestamp --sign "$SIGNING_IDENTITY" "$DMG_PATH"

if [[ -n "${NOTARY_PROFILE:-}" ]]; then
  echo "==> 7. Submitting DMG for Apple notarization (profile: $NOTARY_PROFILE)..."
  xcrun notarytool submit "$DMG_PATH" --keychain-profile "$NOTARY_PROFILE" --wait
  echo "==> 8. Stapling notarization ticket..."
  xcrun stapler staple "$DMG_PATH"
  spctl --assess --type open --context context:primary-signature --verbose "$DMG_PATH"
else
  echo "==> Skipping notarization (set NOTARY_PROFILE to enable)."
fi

SHA256="$(shasum -a 256 "$DMG_PATH" | awk '{print $1}')"
echo "==> Done! Artifact ready at: $DMG_PATH"
echo "==> SHA-256 (for Homebrew Cask): $SHA256"

SIGN_UPDATE="$(find "$BUILD_DIR/dd/SourcePackages" -path "*/bin/sign_update" -type f 2>/dev/null | head -n 1 || true)"
if [[ -n "$SIGN_UPDATE" ]]; then
  echo "==> Sparkle EdDSA signature (for appcast.xml):"
  "$SIGN_UPDATE" --account devsweep "$DMG_PATH" || true
fi
