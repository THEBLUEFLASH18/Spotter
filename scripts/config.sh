# Shared settings for the build and release scripts. Sourced, not run.
APP_NAME="Spotter"
BUNDLE_ID="app.spotter.Spotter"
GITHUB_REPO="THEBLUEFLASH18/Spotter"
# The app asks this URL what the newest version is. It always points at the latest release.
FEED_URL="https://github.com/${GITHUB_REPO}/releases/latest/download/appcast.xml"
# Public half of the update signing key. The private half stays in the login Keychain
# of the Mac that publishes releases (created by Sparkle's generate_keys).
SPARKLE_PUBLIC_KEY="dA+aJA/XeCaxxdVgrK1OeALGXOMSQfPKmUeHi85skNI="
SPARKLE_BIN=".build/artifacts/sparkle/Sparkle/bin"
# Name of the code-signing certificate in the login Keychain (see README, "Signing").
SIGN_IDENTITY="Spotter Signing"

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# SPOTTER_VERSION and SPOTTER_DIST exist so a test build can be made without touching VERSION or dist/.
VERSION="${SPOTTER_VERSION:-$(tr -d '[:space:]' < "$ROOT/VERSION")}"
DIST="${SPOTTER_DIST:-$ROOT/dist}"
APP="$DIST/$APP_NAME.app"
DMG="$DIST/$APP_NAME-$VERSION.dmg"

if ! [[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "Version must look like 1.2.3, got '$VERSION'" >&2
  exit 1
fi
