#!/bin/bash
# Builds Spotter.app and packs it into dist/Spotter-<version>.dmg with an Applications shortcut.
set -euo pipefail
source "$(dirname "$0")/config.sh"
cd "$ROOT"

"$ROOT/scripts/bundle.sh"

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
ditto "$APP" "$STAGE/$APP_NAME.app"
ln -s /Applications "$STAGE/Applications"

rm -f "$DMG"
hdiutil create -volname "$APP_NAME" -srcfolder "$STAGE" -fs HFS+ -format UDZO -quiet "$DMG"
hdiutil verify -quiet "$DMG"
echo "Built $DMG"
