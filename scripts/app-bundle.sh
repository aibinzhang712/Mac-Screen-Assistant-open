# Shared by the build, DMG and optional app icon scripts. Source in a short-lived script.
APP_ARCHIVE="$PROJECT_ROOT/build/屏幕助手.zip"
APP_TEMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/.screen-helper.XXXXXXXX")"
trap 'rm -rf "$APP_TEMP_DIR"' EXIT
trap 'exit 1' HUP INT TERM
STAGING_PATH="$APP_TEMP_DIR/content"
APP_PATH="$STAGING_PATH/屏幕助手.app"
mkdir -p "$STAGING_PATH"

unpack_screen_helper() {
    if [[ ! -f "$APP_ARCHIVE" ]]; then
        printf '找不到构建缓存 %s，请先运行 ./scripts/build.sh\n' "$APP_ARCHIVE" >&2
        return 1
    fi
    ditto -x -k "$APP_ARCHIVE" "$STAGING_PATH"
    codesign --verify --deep --strict "$APP_PATH"
    local metadata="$APP_PATH/Contents/Resources/BuildInfo.txt"
    local inputs=""
    if [[ -f "$metadata" ]]; then
        inputs="$(sed -n 's/^inputs=//p' "$metadata")"
    fi
    require_current_inputs "$inputs"
}

# Hash relative paths and contents, including uncommitted build inputs.
screen_helper_fingerprint() (
    cd "$PROJECT_ROOT"
    export LC_ALL=C
    /usr/bin/shasum -a 256 Sources/*.swift Resources/Info.plist Resources/AppIcon.icns \
        Resources/Sounds/{copy-minimal.wav,ATTRIBUTION.md} Resources/安装说明.txt \
        scripts/{app-bundle,build,package}.sh | /usr/bin/shasum -a 256 | awk '{print $1}'
)

require_current_inputs() {
    local recorded="$1"
    local current
    current="$(screen_helper_fingerprint)"
    if [[ -z "$recorded" || "$recorded" != "$current" ]]; then
        printf '构建输入已变化或缓存缺少版本记录，请重新运行 ./scripts/build.sh\n' >&2
        return 1
    fi
}
