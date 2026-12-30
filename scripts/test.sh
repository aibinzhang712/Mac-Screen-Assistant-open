#!/bin/bash
set -euo pipefail

PROJECT_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$PROJECT_ROOT/scripts/app-bundle.sh"
BUILD_DIR="$APP_TEMP_DIR"

run_app_icon_check() (
    unpack_screen_helper
    printf '==> Running runtime app icon check\n'
    "$APP_PATH/Contents/MacOS/NativeBrightness" --test-app-icon "$BUILD_DIR/runtime-icon.tiff"
)

if [[ "$#" -eq 1 && "$1" == "--app-icon-only" ]]; then
    run_app_icon_check
    exit 0
fi

WITH_APP_ICON=0
SUITE=all
while [[ "$#" -gt 0 ]]; do
    case "$1" in
        --with-app-icon) WITH_APP_ICON=1 ;;
        --suite)
            if [[ "$#" -lt 2 ]]; then printf 'Missing suite name\n' >&2; exit 1; fi
            shift
            SUITE="$1"
            ;;
        *) printf 'Unknown option: %s\n' "$1" >&2; exit 1 ;;
    esac
    shift
done

MATCHED=0
run_test() {
    local name="$1"
    shift
    if [[ "$SUITE" != all && "$SUITE" != "$name" ]]; then return 0; fi
    MATCHED=1
    local out="$BUILD_DIR/test-$name"
    printf '==> Running test suite: %s\n' "$name"
    swiftc "$@" -o "$out"
    "$out"
}

run_test "startup" "$PROJECT_ROOT/Sources/StartupManager.swift" "$PROJECT_ROOT/tests/main.swift"
run_test "single-instance" "$PROJECT_ROOT/Sources/SingleInstance.swift" "$PROJECT_ROOT/tests/single-instance/main.swift"
run_test "appearance" "$PROJECT_ROOT/Sources/AppearanceManager.swift" "$PROJECT_ROOT/tests/appearance/main.swift"
run_test "keep-awake" "$PROJECT_ROOT/Sources/KeepAwake.swift" "$PROJECT_ROOT/tests/keep-awake/main.swift"
run_test "display-brightness" "$PROJECT_ROOT/Sources/DisplayBrightness.swift" "$PROJECT_ROOT/tests/display-brightness/main.swift"
run_test "display-features" "$PROJECT_ROOT/Sources/DisplayFeatures.swift" "$PROJECT_ROOT/tests/display-features/main.swift"
run_test "window-maximize" "$PROJECT_ROOT/Sources/WindowMaximizeShortcut.swift" "$PROJECT_ROOT/tests/window-maximize/main.swift"
run_test "theater-mode" "$PROJECT_ROOT/Sources/DisplayFeatures.swift" "$PROJECT_ROOT/Sources/TheaterMode.swift" "$PROJECT_ROOT/tests/theater-mode/main.swift"
run_test "player-fullscreen" "$PROJECT_ROOT/Sources/PlayerFullScreenMonitor.swift" "$PROJECT_ROOT/tests/player-fullscreen/main.swift"

if [[ "$MATCHED" -eq 0 ]]; then
    printf 'Unknown suite: %s\n' "$SUITE" >&2
    exit 1
fi
if [[ "$WITH_APP_ICON" -eq 1 ]]; then
    run_app_icon_check
fi

printf 'All requested tests passed.\n'
