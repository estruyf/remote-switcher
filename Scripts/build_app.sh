#!/usr/bin/env bash
#
# Builds "Remote Switcher.app" into ./build.
#
#   ./Scripts/build_app.sh            release build, signed
#   ./Scripts/build_app.sh --install  also copy it to /Applications
#   ./Scripts/build_app.sh --run      also (re)launch it
#
# macOS ties the Accessibility and Screen Recording grants to the app's signature.
# An ad-hoc signature changes with every build, so each rebuild would lose them
# while System Settings still shows the app as allowed. The script therefore signs
# with a certificate from your keychain when there is one (Apple Development first,
# then Developer ID Application). CODESIGN_IDENTITY= overrides the choice.

set -euo pipefail
cd "$(dirname "$0")/.."

APP_NAME="Remote Switcher"
EXECUTABLE="RemoteSwitcher"
BUNDLE_ID="dev.eliostruyf.RemoteSwitcher"
VERSION="${VERSION:-0.1.0}"
BUILD_NUMBER="${BUILD_NUMBER:-$(date +%Y%m%d%H%M)}"

INSTALL=0
RUN=0
for arg in "$@"; do
  case "$arg" in
    --install) INSTALL=1 ;;
    --run) RUN=1 ;;
    *) echo "Unknown option: $arg" >&2; exit 1 ;;
  esac
done

if [ -z "${CODESIGN_IDENTITY:-}" ]; then
  identities="$(security find-identity -v -p codesigning 2>/dev/null || true)"
  CODESIGN_IDENTITY="$(printf '%s\n' "$identities" | sed -n 's/.*"\(Apple Development: [^"]*\)".*/\1/p' | head -1)"
  if [ -z "$CODESIGN_IDENTITY" ]; then
    CODESIGN_IDENTITY="$(printf '%s\n' "$identities" | sed -n 's/.*"\(Developer ID Application: [^"]*\)".*/\1/p' | head -1)"
  fi
fi
IDENTITY="${CODESIGN_IDENTITY:--}"

echo "==> Building $EXECUTABLE (release)"
swift build -c release --product "$EXECUTABLE"
BIN="$(swift build -c release --show-bin-path)/$EXECUTABLE"

# The icon is drawn by Scripts/make-icon.swift; redraw it when the script changed.
if [ ! -f Resources/AppIcon.icns ] || [ Scripts/make-icon.swift -nt Resources/AppIcon.icns ]; then
  echo "==> Drawing the icon"
  rm -rf build/AppIcon.iconset
  swift Scripts/make-icon.swift build/AppIcon.iconset docs/icon.png
  iconutil -c icns build/AppIcon.iconset -o Resources/AppIcon.icns
fi

echo "==> Assembling the bundle"
APP="build/$APP_NAME.app"
CONTENTS="$APP/Contents"
rm -rf "$APP"
mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Resources"
cp "$BIN" "$CONTENTS/MacOS/$EXECUTABLE"
cp Resources/AppIcon.icns "$CONTENTS/Resources/AppIcon.icns"
sed -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD_NUMBER/" Resources/Info.plist > "$CONTENTS/Info.plist"

if [ "$IDENTITY" = "-" ]; then
  echo "==> Signing ad hoc (no certificate found: permissions reset after every rebuild)"
  codesign --force --sign - --identifier "$BUNDLE_ID" "$APP"
else
  echo "==> Signing with $IDENTITY"
  codesign --force --sign "$IDENTITY" "$APP"
fi
codesign --verify --strict "$APP"

if [ "$INSTALL" = 1 ]; then
  echo "==> Installing to /Applications"
  pkill -x "$EXECUTABLE" 2>/dev/null || true
  rm -rf "/Applications/$APP_NAME.app"
  cp -R "$APP" "/Applications/"
  APP="/Applications/$APP_NAME.app"
fi

if [ "$RUN" = 1 ]; then
  pkill -x "$EXECUTABLE" 2>/dev/null || true
  sleep 0.5
  open "$APP"
fi

echo "Done: $APP"
