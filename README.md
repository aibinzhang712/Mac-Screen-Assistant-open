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

它把日常高频却分散在系统各处的屏幕与显示控制能力收拢到一个克制、低打扰的原生界面中——支持 **1/64 格细腻亮度调节**、**外接显示器 DDC/CI 硬件调光**、**一键观影模式与播放器全屏智能联动**、**系统深色模式切换**、**屏幕常亮定时**、**`⌘ ↩` 窗口快捷铺满** 与 **防误触屏幕清洁模式**。

---

## 1.1.8（构建 13）变化

构建 13 修复了系统无法返回当前聚焦应用时，按 `⌘ ↩` 无法铺满窗口的问题。助手会核对按键时的应用是否仍在前台、焦点是否仍在同一窗口。切换应用或窗口后会取消本次操作，已铺满或处于系统全屏模式的窗口保持原样。

构建 12 让两个快捷面板各用一份视图完成测量和显示，在三处控制面板中单独刷新发生变化的亮度行，合并短时间内的重复刷新，保留精确输入与最后一次调节值。页签切换沿用原有动画，窗口不可见时跳过过渡。屏幕休眠时暂停播放器窗口查询，仍跟踪播放器退出，在屏幕唤醒时重新检查。

构建 11 减少后台刷新。主设置页首次打开时创建，两个快捷面板隐藏后暂停刷新，闲置约 20 秒释放临时视图。普通键盘监听进入低频检查，主动重检和唤醒仍立即生效。播放器联动按进程变化更新，连续拖动外屏亮度时合并重复写入。

观影模式逐项记录设置的恢复进度，多屏调光区分设备和待确认的亮度值。快捷键支持排除应用，窄屏控制中心改用单列，内容过高时可滚动。开发仓库同步与公开发行分开进行，公开版本和安装包以 [GitHub Releases](https://github.com/aibinzhang712/Mac-Screen-Assistant-open/releases/latest) 为准。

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
  - 以按下亮度键时鼠标所在的屏幕为目标，长按途中跨屏不会改调另一块屏。外屏调光时在对应屏幕底部显示亮度提示。
  - 优先使用 `IOAVService` 发送 DDC/CI 指令（VCP `0x10`）。无法唯一识别控制通道时跳过硬件写入。软件 Gamma 调光可用时，应用会记录接管前的曲线，切回硬件或正常退出时尝试撤销自身的改动。
  - 主窗口与控制面板同步列出多块显示器滑杆，支持分别调节。
- **悬停滚轮与触控板微调**：鼠标悬停在任意亮度或键盘背光滑杆上，直接滚动滚轮或双指轻划触控板即可逐格微调，无需拖拽。
- **键盘背光控制**：支持调节键盘背光亮度，并提供直观的 **`[ 自动 | 手动 ]`** 分段切换；环境光充足自动熄灭时给出柔和状态提示。

### 3. 一键观影模式 & 播放器全屏智能联动
- **一键观影模式** 会先保存本地快照，再按设备能力调整以下七项设置。
  1. **深色模式** → 开启
  2. **原彩显示** → 关闭
  3. **自动调节亮度** → 关闭
  4. **夜览（Night Shift）** → 关闭
  5. **键盘背光** → 切为手动并调至 `0%`
  6. **顶部菜单栏** → 设为「仅全屏隐藏」
  7. **屏幕常亮** → 开启（不限时）
- **播放器全屏智能联动（可开关）**：自动检测全屏播放状态并触发观影模式，支持 **Apple TV、QuickTime Player、IINA、Infuse、VLC、Movist / Movist Pro、mpv、VidHub、SenPlayer、OmniPlayer、Elmedia Player、Kodi、Jellyfin Media Player、Plex** 以及 **腾讯视频、爱奇艺、优酷、哔哩哔哩、芒果 TV、网易爆米花** 等。切换桌面或暂时退出全屏选集时保持观影。关联的播放器全部退出或关闭自动联动时，自动开启的观影会结束。手动开启的观影由用户关闭。
- **恢复与重试**　重启助手时会重新确认自动观影关联的播放器。退出观影时，应用逐项恢复本次更改，原先使用系统自动外观时恢复自动策略。未能确认恢复的项目保留在快照中，设备重新可用后可再点观影开关重试。旧版快照缺少外观策略时，请在系统设置中确认，助手不会据此自动开启不限时常亮。

### 4. 原生系统显示开关与深色模式
- **深色模式** 优先调用 `SkyLight`。接口不可用或切换失败时，可能通过 `osascript` 调用 System Events，届时系统可能请求「自动化」权限。
- **自动亮度** 优先调节内建屏。如果内建屏不可用，仅在能唯一识别目标外屏时调节该屏。
- **屏幕镜像** 默认以系统主屏为来源。主窗口显示来源和目标，快捷面板可悬停查看。已有部分镜像时，关闭镜像仅解除所示组的镜像关系。
- 还可切换 **原彩显示**、**夜览** 以及 **顶部菜单栏显示方式**（常驻显示 / 仅全屏隐藏 / 自动隐藏）。

### 5. 电源、窗口与实用工具
- **屏幕常亮（支持定时）**：通过 `IOPMAssertion` 阻止显示器与系统空闲休眠并定期声明用户活跃，提供 **不限时 / 30 分钟 / 1 小时 / 2 小时** 预设与实时倒计时。
- **窗口快捷铺满（`⌘ ↩` · 可开关）**。按 `Command + 回车` 将当前窗口铺满所在屏幕的可用区域。成功后，灵动岛显示「窗口已最大化」并播放一声轻响。没有刘海屏时，提示显示在窗口所在屏幕的顶部。已铺满时再按，窗口保持原位，也不会重复提示。在「工具与通用 → 窗口快捷铺满 → 排除应用」中选择应用，可保留该应用原有的快捷键。
- **屏幕清洁防误触模式**：全屏纯色遮罩（支持 **黑底 / 白底** 切换，方便检查灰尘与指纹），屏蔽键盘输入，鼠标静止 3 秒后自动隐藏光标与浮层，长按退出按钮约 0.8 秒退出防止擦拭误触。
- **立即息屏** 请求关闭显示器，移动鼠标或按键可唤醒。系统后续休眠遵循电源设置，下载和编译仍可能暂停。
- **登录自启与单实例保护**　先从「应用程序」打开助手，再启用登录自启。登录时通过 `LaunchAgent` 在后台启动，不主动弹出快捷面板或辅助功能授权请求。用户级文件锁用于避免重复启动。

---

## 下载与安装

### 1. 下载 DMG 安装包
前往 [GitHub Releases](https://github.com/aibinzhang712/Mac-Screen-Assistant-open/releases/latest) 下载最新的 Apple Silicon DMG 安装包：

1. 如果旧版本正在运行，请先退出旧版程序。
2. 双击打开 DMG，将 **「屏幕助手.app」** 拖入旁边的 `Applications`（应用程序）文件夹。
3. 弹出磁盘映像，从「应用程序」中打开「屏幕助手」。

> [!NOTE]
> **关于本地签名与 Gatekeeper 提示**
> 本项目默认使用本地 `ad hoc` 签名，未经 Apple 公证。若发布页提供 SHA-256，请先比对下载文件的摘要。
> - 若仅提示无法验证开发者，确认来源可信且文件未被改动后，可在「系统设置 → 隐私与安全性」中选择「仍要打开」。
> - 若提示应用已损坏、被修改、将损坏电脑，或摘要不匹配，请停止安装并从可信来源重新获取。详见 [Apple 安全打开 App 指南](https://support.apple.com/zh-cn/102445)。

### 2. 权限说明

| 权限项 | 适用功能 | 未授权时表现 |
| --- | --- | --- |
| 通常无需额外授权 | 滑杆调光、DDC/CI、原彩、夜览、自动亮度、镜像、菜单栏、常亮、息屏及登录自启 | 取决于设备、系统接口及安装位置 |
| 辅助功能 | 亮度键微调、清洁时锁定键盘、`⌘ ↩` 窗口铺满及播放器全屏识别 | 前三项不可用。全屏识别仍可参考窗口尺寸，准确性可能降低 |
| 自动化 | 深色模式切换的 System Events 备用路径 | 主路径仍可用时无需授权，备用路径可能失败 |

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

# 2. 编译、签名并保存构建缓存 build/屏幕助手.zip
./scripts/build.sh

# 3. 使用构建缓存生成并校验 dist/屏幕助手-macOS-AppleSilicon.dmg
./scripts/package.sh --skip-build
```

也可以直接运行 `./scripts/package.sh` 完成构建和打包。按上面的安装步骤从 DMG 安装或替换应用，弹出磁盘映像后从「应用程序」打开。构建和打包期间的 `.app` 会随临时目录自动清理，避免 Spotlight 显示多个「屏幕助手」。

应用内的 `Contents/Resources/BuildInfo.txt` 记录基础提交、构建输入摘要、目标平台、版本与构建号（`baseCommit`、`inputs`、`target`、`version`、`build`）。`--skip-build` 拒绝过期缓存。打包完成后脚本打印 DMG 的 SHA-256。

本地构建的 1.1.8（13）安装包 SHA-256 为 `c843dc07a32a6af9a3a95478d83e2c266cad74aec176e2ef9a6843aab3b8e853`。重新打包后请以新摘要为准。

测试仅按用户明确指定的范围运行。开发仓工作流仅支持手动触发，可选择单组、全部九组或运行期图标检查。测试产物放在系统临时目录，图标检查使用上述 ZIP 缓存。

```bash
./scripts/test.sh --suite startup  # 仅登录自启，九组中选一组
./scripts/test.sh                  # 9 组单元测试
./scripts/test.sh --app-icon-only  # 单独检查运行期图标
./scripts/test.sh --with-app-icon  # 9 组单元测试及运行期图标检查
```

---

## 项目结构与技术说明

```text
Mac-Screen-Assistant-open/
├── Sources/
│   ├── main.swift                       # 应用入口、共享状态与窗口生命周期
│   ├── AppMenus.swift                   # 系统菜单和状态栏右键菜单
│   ├── KeyboardMonitor.swift            # 权限、按键转发与事件监听恢复
│   ├── CleaningSession.swift            # 清洁遮罩、换屏与光标恢复
│   ├── AppTheaterModeEnvironment.swift  # 观影设置与系统控制器的连接
│   ├── DesktopControlCenterView.swift   # 桌面居中 Bento 毛玻璃控制中心面板
│   ├── MenuBarPopoverView.swift         # 状态栏控制中心弹出面板
│   ├── SettingsView.swift               # 三页签原生分组主窗口（显示/观影/工具）
│   ├── CleaningOverlayView.swift        # 全屏防误触屏幕清洁遮罩与长按退出交互
│   ├── ExternalBrightnessHUD.swift      # 外接显示器底部轻量毛玻璃亮度 HUD
│   ├── DesignTokens.swift               # 统一颜色、字号、圆角、动效与布局 Design Tokens
│   ├── DisplayBrightness.swift          # 多屏亮度路由、IOAVService DDC/CI 与 Gamma 回退调光
│   ├── DisplayFeatures.swift            # 自动亮度、原彩、夜览、键盘背光、屏幕镜像与菜单栏模式
│   ├── AppearanceManager.swift          # 系统外观切换与状态管理
│   ├── TheaterMode.swift                # 观影快照、逐项恢复与重试
│   ├── PlayerFullScreenMonitor.swift    # 媒体播放器识别与全屏观影生命周期监听
│   ├── WindowMaximizeShortcut.swift     # ⌘↩ 将当前窗口铺满屏幕可用区域
│   ├── WindowMaximizeFeedback.swift     # 最大化成功后的灵动岛提示与音效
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
  - `DisplayServices.framework`：显示器亮度读写与自动亮度控制
  - `CoreBrightness.framework`：原彩显示（True Tone）、夜览（Night Shift）与键盘背光状态管理
  - `SkyLight.framework`：全局浅色 / 深色主题切换及菜单栏显隐控制
  - `IOKit`（`IOAVService`）：Apple Silicon 外接显示器硬件 DDC/CI I2C 通信

---

## 隐私声明

- **100% 本地运行**：所有界面交互、亮度控制、快照存储与自动化逻辑均在本地完成。
- **零网络请求**：应用不包含任何网络请求代码，不收集、上传或分析任何使用数据与设备信息。
- **本地状态存储**：使用 `UserDefaults` 保存偏好、排除应用、观影快照及播放器会话信息，用户缓存目录中保存实例锁。登录自启配置位于 `~/Library/LaunchAgents`。

---

## 常见问题（FAQ）

<details>
<summary><strong>1. 外接显示器亮度条或亮度键没有反应？</strong></summary>

- 请确认外接显示器菜单（OSD）中已开启 **DDC/CI** 支持；部分通过特定扩展坞或老旧 HDMI 线连接的显示器可能会屏蔽 I2C 信号。
- 悬停在调光模式标签上可查看原因。软件 Gamma 调光仅改变画面亮度，不改变显示器物理背光功率。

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

欢迎提交 Issue 反馈 Bug、外接显示器兼容情况或功能建议，也欢迎直接提交 Pull Request。提交代码前请先阅读 [贡献指南 (CONTRIBUTING.md)](CONTRIBUTING.md)，说明实际构建和测试情况，未执行的项目请明确标注。

---

## 开源协议

本项目基于 [MIT License](LICENSE) 开源。
