<div align="center">

<img src="docs/assets/app-icon.png" width="112" height="112" alt="Mac Screen Assistant App Icon" />

# Mac Screen Assistant · 屏幕助手

**A pure native Swift + AppKit / SwiftUI screen & display assistant for Apple Silicon Macs — zero third-party dependencies.**

[简体中文](README.md) | English

[![Release](https://img.shields.io/github/v/release/aibinzhang712/Mac-Screen-Assistant-open?style=flat-square&color=007AFF)](https://github.com/aibinzhang712/Mac-Screen-Assistant-open/releases/latest)
[![Unit Tests](https://github.com/aibinzhang712/Mac-Screen-Assistant-open/actions/workflows/test.yml/badge.svg)](https://github.com/aibinzhang712/Mac-Screen-Assistant-open/actions/workflows/test.yml)
[![License: MIT](https://img.shields.io/github/license/aibinzhang712/Mac-Screen-Assistant-open?style=flat-square)](LICENSE)
[![Platform](https://img.shields.io/badge/Platform-macOS%2027%2B%20%7C%20Apple%20Silicon-black?style=flat-square&logo=apple)](https://github.com/aibinzhang712/Mac-Screen-Assistant-open/releases/latest)
[![Swift](https://img.shields.io/badge/Swift-6%20%7C%20AppKit%20%2B%20SwiftUI-F05138?style=flat-square&logo=swift&logoColor=white)](Sources/main.swift)
[![Zero Dependencies](https://img.shields.io/badge/Dependencies-Zero-34C759?style=flat-square)](#architecture--technical-notes)

</div>

---

## Overview

**Mac Screen Assistant** is a lightweight, native macOS display and screen utility built exclusively for Apple Silicon Macs using pure Swift (`swiftc`, AppKit, and SwiftUI) with **zero external dependencies**.

It brings scattered macOS display controls and everyday screen utilities into one cohesive native experience — featuring **1/64 fine brightness steps**, **external monitor DDC/CI hardware dimming**, **one-click Theater Mode with automatic media player fullscreen detection**, **system Dark Mode**, **timed Keep Awake**, **`⌘ ↩` window maximization**, and an **anti-accidental-touch Screen Cleaning Mode**.

---

## Changes in 1.1.8 (build 13)

Build 13 fixes an issue where `⌘ ↩` could fail to maximize the active window when the system focused-app query returned unavailable. The assistant verifies that the app at key-press time is still frontmost and that focus remains on the same window; switching apps or windows cancels the action, while already-maximized or native fullscreen windows remain unchanged.

Build 12 uses a single view per quick panel for measurement and display, refreshes only brightness rows that changed across all three panels, coalesces rapid redundant updates, and preserves exact inputs and the last adjusted value. Tab transitions keep their animation while skipping transitions when hidden. Player window queries pause while displays sleep, still tracking player exits and rechecking on wake.

Build 11 reduces background overhead. The Settings window is created on first open, and both quick panels pause refreshes while hidden and release temporary views after ~20 seconds idle. Standard keyboard monitoring enters low-frequency checks while manual rechecks and wake events remain immediate. Player automation updates on process changes, and continuous external brightness drags coalesce redundant hardware writes.

Theater Mode tracks recovery by setting. External brightness controls distinguish between displays and track pending hardware changes. You can exclude apps from the window shortcut. The desktop panel switches to one column on narrow screens, and long panels scroll. Development repository updates and public releases follow separate schedules. See [GitHub Releases](https://github.com/aibinzhang712/Mac-Screen-Assistant-open/releases/latest) for published versions and downloads.

## Screenshots

<div align="center">
  <img src="docs/assets/desktop-control-center.jpg" width="100%" alt="Centered Desktop Control Center" />
  <br />
  <sub><b>Centered Desktop Control Center</b> · Bento glass two-column layout, external DDC badge & 1/64 fine sliders</sub>
</div>

<br />

<table>
  <tr>
    <td align="center" width="50%">
      <img src="docs/assets/menubar-popover.jpg" width="100%" alt="Menu Bar Popover" />
      <br />
      <sub><b>Menu Bar Control Center Popover</b> · Compact quick sliders & toggles</sub>
    </td>
    <td align="center" width="50%">
      <img src="docs/assets/settings-window.jpg" width="100%" alt="Three-Tab Native Settings Window" />
      <br />
      <sub><b>Three-Tab Native Settings Window</b> · Display, Theater & Tools</sub>
    </td>
  </tr>
</table>

---

## Features

### 1. Three Native Entry Points
- **Centered Desktop Control Center**: Bento-style translucent glass control center triggered on launch or by clicking the Dock icon; dismiss effortlessly with `Esc` or an outside click.
- **Menu Bar Control Center Popover**: Left-click the menu bar icon for quick access, right-click for a context menu, or hide the menu bar icon while automatically preserving the Dock icon when the main window is closed.
- **Three-Tab Native Settings Window**: Cleanly grouped into **Display & Brightness**, **Theater & Scenes**, and **Tools & General**, sized cleanly above the Dock with full light/dark appearance adaptation.

### 2. 1/64 Fine Brightness & Multi-Display DDC/CI Control
- **1/64 Fine Brightness Keys**: Intercepts hardware brightness keys on built-in displays and applies `Option + Shift` fine steps while keeping the native macOS HUD.
- **Per-Display Routing & External DDC/CI**:
  - Brightness keys target the screen under the pointer at key-down. Holding the key while crossing screens keeps the original target. A small HUD shows external display adjustments.
  - The app uses Apple Silicon `IOAVService` for hardware DDC/CI (VCP `0x10`). It skips hardware writes if the control channel is ambiguous. When software gamma dimming is available, it saves the previous curve and attempts to undo its own changes when returning to hardware control or quitting normally.
- **Scroll & Trackpad Hover Dimming**: Hover over any display brightness or keyboard backlight slider and scroll with a mouse wheel or two-finger trackpad gesture to fine-tune without dragging.
- **Keyboard Backlight Control**: Adjust keyboard brightness and toggle between **`[ Auto | Manual ]`** modes with gentle status feedback when ambient light disables the backlight.

### 3. One-Click Theater Mode & Fullscreen Player Automation
- **Theater Mode** saves a local snapshot and adjusts up to seven settings, depending on device support.
  1. **Dark Mode** → On
  2. **True Tone** → Off
  3. **Auto-Brightness** → Off
  4. **Night Shift** → Off
  5. **Keyboard Backlight** → Manual `0%`
  6. **Menu Bar Visibility** → Fullscreen Only
  7. **Keep Awake** → On (Indefinite)
- **Automatic Fullscreen Media Player Trigger (Toggleable)**: Automatically engages Theater Mode when supported players enter fullscreen — including **Apple TV, QuickTime Player, IINA, Infuse, VLC, Movist / Movist Pro, mpv, VidHub, SenPlayer, OmniPlayer, Elmedia Player, Kodi, Jellyfin Media Player, Plex**, plus **Tencent Video, iQIYI, Youku, Bilibili, Mango TV, and Filmly**. Switching Spaces or browsing episodes in a window preserves Theater Mode. Automatic sessions end when all linked players quit or you disable automation. Manually started sessions remain under your control.
- **Recovery** rechecks player sessions on launch. On exit, the app restores settings it changed, including automatic appearance when the original policy was known. Pending items remain in the snapshot. Once the device is available, click the Theater Mode switch again to retry. For a legacy snapshot, confirm the appearance policy in System Settings. The app skips indefinite Keep Awake when the session origin is unknown.

### 4. Native Display Controls & Dark Mode
- **Dark Mode** uses `SkyLight` first. If this fails or the interface is unavailable, the app may call System Events through `osascript`, which can prompt for Automation permission.
- **Auto-Brightness** prefers the built-in display. If unavailable, the app adjusts an external display only when it can identify a single eligible target.
- **Display Mirroring** defaults to the system's main display as the source. The settings window shows the source and destinations. Hover over the quick control to see the same details. In mixed layouts, disabling mirroring affects only the indicated group.
- **Other controls** include True Tone, Night Shift, and menu bar visibility (always visible, hidden in fullscreen, or automatically hidden).

### 5. Power, Window & Screen Utilities
- **Keep Awake (with Timer)**: Prevents display and system sleep via `IOPMAssertion` with **Indefinite / 30 min / 1 hr / 2 hr** presets and live countdown.
- **Quick Window Maximize** fills the usable area of the current screen when you press `⌘ ↩`. A successful change shows a brief confirmation and plays a soft sound. Pressing again leaves the window in place without repeating the confirmation. To preserve an app’s own shortcut, choose it under Tools & General → Window Maximize → Exclude Apps.
- **Screen Cleaning Mode**: Fullscreen black/white solid overlay (making dust and smudges easy to spot), blocks keyboard input, auto-hides the cursor and HUD after 3 seconds of mouse inactivity, and requires a ~0.8s press-and-hold on the exit button to prevent accidental wipes.
- **Sleep Displays Immediately** requests display sleep. Move the pointer or press a key to wake the display. Your Mac still follows its power settings and may suspend background work.
- **Login Startup & Single Instance** uses a per-user LaunchAgent and a file lock. Enable login startup from the installed copy in Applications. Background login skips the quick panel and the Accessibility permission prompt.

---

## Download & Installation

### 1. Install via DMG
Download the latest Apple Silicon DMG installer from [GitHub Releases](https://github.com/aibinzhang712/Mac-Screen-Assistant-open/releases/latest):

1. Quit any running older version of the app.
2. Open the DMG and drag **屏幕助手.app** into **Applications**.
3. Eject the disk image and launch **屏幕助手** from **Applications**.

> [!NOTE]
> **Ad-Hoc Signing & Gatekeeper**
> The default build uses a local ad-hoc signature and has no Apple notarization. Compare the DMG’s SHA-256 with the release page when provided.
> - For an unidentified developer warning, use **System Settings → Privacy & Security → Open Anyway** only if you trust the source and have confirmed the app is intact.
> - If the app is damaged, modified, or flagged as harmful, or the checksum differs, stop installation and obtain a fresh copy from a trusted source. See [Apple’s guide to safely opening apps](https://support.apple.com/zh-cn/102445).

### 2. Permissions

| Permission | Features | Without permission |
| --- | --- | --- |
| Usually none | Sliders, DDC/CI, True Tone, Night Shift, Auto-Brightness, mirroring, menu bar, Keep Awake, display sleep, login startup | Availability depends on hardware, system APIs, and installation location |
| Accessibility | Brightness keys, cleaning keyboard lock, `⌘ ↩` window maximization, and player fullscreen detection | The first three are unavailable. Fullscreen detection can still use window geometry with lower confidence |
| Automation | System Events fallback for Dark Mode | The primary SkyLight path can still work. The fallback may fail |

After replacing an ad-hoc signed build, you may need to remove its old entry under **System Settings → Privacy & Security → Accessibility** and add the installed copy again.

---

## Requirements

- **Architecture**: Apple Silicon Mac (`arm64`)
- **OS**: macOS 27.0 or later
- **Building from Source**: Xcode Command Line Tools (`swiftc`)

---

## Build, Test & Package from Source

```bash
# 1. Clone the repository
git clone https://github.com/aibinzhang712/Mac-Screen-Assistant-open.git
cd Mac-Screen-Assistant-open

# 2. Build, sign, and cache build/屏幕助手.zip
./scripts/build.sh

# 3. Package and verify dist/屏幕助手-macOS-AppleSilicon.dmg
./scripts/package.sh --skip-build
```

Running `./scripts/package.sh` alone builds and packages in one step. Install from the DMG, eject it, and launch from Applications. Temporary app bundles are removed after packaging.

The bundled `Contents/Resources/BuildInfo.txt` records `baseCommit`, `inputs`, `target`, `version`, and `build`. Packaging rejects stale caches with `--skip-build` and prints the DMG’s SHA-256 on completion.

The published 1.1.8 (build 13) DMG SHA-256 is `c843dc07a32a6af9a3a95478d83e2c266cad74aec176e2ef9a6843aab3b8e853`. If you repackage locally, use the newly printed digest.

Run tests only when explicitly requested, within the selected scope. The workflow is manual (`workflow_dispatch`). Test outputs use a temporary directory. Icon checks use the ZIP cache.

```bash
./scripts/test.sh --suite startup  # One of nine suites
./scripts/test.sh                  # All nine suites
./scripts/test.sh --app-icon-only  # Runtime icon only
./scripts/test.sh --with-app-icon  # All nine suites and runtime icon
```

---

## Architecture & Technical Notes

```text
Mac-Screen-Assistant-open/
├── Sources/
│   ├── main.swift                       # App entry point, shared state and window lifecycle
│   ├── AppMenus.swift                   # Application and status item menus
│   ├── KeyboardMonitor.swift            # Permissions, event taps and key routing
│   ├── CleaningSession.swift            # Cleaning overlays and cursor recovery
│   ├── AppTheaterModeEnvironment.swift  # System controls used by Theater Mode
│   ├── DesktopControlCenterView.swift   # Centered Bento glass Control Center panel
│   ├── MenuBarPopoverView.swift         # Menu bar popover Control Center
│   ├── SettingsView.swift               # 3-tab native grouped Settings window
│   ├── CleaningOverlayView.swift        # Fullscreen cleaning overlay & hold-to-exit button
│   ├── ExternalBrightnessHUD.swift      # External display glass brightness HUD
│   ├── DesignTokens.swift               # Unified colors, typography, radii, motion & layout tokens
│   ├── DisplayBrightness.swift          # Multi-display routing, IOAVService DDC/CI & Gamma fallback
│   ├── DisplayFeatures.swift            # Auto-Brightness, True Tone, Night Shift, Keyboard, Mirror, Menu Bar
│   ├── AppearanceManager.swift          # System appearance switching & observation
│   ├── TheaterMode.swift                # Theater Mode snapshot, recovery & retries
│   ├── PlayerFullScreenMonitor.swift    # Media player detection & fullscreen lifecycle tracking
│   ├── WindowMaximizeShortcut.swift     # ⌘↩ focus checks, window maximization & exclusions
│   ├── WindowMaximizeFeedback.swift     # On-screen and audio confirmation
│   ├── KeepAwake.swift                  # IOPMAssertion keep-awake & countdown timer
│   ├── StartupManager.swift             # LaunchAgent auto-start & path self-healing
│   ├── SingleInstance.swift             # File-lock single-instance guard
│   └── AppIcon.swift                    # Runtime Dock icon rendering & test hook
├── Resources/                           # Info.plist, AppIcon.icns, installer notes
├── scripts/                             # build.sh, test.sh, package.sh
├── tests/                               # 9 standalone unit test suites
├── LICENSE                              # MIT License
├── CHANGELOG.md                         # Release history
├── CONTRIBUTING.md                      # Contribution & compiler constraints guide
└── SECURITY.md                          # Security & privacy policy
```

### Technical Notes
- **Zero External Dependencies**: Compiled directly with `swiftc` against system frameworks (`AppKit`, `SwiftUI`, `IOKit`, `CoreGraphics`, `ApplicationServices`).
- **Dynamic Symbol Loading**: Where macOS lacks public high-level APIs, the app loads system symbols dynamically via `dlopen` / `dlsym`:
  - `DisplayServices.framework`: Display brightness and Auto-Brightness control
  - `CoreBrightness.framework`: True Tone, Night Shift, and keyboard backlight control
  - `SkyLight.framework`: Instant global Light/Dark appearance switching and menu bar visibility
  - `IOKit` (`IOAVService`): Hardware DDC/CI I2C communication on Apple Silicon

---

## Privacy

- **100% Local**: All controls, state snapshots, and event monitoring run locally on your Mac.
- **Zero Network Access**: No telemetry, analytics, crash reporting, or outbound network connections.
- **Local Storage Only**: Preferences, shortcut exclusions, Theater Mode snapshots, and player session information use `UserDefaults`. The instance lock lives in the user cache. Login startup uses `~/Library/LaunchAgents`.

---

## Contributing

Bug reports, monitor compatibility feedback, and Pull Requests are very welcome! Please read [CONTRIBUTING.md](CONTRIBUTING.md) before submitting a PR. Report actual build and test results, including any steps skipped.

---

## License

Licensed under the [MIT License](LICENSE).
