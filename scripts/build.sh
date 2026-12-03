#!/bin/bash
set -euo pipefail
PROJECT_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_PATH="$PROJECT_ROOT/build/屏幕助手.app"
mkdir -p "$APP_PATH/Contents/MacOS" "$APP_PATH/Contents/Resources"
cp "$PROJECT_ROOT/Resources/Info.plist" "$APP_PATH/Contents/Info.plist"
# Use a new resource identity for the changed artwork; remove the obsolete output only.
rm -f "$APP_PATH/Contents/Resources/AppIcon.icns"
cp "$PROJECT_ROOT/Resources/AppIcon.icns" "$APP_PATH/Contents/Resources/HeliumAppIcon.icns"
swiftc -O "$PROJECT_ROOT"/Sources/*.swift -o "$APP_PATH/Contents/MacOS/NativeBrightness"
codesign --force --deep --sign - "$APP_PATH"
codesign --verify --deep --strict "$APP_PATH"
printf '构建完成：%s\n' "$APP_PATH"
