#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

export CLANG_MODULE_CACHE_PATH="${CLANG_MODULE_CACHE_PATH:-/tmp/clang-module-cache}"

echo "Building SidebarLocal release binaries..."
swift build -c release --disable-sandbox

BIN_DIR="$(swift build -c release --disable-sandbox --show-bin-path)"
APP_DIR="$ROOT_DIR/dist/SidebarLocal.app"
APP_VERSION="${SIDEBAR_VERSION:-1.0.0}"
APP_VERSION="${APP_VERSION#sidebar-v}"
APP_VERSION="${APP_VERSION#v}"
rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Helpers" "$APP_DIR/Contents/Resources"

cp "$BIN_DIR/SidebarLocal" "$APP_DIR/Contents/MacOS/SidebarLocal"
cp "$BIN_DIR/SidebarLocalMCP" "$APP_DIR/Contents/Helpers/SidebarLocalMCP"
cp "$BIN_DIR/SidebarLocalDockTileHelper" "$APP_DIR/Contents/Helpers/SidebarLocalDockTileHelper"
chmod +x "$APP_DIR/Contents/MacOS/SidebarLocal" \
  "$APP_DIR/Contents/Helpers/SidebarLocalMCP" \
  "$APP_DIR/Contents/Helpers/SidebarLocalDockTileHelper"

printf "APPL????" > "$APP_DIR/Contents/PkgInfo"

echo "Generating AppIcon.icns..."
swift "$ROOT_DIR/scripts/generate_app_icon.swift" "$APP_DIR/Contents/Resources/AppIcon.icns"
cp "$ROOT_DIR/Sources/SidebarLocal/Resources/SidebarLocal.sdef" "$APP_DIR/Contents/Resources/SidebarLocal.sdef"

cat > "$APP_DIR/Contents/Info.plist" << PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleDisplayName</key>
  <string>SidebarLocal</string>
  <key>CFBundleExecutable</key>
  <string>SidebarLocal</string>
  <key>CFBundleIconFile</key>
  <string>AppIcon</string>
  <key>CFBundleIdentifier</key>
  <string>at.sidebarlocal.SidebarLocal</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>SidebarLocal</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>${APP_VERSION}</string>
  <key>CFBundleVersion</key>
  <string>1</string>
  <key>CFBundleURLTypes</key>
  <array>
    <dict>
      <key>CFBundleTypeRole</key>
      <string>Editor</string>
      <key>CFBundleURLName</key>
      <string>at.sidebarlocal.SidebarLocal</string>
      <key>CFBundleURLSchemes</key>
      <array>
        <string>sidebarlocal</string>
      </array>
    </dict>
  </array>
  <key>LSMinimumSystemVersion</key>
  <string>13.0</string>
  <key>LSUIElement</key>
  <true/>
  <key>NSHighResolutionCapable</key>
  <true/>
  <key>NSAppleScriptEnabled</key>
  <true/>
  <key>OSAScriptingDefinition</key>
  <string>SidebarLocal.sdef</string>
  <key>NSAppleEventsUsageDescription</key>
  <string>SidebarLocal uses Apple Events to control media players and system appearance.</string>
  <key>NSCalendarsUsageDescription</key>
  <string>SidebarLocal reads and adds calendar events in the Calendar popup.</string>
  <key>NSCalendarsFullAccessUsageDescription</key>
  <string>SidebarLocal reads and adds calendar events in the Calendar popup.</string>
  <key>NSRemindersUsageDescription</key>
  <string>SidebarLocal displays and completes reminders in the Calendar popup.</string>
  <key>NSRemindersFullAccessUsageDescription</key>
  <string>SidebarLocal displays and completes reminders in the Calendar popup.</string>
  <key>NSLocationUsageDescription</key>
  <string>SidebarLocal uses your location to fetch local weather.</string>
</dict>
</plist>
PLIST

SIGN_IDENTITY="-"
if security find-identity -v -p codesigning 2>/dev/null | grep -q "SidebarLocal Signing"; then
  SIGN_IDENTITY="SidebarLocal Signing"
fi

codesign --force --deep --sign "$SIGN_IDENTITY" "$APP_DIR"
codesign --verify --deep --strict "$APP_DIR"
echo "Packaged ($SIGN_IDENTITY): $APP_DIR"
PLIST_CHECK="$(plutil -lint "$APP_DIR/Contents/Info.plist")"
echo "$PLIST_CHECK"
