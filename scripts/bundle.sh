#!/bin/bash
# Builds a release binary and wraps it in dist/Spotter.app.
set -euo pipefail
source "$(dirname "$0")/config.sh"
cd "$ROOT"

# Universal build, so the app runs on both Apple Silicon and Intel Macs.
ARCHS=(--arch arm64 --arch x86_64)
swift build -c release "${ARCHS[@]}"
BUILD="$(swift build -c release "${ARCHS[@]}" --show-bin-path)"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Frameworks" "$APP/Contents/Resources"
cp "$BUILD/$APP_NAME" "$APP/Contents/MacOS/$APP_NAME"
# Refuse to ship a build that is missing an architecture or can't find Sparkle at launch.
ARCH_LIST="$(lipo -archs "$APP/Contents/MacOS/$APP_NAME")"
if [[ "$ARCH_LIST" != *arm64* || "$ARCH_LIST" != *x86_64* ]]; then
  echo "Expected a universal binary, got: $ARCH_LIST" >&2
  exit 1
fi
# (Captured first: piping straight into grep -q trips pipefail when grep exits early.)
LOAD_COMMANDS="$(otool -l "$APP/Contents/MacOS/$APP_NAME")"
if [[ "$LOAD_COMMANDS" != *"@executable_path/../Frameworks"* ]]; then
  echo "The binary has no rpath to Contents/Frameworks, so Sparkle would not load." >&2
  exit 1
fi
# Strip local symbols: with the voice library linked in this saves about a quarter of the download.
strip -x "$APP/Contents/MacOS/$APP_NAME" 2>/dev/null || true
# ditto keeps the framework's internal symlinks intact.
ditto "$BUILD/Sparkle.framework" "$APP/Contents/Frameworks/Sparkle.framework"

# App icon, from assets/AppIcon.png (1024x1024).
ICON_KEY=""
if [[ -f assets/AppIcon.png ]]; then
  ICONSET="$(mktemp -d)/AppIcon.iconset"
  mkdir -p "$ICONSET"
  for size in 16 32 128 256 512; do
    sips -z "$size" "$size" assets/AppIcon.png --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
    sips -z "$((size * 2))" "$((size * 2))" assets/AppIcon.png --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
  done
  iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
  rm -rf "$(dirname "$ICONSET")"
  ICON_KEY="<key>CFBundleIconFile</key><string>AppIcon</string>"
fi

# The mascot's animation frames, and the credits for the open-source projects Spotter builds on.
if [[ -d assets/Mascot ]]; then
  ditto assets/Mascot "$APP/Contents/Resources/Mascot"
fi
if [[ -f THIRD-PARTY-NOTICES.md ]]; then
  cp THIRD-PARTY-NOTICES.md "$APP/Contents/Resources/THIRD-PARTY-NOTICES.md"
fi
# Sparkle's licence asks that its text travel with every copy of the framework.
SPARKLE_LICENSE=".build/artifacts/sparkle/Sparkle/LICENSE"
if [[ ! -f "$SPARKLE_LICENSE" ]]; then
  echo "Sparkle's LICENSE file is missing at $SPARKLE_LICENSE; refusing to build without it." >&2
  exit 1
fi
cp "$SPARKLE_LICENSE" "$APP/Contents/Resources/Sparkle-LICENSE.txt"
# The same goes for FluidAudio (the natural voice) and the components it brings with it.
FLUID=".build/checkouts/FluidAudio"
if [[ ! -f "$FLUID/LICENSE" ]]; then
  echo "FluidAudio's LICENSE file is missing at $FLUID/LICENSE; refusing to build without it." >&2
  exit 1
fi
cp "$FLUID/LICENSE" "$APP/Contents/Resources/FluidAudio-LICENSE.txt"
if [[ -d "$FLUID/ThirdPartyLicenses" ]]; then
  ditto "$FLUID/ThirdPartyLicenses" "$APP/Contents/Resources/FluidAudio-ThirdPartyLicenses"
fi

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>$APP_NAME</string>
  <key>CFBundleDisplayName</key><string>$APP_NAME</string>
  <key>CFBundleExecutable</key><string>$APP_NAME</string>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  $ICON_KEY
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSScreenCaptureUsageDescription</key><string>Spotter looks at your screen, only when you turn that on, so it can point at what to click or where to type.</string>
  <key>SUFeedURL</key><string>$FEED_URL</string>
  <key>SUPublicEDKey</key><string>$SPARKLE_PUBLIC_KEY</string>
  <key>SUEnableAutomaticChecks</key><true/>
  <key>SUScheduledCheckInterval</key><integer>86400</integer>
</dict>
</plist>
PLIST
plutil -lint "$APP/Contents/Info.plist" >/dev/null

# Sign with the stable "Spotter Signing" certificate when this Mac has it, so macOS recognises every
# build as the same app and keeps its Keychain and Screen Recording approvals. Without it, fall back to
# an ad-hoc signature (the app still runs, but macOS forgets those approvals on every build).
# The certificate is self-signed: it is not an Apple Developer ID and does not satisfy Gatekeeper on other Macs.
IDENTITIES="$(security find-identity -p codesigning 2>/dev/null || true)"
if [[ -n "${SPOTTER_SIGN_IDENTITY:-}" ]]; then
  SIGN_AS="$SPOTTER_SIGN_IDENTITY"
elif [[ "$IDENTITIES" == *"\"$SIGN_IDENTITY\""* ]]; then
  SIGN_AS="$SIGN_IDENTITY"
else
  SIGN_AS="-"
  echo "Note: no \"$SIGN_IDENTITY\" certificate in the Keychain; using an ad-hoc signature." >&2
fi

# Signed from the inside out.
SPARKLE="$APP/Contents/Frameworks/Sparkle.framework/Versions/B"
codesign --force --sign "$SIGN_AS" "$SPARKLE/XPCServices/Installer.xpc"
codesign --force --sign "$SIGN_AS" --preserve-metadata=entitlements "$SPARKLE/XPCServices/Downloader.xpc"
codesign --force --sign "$SIGN_AS" "$SPARKLE/Autoupdate"
codesign --force --sign "$SIGN_AS" "$SPARKLE/Updater.app"
codesign --force --sign "$SIGN_AS" "$APP/Contents/Frameworks/Sparkle.framework"
codesign --force --sign "$SIGN_AS" --identifier "$BUNDLE_ID" "$APP"
codesign --verify --deep --strict "$APP"

echo "Built $APP (version $VERSION)"
