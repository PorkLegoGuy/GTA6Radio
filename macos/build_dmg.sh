#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
ICON_SRC="$REPO_ROOT/GTA6Radio/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png"
ICNS_OUT="$SCRIPT_DIR/Resources/AppIcon.icns"
BUILD_ROOT="$REPO_ROOT/build"
DERIVED_MAC="$(mktemp -d /tmp/viceradio_mac_derived.XXXXXX)"
APP_OUT="$BUILD_ROOT/Vice Radio.app"
DMG_STAGE="$BUILD_ROOT/dmg-stage"
DMG_OUT="$BUILD_ROOT/ViceRadio-macOS.dmg"

echo "[1/4] Generating AppIcon.icns from shared AppIcon.png..."
ICONSET_DIR="$SCRIPT_DIR/Resources/AppIcon.iconset"
rm -rf "$ICONSET_DIR"
mkdir -p "$ICONSET_DIR"
for sz in 16 32 128 256 512; do
  sips -z "$sz" "$sz" "$ICON_SRC" --out "$ICONSET_DIR/icon_${sz}x${sz}.png" >/dev/null
  double=$((sz * 2))
  sips -z "$double" "$double" "$ICON_SRC" --out "$ICONSET_DIR/icon_${sz}x${sz}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET_DIR" -o "$ICNS_OUT"
rm -rf "$ICONSET_DIR"

echo "[2/4] Generating Xcode project..."
(cd "$SCRIPT_DIR" && xcodegen generate)

echo "[3/4] Building Release Vice Radio.app..."
rm -rf "$DERIVED_MAC" "$APP_OUT"
mkdir -p "$BUILD_ROOT"
xcodebuild \
  -project "$SCRIPT_DIR/ViceRadioMac.xcodeproj" \
  -scheme ViceRadioMac \
  -configuration Release \
  -derivedDataPath "$DERIVED_MAC" \
  CODE_SIGN_IDENTITY="-" \
  CODE_SIGN_STYLE=Manual \
  DEVELOPMENT_TEAM="" \
  build

BUILT_APP="$DERIVED_MAC/Build/Products/Release/Vice Radio.app"
if [[ ! -d "$BUILT_APP" ]]; then
  echo "ERROR: Built app not found at $BUILT_APP" >&2
  exit 1
fi
STAGE_ROOT="$(mktemp -d /tmp/viceradio_dmg.XXXXXX)"
STAGE_APP="$STAGE_ROOT/Vice Radio.app"
STAGE_DMG_DIR="$STAGE_ROOT/dmg"
trap 'rm -rf "$STAGE_ROOT" "$DERIVED_MAC"' EXIT

ditto --norsrc --noextattr "$BUILT_APP" "$STAGE_APP"
xattr -cr "$STAGE_APP" 2>/dev/null || true
codesign --force --deep --sign - "$STAGE_APP"

cp -R "$STAGE_APP" "$APP_OUT"

echo "[4/4] Packaging ViceRadio-macOS.dmg..."
rm -rf "$DMG_STAGE" "$DMG_OUT"
mkdir -p "$STAGE_DMG_DIR"
ditto --norsrc "$STAGE_APP" "$STAGE_DMG_DIR/Vice Radio.app"
ln -s /Applications "$STAGE_DMG_DIR/Applications"
hdiutil create -volname "Vice Radio" -srcfolder "$STAGE_DMG_DIR" -ov -format UDZO -imagekey zlib-level=9 "$DMG_OUT" >/dev/null

ls -lh "$APP_OUT" "$DMG_OUT"
