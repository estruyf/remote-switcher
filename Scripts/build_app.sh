#!/usr/bin/env bash
#
# Builds "Remote Switcher.app" into ./build.
#
#   ./Scripts/build_app.sh             release build for this Mac, signed
#   ./Scripts/build_app.sh --install   also copy it to /Applications
#   ./Scripts/build_app.sh --run       also (re)launch it
#   ./Scripts/build_app.sh --release   universal (Apple silicon + Intel), hardened
#                                      runtime, zipped into ./dist for a GitHub release
#   ./Scripts/build_app.sh --notarize  --release, then notarize with Apple and staple
#
# macOS ties the Accessibility and Screen Recording grants to the app's signature.
# An ad-hoc signature changes with every build, so each rebuild would lose them
# while System Settings still shows the app as allowed. The script therefore signs
# with a certificate from your keychain when there is one (Apple Development first,
# then Developer ID Application). CODESIGN_IDENTITY= overrides the choice.
#
# A release is for other Macs, so it needs a Developer ID Application certificate,
# and to open without a Gatekeeper warning it must be notarized. Store the notary
# credentials once (an app-specific password from account.apple.com):
#
#   xcrun notarytool store-credentials remoteswitcher \
#     --apple-id you@example.com --team-id TEAMID --password <app-specific-password>
#
# NOTARY_PROFILE= picks another stored profile. In CI, set NOTARY_APPLE_ID,
# NOTARY_TEAM_ID and NOTARY_PASSWORD instead.
#
# The version comes from VERSION= (default below).

set -euo pipefail
cd "$(dirname "$0")/.."

APP_NAME="Remote Switcher"
EXECUTABLE="RemoteSwitcher"
BUNDLE_ID="dev.eliostruyf.RemoteSwitcher"
VERSION="${VERSION:-0.3.6}"
BUILD_NUMBER="${BUILD_NUMBER:-$(date +%Y%m%d%H%M)}"
NOTARY_PROFILE="${NOTARY_PROFILE:-remoteswitcher}"
DIST="dist"

INSTALL=0
RUN=0
RELEASE=0
NOTARIZE=0
for arg in "$@"; do
  case "$arg" in
    --install) INSTALL=1 ;;
    --run) RUN=1 ;;
    --release) RELEASE=1 ;;
    --notarize) RELEASE=1; NOTARIZE=1 ;;
    *) echo "Unknown option: $arg" >&2; exit 1 ;;
  esac
done

identities="$(security find-identity -v -p codesigning 2>/dev/null || true)"
developer_id="$(printf '%s\n' "$identities" | sed -n 's/.*"\(Developer ID Application: [^"]*\)".*/\1/p' | head -1)"
if [ -z "${CODESIGN_IDENTITY:-}" ]; then
  if [ "$RELEASE" = 1 ]; then
    CODESIGN_IDENTITY="$developer_id"
  else
    CODESIGN_IDENTITY="$(printf '%s\n' "$identities" | sed -n 's/.*"\(Apple Development: [^"]*\)".*/\1/p' | head -1)"
    CODESIGN_IDENTITY="${CODESIGN_IDENTITY:-$developer_id}"
  fi
fi
IDENTITY="${CODESIGN_IDENTITY:--}"
if [ "$RELEASE" = 1 ] && [[ "$IDENTITY" != "Developer ID Application:"* ]]; then
  echo "A release needs a Developer ID Application certificate (set CODESIGN_IDENTITY)." >&2
  exit 1
fi

# A renewed certificate has the same name as the old one, and codesign refuses a name
# that matches two. Sign with the hash of the one that's valid longest.
SIGN_WITH="$IDENTITY"
latest=0
for hash in $(printf '%s\n' "$identities" | grep -F "\"$IDENTITY\"" | awk '{print $2}' | sort -u); do
  ends="$(security find-certificate -a -c "$IDENTITY" -Z -p | awk -v h="$hash" '/^SHA-1 hash:/{on=($3==h)} on && !/^SHA-/' \
    | /usr/bin/openssl x509 -noout -enddate | cut -d= -f2)"
  ends="$(LC_ALL=C date -j -u -f '%b %e %T %Y GMT' "$ends" +%s)"
  if [ "$ends" -gt "$latest" ]; then latest="$ends"; SIGN_WITH="$hash"; fi
done

if [ "$RELEASE" = 1 ]; then
  # Asking SwiftPM for both slices at once (--arch arm64 --arch x86_64) writes the
  # same intermediate files twice and fails; each slice gets its own scratch path
  # and lipo joins them.
  echo "==> Building $EXECUTABLE $VERSION (universal)"
  SLICES=()
  for arch in arm64 x86_64; do
    echo "--> $arch"
    swift build -c release --arch "$arch" --scratch-path ".build/$arch" --product "$EXECUTABLE"
    SLICES+=("$(swift build -c release --arch "$arch" --scratch-path ".build/$arch" --show-bin-path)/$EXECUTABLE")
  done
  mkdir -p build
  BIN="build/$EXECUTABLE-universal"
  lipo -create -output "$BIN" "${SLICES[@]}"
else
  echo "==> Building $EXECUTABLE (release)"
  swift build -c release --product "$EXECUTABLE"
  BIN="$(swift build -c release --show-bin-path)/$EXECUTABLE"
fi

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
chmod +x "$CONTENTS/MacOS/$EXECUTABLE"
cp Resources/AppIcon.icns "$CONTENTS/Resources/AppIcon.icns"
sed -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD_NUMBER/" Resources/Info.plist > "$CONTENTS/Info.plist"
printf 'APPL????' > "$CONTENTS/PkgInfo"

if [ "$IDENTITY" = "-" ]; then
  echo "==> Signing ad hoc (no certificate found: permissions reset after every rebuild)"
  codesign --force --sign - --identifier "$BUNDLE_ID" "$APP"
elif [ "$RELEASE" = 1 ]; then
  # Notarization requires the hardened runtime and a secure timestamp. The app
  # needs no entitlements: Accessibility, Screen Recording and Local Network are
  # permissions the user grants, not entitlements.
  echo "==> Signing with $IDENTITY (hardened runtime)"
  codesign --force --timestamp --options runtime --sign "$SIGN_WITH" "$APP"
else
  echo "==> Signing with $IDENTITY"
  codesign --force --sign "$SIGN_WITH" "$APP"
fi
codesign --verify --strict "$APP"

if [ "$RELEASE" = 1 ]; then
  ZIP="$DIST/Remote-Switcher-$VERSION.zip"
  mkdir -p "$DIST"
  rm -f "$ZIP"
  ditto -c -k --keepParent "$APP" "$ZIP"

  if [ "$NOTARIZE" = 1 ]; then
    echo "==> Submitting to Apple for notarization (this takes a few minutes)"
    if [ -n "${NOTARY_APPLE_ID:-}" ] && [ -n "${NOTARY_TEAM_ID:-}" ] && [ -n "${NOTARY_PASSWORD:-}" ]; then
      xcrun notarytool submit "$ZIP" --apple-id "$NOTARY_APPLE_ID" --team-id "$NOTARY_TEAM_ID" \
        --password "$NOTARY_PASSWORD" --wait
    else
      xcrun notarytool submit "$ZIP" --keychain-profile "$NOTARY_PROFILE" --wait
    fi
    # The ticket is stapled to the app, so the zip is made again afterwards.
    echo "==> Stapling the ticket"
    xcrun stapler staple "$APP"
    rm -f "$ZIP"
    ditto -c -k --keepParent "$APP" "$ZIP"
    spctl --assess --type execute --verbose "$APP"
  fi
  echo "==> $ZIP"
fi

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
