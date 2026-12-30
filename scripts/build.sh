#!/bin/bash
set -euo pipefail
PROJECT_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$PROJECT_ROOT/scripts/app-bundle.sh"
INPUTS="$(screen_helper_fingerprint)"
BASE_COMMIT="$(git -C "$PROJECT_ROOT" rev-parse --verify HEAD 2>/dev/null || printf 'source-archive')"
PLIST="$PROJECT_ROOT/Resources/Info.plist"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PLIST")"
BUILD_NUMBER="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$PLIST")"
TARGET="arm64-apple-macos$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' "$PLIST")"
mkdir -p "$PROJECT_ROOT/build"
mkdir -p "$APP_PATH/Contents/MacOS" "$APP_PATH/Contents/Resources"
cp "$PROJECT_ROOT/Resources/Info.plist" "$APP_PATH/Contents/Info.plist"
cp "$PROJECT_ROOT/Resources/AppIcon.icns" "$APP_PATH/Contents/Resources/HeliumAppIcon.icns"
mkdir -p "$APP_PATH/Contents/Resources/Sounds"
cp "$PROJECT_ROOT/Resources/Sounds/"{copy-minimal.wav,ATTRIBUTION.md} "$APP_PATH/Contents/Resources/Sounds/"
cat > "$APP_PATH/Contents/Resources/BuildInfo.txt" <<EOF
version=$VERSION
build=$BUILD_NUMBER
baseCommit=$BASE_COMMIT
inputs=$INPUTS
target=$TARGET
EOF
printf '构建 %s (%s) %s\n输入摘要 %s\n' "$VERSION" "$BUILD_NUMBER" "$TARGET" "$INPUTS"
swiftc -O -target "$TARGET" "$PROJECT_ROOT"/Sources/*.swift -o "$APP_PATH/Contents/MacOS/NativeBrightness"
codesign --force --deep --sign - "$APP_PATH"
codesign --verify --deep --strict "$APP_PATH"
ditto -c -k --sequesterRsrc --keepParent "$APP_PATH" "$APP_TEMP_DIR/屏幕助手.zip"
require_current_inputs "$INPUTS"
mv -f "$APP_TEMP_DIR/屏幕助手.zip" "$APP_ARCHIVE"
printf '构建缓存已更新 %s\n' "$APP_ARCHIVE"
