#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MAC_PKG_DIR="$ROOT_DIR/apps/macos"
DIST_DIR="$ROOT_DIR/dist"
SCRATCH_DIR="${COFDECK_SWIFT_SCRATCH:-/tmp/cofdeck-swift-build}"
APP_NAME="CofDeck.app"
DIST_APP="$DIST_DIR/$APP_NAME"
INSTALL_APP="/Applications/$APP_NAME"
ICON_SRC="$MAC_PKG_DIR/Resources/AppIcon.icns"
AVATAR_SRC="$MAC_PKG_DIR/Resources/KofiAvatar.png"

mkdir -p "$DIST_DIR"

echo "==> Building CofDeckMac (release) and CofDeckSelfTest (debug)..."
cd "$MAC_PKG_DIR"
swift build --scratch-path "$SCRATCH_DIR" -c release --product CofDeckMac
swift build --scratch-path "$SCRATCH_DIR" -c debug --product CofDeckSelfTest

RELEASE_BIN="$SCRATCH_DIR/release/CofDeckMac"
if [[ ! -x "$RELEASE_BIN" ]]; then
  RELEASE_BIN="$(find "$SCRATCH_DIR" -path "*/release/CofDeckMac" -type f -perm +111 | head -n 1)"
fi
if [[ -z "${RELEASE_BIN:-}" || ! -x "$RELEASE_BIN" ]]; then
  echo "ERROR: Could not locate compiled CofDeckMac release binary under $SCRATCH_DIR" >&2
  exit 1
fi

echo "==> Assembling $DIST_APP..."
rm -rf "$DIST_APP"
mkdir -p "$DIST_APP/Contents/MacOS" "$DIST_APP/Contents/Resources"

cp "$RELEASE_BIN" "$DIST_APP/Contents/MacOS/CofDeckMac"
chmod 755 "$DIST_APP/Contents/MacOS/CofDeckMac"

if [[ -f "$ICON_SRC" ]]; then
  cp "$ICON_SRC" "$DIST_APP/Contents/Resources/AppIcon.icns"
fi
if [[ -f "$AVATAR_SRC" ]]; then
  cp "$AVATAR_SRC" "$DIST_APP/Contents/Resources/KofiAvatar.png"
fi

cat > "$DIST_APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleDisplayName</key>
    <string>CofDeck</string>
    <key>CFBundleExecutable</key>
    <string>CofDeckMac</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.cofdeck.macos</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>CofDeck</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.developer-tools</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>LSUIElement</key>
    <false/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSLocalNetworkUsageDescription</key>
    <string>CofDeck uses your local Wi-Fi network to pair and communicate securely with your Android companion deck.</string>
    <key>NSBonjourServices</key>
    <array>
        <string>_cofdeck._tcp</string>
    </array>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
</dict>
</plist>
PLIST

echo "==> Ad-hoc code signing $DIST_APP..."
codesign --force --deep --sign - "$DIST_APP"
codesign --verify --deep --strict "$DIST_APP"

echo "==> Installing to $INSTALL_APP..."
rm -rf "$INSTALL_APP"
ditto "$DIST_APP" "$INSTALL_APP"
codesign --verify --deep --strict "$INSTALL_APP"

echo "==> Creating macOS zip archive..."
rm -f "$DIST_DIR/CofDeck-macOS.zip"
ditto -c -k --sequesterRsrc --keepParent "$DIST_APP" "$DIST_DIR/CofDeck-macOS.zip"

echo "==> Done: $INSTALL_APP and $DIST_DIR/CofDeck-macOS.zip"
