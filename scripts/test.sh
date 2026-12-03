#!/bin/bash
set -euo pipefail

PROJECT_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUILD_DIR="$PROJECT_ROOT/build"
mkdir -p "$BUILD_DIR"

WITH_APP_ICON=0
for arg in "$@"; do
    case "$arg" in
        --with-app-icon)
            WITH_APP_ICON=1
            ;;
        *)
            printf 'Unknown option: %s\n' "$arg" >&2
            exit 1
            ;;
    esac
done

run_test() {
    local name="$1"
    shift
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

if [[ "$WITH_APP_ICON" -eq 1 ]]; then
    APP_BIN="$BUILD_DIR/屏幕助手.app/Contents/MacOS/NativeBrightness"
    if [[ ! -x "$APP_BIN" ]]; then
        printf 'App binary not found at %s. Run ./scripts/build.sh first.\n' "$APP_BIN" >&2
        exit 1
    fi
    printf '==> Running runtime app icon check\n'
    "$APP_BIN" --test-app-icon "$BUILD_DIR/runtime-icon.tiff"
fi

printf 'All requested tests passed.\n'
