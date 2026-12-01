<div align="center">

<img src="assets/app-icon.png" width="128" height="128" alt="DiskGuard App Icon" />

# DiskGuard

**Native, lightweight, and safe macOS disk cleaner, app uninstaller, and system monitor**

[![macOS](https://img.shields.io/badge/macOS-14.0%2B-000000?logo=apple&logoColor=white)](https://www.apple.com/macos/)
[![Swift](https://img.shields.io/badge/Swift-6.0-F05138?logo=swift&logoColor=white)](https://swift.org/)
[![Latest Release](https://img.shields.io/github/v/release/caizhenyu666/DiskGuard?label=Release&color=16a34a)](https://github.com/caizhenyu666/DiskGuard/releases/latest)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue)](LICENSE)

[简体中文](README.md) · **English**

[Why DiskGuard](#-why-diskguard) · [Quick Start](#-quick-start) · [Features](#-features) · [Floating HUD & Pet](#-floating-hud--desktop-pet) · [Safety & Privacy](#-safety--privacy) · [FAQ](#-faq)

</div>

---

## ✨ Why DiskGuard

Many macOS cleaners and monitors are bloated, battery-hungry, perform irreversible deletions, or phone home with telemetry. **DiskGuard** is built natively with Swift 6, SwiftUI, and AppKit to keep everyday Mac utilities fast, safe, and unobtrusive:

- **🪶 Native & Low Overhead**: Pure SwiftUI & macOS system frameworks with low-power background sampling for effortless menu bar and floating HUD presence.
- **🛡️ Trash-First & 3-Tier Safety**: Every cleanup defaults to the macOS Trash—never silent permanent deletion. Items are strictly categorized into **Safe**, **Caution**, and **Read-Only**, with hardcoded locks protecting user folders and `.git` repositories.
- **🧰 All-in-One Toolkit**: Replaces separate disk cleaners, app uninstallers, menu bar monitors, port killers, and keep-awake tools in a single lightweight app.
- **🔒 100% Local Privacy**: All disk scanning, process metrics, battery health, and VPN/TUN detection rely exclusively on local macOS APIs with **zero external probes or analytics**.

---

## 🚀 Quick Start

### Option 1: Download Prebuilt App (Recommended · Apple Silicon)

1. Download the latest `DiskGuard-vX.Y.Z.zip` from [GitHub Releases](https://github.com/caizhenyu666/DiskGuard/releases/latest).
2. Unzip and drag `DiskGuard.app` into `/Applications`.
3. **First Launch Note (Gatekeeper)**:
   Because this open-source project does not use paid Apple notarization, if macOS warns that the developer cannot be verified or the app is damaged, remove the quarantine attribute once and launch:
   ```bash
   xattr -cr /Applications/DiskGuard.app
   open /Applications/DiskGuard.app
   ```
4. **Full Disk Access (Recommended)**:
   Enable DiskGuard under **System Settings → Privacy & Security → Full Disk Access** for complete cache and directory scanning. *(Process monitor, port inspector, keep-awake, and desktop pet work even without it.)*

### Option 2: Build from Source (Apple Silicon & Intel Mac)

> Requirements: macOS 14.0 (Sonoma) or later with Xcode Command Line Tools (Swift 6.0+).

```bash
git clone https://github.com/caizhenyu666/DiskGuard.git
cd DiskGuard
./scripts/build-app.sh
open dist/DiskGuard.app
```

> **In-App Updates**: Click **Check for Updates** from the main toolbar or menu bar anytime to download the latest GitHub Release with automatic SHA-256 checksum and code-signature verification.

---

## 🧩 Features

| Module | Capabilities |
| :--- | :--- |
| **🧹 Storage Cleanup (3-Tier Safety)** | • **Safe Caches**: Re-creatable app caches, Xcode/Unity/JetBrains/Homebrew/npm/pip/uv/Conda caches & logs, with one-click *Select All Safe*.<br>• **Caution / Dev Leftovers**: Unchecked by default with path-by-path highlight confirmation before trashing (clean Codex worktrees, HybridCLR temp projects, IDE indexes, `.dmg`/`.pkg` installers older than 7 days).<br>• **Read-Only Space Insights**: Engine installs, large apps, IM containers, `Application Support`, Trash & local snapshots — strictly view-only, never deletable in-app.<br>Includes a **drill-down directory size browser** and an in-app `~/.Trash` manager (explicit double confirmation required for permanent deletion). |
| **📦 App Uninstaller** | Scans `/Applications` and `~/Applications` to locate associated files across `Application Support`, `Caches`, `Preferences`, `Containers`, `Group Containers`, `Logs`, saved states, and `LaunchAgents`, moving selected items to Trash together.<br>*System apps, WeChat/DingTalk containers, and DiskGuard itself are protected.* |
| **🚀 Startup Items Manager** | Inspects `LaunchAgents`, `LaunchDaemons`, and Login Items; cross-matches live running processes and flags orphaned plist files from uninstalled apps; supports enable/disable and trashing remnants. |
| **📊 Low-Overhead Process Monitor** | Aggregates **Memory** and **CPU** usage by `.app` bundle; hover-to-freeze row ordering and manual pause prevent list jumping; enforces double confirmation for `SIGKILL` and multi-process CLI batch termination (`node`, `python3`, etc.). |
| **🔌 Local Port Inspector** | Pure local `libproc` TCP listener enumeration with IPv4/IPv6 dual-stack merging, common dev port hints, one-click open `localhost:<port>`, graceful quit, and confirmed force kill. |
| **🛡️ System Health & Network** | Real-time memory pressure & Swap, thermal state, battery health, upload/download throughput, and macOS maintenance tips; pure-local detection of System VPNs, TUN tunnels (Clash, Surge, Tailscale, etc.), and System Proxies. |
| **☕ Menu Bar & Keep Awake** | Customize live menu bar metrics (**Memory, CPU, Download Speed, Free Disk, VPN badge**); built-in native IOKit **Keep Awake** (`30m / 1h / 2h / 4h / Indefinite`) supporting both *Keep Display Awake* and *Allow Display Sleep* modes. |

---

## 🐶 Floating HUD & Desktop Pet

DiskGuard includes an always-on-top floating window in the top-right corner (automatically surfaced when the main window minimizes), offering **Transparent** or **Frosted Glass** styles and **3 switchable modes** via right-click:

- **Breathing Westie Pet**: Reacts dynamically to CPU load, memory pressure, and disk space with mood animations and speech bubbles; supports Small / Medium / Large sizes and **custom Vision pet pack imports**.
- **Mini Pill**: Compact live summary of memory, CPU, and network/VPN status; double-click to restore the main window.
- **Expanded Dashboard**: Real-time overview of memory, CPU, network throughput, and VPN status.

<div align="center">

| Happy | Idle | Busy | Stressed | Sleepy |
| :---: | :---: | :---: | :---: | :---: |
| <img src="Sources/DiskGuard/Resources/Pets/westie/happy.png" width="84" alt="Happy" /> | <img src="Sources/DiskGuard/Resources/Pets/westie/idle.png" width="84" alt="Idle" /> | <img src="Sources/DiskGuard/Resources/Pets/westie/busy.png" width="84" alt="Busy" /> | <img src="Sources/DiskGuard/Resources/Pets/westie/stressed.png" width="84" alt="Stressed" /> | <img src="Sources/DiskGuard/Resources/Pets/westie/sleepy.png" width="84" alt="Sleepy" /> |

</div>

---

## 🔒 Safety & Privacy

1. **Trash-First Deletion**: Cleanup and uninstallation always go through `FileManager.default.trashItem` so items remain recoverable; permanent deletion is only possible inside the Trash manager with explicit double confirmation.
2. **Hardcoded Protected Paths & Project Locks**:
   - Strictly blocks `/System`, `/Applications`, `~/Desktop`, `~/Documents`, `~/Pictures`, `~/Movies`, `~/Music`, `~/.ssh`, `~/Library/Keychains`, WeChat/DingTalk containers, and any `.git/` repository.
   - Enforces canonical `allowedRoot` path validation, rejecting symlinks and `..` path traversal.
   - Automatically locks running Unity projects (`UnityLockfile`) and Git worktrees with uncommitted changes.
3. **Process Guardrails**: Critical system processes, other-UID processes, and DiskGuard itself cannot be terminated; `SIGKILL` and multi-process CLI group terminations require explicit confirmation.
4. **Zero External Probes**: System telemetry and VPN/proxy checks rely exclusively on local macOS APIs (`mach`, `sysctl`, `IOKit`, `libproc`, `SystemConfiguration`, `getifaddrs`). The only network request happens when you explicitly check for updates via GitHub Releases.

---

## ❓ FAQ

<details>
<summary><b>1. macOS says the developer cannot be verified or the app is damaged on first launch.</b></summary>

Since this is a personal open-source build without paid Apple Developer notarization, macOS Gatekeeper blocks downloaded archives by default. After moving `DiskGuard.app` to `/Applications`, run once in Terminal:
```bash
xattr -cr /Applications/DiskGuard.app
open /Applications/DiskGuard.app
```

</details>

<details>
<summary><b>2. Is Full Disk Access required?</b></summary>

It is optional but recommended for thorough disk cleanup. Without it, process monitoring (Memory/CPU), port inspection, system health, keep-awake, menu bar metrics, and the desktop pet still work normally. Granting it enables scanning protected app caches and sandboxed containers.

</details>

<details>
<summary><b>3. Does it work on Intel Macs?</b></summary>

Yes. Prebuilt release zips target Apple Silicon by default; Intel Mac users can build a native binary locally in seconds by running `./scripts/build-app.sh` with Xcode Command Line Tools installed.

</details>

<details>
<summary><b>4. Could DiskGuard accidentally delete important files or Git repos?</b></summary>

Risk-sensitive items live in the Caution or Read-Only tiers, deletions default to Trash rather than permanent removal, and the core safety guard strictly blocks `.git/` folders, personal user directories, IM data containers, and active project locks.

</details>

---

## 🤝 Contributing & License

[Issues](https://github.com/caizhenyu666/DiskGuard/issues) and Pull Requests are very welcome—whether for bug reports, new safe cleanup rules, or UI improvements!

Released under the [MIT License](LICENSE). If you find DiskGuard useful, consider giving it a ⭐ **Star**!
