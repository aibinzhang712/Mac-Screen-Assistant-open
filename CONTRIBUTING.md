# 参与贡献 · Contributing Guide

感谢你对 **屏幕助手（Mac Screen Assistant）** 的关注与支持！无论你是报告 Bug、反馈外接显示器兼容性，还是提交代码改进，都非常欢迎。

---

## 提交 Issue 前的建议

1. 先搜索已有 [Issues](https://github.com/aibinzhang712/Mac-Screen-Assistant-open/issues)，确认问题未被重复提交。
2. 如果是外接显示器调光或硬件特性问题，请尽量附带：
   - Mac 型号（如 M3 MacBook Pro）与 macOS 版本
   - 外接显示器型号及连接方式（USB-C / HDMI / 扩展坞）
   - 显示器 OSD 中是否开启了 DDC/CI
   - 辅助功能权限是否已授权

---

## 本地开发环境

### 环境要求
- Apple Silicon Mac（`arm64`）
- macOS 27.0+
- Xcode Command Line Tools（`swiftc`）

### 构建与打包
```bash
# 编译、校验本地签名并缓存 build/屏幕助手.zip
./scripts/build.sh

# 使用当前缓存生成并校验 DMG，打印 SHA-256
./scripts/package.sh --skip-build
```

也可使用 `./scripts/package.sh` 一次完成构建与打包。自 1.1.8（构建 10）起，应用内的 `Contents/Resources/BuildInfo.txt` 记录 `baseCommit`、`inputs`、`target`、`version` 和 `build`。缓存过期时请重新构建。临时应用由脚本清理，安装请按 [README](README.md#下载与安装) 从 DMG 拖入「应用程序」。

### 按需测试

默认跳过测试，只有用户明确要求时才执行指定范围。工作流仅支持手动触发（`workflow_dispatch`），推送和提交 PR 不自动运行。测试产物保存在临时目录，图标检查使用上述 ZIP 缓存。

```bash
./scripts/test.sh --suite startup  # 仅登录自启，九组中选一组
./scripts/test.sh                  # 全部九组
./scripts/test.sh --app-icon-only  # 仅运行期图标
./scripts/test.sh --with-app-icon  # 全部九组及运行期图标
```

---

## 架构与 SwiftUI 编译约束（重要）

本项目**不使用 `.xcodeproj`**，而是直接通过 `scripts/build.sh` 调用命令行 `swiftc` 编译 `Sources/*.swift`。在修改或新增代码时，请务必遵守以下项目约束：

1. **禁止在视图中使用 `@State` 等 SwiftUI 宏**：
   - 命令行 `swiftc` 未挂载 `SwiftUIMacros`，使用 `@State` 会导致编译报错或宏展开异常。
   - 视图局部交互状态请统一使用 `@StateObject` 配合轻量 `ObservableObject` 包装类（参考项目中的 `ObservableBox` / `CleaningObservableBox`）。
2. **胶囊描边渲染规范**：
   - 在 macOS 27 SwiftUI 中，避免直接使用 `Capsule().strokeBorder(...)`（会在胶囊左右两端产生 1px 竖线渲染瑕疵）。
   - 请统一改用 `.stroke(..., lineWidth: w * 2).clipShape(Capsule())`，并将阴影保留在 `.clipShape(...)` 之外。
3. **浅色 / 深色主题过渡稳定性**：
   - 主题表面切换请使用 `ZStack` + `opacity` 交叉过渡，保持卡片与控件的结构身份稳定，避免切换途中动画重置或点击失效。
4. **清洁模式光标隐藏配对**：
   - 隐藏与恢复鼠标指针必须通过 `setCursorHidden(_:)` 严格 1:1 配对 `NSCursor.hide()` 与 `NSCursor.unhide()`，并在退出清洁模式及 `applicationWillTerminate` 时强制恢复。
5. **零第三方依赖 & 零联网**：
   - 请保持零外部依赖与 100% 本地运行原则，不要引入第三方包管理器或任何网络请求。

---

## Pull Request 流程

1. Fork 本仓库并从 `main` 创建特性分支（如 `feat/ddc-support` 或 `fix/popover-layout`）。
2. 保持改动聚焦单一主题。涉及亮度计算、观影恢复、全屏检测或窗口铺满等核心逻辑时，同步在 `tests/` 下补充对应场景。
3. 使用 PR 模板说明改动动机、方案和实际构建结果。逐项说明测试范围、结果或未执行情况。
4. 公开贡献 PR 请勿提交 `build/`、`dist/*.dmg` 或 `.DS_Store`。开发仓库按项目规范同步安装包，公开发版另行处理，实际可下载的版本以 [GitHub Releases](https://github.com/aibinzhang712/Mac-Screen-Assistant-open/releases/latest) 为准。
