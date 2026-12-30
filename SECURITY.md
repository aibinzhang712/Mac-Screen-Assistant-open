# Security & Privacy Policy

## Supported Versions

| Version | Supported |
| :--- | :--- |
| `1.1.x` | ✅ Supported |
| `< 1.1` | ❌ Upgrade to latest release |

---

## Privacy & Local-Only Design

**Mac Screen Assistant (屏幕助手)** is designed to operate **100% locally** on your Mac:

- **No network connections**: The application contains zero networking code, telemetry, analytics, or auto-update checks.
- **No data collection**: No usage metrics, display serials, window titles, or crash reports ever leave your device.
- **Local storage** uses `UserDefaults` for preferences, app exclusions, display settings, Theater Mode snapshots, and player session information. Unconfirmed recovery items persist for retry. The instance lock lives in the user cache. Login startup uses a per-user plist in `~/Library/LaunchAgents`.

---

## Permissions & System APIs

- **Accessibility** enables fine brightness keys, keyboard blocking during cleaning, and the `⌘ ↩` window shortcut. It also improves fullscreen detection for supported players. Without it, the app can still use window geometry. Background login skips the Accessibility prompt.
- **Window shortcuts** use the focused window to determine which window to resize. Excluded apps retain their own shortcut. The app does not log keystrokes.
- **Automation** may be requested when Dark Mode falls back to System Events through `osascript`. The primary SkyLight path does not require this permission.
- **Dynamic Private Frameworks**: System display toggles (`DisplayServices`, `CoreBrightness`, `SkyLight`) and Apple Silicon DDC/CI (`IOAVService`) are loaded dynamically at runtime without modifying system files or requiring SIP disablement.

---

## Installation and build identity

Development pushes and public releases are separate. Obtain published DMGs from [GitHub Releases](https://github.com/aibinzhang712/Mac-Screen-Assistant-open/releases/latest) and compare the SHA-256 when provided. Starting in 1.1.8 (build 10), `Contents/Resources/BuildInfo.txt` records the source base, input digest, target, and version.

The default build is ad-hoc signed and lacks Apple notarization. Follow [Apple’s safe-opening guidance](https://support.apple.com/zh-cn/102445) for an unidentified developer warning. If macOS reports damage, modification, or harmful software, or the checksum differs, stop and obtain a trusted copy.

---

## Reporting a Vulnerability

If you discover a security issue (for example, privilege escalation, LaunchAgent path injection, or unsafe file/IPC handling):

1. **Please do not disclose unpatched vulnerabilities publicly in regular Issues.**
2. Use GitHub's **[Private Vulnerability Reporting / Security Advisories](https://github.com/aibinzhang712/Mac-Screen-Assistant-open/security/advisories)** tab to report the issue privately with reproduction steps and affected version.
3. If private advisories are unavailable, open an Issue without exploit details and request a private contact channel.

We aim to acknowledge reports within 72 hours and coordinate a fix promptly.
