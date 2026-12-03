#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT_DIR"

echo "========================================"
echo "  Grasslook Release Packaging Pipeline  "
echo "========================================"

echo "==> [1/5] Generating Xcode Project..."
xcodegen generate

echo "==> [2/5] Building Grasslook in Release Configuration..."
xcodebuild -project "Grasslook.xcodeproj" -scheme Grasslook -configuration Release -derivedDataPath .derivedData build

echo "==> [3/5] Running Unit Tests..."
xcodebuild -project "Grasslook.xcodeproj" -scheme Grasslook -derivedDataPath .derivedData test

echo "==> [4/5] Creating Custom DMG Installer..."
APP_PATH=".derivedData/Build/Products/Release/Grasslook.app"
STAGING_DIR="dist/dmg_staging"
RW_DMG_PATH="dist/Grasslook_rw.dmg"
DMG_PATH="dist/Grasslook.dmg"
VOL_NAME="Grasslook"
BG_1X="packaging/dmg-background@1x.png"
BG_2X="packaging/dmg-background@2x.png"
BG_TIFF="packaging/dmg-background.tiff"
MOUNT_POINT=""

cleanup_dmg_build() {
  if [ -n "$MOUNT_POINT" ] && [ -d "$MOUNT_POINT" ]; then
    hdiutil detach "$MOUNT_POINT" -quiet || hdiutil detach "$MOUNT_POINT" -force -quiet || true
  fi
  rm -rf "$STAGING_DIR" "$RW_DMG_PATH" "$BG_1X" "$BG_2X" "$BG_TIFF"
}
trap cleanup_dmg_build EXIT

if [ -d "/Volumes/$VOL_NAME" ]; then
  hdiutil detach "/Volumes/$VOL_NAME" -quiet || hdiutil detach "/Volumes/$VOL_NAME" -force -quiet || true
fi

swift packaging/generate_dmg_background.swift "$BG_1X" "$BG_2X"
/usr/bin/tiffutil -cathidpicheck "$BG_1X" "$BG_2X" -out "$BG_TIFF"

mkdir -p "$STAGING_DIR/.background"
rm -rf "${STAGING_DIR:?}/"*
mkdir -p "$STAGING_DIR/.background"

ditto "$APP_PATH" "$STAGING_DIR/Grasslook.app"
ln -s /Applications "$STAGING_DIR/Applications"
cp "$BG_TIFF" "$STAGING_DIR/.background/background.tiff"

APP_ICNS="$APP_PATH/Contents/Resources/AppIcon.icns"
if [ -f "$APP_ICNS" ]; then
  cp "$APP_ICNS" "$STAGING_DIR/.VolumeIcon.icns"
fi

rm -f "$RW_DMG_PATH" "$DMG_PATH"

hdiutil create \
  -volname "$VOL_NAME" \
  -srcfolder "$STAGING_DIR" \
  -fs HFS+ \
  -size 64m \
  -ov \
  -format UDRW \
  "$RW_DMG_PATH"

ATTACH_OUTPUT="$(hdiutil attach -readwrite -noverify -noautoopen "$RW_DMG_PATH")"
MOUNT_POINT="$(printf '%s\n' "$ATTACH_OUTPUT" | awk -F'\t' '/\/Volumes\// {print $NF; exit}')"
if [ -z "$MOUNT_POINT" ] || [ ! -d "$MOUNT_POINT" ]; then
  echo "Failed to determine mounted volume path for $RW_DMG_PATH" >&2
  exit 1
fi

SETFILE_BIN="$(xcrun -f SetFile 2>/dev/null || command -v SetFile || true)"
if [ -n "$SETFILE_BIN" ] && [ -f "$MOUNT_POINT/.VolumeIcon.icns" ]; then
  "$SETFILE_BIN" -a C "$MOUNT_POINT" || true
fi

osascript <<EOF
tell application "Finder"
  tell disk "$VOL_NAME"
    open
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    set pathbar visible of container window to false
    set the bounds of container window to {180, 140, 820, 570}
    set viewOptions to the icon view options of container window
    set arrangement of viewOptions to not arranged
    set icon size of viewOptions to 112
    set text size of viewOptions to 13
    set background picture of viewOptions to file ".background:background.tiff"
    set position of item "Grasslook.app" of container window to {180, 196}
    set position of item "Applications" of container window to {460, 196}
    close
    open
    update without registering applications
    delay 2
    close
  end tell
end tell
EOF

sync
hdiutil detach "$MOUNT_POINT"
MOUNT_POINT=""

hdiutil convert "$RW_DMG_PATH" -format UDZO -imagekey zlib-level=9 -ov -o "$DMG_PATH"
hdiutil verify "$DMG_PATH"

echo "==> [5/5] Packaging NPM Distribution Bundle..."
mkdir -p npm/app
tar -czf npm/app/Grasslook.app.tar.gz -C .derivedData/Build/Products/Release Grasslook.app

echo "========================================"
echo "  Release Packages Created!"
echo "  DMG Artifact: $DMG_PATH ($(ls -lh "$DMG_PATH" | awk '{print $5}'))"
echo "  NPM Artifact: npm/app/Grasslook.app.tar.gz ($(ls -lh npm/app/Grasslook.app.tar.gz | awk '{print $5}'))"
echo "========================================"
