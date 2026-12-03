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

It brings scattered macOS display controls and everyday screen utilities into one cohesive native experience — featuring **1/64 fine brightness steps**, **external monitor DDC/CI hardware dimming**, **one-click Theater Mode with automatic media player fullscreen detection**, **permission-free instant Dark Mode**, **timed Keep Awake**, **`⌘ ↩` window maximize/restore**, and an **anti-accidental-touch Screen Cleaning Mode**.

---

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
  - When your pointer is on an external display, brightness keys adjust only that monitor and show a compact glass HUD at the bottom of that screen.
  - Uses Apple Silicon `IOAVService` DDC/CI (VCP `0x10`) for hardware backlight control, and seamlessly falls back to `CGSetDisplayTransferByFormula` gamma dimming on unsupported displays (automatically restoring color tables on quit).
- **Scroll & Trackpad Hover Dimming**: Hover over any display brightness or keyboard backlight slider and scroll with a mouse wheel or two-finger trackpad gesture to fine-tune without dragging.
- **Keyboard Backlight Control**: Adjust keyboard brightness and toggle between **`[ Auto | Manual ]`** modes with gentle status feedback when ambient light disables the backlight.

### 3. One-Click Theater Mode & Fullscreen Player Automation
- **One-Click Theater Mode (7-Setting Snapshot & Full Restore)**: Persists your current display/system state before switching into a distraction-free viewing environment, and restores every setting cleanly when turned off:
  1. **Dark Mode** → On
  2. **True Tone** → Off
  3. **Auto-Brightness** → Off
  4. **Night Shift** → Off
  5. **Keyboard Backlight** → Manual `0%`
  6. **Menu Bar Visibility** → Fullscreen Only
  7. **Keep Awake** → On (Indefinite)
- **Automatic Fullscreen Media Player Trigger (Toggleable)**: Automatically engages Theater Mode when supported players enter fullscreen — including **Apple TV, QuickTime Player, IINA, Infuse, VLC, Movist / Movist Pro, mpv, VidHub, SenPlayer, OmniPlayer, Elmedia Player, Kodi, Jellyfin Media Player, Plex**, plus **Tencent Video, iQIYI, Youku, Bilibili, Mango TV, and Filmly**. Stays active while switching Spaces or temporarily browsing episode lists, restores only after quitting the player or manually disabling Theater Mode, and never misfires on chat/conferencing apps.

### 4. Native Display Toggles & Instant Dark Mode
- **Permission-Free Instant Dark Mode**: Uses `SkyLight` theme APIs to toggle macOS Light/Dark mode instantaneously without triggering `osascript` Automation prompts.
- **Unified Display Toggles**: Control **Auto-Brightness**, **True Tone**, **Night Shift**, **Display Mirror / Extended Desktop**, and **Menu Bar Visibility** (`Always Show` / `Hide in Fullscreen Only` / `Auto-Hide`) from one place.

### 5. Power, Window & Screen Utilities
- **Keep Awake (with Timer)**: Prevents display and system sleep via `IOPMAssertion` with **Indefinite / 30 min / 1 hr / 2 hr** presets and live countdown.
- **Quick Window Maximize (`⌘ ↩`, Toggleable)**: Press `Command + Return` to tile-maximize the active frontmost window to the current screen's visible frame, and press again to restore its previous frame.
- **Screen Cleaning Mode**: Fullscreen black/white solid overlay (making dust and smudges easy to spot), blocks keyboard input, auto-hides the cursor and HUD after 3 seconds of mouse inactivity, and requires a ~0.8s press-and-hold on the exit button to prevent accidental wipes.
- **Sleep Displays Immediately**: Powers down displays while keeping background downloads or builds running; wake anytime by moving the mouse or pressing a key.
- **Silent Login Startup & Single Instance**: LaunchAgent auto-start with automatic `/Applications` path repair, protected by a user-level file lock.

---

## Download & Installation

### 1. Install via DMG
Download the latest `屏幕助手-macOS-AppleSilicon.dmg` from [GitHub Releases](https://github.com/aibinzhang712/Mac-Screen-Assistant-open/releases/latest):

1. Quit any running older version of the app.
2. Open the DMG and drag **屏幕助手.app** into **Applications**.
3. Eject the disk image and launch **屏幕助手** from **Applications**.

> [!NOTE]
> **Ad-Hoc Signing & Gatekeeper**
> This open-source release is ad-hoc signed without a paid Apple Developer ID certificate. If macOS warns that the developer cannot be verified on first launch:
> - Open **System Settings → Privacy & Security** and click **Open Anyway**; or
> - Remove the quarantine attribute in Terminal:
>   ```bash
>   xattr -cr /Applications/屏幕助手.app
>   ```

### 2. Permissions

| Permission | Features Enabled | Without Permission |
| :--- | :--- | :--- |
| **None Required** | Control Center sliders, External DDC/CI, Dark Mode, True Tone / Night Shift / Auto-Brightness / Mirroring, Menu Bar visibility, Keep Awake, Sleep Displays, Login Startup | Works out of the box |
| **Accessibility** | `1/64` brightness key interception, Screen Cleaning keyboard lock, `⌘ ↩` window maximize/restore | Only these 3 features are unavailable; the UI guides you to System Settings |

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

# 2. Build and ad-hoc sign (outputs build/屏幕助手.app)
./scripts/build.sh

# 3. Run all 9 unit test suites
./scripts/test.sh

# 4. Run all tests including runtime app icon verification (requires build first)
./scripts/test.sh --with-app-icon

# 5. Launch the built app
open build/屏幕助手.app

# 6. Build and verify the DMG installer (outputs dist/屏幕助手-macOS-AppleSilicon.dmg)
./scripts/package.sh
```

---

## Architecture & Technical Notes

```text
Mac-Screen-Assistant-open/
├── Sources/
│   ├── main.swift                       # App entry point, event taps, menu bar & window lifecycle
│   ├── DesktopControlCenterView.swift   # Centered Bento glass Control Center panel
│   ├── MenuBarPopoverView.swift         # Menu bar popover Control Center
│   ├── SettingsView.swift               # 3-tab native grouped Settings window
│   ├── CleaningOverlayView.swift        # Fullscreen cleaning overlay & hold-to-exit button
│   ├── ExternalBrightnessHUD.swift      # External display glass brightness HUD
│   ├── DesignTokens.swift               # Unified colors, typography, radii, motion & layout tokens
│   ├── DisplayBrightness.swift          # Multi-display routing, IOAVService DDC/CI & Gamma fallback
│   ├── DisplayFeatures.swift            # Auto-Brightness, True Tone, Night Shift, Keyboard, Mirror, Menu Bar
│   ├── AppearanceManager.swift          # SkyLight instant Dark Mode switching & observation
│   ├── TheaterMode.swift                # 7-setting Theater Mode snapshot, persistence & restore
│   ├── PlayerFullScreenMonitor.swift    # Media player detection & fullscreen lifecycle tracking
│   ├── WindowMaximizeShortcut.swift     # ⌘↩ active window tile-maximize & frame restore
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
  - `DisplayServices.framework`: Built-in display brightness and Auto-Brightness control
  - `CoreBrightness.framework`: True Tone, Night Shift, and keyboard backlight control
  - `SkyLight.framework`: Instant global Light/Dark appearance switching and menu bar visibility
  - `IOKit` (`IOAVService`): Hardware DDC/CI I2C communication on Apple Silicon

---

## Privacy

- **100% Local**: All controls, state snapshots, and event monitoring run locally on your Mac.
- **Zero Network Access**: No telemetry, analytics, crash reporting, or outbound network connections.
- **Local Storage Only**: Preferences and snapshots are stored strictly in `UserDefaults`, Application Support, and `~/Library/LaunchAgents` (only when login startup is enabled).

---

## Contributing

Bug reports, monitor compatibility feedback, and Pull Requests are very welcome! Please read [CONTRIBUTING.md](CONTRIBUTING.md) before submitting a PR and ensure `./scripts/build.sh` and `./scripts/test.sh` pass.

---

## License

Licensed under the [MIT License](LICENSE).
