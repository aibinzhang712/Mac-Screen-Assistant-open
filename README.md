<div align="center">

<img src="docs/assets/app-icon.png" width="112" height="112" alt="屏幕助手 App Icon" />

# 屏幕助手 · Mac Screen Assistant

**纯原生 Swift + AppKit / SwiftUI 打造的 macOS 屏幕与显示辅助工具（Apple Silicon · 零第三方依赖）**

简体中文 | [English](README_EN.md)

[![Release](https://img.shields.io/github/v/release/aibinzhang712/Mac-Screen-Assistant-open?style=flat-square&color=007AFF)](https://github.com/aibinzhang712/Mac-Screen-Assistant-open/releases/latest)
[![Unit Tests](https://github.com/aibinzhang712/Mac-Screen-Assistant-open/actions/workflows/test.yml/badge.svg)](https://github.com/aibinzhang712/Mac-Screen-Assistant-open/actions/workflows/test.yml)
[![License: MIT](https://img.shields.io/github/license/aibinzhang712/Mac-Screen-Assistant-open?style=flat-square)](LICENSE)
[![Platform](https://img.shields.io/badge/Platform-macOS%2027%2B%20%7C%20Apple%20Silicon-black?style=flat-square&logo=apple)](https://github.com/aibinzhang712/Mac-Screen-Assistant-open/releases/latest)
[![Swift](https://img.shields.io/badge/Swift-6%20%7C%20AppKit%20%2B%20SwiftUI-F05138?style=flat-square&logo=swift&logoColor=white)](Sources/main.swift)
[![Zero Dependencies](https://img.shields.io/badge/Dependencies-Zero-34C759?style=flat-square)](#项目结构与技术说明)

</div>

---

## 项目简介

**屏幕助手（Mac Screen Assistant）** 是一款专为 Apple Silicon Mac 设计的轻量原生屏幕与显示辅助工具，直接通过命令行 `swiftc` 编译构建，不引入任何第三方库。

它把日常高频却分散在系统各处的屏幕与显示控制能力收拢到一个克制、低打扰的原生界面中——支持 **1/64 格细腻亮度调节**、**外接显示器 DDC/CI 硬件调光**、**一键观影模式与播放器全屏智能联动**、**免权限瞬时深色模式切换**、**屏幕常亮定时**、**`⌘ ↩` 窗口快捷铺满** 与 **防误触屏幕清洁模式**。

---

## 界面预览

<div align="center">
  <img src="docs/assets/desktop-control-center.jpg" width="100%" alt="桌面居中快捷控制中心" />
  <br />
  <sub><b>桌面居中快捷控制中心</b> · Bento 毛玻璃双栏布局、多屏 DDC 标识与 1/64 精细滑杆</sub>
</div>

<br />

<table>
  <tr>
    <td align="center" width="50%">
      <img src="docs/assets/menubar-popover.jpg" width="100%" alt="状态栏控制中心面板" />
      <br />
      <sub><b>状态栏控制中心面板</b> · 紧凑快速调光与常用开关</sub>
    </td>
    <td align="center" width="50%">
      <img src="docs/assets/settings-window.jpg" width="100%" alt="三页签原生分组主窗口" />
      <br />
      <sub><b>三页签原生分组主窗口</b> · 显示与亮度 / 观影与场景 / 工具与通用</sub>
    </td>
  </tr>
</table>

---

## 核心功能

### 1. 三种原生交互入口
- **桌面居中控制中心**：点击程序坞图标或启动应用时在桌面居中弹出 Bento 风格毛玻璃快捷面板，按 `Esc` 或点击外部即收起。
- **控制中心状态栏面板**：左键点击状态栏图标展开紧凑控制面板，右键打开快捷菜单；支持隐藏状态栏图标（关闭主窗口时自动保留程序坞入口，防止找不到应用）。
- **三页签原生分组主窗口**：分为 **显示与亮度 / 观影与场景 / 工具与通用** 三大页签，固定安全高度不遮挡 Dock，完整响应浅色 / 深色系统外观。

### 2. 1/64 格精细亮度与多屏外接调光
- **1/64 格细腻亮度键**：监听系统亮度按键，在内建显示器上自动附带 `Option + Shift` 实现 1/64 格精细步进，并保留系统原生 HUD。
- **多屏路由与外接屏 DDC/CI**：
  - 鼠标位于外接显示器时，按键独立调节鼠标所在屏幕，并在对应副屏底部弹出轻量毛玻璃 HUD。
  - 在 Apple Silicon 上优先通过 `IOAVService` 发送 DDC/CI 指令（VCP `0x10`）调节显示器物理硬件背光；若显示器不支持 DDC/CI，则自动无缝回退至 `CGSetDisplayTransferByFormula` 软件调光，并在退出应用时自动还原色彩表。
  - 主窗口与控制面板同步列出多块显示器滑杆，支持分别调节。
- **悬停滚轮与触控板微调**：鼠标悬停在任意亮度或键盘背光滑杆上，直接滚动滚轮或双指轻划触控板即可逐格微调，无需拖拽。
- **键盘背光控制**：支持调节键盘背光亮度，并提供直观的 **`[ 自动 | 手动 ]`** 分段切换；环境光充足自动熄灭时给出柔和状态提示。

### 3. 一键观影模式 & 播放器全屏智能联动
- **一键观影模式（7 项快照无损还原）**：开启前自动将当前显示与系统状态持久化保存为快照，一键切换至沉浸观影环境；关闭后完整还原开启前状态：
  1. **深色模式** → 开启
  2. **原彩显示** → 关闭
  3. **自动调节亮度** → 关闭
  4. **夜览（Night Shift）** → 关闭
  5. **键盘背光** → 切为手动并调至 `0%`
  6. **顶部菜单栏** → 设为「仅全屏隐藏」
  7. **屏幕常亮** → 开启（不限时）
- **播放器全屏智能联动（可开关）**：自动检测全屏播放状态并触发观影模式，支持 **Apple TV、QuickTime Player、IINA、Infuse、VLC、Movist / Movist Pro、mpv、VidHub、SenPlayer、OmniPlayer、Elmedia Player、Kodi、Jellyfin Media Player、Plex** 以及 **腾讯视频、爱奇艺、优酷、哔哩哔哩、芒果 TV、网易爆米花** 等。切换桌面空间或暂退小窗选集时保持稳态不闪烁，退出播放器或手动关闭观影模式后自动还原（手动关闭后在播放器退出前不会再次强开），且不会误触发微信、会议类非播放器全屏窗口。

### 4. 原生系统显示开关 & 免权限深色模式
- **免权限瞬时深色模式**：优先调用 `SkyLight` 系统主题接口瞬时切换 macOS 全局浅色 / 深色外观，无需拉起 `osascript` 或请求「自动化」权限，并实时同步系统外观变化。
- **一站系统显示控制**：直接控制 **自动亮度调节**、**原彩显示**、**夜览**、**屏幕镜像 / 扩展桌面** 以及 **顶部菜单栏显示方式**（常驻显示 / 仅全屏隐藏 / 自动隐藏）。

### 5. 电源、窗口与实用工具
- **屏幕常亮（支持定时）**：通过 `IOPMAssertion` 阻止显示器与系统空闲休眠并定期声明用户活跃，提供 **不限时 / 30 分钟 / 1 小时 / 2 小时** 预设与实时倒计时。
- **窗口快捷铺满（`⌘ ↩` · 可开关）**：按下 `Command + 回车` 将当前前台窗口铺满所在屏幕可用区域，再次按下恢复原本窗口尺寸与位置。
- **屏幕清洁防误触模式**：全屏纯色遮罩（支持 **黑底 / 白底** 切换，方便检查灰尘与指纹），屏蔽键盘输入，鼠标静止 3 秒后自动隐藏光标与浮层，长按退出按钮约 0.8 秒退出防止擦拭误触。
- **立即息屏**：一键关闭显示器背光同时保持后台下载或编译任务运行，移动鼠标或按键唤醒。
- **开机静默自启 & 单实例保护**：基于 `LaunchAgent` 实现登录静默自启（从 `/Applications` 启动时自动修正脚本路径），并采用用户级文件锁保证单实例运行。

---

## 下载与安装

### 1. 下载 DMG 安装包
前往 [GitHub Releases](https://github.com/aibinzhang712/Mac-Screen-Assistant-open/releases/latest) 下载最新的 `屏幕助手-macOS-AppleSilicon.dmg`：

1. 如果旧版本正在运行，请先退出旧版程序。
2. 双击打开 DMG，将 **「屏幕助手.app」** 拖入旁边的 `Applications`（应用程序）文件夹。
3. 弹出磁盘映像，从「应用程序」中打开「屏幕助手」。

> [!NOTE]
> **关于本地签名与 Gatekeeper 提示**
> 本项目为纯免费开源软件，发布包采用本地 `ad hoc` 签名（未购置 Apple Developer ID 公证证书）。首次打开如遇 macOS 提示“无法验证开发者”或“已损坏”，可通过以下任一方式放行：
> - **图形界面**：打开 **系统设置 → 隐私与安全性**，在底部安全提示中点击 **「仍要打开」**；
> - **终端命令**（移除隔离属性）：
>   ```bash
>   xattr -cr /Applications/屏幕助手.app
>   ```

### 2. 权限说明

应用按最小权限原则设计，核心控制中心功能**开箱可用**：

| 权限项 | 适用功能 | 未授权时表现 |
| :--- | :--- | :--- |
| **无需额外权限** | 控制中心滑杆调光、外接屏 DDC/CI、深色模式、原彩/夜览/自动亮度/镜像开关、菜单栏显隐、屏幕常亮、立即息屏、开机自启 | 全部正常可用 |
| **辅助功能（Accessibility）** | `1/64` 精细亮度键拦截、屏幕清洁模式锁定键盘、`⌘ ↩` 窗口快捷铺满/还原 | 仅上述 3 项受限；主界面会提示并引导跳转至设置授权 |

> 若重新编译或替换新版 `.app` 后辅助功能仍显示待授权，请在 **系统设置 → 隐私与安全性 → 辅助功能** 中先移除旧条目，再重新勾选 `应用程序` 内的「屏幕助手」。

---

## 系统要求

- **硬件架构**：Apple Silicon Mac（`arm64`，M 系列芯片）
- **操作系统**：macOS 27.0 及以上
- **源码编译环境**（仅本地构建需要）：Xcode Command Line Tools（Swift 编译器）

---

## 从源码编译、测试与打包

```bash
# 1. 克隆仓库
git clone https://github.com/aibinzhang712/Mac-Screen-Assistant-open.git
cd Mac-Screen-Assistant-open

# 2. 编译应用并进行 ad hoc 签名校验（产物位于 build/屏幕助手.app）
./scripts/build.sh

# 3. 运行全部 9 组单元测试
./scripts/test.sh

# 4. 连同运行期 App Icon 检查一起执行完整测试（需先 build）
./scripts/test.sh --with-app-icon

# 5. 运行编译后的应用
open build/屏幕助手.app

# 6. 生成 DMG 安装包并执行 hdiutil verify 校验（产物位于 dist/屏幕助手-macOS-AppleSilicon.dmg）
./scripts/package.sh
```

---

## 项目结构与技术说明

```text
Mac-Screen-Assistant-open/
├── Sources/
│   ├── main.swift                       # 应用入口、事件监听、菜单栏与窗口生命周期编排
│   ├── DesktopControlCenterView.swift   # 桌面居中 Bento 毛玻璃控制中心面板
│   ├── MenuBarPopoverView.swift         # 状态栏控制中心弹出面板
│   ├── SettingsView.swift               # 三页签原生分组主窗口（显示/观影/工具）
│   ├── CleaningOverlayView.swift        # 全屏防误触屏幕清洁遮罩与长按退出交互
│   ├── ExternalBrightnessHUD.swift      # 外接显示器底部轻量毛玻璃亮度 HUD
│   ├── DesignTokens.swift               # 统一颜色、字号、圆角、动效与布局 Design Tokens
│   ├── DisplayBrightness.swift          # 多屏亮度路由、IOAVService DDC/CI 与 Gamma 回退调光
│   ├── DisplayFeatures.swift            # 自动亮度、原彩、夜览、键盘背光、屏幕镜像与菜单栏模式
│   ├── AppearanceManager.swift          # SkyLight 瞬时深色模式切换与外观状态管理
│   ├── TheaterMode.swift                # 一键观影模式 7 项状态快照、持久化与无损还原
│   ├── PlayerFullScreenMonitor.swift    # 媒体播放器识别与全屏观影生命周期监听
│   ├── WindowMaximizeShortcut.swift     # ⌘↩ 全局窗口铺满与原始尺寸还原
│   ├── KeepAwake.swift                  # IOPMAssertion 屏幕常亮与定时倒计时
│   ├── StartupManager.swift             # LaunchAgent 登录自启与路径自动修复
│   ├── SingleInstance.swift             # 文件锁单实例互斥保护
│   └── AppIcon.swift                    # 运行期程序坞图标渲染与自检
├── Resources/                           # Info.plist、应用图标与安装包说明
├── scripts/                             # build.sh / test.sh / package.sh 构建测试打包脚本
├── tests/                               # 9 个核心模块的独立单元测试套件
├── LICENSE                              # MIT 开源协议
├── CHANGELOG.md                         # 版本变更记录
├── CONTRIBUTING.md                      # 贡献指南与编译规范
└── SECURITY.md                          # 安全与隐私说明
```

### 技术实现说明
- **零第三方依赖**：仅使用 macOS 系统原生框架（`AppKit`、`SwiftUI`、`IOKit`、`CoreGraphics`、`ApplicationServices`）并通过 `swiftc` 直接编译。
- **动态符号按需加载**：部分 macOS 显示特性没有公开高阶 API，项目通过 `dlopen` / `dlsym` 按需调用系统私有框架实现原生体验：
  - `DisplayServices.framework`：内建屏亮度读写与自动亮度控制
  - `CoreBrightness.framework`：原彩显示（True Tone）、夜览（Night Shift）与键盘背光状态管理
  - `SkyLight.framework`：全局浅色 / 深色主题切换及菜单栏显隐控制
  - `IOKit`（`IOAVService`）：Apple Silicon 外接显示器硬件 DDC/CI I2C 通信

---

## 隐私声明

- **100% 本地运行**：所有界面交互、亮度控制、快照存储与自动化逻辑均在本地完成。
- **零网络请求**：应用不包含任何网络请求代码，不收集、上传或分析任何使用数据与设备信息。
- **本地状态存储**：仅使用系统 `UserDefaults`、应用支持目录快照及 `~/Library/LaunchAgents`（仅开启登录自启时）保存用户偏好。

---

## 常见问题（FAQ）

<details>
<summary><strong>1. 外接显示器亮度条或亮度键没有反应？</strong></summary>

- 请确认外接显示器菜单（OSD）中已开启 **DDC/CI** 支持；部分通过特定扩展坞或老旧 HDMI 线连接的显示器可能会屏蔽 I2C 信号。
- 若显示器不支持硬件 DDC/CI，应用会自动切换为软件 Gamma 调光（支持调节画面亮度，但不改变显示器物理背光功率）。

</details>

<details>
<summary><strong>2. 为什么重新编译或覆盖安装后“辅助功能”失效了？</strong></summary>

因为发布包与本地构建默认采用 `ad hoc` 本地签名，新构建产物的代码签名哈希会变化。请打开 **系统设置 → 隐私与安全性 → 辅助功能**，选中旧的「屏幕助手」点击 `-` 移除，然后重新添加并勾选 `/Applications/屏幕助手.app`。

</details>

<details>
<summary><strong>3. 为什么项目源码里不使用 SwiftUI 的 <code>@State</code>？</strong></summary>

为了保持零 Xcode 工程文件、直接使用命令行 `swiftc Sources/*.swift` 极速编译（无需挂载 `SwiftUIMacros` 插件），项目中的视图局部状态统一采用 `@StateObject` 搭配轻量的 `ObservableObject` 包装类（`ObservableBox`），详细规范见 [CONTRIBUTING.md](CONTRIBUTING.md)。

</details>

---

## 参与贡献

欢迎提交 Issue 反馈 Bug、外接显示器兼容情况或功能建议，也欢迎直接提交 Pull Request。提交代码前请先阅读 [贡献指南 (CONTRIBUTING.md)](CONTRIBUTING.md) 并确保 `./scripts/build.sh` 与 `./scripts/test.sh` 全部通过。

---

## 开源协议

本项目基于 [MIT License](LICENSE) 开源。
