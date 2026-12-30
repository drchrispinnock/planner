#!/bin/bash
# Prepares a Sparkle release. Does not publish anything.
#   ./release.sh 0.2 "What changed"
#   NOTARY_PROFILE=name   notarize and staple first (profile from `xcrun notarytool store-credentials`)
#
# Then publish:
#   gh release create v0.2 build/Planner-0.2.zip --title "Planner 0.2" --notes "What changed"
#   git commit -am "Release 0.2" && git push      # pushes the updated appcast.xml
set -euo pipefail
cd "$(dirname "$0")"
VERSION="${1:?usage: ./release.sh VERSION [notes]}"
NOTES="${2:-}"
REPO=drchrispinnock/planner

if [ -n "$(git status --porcelain -- Sources Resources Package.swift)" ]; then
  echo "Commit your source changes first (the build number comes from the commit count)." >&2
  exit 1
fi

SIGN_IDENTITY="${SIGN_IDENTITY:-Developer ID Application}" VERSION="$VERSION" ./build.sh
APP=build/Planner.app
ZIP="build/Planner-$VERSION.zip"

if [ -n "${NOTARY_PROFILE:-}" ]; then
  ditto -c -k --keepParent "$APP" build/notarize.zip
  xcrun notarytool submit build/notarize.zip --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$APP"
  rm -f build/notarize.zip
fi

rm -f "$ZIP"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"
SIGNATURE=$(.build/artifacts/sparkle/Sparkle/bin/sign_update --account planner "$ZIP")
BUILD=$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" "$APP/Contents/Info.plist")
URL="https://github.com/$REPO/releases/download/v$VERSION/Planner-$VERSION.zip"

python3 - "$VERSION" "$BUILD" "$URL" "$SIGNATURE" "$NOTES" <<'PY'
import sys, email.utils
version, build, url, sig, notes = sys.argv[1:6]
item = f"""    <item>
      <title>Version {version}</title>
      <pubDate>{email.utils.formatdate(localtime=True)}</pubDate>
      <sparkle:version>{build}</sparkle:version>
      <sparkle:shortVersionString>{version}</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>15.0</sparkle:minimumSystemVersion>
      <description><![CDATA[{notes}]]></description>
      <enclosure url="{url}" {sig} type="application/octet-stream"/>
    </item>
"""
s = open("appcast.xml").read()
marker = "  </channel>"
anchor = s.find("    <item>")
s = s[:anchor] + item + s[anchor:] if anchor >= 0 else s.replace(marker, item + marker)
open("appcast.xml", "w").write(s)
PY

echo
echo "Ready: $ZIP (build $BUILD); appcast.xml updated."
echo "Publish with:"
echo "  gh release create v$VERSION $ZIP --title \"Planner $VERSION\" --notes \"$NOTES\""
echo "  git commit -am \"Release $VERSION\" && git push"
