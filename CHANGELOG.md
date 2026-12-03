# Changelog

All notable changes to **屏幕助手 (Mac Screen Assistant)** are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.1.7] - 2026-12-03

Initial public open-source release on GitHub (`Mac-Screen-Assistant-open`).

### Added
- **Desktop Centered Control Center**: Bento-style translucent glass quick control panel opened at launch or on Dock icon click (`Esc` or outside click to dismiss).
- **One-Click Theater Mode & Fullscreen Player Automation**:
  - Snapshots 7 display/system settings (Dark Mode, True Tone, Auto-Brightness, Night Shift, Keyboard Backlight `0%`, Menu Bar fullscreen-only hide, Keep Awake) with persistent storage and full restore.
  - Automatically triggers on fullscreen playback across Apple TV, QuickTime Player, IINA, Infuse, VLC, Movist / Movist Pro, mpv, VidHub, SenPlayer, OmniPlayer, Elmedia Player, Kodi, Jellyfin Media Player, Plex, and Chinese streaming apps (Tencent Video, iQIYI, Youku, Bilibili, Mango TV, Filmly).
- **SkyLight Instant Dark Mode**: Permission-free instant Light/Dark appearance toggling without spawning `osascript`.
- **Quick Window Tile-Maximize (`⌘ ↩`)**: Global shortcut to maximize the frontmost window to the visible screen area and restore its original frame on second press.
- **Multi-Display & External DDC/CI Dimming**: Per-display brightness routing via pointer location, Apple Silicon `IOAVService` DDC/CI (`VCP 0x10`) hardware control, `CGSetDisplayTransferByFormula` software fallback, and external glass HUD.
- **Scroll & Trackpad Hover Dimming**: Fine-tune any display or keyboard backlight slider with mouse wheel or two-finger trackpad scroll.
- **Native System Display & Menu Bar Controls**: Auto-Brightness, True Tone, Night Shift, Display Mirror / Extended Desktop, Keyboard Backlight (`[ Auto | Manual ]`), Sleep Displays, and 3-mode Menu Bar Visibility (`Always Show` / `Fullscreen Only` / `Auto-Hide`).
- **Open-Source Infrastructure**: MIT `LICENSE`, bilingual `README.md` / `README_EN.md`, `CONTRIBUTING.md`, `SECURITY.md`, unified `scripts/test.sh`, GitHub Issue/PR templates, and GitHub Actions CI.

### Improved
- Reorganized Settings window into 3 balanced native tabs (**Display & Brightness**, **Theater & Scenes**, **Tools & General**) with fixed safe height above the Dock.
- Expanded Menu Bar Popover layout, improved Light/Dark surface contrast, and eliminated label truncation.
- Added press-and-hold (~0.8s) exit button, black/white background toggle, and 3-second idle cursor/HUD hiding in Screen Cleaning Mode.
- Added timed Keep Awake presets (Indefinite / 30m / 1h / 2h) with live countdown.

### Fixed
- Verified `CGConfigureDisplayMirrorOfDisplay` status before completing display mirroring configuration.
- Fixed Dark Mode Bento tile click dead-zones, view rebuilds, and asynchronous `SkyLight` state settling races.
- Prevented Settings window from popping open automatically upon exiting Screen Cleaning Mode.
- Kept Menu Bar popover pinned above fullscreen apps.
- Synchronized keyboard backlight state properly when switching back from `0%` manual to Auto mode.

---

## Historical Milestones (Pre-Open-Source)

- **1.1.6** (2026-11-21): Added system Dark Mode toggle, refined UI interactions, and upgraded Screen Cleaning Mode.
- **1.1.5** (2026-10-30): Added window shortcuts and refined dark glass appearance.
- **1.1.2** (2026-10-30): Added Helium app icon, Keep Awake controls, single-instance lock, runtime Dock icon sync, and DMG packaging.
- **1.0.0** (2026-10-29): Initial release with 1/64 fine brightness keys and Screen Cleaning Mode.
