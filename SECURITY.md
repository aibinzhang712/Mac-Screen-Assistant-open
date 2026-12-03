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
- **Minimal local persistence**: Settings and Theater Mode snapshots are stored locally in `UserDefaults`, Application Support, and (only when login startup is enabled) `~/Library/LaunchAgents`.

---

## Permissions & System APIs

- **Accessibility Permission** is optional and requested only for:
  1. Intercepting brightness keys to provide 1/64 fine steps (`Option + Shift`) and per-display routing.
  2. Temporarily blocking keyboard input during Screen Cleaning Mode.
  3. Handling the global `⌘ ↩` active window maximize/restore shortcut.
- **Dynamic Private Frameworks**: System display toggles (`DisplayServices`, `CoreBrightness`, `SkyLight`) and Apple Silicon DDC/CI (`IOAVService`) are loaded dynamically at runtime without modifying system files or requiring SIP disablement.

---

## Reporting a Vulnerability

If you discover a security issue (for example, privilege escalation, LaunchAgent path injection, or unsafe file/IPC handling):

1. **Please do not disclose unpatched vulnerabilities publicly in regular Issues.**
2. Use GitHub's **[Private Vulnerability Reporting / Security Advisories](https://github.com/aibinzhang712/Mac-Screen-Assistant-open/security/advisories)** tab to report the issue privately with reproduction steps and affected version.
3. If private advisories are unavailable, open an Issue without exploit details and request a private contact channel.

We aim to acknowledge reports within 72 hours and coordinate a fix promptly.
