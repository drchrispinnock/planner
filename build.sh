#!/bin/bash
# Builds Planner.app into ./build.
#   ./build.sh [--install]        --install copies it to /Applications
#   SIGN_IDENTITY="Developer ID Application"   codesign identity (default: ad-hoc "-")
#   VERSION=0.2                   marketing version to stamp (default: Resources/Info.plist)
# The build number is the git commit count, so it always increases.
set -euo pipefail
cd "$(dirname "$0")"
IDENTITY="${SIGN_IDENTITY:--}"
PB=/usr/libexec/PlistBuddy

swift build -c release
BIN=$(swift build -c release --show-bin-path)

APP=build/Planner.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"
cp "$BIN/Planner" "$APP/Contents/MacOS/Planner"
cp Resources/Info.plist "$APP/Contents/Info.plist"
[ -f Resources/AppIcon.icns ] && cp Resources/AppIcon.icns "$APP/Contents/Resources/"
ditto "$BIN/Sparkle.framework" "$APP/Contents/Frameworks/Sparkle.framework"

BUILD=$(git rev-list --count HEAD 2>/dev/null || echo 1)
$PB -c "Set :CFBundleVersion $BUILD" "$APP/Contents/Info.plist"
if [ -n "${VERSION:-}" ]; then
  $PB -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist"
fi

if [ "$IDENTITY" = "-" ]; then
  # Development build: ad-hoc. Sparkle.framework keeps its own signature.
  codesign --force --sign - "$APP" >/dev/null
else
  # Distribution build: Developer ID + hardened runtime on everything, inside out.
  SPK="$APP/Contents/Frameworks/Sparkle.framework/Versions/B"
  SIGN=(codesign --force --timestamp --options runtime --sign "$IDENTITY")
  "${SIGN[@]}" "$SPK/XPCServices/Installer.xpc"
  "${SIGN[@]}" --preserve-metadata=entitlements "$SPK/XPCServices/Downloader.xpc"
  "${SIGN[@]}" "$SPK/Autoupdate"
  "${SIGN[@]}" "$SPK/Updater.app"
  "${SIGN[@]}" "$APP/Contents/Frameworks/Sparkle.framework"
  "${SIGN[@]}" "$APP"
  codesign --verify --deep --strict "$APP"
fi
echo "Built $APP ($($PB -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist") build $BUILD)"

if [[ "${1:-}" == "--install" ]]; then
  rm -rf /Applications/Planner.app
  ditto "$APP" /Applications/Planner.app
  echo "Installed /Applications/Planner.app"
fi
