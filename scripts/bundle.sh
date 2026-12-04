#!/bin/bash
# Builds a release binary and wraps it in dist/Spotter.app (menu bar app, no Dock icon).
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release
APP=dist/Spotter.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp .build/release/Spotter "$APP/Contents/MacOS/Spotter"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Spotter</string>
  <key>CFBundleExecutable</key><string>Spotter</string>
  <key>CFBundleIdentifier</key><string>app.spotter.Spotter</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST
echo "Built $APP"
