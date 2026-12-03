#!/bin/bash
set -euo pipefail
PROJECT_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
if [[ "${1:-}" != "--skip-build" ]]; then
    "$PROJECT_ROOT/scripts/build.sh"
fi
APP_PATH="$PROJECT_ROOT/build/屏幕助手.app"
DIST_PATH="$PROJECT_ROOT/dist"
mkdir -p "$DIST_PATH"
STAGING_PATH="$(mktemp -d "$PROJECT_ROOT/build/dmg-stage.XXXXXX")"
trap 'rm -rf "$STAGING_PATH"' EXIT

ditto "$APP_PATH" "$STAGING_PATH/屏幕助手.app"
ln -s /Applications "$STAGING_PATH/Applications"
cp "$PROJECT_ROOT/Resources/安装说明.txt" "$STAGING_PATH/安装说明.txt"
codesign --verify --deep --strict "$STAGING_PATH/屏幕助手.app"

hdiutil create -ov -volname "屏幕助手安装" -fs HFS+ -srcfolder "$STAGING_PATH" -format UDZO "$DIST_PATH/屏幕助手-macOS-AppleSilicon.dmg"
hdiutil verify "$DIST_PATH/屏幕助手-macOS-AppleSilicon.dmg"
printf '安装包完成：%s\n' "$DIST_PATH/屏幕助手-macOS-AppleSilicon.dmg"
