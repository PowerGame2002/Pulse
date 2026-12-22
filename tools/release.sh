#!/bin/bash
# Builds Pulse.app, zips it and publishes it as a GitHub release.
# The app's built-in updater reads the latest release, so the asset name
# (Pulse-<version>.zip) and the tag (v<version>) must keep this shape.
# Usage: tools/release.sh 0.8.0 [notes-file]
set -euo pipefail

cd "$(dirname "$0")/.."
VERSION="${1:?usage: tools/release.sh <version> [notes-file]}"
NOTES="${2:-}"
ZIP="build/Pulse-$VERSION.zip"

if [ -n "$(git status --porcelain)" ]; then
    echo "✗ Uncommitted changes: commit first, the release is built from HEAD." >&2
    exit 1
fi

tools/build-app.sh "$VERSION"

echo "▸ Zipping"
rm -f "$ZIP"
ditto -c -k --sequesterRsrc --keepParent build/Pulse.app "$ZIP"
shasum -a 256 "$ZIP"

echo "▸ Publishing v$VERSION"
if [ -n "$NOTES" ]; then
    gh release create "v$VERSION" "$ZIP" --title "Pulse $VERSION" --notes-file "$NOTES"
else
    gh release create "v$VERSION" "$ZIP" --title "Pulse $VERSION" --generate-notes
fi
echo "✓ https://github.com/PowerGame2002/Pulse/releases/tag/v$VERSION"
