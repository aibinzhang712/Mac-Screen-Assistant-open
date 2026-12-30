#!/bin/bash
set -euo pipefail
PROJECT_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
if [[ "${1:-}" != "--skip-build" ]]; then
    "$PROJECT_ROOT/scripts/build.sh"
fi
source "$PROJECT_ROOT/scripts/app-bundle.sh"
unpack_screen_helper
DIST_PATH="$PROJECT_ROOT/dist"
mkdir -p "$DIST_PATH"

ln -s /Applications "$STAGING_PATH/Applications"
cp "$PROJECT_ROOT/Resources/安装说明.txt" "$STAGING_PATH/安装说明.txt"

DMG_NAME="屏幕助手-macOS-AppleSilicon.dmg"
hdiutil create -volname "屏幕助手安装" -fs HFS+ -srcfolder "$STAGING_PATH" -format UDZO "$APP_TEMP_DIR/$DMG_NAME"
hdiutil verify "$APP_TEMP_DIR/$DMG_NAME"
require_current_inputs "$(sed -n 's/^inputs=//p' "$APP_PATH/Contents/Resources/BuildInfo.txt")"
mv -f "$APP_TEMP_DIR/$DMG_NAME" "$DIST_PATH/$DMG_NAME"
printf '安装包已更新 %s\n' "$DIST_PATH/$DMG_NAME"
/usr/bin/shasum -a 256 "$DIST_PATH/$DMG_NAME"
