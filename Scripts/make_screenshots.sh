#!/usr/bin/env bash
#
# Renders the README screenshots into docs/screenshots.
#
#   ./Scripts/make_screenshots.sh [output-dir]
#
# The bar in them is the app's real view, showing made-up remotes; the desktop
# and the remote windows around it are drawn. Nothing on your screen is captured.

set -euo pipefail
cd "$(dirname "$0")/.."

OUT="${1:-docs/screenshots}"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# Everything but the app's entry point, which would clash with the renderer's own.
SOURCES=$(find Sources/RemoteSwitcher -name '*.swift' ! -name 'main.swift')

# shellcheck disable=SC2086
swiftc -O -o "$WORK/screenshots" $SOURCES Scripts/Screenshots/main.swift 2>&1 | grep -v 'search path' || true
"$WORK/screenshots" "$OUT"

# Rendered at 2x (3200 px); 2000 px is still sharp in a README and a third the size.
for png in "$OUT"/*.png; do sips -Z 2000 "$png" >/dev/null; done
echo "Screenshots in $OUT"
