<p align="center">
  <img src="./docs/banner.png" alt="LexiCPE" width="100%" />
</p>

<h1 align="center">LexiCPE</h1>

<p align="center">
  <strong>专为 macOS 打造的零依赖原生华为 5G CPE 桌面控制台与菜单栏实时监控工具</strong>
</p>

<p align="center">
  <strong>简体中文</strong> · <a href="./README.en.md">English</a>
</p>

<p align="center">
  <a href="https://github.com/peryixing-lab/LexiCPE/releases/latest"><img src="https://img.shields.io/github/v/release/peryixing-lab/LexiCPE?style=flat-square&label=Release&color=0B7A45" alt="Latest Release" /></a>
  <img src="https://img.shields.io/badge/macOS-13%2B%20Universal-111111?style=flat-square" alt="macOS 13+ Universal" />
  <img src="https://img.shields.io/badge/Swift-5%20%C2%B7%20SwiftUI%20%C2%B7%20Zero%20Deps-2CB272?style=flat-square" alt="SwiftUI Zero Dependencies" />
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MITNC--1.0-blue.svg?style=flat-square" alt="MITNC-1.0" /></a>
</p>

<p align="center">
  <a href="https://github.com/peryixing-lab/LexiCPE/releases/latest"><strong>下载 macOS 版</strong></a> ·
  <a href="#这个工具能帮你搞定什么">核心功能</a> ·
  <a href="#快捷键速查">快捷键</a> ·
  <a href="#安装与使用">安装与使用</a> ·
  <a href="#从源码编译与运行测试">源码构建</a> ·
  <a href="#许可协议">许可协议</a>
</p>

---

> 桌面摆着一台华为 5G CPE 路由器，想随时瞄一眼当前实时网速、5G 信号质量（RSRP / SINR / PCI）、顺手收一条 SIM 卡验证码短信，或者切换 N78/N41 锁频锁小区——每次都要翻浏览器输 `192.168.8.1`、重新登后台，还动不动会话失效弹回登录页？

在 macOS 上日常使用华为 5G CPE 网关时，通常都会遇到这几个现实卡点：

- 浏览器 WebUI 无法常驻桌面与顶部菜单栏，想看实时上下行速率、本月流量消耗和 5G 射频参数必须反复切网页；
- 基于套壳 WebView 的第三方工具容易受 WebKit ITP / Cookie 隔离与并发轮询影响，频繁触发 `125003`（CSRF 令牌失效）或 `108006`（握手失配）；
- SIM 卡收到验证码短信或流量接近套餐上限时没有原生桌面系统通知，终端列表里的设备名称也经常出现编码乱码、难以分辨；
- 锁频段、扫邻区按 SINR 排序、锁定 PCI 小区或临时开关漫游 / 移动数据，在原厂网页里层级太深、操作繁琐。

**`LexiCPE`** 基于 **Swift 5 / SwiftUI / AppKit / URLSession / CryptoKit** 零第三方依赖原生构建：**完全移除隐藏 WebView**，原生实现华为网关 **SCRAM-SHA256 握手认证、隔离 `SessionID` Cookie 与单次 CSRF 令牌 FIFO 串行互斥**，在 macOS 13.0+（Apple Silicon & Intel 通用）上提供 **1Hz 菜单栏实时网速监控、5G 锁频锁小区工作台、类邮件短信中心与系统通知、设备参数检视与 SHA-256 校验应用内更新**。

---

## 这个工具能帮你搞定什么？

### 1. 概览仪表盘与常驻菜单栏实时监控
- **顶部菜单栏实时网速（`MenuBarExtra`）**：常驻菜单栏即时展示当前下行速率，下拉弹出面板即可查看在线状态、信号格、实时上下行速率、RSRP / SINR / PCI 与本月累计流量，并一键唤起主窗口或刷新。
- **低能耗自适应轮询**：前台支持 `0.5s / 1s / 2s / 3s` 实时采样频率切换，展示 4 项核心 KPI、实时速率折线图、当前服务小区与快捷在线终端列表；窗口隐藏或失焦时自动降频至 `5s` 降低能耗。

### 2. 纯原生网络层与稳定会话管理
- **零 WebView 原生直连**：通过 [`CPENative`](LexiCPE/Core/CPENative.swift) 与 [`HWScram`](LexiCPE/Core/HWScram.swift) 使用原生 `URLSession` + `CryptoKit` 完成 PBKDF2 / SCRAM-SHA256 握手与全量 XML API 交互，统一对 XML 实体（如 `&#x2F;`）解码后再参与 HMAC 校验。
- **单次 CSRF 令牌串行互斥**：内置 `AsyncSerialGate` 异步互斥锁，保证高并发轮询与写入请求不会抢占或作废单次 32 位 CSRF 令牌，彻底告别 `125003` 竞态失败。
- **免反复弹钥匙串的本地凭据**：网关管理密码保存在当前用户专属的 `~/Library/Application Support/LexiCPE/`（文件权限自动收紧为 `0600`），仅存本机局域网网关凭据、不上传任何远程服务器。

### 3. 5G 射频工作台：锁频段、邻区扫描与锁 PCI 小区
- **服务小区 + 5G NR 频段锁定**：支持一键切换自动全频段或锁定 `N78`（3.5 GHz）、`N77`（3.3 GHz）、`N41`（2.6 GHz）、`N1`（2.1 GHz）、`N28`（700 MHz）。
- **邻区扫描与多维排序**：全宽邻区表格支持按 **SINR / RSRP / PCI** 着色排序，点选目标小区即可快速锁定或解除 PCI 锁定。

### 4. 类邮件短信中心与原生系统通知
- **收发件箱与快速发信**：采用 macOS 邮件风格分栏布局，支持收件箱 / 发件箱切换、关键词实时搜索、未读计数与新建/回复短信。
- **后台新短信 & 月套餐预警**：每 30 秒静默轮询网关短信并推送 macOS 原生系统通知（显示发件号码与正文摘要）；支持自定义月套餐 GB 限额，在 **80% / 90% / 100%** 节点自动提醒并按月重置。

### 5. 设备控制、全量参数检视与终端备注名
- **设备控制（`设备控制`）**：一站式开关移动数据、飞行模式、数据漫游与 WLAN，提供重启设备、重启移动网络以及带二次确认保护的恢复出厂设置。
- **参数检视与在线终端（`设备参数`）**：涵盖「全部概览 / 设备信息 / 网络流量 / 射频指标 / 在线终端」5 个分组，支持全文搜索、点按即复制、电脑版 / 移动版 User-Agent 切换（电脑版可读取完整邻区、MCS、RANK、CQI 字段），并内置终端主机名乱码修复与本机自定义备注名。

### 6. 原生桌面体验与 SHA-256 校验更新
- **深浅自适应外观与开机自启**：支持跟随系统 / 浅色 / 深色外观、全键盘快捷键导航、基于 `SMAppService` 的登录自启动。
- **安全应用内更新**：[`UpdateManager`](LexiCPE/Core/UpdateManager.swift) 自动检查 GitHub 最新 Release，下载至 `~/Downloads` 前强制核验发布说明中的 `SHA256` 校验值，不匹配自动删除并在访达中定位安全安装包。

---

## 快捷键速查

| 功能 | 快捷键 |
| :--- | :--- |
| 概览仪表盘 | `⌘ 1` |
| 短信中心 | `⌘ 2` |
| 设备控制 | `⌘ 3` |
| 锁频锁小区 | `⌘ 4` |
| 设备参数 | `⌘ 5` |
| 偏好设置 | `⌘ 6` 或 `⌘ ,` |
| 立即刷新全部数据 | `⌘ R` |
| 新建短信 | `⌘ N` |

---

## 安装与使用

### 1. 直接下载（推荐）
前往 [GitHub Releases](https://github.com/peryixing-lab/LexiCPE/releases/latest) 下载最新版本（macOS 13.0+，Apple Silicon & Intel 通用）：

- **`LexiCPE-1.4.0-macOS.dmg`**：双击挂载后将 `LexiCPE.app` 拖入「应用程序」文件夹即可；
- **`LexiCPE-1.4.0-macOS.zip`**：解压后直接将 `LexiCPE.app` 移入「应用程序」。

> **首次打开说明**：当前发行版采用本地 Ad-hoc 签名（未经过 Apple 公证）。若首次打开提示“无法验证开发者”或“已损坏”，请右键点击 `LexiCPE.app` 选择「打开」，或在终端执行：
> ```bash
> xattr -cr /Applications/LexiCPE.app
> ```

### 2. 连接网关
1. 确保 Mac 已通过网线或 Wi-Fi 连接到你的华为 5G CPE 局域网；
2. 打开 `LexiCPE`，确认网关地址（默认 `192.168.8.1`，支持自定义局域网 IP）与管理员账号（默认 `admin`），输入管理密码登录；
3. 首次访问局域网网关时，请允许 macOS 弹出的「本地网络」访问权限。

---

## 从源码编译与运行测试

环境要求：**macOS 13.0+**、**Xcode 15+**。

```bash
# 1. 克隆仓库
git clone https://github.com/peryixing-lab/LexiCPE.git
cd LexiCPE

# 2. 校验 Xcode 工程文件结构
python3 .github/validate_pbxproj.py

# 3. 运行纯原生单元测试（无需实体 CPE 硬件与网络）
xcodebuild test \
  -project LexiCPE.xcodeproj \
  -scheme LexiCPE \
  -destination 'platform=macOS' \
  CODE_SIGNING_ALLOWED=YES \
  CODE_SIGN_IDENTITY=- \
  CODE_SIGNING_REQUIRED=YES

# 4. 构建 Release 归档包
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

如需重新生成多尺寸矢量图标资源，可执行：

```bash
swift Design/render-icon.swift
```

---

## 项目结构

| 路径 | 说明 |
| :--- | :--- |
| [`LexiCPE/LexiCPEApp.swift`](LexiCPE/LexiCPEApp.swift) | macOS 应用入口、主窗口、快捷键命令菜单与常驻菜单栏 `MenuBarExtra` |
| [`LexiCPE/Core/`](LexiCPE/Core/) | 原生 HTTP 客户端（`CPENative`）、`HWScram`（SCRAM-SHA256/PBKDF2）、XML 解析、`CPEBridge` 会话管理、状态模型、凭据存储与 SHA-256 更新器 |
| [`LexiCPE/Views/`](LexiCPE/Views/) | 概览仪表盘、短信中心、设备控制、锁频锁小区、参数检视、偏好设置、登录页与更新日志 |
| [`LexiCPETests/`](LexiCPETests/) | 离线单元测试：SCRAM/PBKDF2 向量校验、XML 解码、本地凭据存储、速率采样、轮询策略与更新校验 |
| [`Design/`](Design/) | 矢量图标定义（`AppIcon.svg`）与 CoreGraphics 多尺寸渲染脚本（`render-icon.swift`） |
| [`.github/workflows/build.yml`](.github/workflows/build.yml) | GitHub Actions 自动测试、构建打包与 Release 发布工作流 |

---

## 许可协议

本项目采用 **[MITNC-1.0](LICENSE)**。

该许可不向 Anthropic 及第 2 条列明的其他主体授予权利。再分发时须保留版权声明、许可声明和第 2 条。

> 本工具仅用于管理你本人拥有管理权限的局域网 5G CPE 网关设备，不包含任何遥测上报或第三方服务依赖。
