#!/usr/bin/env bash
# Assembles build/LaserCade.app (arm64, ad-hoc signed).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APPLE_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
DATA_SRC="$APPLE_DIR/../data"
RES_DATA="$APPLE_DIR/Sources/LaserCade/Resources/data"
APP="$APPLE_DIR/build/LaserCade.app"
HYPSEUS_BIN="${LASERCADE_HOME:-$HOME/LaserCade}/bin/hypseus"

cd "$APPLE_DIR"

echo "Syncing catalog and history..."
mkdir -p "$RES_DATA"
rsync -a "$DATA_SRC/catalog.json" "$RES_DATA/catalog.json"
if [[ -f "$DATA_SRC/cabinets.json" ]]; then rsync -a "$DATA_SRC/cabinets.json" "$RES_DATA/cabinets.json"; fi
# Curated gameplay videos (optional; the Watch tab works without it).
if [[ -f "$DATA_SRC/videos.json" ]]; then
  rsync -a "$DATA_SRC/videos.json" "$RES_DATA/videos.json"
else
  rm -f "$RES_DATA/videos.json"
fi
# ROM and disc revision tables (optional; the revision check stays off without it).
if [[ -f "$DATA_SRC/revisions.json" ]]; then
  rsync -a "$DATA_SRC/revisions.json" "$RES_DATA/revisions.json"
else
  rm -f "$RES_DATA/revisions.json"
fi
if [[ -d "$DATA_SRC/history" ]]; then
  mkdir -p "$RES_DATA/history"
  rsync -a --delete "$DATA_SRC/history/" "$RES_DATA/history/"
fi

echo "Building (release, arm64)..."
swift build -c release --arch arm64
BIN_DIR="$(swift build -c release --arch arm64 --show-bin-path)"

echo "Assembling app bundle..."
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/LaserCade" "$APP/Contents/MacOS/LaserCade"
if [[ -d "$BIN_DIR/LaserCade_LaserCade.bundle" ]]; then
  cp -R "$BIN_DIR/LaserCade_LaserCade.bundle" "$APP/Contents/Resources/"
else
  echo "warning: resource bundle LaserCade_LaserCade.bundle not found in $BIN_DIR" >&2
fi
if [[ -x "$HYPSEUS_BIN" ]]; then
  cp "$HYPSEUS_BIN" "$APP/Contents/Resources/hypseus"
  chmod +x "$APP/Contents/Resources/hypseus"
  echo "Bundled hypseus from $HYPSEUS_BIN"
else
  echo "note: $HYPSEUS_BIN not found; run scripts/build-hypseus.sh to bundle Hypseus."
fi

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>LaserCade</string>
  <key>CFBundleDisplayName</key><string>LaserCade</string>
  <key>CFBundleIdentifier</key><string>com.carlosfranzetti.lasercade</string>
  <key>CFBundleExecutable</key><string>LaserCade</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.games</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>CFBundleURLTypes</key>
  <array>
    <dict>
      <key>CFBundleURLName</key><string>com.carlosfranzetti.lasercade</string>
      <key>CFBundleURLSchemes</key>
      <array><string>lasercade</string></array>
    </dict>
  </array>
</dict>
</plist>
PLIST

echo "Signing (ad hoc)..."
codesign --force --deep -s - "$APP"

echo "Built: $APP"
