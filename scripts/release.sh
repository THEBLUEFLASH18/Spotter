#!/bin/bash
# Publishes the version in the VERSION file as a GitHub release that installed copies
# of Spotter will update to.
#
#   1. Edit VERSION (e.g. 0.1.0 -> 0.2.0), commit and push.
#   2. Run ./scripts/release.sh   (optionally: ./scripts/release.sh "What changed")
#
# Needs the gh CLI signed in, and the update signing key in this Mac's login Keychain.
set -euo pipefail
source "$(dirname "$0")/config.sh"
cd "$ROOT"

TAG="v$VERSION"
NOTES="${1:-Spotter $VERSION}"

if [[ -n "$(git status --porcelain)" ]]; then
  echo "Commit or stash your changes first, so the release matches the code on GitHub." >&2
  exit 1
fi
git fetch -q origin
if [[ "$(git rev-parse HEAD)" != "$(git rev-parse '@{u}')" ]]; then
  echo "Push your commits first (HEAD differs from the branch on GitHub)." >&2
  exit 1
fi
if gh release view "$TAG" --repo "$GITHUB_REPO" >/dev/null 2>&1; then
  echo "Release $TAG already exists. Raise the number in VERSION." >&2
  exit 1
fi

"$ROOT/scripts/make-dmg.sh"

# The feed: one signed entry describing this DMG.
FEED_DIR="$(mktemp -d)"
trap 'rm -rf "$FEED_DIR"' EXIT
cp "$DMG" "$FEED_DIR/"
"$SPARKLE_BIN/generate_appcast" \
  --download-url-prefix "https://github.com/$GITHUB_REPO/releases/download/$TAG/" \
  --link "https://github.com/$GITHUB_REPO" \
  -o "$FEED_DIR/appcast.xml" "$FEED_DIR"
if ! grep -q 'sparkle:edSignature=' "$FEED_DIR/appcast.xml"; then
  echo "The feed was not signed. Is the signing key in this Mac's Keychain?" >&2
  exit 1
fi
cp "$FEED_DIR/appcast.xml" "$DIST/appcast.xml"

gh release create "$TAG" "$DMG" "$DIST/appcast.xml" \
  --repo "$GITHUB_REPO" --target "$(git rev-parse HEAD)" \
  --title "Spotter $VERSION" --notes "$NOTES"
echo "Published $TAG"
