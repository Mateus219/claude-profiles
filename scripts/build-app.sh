#!/bin/bash
# Builds "Claude Profiles.app" and a zip of it into ./build
#
#   ./scripts/build-app.sh                 universal (Apple silicon + Intel), needs Xcode
#   UNIVERSAL=0 ./scripts/build-app.sh     this Mac's architecture only (Command Line Tools are enough)
#   VERSION=1.2.0 ./scripts/build-app.sh   set the version shown in Finder / About
set -euo pipefail

cd "$(dirname "$0")/.."

VERSION="${VERSION:-0.0.0}"
BUILD_NUMBER="${BUILD_NUMBER:-1}"
APP_NAME="Claude Profiles"
OUT="build"
APP="$OUT/$APP_NAME.app"

if [[ "${UNIVERSAL:-1}" == "1" ]]; then
  ARCH_FLAGS=(--arch arm64 --arch x86_64)
else
  ARCH_FLAGS=()
fi

echo "==> Building ($VERSION)"
swift build -c release ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"}
BIN_DIR="$(swift build -c release ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"} --show-bin-path)"

echo "==> Assembling $APP"
rm -rf "$OUT"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/ClaudeProfiles" "$APP/Contents/MacOS/ClaudeProfiles"
echo "==> Icon"
ICONSET="$OUT/AppIcon.iconset"
mkdir -p "$ICONSET"
for size in 16 32 128 256 512; do
  sips -z $size $size Resources/AppIcon.png --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
  sips -z $((size * 2)) $((size * 2)) Resources/AppIcon.png --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
rm -rf "$ICONSET"

sed -e "s/__VERSION__/$VERSION/g" -e "s/__BUILD__/$BUILD_NUMBER/g" Resources/Info.plist > "$APP/Contents/Info.plist"
plutil -lint "$APP/Contents/Info.plist" >/dev/null

echo "==> Signing (ad-hoc)"
codesign --force --deep --sign - "$APP"
codesign --verify --deep --strict "$APP"

echo "==> Zipping"
ZIP="ClaudeProfiles-$VERSION.zip"
(cd "$OUT" && ditto -c -k --keepParent "$APP_NAME.app" "$ZIP")

echo "Done: $OUT/$ZIP"
