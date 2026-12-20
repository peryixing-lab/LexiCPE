<p align="center">
  <img src="./docs/banner.png" alt="LexiCPE" width="100%" />
</p>

<h1 align="center">LexiCPE</h1>

<p align="center">
  <strong>Zero-Dependency Native Huawei 5G CPE Desktop Console and Menu Bar Monitor for macOS</strong>
</p>

<p align="center">
  <a href="./README.md">简体中文</a> · <strong>English</strong>
</p>

<p align="center">
  <a href="https://github.com/peryixing-lab/LexiCPE/releases/latest"><img src="https://img.shields.io/github/v/release/peryixing-lab/LexiCPE?style=flat-square&label=Release&color=0B7A45" alt="Latest Release" /></a>
  <img src="https://img.shields.io/badge/macOS-13%2B%20Universal-111111?style=flat-square" alt="macOS 13+ Universal" />
  <img src="https://img.shields.io/badge/Swift-5%20%C2%B7%20SwiftUI%20%C2%B7%20Zero%20Deps-2CB272?style=flat-square" alt="SwiftUI Zero Dependencies" />
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MITNC--1.0-blue.svg?style=flat-square" alt="MITNC-1.0" /></a>
</p>

<p align="center">
  <a href="https://github.com/peryixing-lab/LexiCPE/releases/latest"><strong>Download for macOS</strong></a> ·
  <a href="#what-can-this-tool-do">Features</a> ·
  <a href="#keyboard-shortcuts">Shortcuts</a> ·
  <a href="#installation-and-usage">Installation</a> ·
  <a href="#building-from-source-and-running-tests">Build</a> ·
  <a href="#license">License</a>
</p>

---

> Got a Huawei 5G CPE router sitting on your desk and want to glance at live internet speed, 5G signal quality (RSRP / SINR / PCI), grab a SIM verification SMS, or switch N78/N41 band and cell locks—only to find yourself opening a browser to `192.168.8.1`, logging back into the admin panel, and getting kicked back to the login screen every time the session expires?

When managing a Huawei 5G CPE gateway day to day on macOS, you typically run into these practical bottlenecks:

- The browser WebUI cannot stay pinned to your desktop or top menu bar, forcing you to switch tabs constantly just to check live upload/download speeds, monthly data usage, and 5G RF metrics;
- Third-party WebView wrapper apps are prone to WebKit ITP / cookie isolation and concurrent polling issues, frequently triggering `125003` (CSRF token invalid) or `108006` (handshake mismatch);
- There are no native macOS notifications when a SIM verification SMS arrives or data usage nears your monthly cap, and client hostnames in the connected devices list often suffer from garbled encoding;
- Locking frequency bands, scanning neighbor cells sorted by SINR, locking a PCI cell, or toggling roaming / mobile data requires digging through deeply nested menus in the stock web interface.

**`LexiCPE`** is built natively with **Swift 5 / SwiftUI / AppKit / URLSession / CryptoKit** and zero third-party dependencies: **completely eliminating hidden WebViews**, it natively implements the Huawei gateway **SCRAM-SHA256 handshake, isolated `SessionID` cookie handling, and FIFO serialized single-use CSRF token mutual exclusion**, bringing **1Hz menu bar live speed monitoring, a 5G band & cell lock workbench, a Mail-style SMS center with native notifications, device parameter inspection, and SHA-256-verified in-app updates** to macOS 13.0+ (Universal for Apple Silicon & Intel).

---

## What Can This Tool Do?

### 1. Overview Dashboard & Persistent Menu Bar Real-Time Monitor
- **Top Menu Bar Live Speed (`MenuBarExtra`)**: Stays in the menu bar displaying live download speed; click the popover to view online status, signal bars, live upload/download rates, RSRP / SINR / PCI, and cumulative monthly traffic, or wake the main window / refresh with one click.
- **Low-Power Adaptive Polling**: Supports `0.5s / 1s / 2s / 3s` live sampling intervals in the foreground, displaying 4 core KPIs, a live speed line chart, current serving cell info, and a quick list of online clients; automatically throttles down to `5s` when the window is hidden or unfocused to save power.

### 2. Pure-Native Networking & Rock-Solid Session Management
- **Zero-WebView Native Direct Connection**: Uses [`CPENative`](LexiCPE/Core/CPENative.swift) and [`HWScram`](LexiCPE/Core/HWScram.swift) over native `URLSession` + `CryptoKit` for PBKDF2 / SCRAM-SHA256 handshakes and full XML API communication, uniformly decoding XML entities (such as `&#x2F;`) prior to HMAC verification.
- **Serialized Single-Use CSRF Token Mutex**: Built-in `AsyncSerialGate` async mutex ensures high-concurrency polling and write requests never race over or invalidate the single-use 32-character CSRF token, eliminating `125003` race failures.
- **Local Credentials Without Repeated Keychain Prompts**: Gateway admin credentials are stored in the current user's private `~/Library/Application Support/LexiCPE/` directory (with file permissions tightened to `0600`), keeping LAN gateway credentials strictly local with zero uploads to any remote server.

### 3. 5G RF Workbench: Band Locking, Neighbor Cell Scan & PCI Cell Lock
- **Serving Cell + 5G NR Band Locking**: One-click switch between automatic all-band mode or locking `N78` (3.5 GHz), `N77` (3.3 GHz), `N41` (2.6 GHz), `N1` (2.1 GHz), and `N28` (700 MHz).
- **Neighbor Cell Scan & Multi-Column Sorting**: Full-width neighbor cell table with color-coded sorting by **SINR / RSRP / PCI**; click any target cell to quickly lock or unlock PCI.

### 4. Mail-Style SMS Center & Native System Notifications
- **Inbox / Outbox & Quick Compose**: Adopts a macOS Mail-style split layout with Inbox / Outbox switching, live keyword search, unread counts, and new message / reply composition.
- **Background SMS Polling & Monthly Data Cap Alerts**: Silently polls gateway SMS every 30 seconds and delivers native macOS notifications (showing sender number and message preview); supports custom monthly GB quota alerts at **80% / 90% / 100%** thresholds with automatic monthly reset.

### 5. Device Controls, Full Parameter Inspector & Client Nicknames
- **Device Controls**: One-stop toggles for mobile data, airplane mode, data roaming, and WLAN, plus device reboot, mobile network restart, and factory reset protected by secondary confirmation.
- **Parameter Inspector & Online Clients (`Device Parameters`)**: Covers 5 groups—Overview / Device Info / Network Traffic / RF Metrics / Online Clients—with full-text search, click-to-copy, Desktop / Mobile User-Agent switching (Desktop mode exposes full neighbor cell, MCS, RANK, and CQI fields), built-in client hostname encoding repair, and local custom device nicknames.

### 6. Native Desktop Polish & SHA-256 Verified Updates
- **Adaptive Appearance & Launch at Login**: Supports System / Light / Dark appearance, full keyboard shortcut navigation, and `SMAppService`-powered launch at login.
- **Secure In-App Updates**: [`UpdateManager`](LexiCPE/Core/UpdateManager.swift) automatically checks the latest GitHub Release and strictly verifies the `SHA256` checksum from the release notes before keeping downloads in `~/Downloads`, automatically deleting mismatched files and revealing verified installers in Finder.

---

## Keyboard Shortcuts

| Feature | Shortcut |
| :--- | :--- |
| Overview Dashboard | `⌘ 1` |
| SMS Center | `⌘ 2` |
| Device Controls | `⌘ 3` |
| Band & Cell Lock | `⌘ 4` |
| Device Parameters | `⌘ 5` |
| Preferences | `⌘ 6` or `⌘ ,` |
| Refresh All Data Now | `⌘ R` |
| New SMS | `⌘ N` |

---

## Installation and Usage

### 1. Direct Download (Recommended)
Go to [GitHub Releases](https://github.com/peryixing-lab/LexiCPE/releases/latest) to download the latest release (macOS 13.0+, Universal for Apple Silicon & Intel):

- **`LexiCPE-1.4.0-macOS.dmg`**: Double-click to mount and drag `LexiCPE.app` into your `Applications` folder;
- **`LexiCPE-1.4.0-macOS.zip`**: Extract and move `LexiCPE.app` directly into `Applications`.

> **First-Launch Note**: Current releases use local ad-hoc signing (not notarized by Apple). If macOS warns *"cannot be verified"* or *"is damaged"* on first launch, right-click `LexiCPE.app` and choose **Open**, or run in Terminal:
> ```bash
> xattr -cr /Applications/LexiCPE.app
> ```

### 2. Connect to Your Gateway
1. Make sure your Mac is connected to your Huawei 5G CPE's local network via Ethernet or Wi-Fi;
2. Open `LexiCPE`, confirm the gateway address (default `192.168.8.1`; custom LAN IPs supported) and admin username (default `admin`), and enter your admin password to sign in;
3. On first connection to the LAN gateway, allow the macOS **"Local Network"** permission prompt.

---

## Building from Source and Running Tests

Requirements: **macOS 13.0+**, **Xcode 15+**.

```bash
# 1. Clone the repository
git clone https://github.com/peryixing-lab/LexiCPE.git
cd LexiCPE

# 2. Validate Xcode project structure
python3 .github/validate_pbxproj.py

# 3. Run pure-native unit tests (no physical CPE hardware or network required)
xcodebuild test \
  -project LexiCPE.xcodeproj \
  -scheme LexiCPE \
  -destination 'platform=macOS' \
  CODE_SIGNING_ALLOWED=YES \
  CODE_SIGN_IDENTITY=- \
  CODE_SIGNING_REQUIRED=YES

# 4. Build a Release archive
xcodebuild archive \
  -project LexiCPE.xcodeproj \
  -scheme LexiCPE \
  -configuration Release \
  -sdk macosx \
  -archivePath build/LexiCPE.xcarchive \
  -destination 'generic/platform=macOS' \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  SKIP_INSTALL=NO
```

To regenerate the multi-size vector icon assets, run:

```bash
swift Design/render-icon.swift
```

---

## Project Structure

| Path | Description |
| :--- | :--- |
| [`LexiCPE/LexiCPEApp.swift`](LexiCPE/LexiCPEApp.swift) | macOS app entry point, main window, keyboard command menu, and persistent `MenuBarExtra` |
| [`LexiCPE/Core/`](LexiCPE/Core/) | Native HTTP client (`CPENative`), `HWScram` (SCRAM-SHA256/PBKDF2), XML parsing, `CPEBridge` session manager, state models, credential store, and SHA-256 updater |
| [`LexiCPE/Views/`](LexiCPE/Views/) | Overview dashboard, SMS center, device controls, band & cell lock, parameter inspector, preferences, login screen, and changelog |
| [`LexiCPETests/`](LexiCPETests/) | Offline unit tests: SCRAM/PBKDF2 test vectors, XML decoding, local credential store, speed sampling, polling policy, and update checksum verification |
| [`Design/`](Design/) | Vector icon definition (`AppIcon.svg`) and CoreGraphics multi-size rendering script (`render-icon.swift`) |
| [`.github/workflows/build.yml`](.github/workflows/build.yml) | GitHub Actions workflow for automated testing, packaging, and Release publishing |

---

## License

This project is licensed under **[MITNC-1.0](LICENSE)**.

The license excludes Anthropic and the other parties defined in Section 2. Redistributors must retain the copyright and permission notices and Section 2.

> This tool is intended solely for managing LAN 5G CPE gateway devices that you own and are authorized to administer, and contains no telemetry reporting or third-party service dependencies.
