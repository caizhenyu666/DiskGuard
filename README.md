<div align="center">

<img src="assets/app-icon.png" width="128" height="128" alt="DiskGuard App Icon" />

# DiskGuard

**原生、轻量、安全的 macOS 存储清理、应用卸载与系统监控工具**

[![macOS](https://img.shields.io/badge/macOS-14.0%2B-000000?logo=apple&logoColor=white)](https://www.apple.com/macos/)
[![Swift](https://img.shields.io/badge/Swift-6.0-F05138?logo=swift&logoColor=white)](https://swift.org/)
[![Latest Release](https://img.shields.io/github/v/release/caizhenyu666/DiskGuard?label=Release&color=16a34a)](https://github.com/caizhenyu666/DiskGuard/releases/latest)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue)](LICENSE)

**简体中文** · [English](README_EN.md)

[为什么选择 DiskGuard](#-为什么选择-diskguard) · [快速开始](#-快速开始) · [功能全景](#-功能全景) · [桌面悬浮窗与桌宠](#-桌面悬浮窗与呼吸桌宠) · [安全与隐私](#-安全与隐私承诺) · [常见问题](#-常见问题)

</div>

---

## ✨ 为什么选择 DiskGuard

许多 macOS 清理或监控工具要么体积臃肿、后台常驻耗电，要么直接执行不可逆删除，甚至暗藏遥测上报。**DiskGuard** 使用纯原生 Swift 6 + SwiftUI / AppKit 构建，把日常高频工具融为一体：

- **🪶 原生极致轻量**：基于 SwiftUI 与 macOS 原生系统框架打造，低功耗后台采样，菜单栏与悬浮窗常驻几乎零负担。
- **🛡️ 废纸篓优先 & 三级风险管控**：所有清理默认通过系统废纸篓中转，绝不静默永久删除；将扫描项严格划分为「安全缓存」「需确认」「仅洞察」三层，关键目录与代码仓库硬编码锁定。
- **🧰 一站式桌面效率百宝箱**：一款应用覆盖 **存储清理、应用完整卸载、启动项管理、内存/CPU 进程监控、本地端口释放、VPN/网络状态、防休眠与桌面悬浮窗**。
- **🔒 100% 本地零遥测**：所有磁盘扫描、进程采集、电池与 VPN/TUN 状态均只调用本地 macOS API，**不发起任何外网探针请求**。

---

## 🚀 快速开始

### 方式一：下载预编译版本（推荐 · Apple Silicon）

1. 前往 [GitHub Releases](https://github.com/caizhenyu666/DiskGuard/releases/latest) 下载最新的 `DiskGuard-vX.Y.Z.zip`。
2. 解压后将 `DiskGuard.app` 拖入 `/Applications`（应用程序）目录。
3. **首次打开提示处理（Gatekeeper）**：
   由于开源个人项目未购买付费 Apple 开发者公证，首次双击若提示“无法验证开发者”或“文件已损坏”，在终端执行以下命令移除隔离属性后打开即可：
   ```bash
   xattr -cr /Applications/DiskGuard.app
   open /Applications/DiskGuard.app
   ```
4. **授予「完全磁盘访问权限」（推荐）**：
   前往 **系统设置 → 隐私与安全性 → 完全磁盘访问权限**，勾选 DiskGuard，即可解锁完整缓存目录与大体积空间扫描（未授权时，进程监控、端口排查、防休眠与桌宠等功能仍可正常使用）。

### 方式二：从源码编译构建（支持 Apple Silicon & Intel Mac）

> 环境要求：macOS 14.0 (Sonoma) 或更高版本，已安装 Xcode Command Line Tools（Swift 6.0+）。

```bash
git clone https://github.com/caizhenyu666/DiskGuard.git
cd DiskGuard
./scripts/build-app.sh
open dist/DiskGuard.app
```

> **应用内自动更新**：后续新版本可直接点击应用右上角或菜单栏中的「检查更新」，程序会自动拉取 GitHub Releases 并校验 SHA-256 摘要与代码签名后完成替换重启。

---

## 🧩 功能全景

| 模块 | 核心能力 |
| :--- | :--- |
| **🧹 存储空间清理** | **三级风险分层扫描**：<br>• **安全缓存（Safe）**：Chrome / JetBrains / Homebrew / Xcode / Unity / npm / pip / uv / Conda 缓存与日志，支持「全选安全项」。<br>• **开发残留 / 需确认（Caution）**：默认不勾选，移入废纸篓前高亮路径二次确认（如干净的 Codex worktree、HybridCLR 临时工程、IDE 索引、Downloads 中超 7 天的 `.dmg`/`.pkg`）。<br>• **大体积空间洞察（Read-Only）**：引擎版本、大型应用、IM 容器、`Application Support`、废纸篓与本地快照提示，程序内永远禁止删除。<br>支持 **逐级文件夹下钻** 查看子目录占比，以及应用内管理 `~/.Trash`（二次确认后才可彻底清除）。 |
| **📦 应用完整卸载器** | 自动扫描 `/Applications` 与 `~/Applications` 中的第三方应用，精准关联 `Application Support`、`Caches`、`Preferences`、`Containers`、`Group Containers`、`Logs`、窗口状态与 `LaunchAgents` 残留文件，勾选后一键统一移入废纸篓。<br>*系统应用、微信/钉钉数据容器与 DiskGuard 自身受保护禁止卸载。* |
| **🚀 启动项排查与管理** | 扫描用户代理（`LaunchAgents`）、全局服务（`LaunchDaemons`）与登录项，交叉匹配实时运行进程并标记「已卸载应用的残余 plist」，支持一键启停或移入废纸篓。 |
| **📊 低功耗进程监控** | 按 `.app` 应用组聚合统计 **内存** 与 **CPU** 占用；提供悬停锁定行序与手动暂停防跳动机制；支持平滑退出、`SIGKILL` 二次确认及多进程 CLI（如 `node`、`python3`）批量结束防误杀弹窗。 |
| **🔌 本地监听端口监控** | 纯本地 `libproc` 枚举 TCP 监听端口，支持 IPv4/IPv6 双栈合并、常用开发端口识别、浏览器一键打开 `localhost:<port>`、安全退出与确认强杀释放占用。 |
| **🛡️ 系统状态与网络看板** | 一屏掌握内存压力与 Swap、散热状态、电池健康度、实时上下行网速与 macOS 维护建议；纯本地识别系统 VPN、TUN 隧道（Clash / Surge / Tailscale 等）与系统代理状态。 |
| **☕ 菜单栏常驻与防休眠** | 支持将 **内存 / CPU / 实时网速 / 剩余磁盘 / VPN 状态** 自由组合显示在顶部菜单栏；内置原生 IOKit **快捷防休眠（Keep Awake）**，支持 `30 分钟 / 1 小时 / 2 小时 / 4 小时 / 持续`，可选「保持亮屏」或「允许息屏」。 |

---

## 🐶 桌面悬浮窗与呼吸桌宠

DiskGuard 提供常驻屏幕右上角的悬浮小窗（主窗口最小化时也可自动呼出），支持 **透明 / 毛玻璃** 两种材质与 **三种形态** 右键自由切换：

- **呼吸桌宠（Westie）**：根据系统 CPU、内存压力与磁盘状态实时切换情绪与气泡提示，支持小/中/大尺寸调节，并可 **导入自定义桌宠包**。
- **迷你胶囊**：紧凑显示内存、CPU 与网络/VPN 核心指标，双击立即还原主窗口。
- **完整仪表盘**：实时监控内存、CPU、上下行网速与 VPN 状态。

<div align="center">

| 开心 (Happy) | 悠闲 (Idle) | 忙碌 (Busy) | 紧张 (Stressed) | 犯困 (Sleepy) |
| :---: | :---: | :---: | :---: | :---: |
| <img src="Sources/DiskGuard/Resources/Pets/westie/happy.png" width="84" alt="Happy" /> | <img src="Sources/DiskGuard/Resources/Pets/westie/idle.png" width="84" alt="Idle" /> | <img src="Sources/DiskGuard/Resources/Pets/westie/busy.png" width="84" alt="Busy" /> | <img src="Sources/DiskGuard/Resources/Pets/westie/stressed.png" width="84" alt="Stressed" /> | <img src="Sources/DiskGuard/Resources/Pets/westie/sleepy.png" width="84" alt="Sleepy" /> |

</div>

---

## 🔒 安全与隐私承诺

1. **默认废纸篓中转**：清理与卸载操作统一调用 `FileManager.default.trashItem`，随时可从废纸篓恢复；只有用户在废纸篓管理页主动二次确认时才执行彻底删除。
2. **硬编码目录与工程锁保护**：
   - 严禁触碰 `/System`、`/Applications`、`~/Desktop`、`~/Documents`、`~/Pictures`、`~/Movies`、`~/Music`、`~/.ssh`、`~/Library/Keychains`、微信/钉钉容器以及任意 `.git/` 代码仓库。
   - 严格校验 `allowedRoot` 规范化路径，拒绝跟进符号链接与 `..` 路径穿越。
   - 自动检测并锁定正在运行的 Unity 工程（`UnityLockfile`）及含未提交改动的 Git worktree。
3. **进程防护红线**：系统关键进程、其他 UID 进程与 DiskGuard 自身受硬保护禁止结束；强杀（`SIGKILL`）与多实例 CLI 进程组退出必须经过弹窗二次确认。
4. **零外网探针与零数据收集**：所有系统指标与 VPN/代理识别全部基于本地 macOS API（`mach`、`sysctl`、`IOKit`、`libproc`、`SystemConfiguration`、`getifaddrs`）；应用内唯一的网络行为仅限于你主动点击「检查更新」时请求 GitHub Releases。

---

## ❓ 常见问题

<details>
<summary><b>1. 首次打开提示「无法验证开发者」或「已损坏」怎么办？</b></summary>

由于当前为个人开源编译发布，尚未配置付费 Apple Developer 公证签名，macOS Gatekeeper 会拦截来自网络的压缩包。将 `DiskGuard.app` 拖入 `/Applications` 后，在终端执行一次即可正常打开：
```bash
xattr -cr /Applications/DiskGuard.app
open /Applications/DiskGuard.app
```

</details>

<details>
<summary><b>2. 必须授予「完全磁盘访问权限」吗？</b></summary>

不是必须的，但建议在需要清理磁盘空间时开启。未授权情况下，进程监控（内存/CPU）、本地端口释放、系统状态、防休眠、菜单栏与桌面桌宠均可正常工作；授权后才能完整扫描浏览器、开发工具与沙盒容器缓存。

</details>

<details>
<summary><b>3. Intel 芯片的 Mac 可以使用吗？</b></summary>

可以。预编译 Release 包目前默认面向 Apple Silicon 构建，Intel Mac 用户只需安装 Xcode Command Line Tools 后执行源码构建命令 `./scripts/build-app.sh`，即可在本机生成对应架构的 `dist/DiskGuard.app`。

</details>

<details>
<summary><b>4. 会不会误删重要文件或代码仓库？</b></summary>

DiskGuard 将所有可疑目录都放在「需确认」甚至「仅查看」层级，所有清理默认移入废纸篓而非直接 `rm`，并且底层代码对 `.git/` 目录、个人文档目录、聊天数据容器及运行中的工程做了强制隔离。

</details>

---

## 🤝 贡献与开源协议

欢迎提交 [Issue](https://github.com/caizhenyu666/DiskGuard/issues) 反馈问题、提出新清理规则建议，或直接发起 Pull Request！

本项目基于 [MIT License](LICENSE) 开源。如果 DiskGuard 对你有帮助，欢迎点亮右上角的 ⭐ **Star** 支持一下！
