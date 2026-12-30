import AppKit
import SwiftUI

private struct PopoverModuleSurface: View {
    @Environment(\.colorSchemeContrast) private var contrast
    let isDark: Bool
    let reduceTransparency: Bool
    var cornerRadius: CGFloat = 12

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let borderColor = contrast == .increased
            ? Color(nsColor: .separatorColor)
            : Color.primary.opacity(isDark ? 0.07 : 0.045)
        let borderWidth: CGFloat = contrast == .increased ? 1.0 : 0.5

        shape
            .fill(reduceTransparency ? AnyShapeStyle(Color(nsColor: .controlBackgroundColor)) : AnyShapeStyle(.fill.quaternary))
            .overlay(
                shape.strokeBorder(borderColor, lineWidth: borderWidth)
            )
            .allowsHitTesting(false)
    }
}

private struct PopoverTileButtonStyle: ButtonStyle {
    let reduceMotion: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1.0)
            .animation(DSMotion.press(reduceMotion), value: configuration.isPressed)
    }
}

private struct PopoverControlTile<Subtitle: View, Accessory: View>: View {
    @Environment(\.colorSchemeContrast) private var contrast
    let title: String
    let systemImage: String
    let isActive: Bool
    let isEnabled: Bool
    let isDark: Bool
    let reduceTransparency: Bool
    let reduceMotion: Bool
    let action: () -> Void
    @ViewBuilder let subtitle: () -> Subtitle
    @ViewBuilder let accessory: () -> Accessory

    @StateObject private var hovered = ObservableBox(false)

    var body: some View {
        let activeOn = isActive && isEnabled
        let hasAccessory = (Accessory.self != EmptyView.self)
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        let borderColor = contrast == .increased
            ? Color(nsColor: .separatorColor)
            : Color.primary.opacity(isDark ? 0.07 : 0.045)
        let borderWidth: CGFloat = contrast == .increased ? 1.0 : 0.5

        ZStack(alignment: .trailing) {
            Button {
                Haptics.tick()
                action()
            } label: {
                HStack(spacing: 10) {
                    ZStack {
                        Circle()
                            .fill(.fill.tertiary)
                            .frame(width: 32, height: 32)

                        Circle()
                            .fill(DSAccent.blue(isDark))
                            .frame(width: 32, height: 32)
                            .opacity(activeOn ? 1 : 0)

                        Image(systemName: systemImage)
                            .font(.system(size: 14, weight: .regular))
                            .foregroundStyle(
                                activeOn
                                    ? AnyShapeStyle(Color.white)
                                    : (isEnabled ? AnyShapeStyle(.primary) : AnyShapeStyle(.tertiary))
                            )
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                            .font(DSFont.cardTitle)
                            .foregroundStyle(isEnabled ? AnyShapeStyle(.primary) : AnyShapeStyle(.tertiary))
                            .lineLimit(1)

                        subtitle()
                    }

                    Spacer(minLength: 0)
                }
                .padding(.leading, 11)
                .padding(.trailing, hasAccessory ? 38 : 11)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                .background {
                    ZStack {
                        shape.fill(reduceTransparency ? AnyShapeStyle(Color(nsColor: .controlBackgroundColor)) : AnyShapeStyle(.fill.quaternary))
                        shape.fill(.fill.tertiary)
                            .opacity(hovered.value && isEnabled ? 1 : 0)
                    }
                }
                .overlay(
                    shape.strokeBorder(borderColor, lineWidth: borderWidth)
                )
                .contentShape(shape)
            }
            .buttonStyle(PopoverTileButtonStyle(reduceMotion: reduceMotion))
            .disabled(!isEnabled)

            if hasAccessory {
                accessory()
                    .padding(.trailing, 10)
            }
        }
        .onHover { hovered.value = $0 }
        .animation(DSMotion.snappy(reduceMotion), value: activeOn)
        .animation(.easeOut(duration: 0.14), value: hovered.value)
    }
}

private struct PopoverDurationTrigger: View {
    let isAwake: Bool
    let selectedDuration: TimeInterval?
    let onActivate: (TimeInterval?) -> Void
    let onTurnOff: () -> Void

    @StateObject private var hovered = ObservableBox(false)
    @StateObject private var anchor = NativeMenuAnchorHolder()

    var body: some View {
        Button {
            Haptics.tick()
            NativeDurationMenuPresenter.popUpQuickAction(
                from: anchor.view,
                isAwake: isAwake,
                selected: selectedDuration,
                onActivate: onActivate,
                onTurnOff: onTurnOff
            )
        } label: {
            Image(systemName: "chevron.down")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(hovered.value ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                .frame(width: 22, height: 22)
                .background(
                    Circle()
                        .fill(.fill.tertiary)
                        .opacity(hovered.value ? 1 : 0)
                )
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .background(NativeMenuAnchorBridge(holder: anchor))
        .onHover { hovered.value = $0 }
        .animation(.easeOut(duration: 0.14), value: hovered.value)
        .help(isAwake ? "切换常亮时长或关闭" : "选择时长并开启屏幕常亮")
        .accessibilityLabel(isAwake ? "切换常亮时长" : "选择时长并开启屏幕常亮")
    }
}

private struct PopoverMenuBarControlRow: View {
    let mode: MenuBarVisibilityMode
    let isDark: Bool
    let reduceTransparency: Bool
    let reduceMotion: Bool
    let onSelect: (MenuBarVisibilityMode) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 6) {
                Image(systemName: "menubar.rectangle")
                    .font(.system(size: 13, weight: .regular))
                    .foregroundStyle(.secondary)

                Text("顶部菜单栏")
                    .font(DSFont.cardTitle)
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Spacer(minLength: 4)

                if mode == .desktopOnly {
                    Text("仅桌面隐藏")
                        .font(DSFont.popoverSubtitle)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            TactileSegmentedControl(
                segments: MenuBarVisibilityMode.panelSegments,
                selectedIndex: mode.panelIndex,
                isEnabled: true,
                tint: .brightness,
                isDark: isDark,
                reduceMotion: reduceMotion,
                isCompact: false,
                trackHeight: 26,
                fixedWidth: nil,
                isOnGlass: true
            ) { index in
                onSelect(MenuBarVisibilityMode.panelModes[index])
            }
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 11)
        .background(PopoverModuleSurface(isDark: isDark, reduceTransparency: reduceTransparency))
        .help("切换顶部菜单栏：常驻显示、仅全屏隐藏或自动隐藏")
    }
}

private struct PopoverQuickActionButton: View {
    @Environment(\.colorSchemeContrast) private var contrast
    let title: String
    let systemImage: String
    let isEnabled: Bool
    let isDark: Bool
    let reduceTransparency: Bool
    let reduceMotion: Bool
    let action: () -> Void

    @StateObject private var hovered = ObservableBox(false)

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        let borderColor = contrast == .increased
            ? Color(nsColor: .separatorColor)
            : Color.primary.opacity(isDark ? 0.07 : 0.045)
        let borderWidth: CGFloat = contrast == .increased ? 1.0 : 0.5

        Button {
            Haptics.tap()
            action()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: systemImage)
                    .font(.system(size: 13, weight: .regular))
                    .foregroundStyle(isEnabled ? AnyShapeStyle(.secondary) : AnyShapeStyle(.tertiary))

                Text(title)
                    .font(DSFont.rowTitle)
                    .foregroundStyle(isEnabled ? AnyShapeStyle(.primary) : AnyShapeStyle(.tertiary))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 38)
            .background {
                ZStack {
                    shape.fill(reduceTransparency ? AnyShapeStyle(Color(nsColor: .controlBackgroundColor)) : AnyShapeStyle(.fill.quaternary))
                    shape.fill(.fill.tertiary)
                        .opacity(hovered.value && isEnabled ? 1 : 0)
                }
            }
            .overlay(
                shape.strokeBorder(borderColor, lineWidth: borderWidth)
            )
            .contentShape(shape)
        }
        .buttonStyle(PopoverTileButtonStyle(reduceMotion: reduceMotion))
        .disabled(!isEnabled)
        .onHover { hovered.value = $0 }
        .animation(.easeOut(duration: 0.14), value: hovered.value)
    }
}

private struct PopoverFooterButton: View {
    let title: String
    var systemImage: String? = nil
    let isDestructive: Bool
    let action: () -> Void

    @StateObject private var hovered = ObservableBox(false)

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)

        Button {
            Haptics.tap()
            action()
        } label: {
            HStack(spacing: 5) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 12, weight: .regular))
                }
                Text(title)
                    .font(DSFont.button)
            }
            .foregroundStyle(
                isDestructive && hovered.value
                    ? AnyShapeStyle(Color(nsColor: .systemRed))
                    : (hovered.value ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
            )
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                shape
                    .fill(
                        isDestructive
                            ? AnyShapeStyle(Color(nsColor: .systemRed).opacity(0.14))
                            : AnyShapeStyle(.fill.quaternary)
                    )
                    .opacity(hovered.value ? 1 : 0)
            )
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { hovered.value = $0 }
        .animation(.easeOut(duration: 0.14), value: hovered.value)
    }
}

private struct PopoverTheaterModeCard: View {
    @Environment(\.colorSchemeContrast) private var contrast
    let isActive: Bool
    let isDark: Bool
    let reduceTransparency: Bool
    let reduceMotion: Bool
    let action: () -> Void

    @StateObject private var hovered = ObservableBox(false)

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        let borderColor = contrast == .increased
            ? Color(nsColor: .separatorColor)
            : Color.primary.opacity(isDark ? 0.07 : 0.045)
        let borderWidth: CGFloat = contrast == .increased ? 1.0 : 0.5

        Button {
            Haptics.tick()
            action()
        } label: {
            HStack(spacing: 10) {
                ZStack {
                    Circle()
                        .fill(.fill.tertiary)
                        .frame(width: 32, height: 32)

                    Circle()
                        .fill(DSAccent.blue(isDark))
                        .frame(width: 32, height: 32)
                        .opacity(isActive ? 1 : 0)

                    Image(systemName: isActive ? "film.fill" : "film")
                        .font(.system(size: 14, weight: .regular))
                        .foregroundStyle(isActive ? AnyShapeStyle(Color.white) : AnyShapeStyle(.primary))
                        .contentTransition(.symbolEffect(.replace))
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("一键观影模式")
                        .font(DSFont.cardTitle)
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    Text(isActive ? "已开启 · 关闭后恢复观影前状态" : "深色 · 关原彩与背光 · 藏栏常亮")
                        .font(DSFont.popoverSubtitle)
                        .foregroundStyle(isActive ? AnyShapeStyle(DSAccent.blue(isDark)) : AnyShapeStyle(.secondary))
                        .lineLimit(1)
                }

                Spacer(minLength: 6)

                ZStack(alignment: isActive ? .trailing : .leading) {
                    ZStack {
                        Capsule(style: .continuous)
                            .fill(.fill.secondary)
                        Capsule(style: .continuous)
                            .fill(DSAccent.blue(isDark))
                            .opacity(isActive ? 1 : 0)
                    }

                    Circle()
                        .fill(Color.white)
                        .shadow(color: Color.black.opacity(isDark ? 0.30 : 0.16), radius: 1.5, y: 0.8)
                        .frame(width: 15, height: 15)
                        .padding(2)
                }
                .frame(width: 34, height: 19)
                .allowsHitTesting(false)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
            .background {
                ZStack {
                    shape.fill(reduceTransparency ? AnyShapeStyle(Color(nsColor: .controlBackgroundColor)) : AnyShapeStyle(.fill.quaternary))
                    shape.fill(.fill.tertiary)
                        .opacity(hovered.value ? 1 : 0)
                }
            }
            .overlay(
                shape.strokeBorder(borderColor, lineWidth: borderWidth)
            )
            .contentShape(shape)
        }
        .buttonStyle(PopoverTileButtonStyle(reduceMotion: reduceMotion))
        .onHover { hovered.value = $0 }
        .animation(DSMotion.snappy(reduceMotion), value: isActive)
        .animation(.easeOut(duration: 0.14), value: hovered.value)
        .accessibilityLabel("一键观影模式")
        .accessibilityValue(isActive ? "已开启" : "已关闭")
        .help("观影时联动可用的显示设置与屏幕常亮，全屏时隐藏菜单栏")
    }
}

struct MenuBarPopoverView: View {
    let state: SettingsState
    @ObservedObject private var updates: ControlSurfaceUpdates
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let panelWidth: CGFloat
    let maxPanelHeight: CGFloat

    init(state: SettingsState, panelWidth: CGFloat = DSLayout.popoverWidth, maxPanelHeight: CGFloat = 900) {
        self.state = state
        self.updates = state.popoverUpdates
        self.panelWidth = panelWidth
        self.maxPanelHeight = maxPanelHeight
    }

    var body: some View {
        let isDark = state.appAppearance.resolvesToDark(systemIsDark: colorScheme == .dark)

        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 6) {
                Text("屏幕助手")
                    .font(DSFont.popoverTitle)
                    .foregroundStyle(.primary)

                Spacer()

                HStack(spacing: 5) {
                    Circle()
                        .fill(state.ready ? DSAccent.green(isDark) : Color.orange)
                        .frame(width: 6, height: 6)
                    Text(state.listenerLabel)
                        .font(DSFont.popoverSubtitle)
                        .foregroundStyle(state.ready ? AnyShapeStyle(.secondary) : AnyShapeStyle(DSTint.warning.text(isDark)))
                }
                .help(state.ready ? "亮度键细调已启用" : state.status)
            }
            .padding(.horizontal, 2)

            PanelScrollRegion { controls(isDark: isDark) }

            Divider()
                .opacity(0.6)
                .padding(.top, 1)

            HStack {
                PopoverFooterButton(
                    title: "打开主窗口",
                    systemImage: "macwindow",
                    isDestructive: false,
                    action: state.openMainWindow
                )

                Spacer()

                PopoverFooterButton(
                    title: "退出",
                    isDestructive: true,
                    action: state.quit
                )
            }
        }
        .padding(14)
        .frame(width: panelWidth)
        .frame(maxHeight: maxPanelHeight)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: isDark)
    }

    private func controls(isDark: Bool) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            if !state.ready {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 12, weight: .regular))
                        .foregroundStyle(DSTint.warning.text(isDark))
                    Text(state.listenerIssue)
                        .font(DSFont.popoverSubtitle)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Spacer()
                    Button(state.listenerAction) {
                        Haptics.tap()
                        state.resolveListenerIssue()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.mini)
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(DSTint.warning.colors(isDark)[0].opacity(isDark ? 0.16 : 0.10))
                )
            }

            VStack(spacing: 11) {
                if state.displays.isEmpty && !state.keyboardBacklight.supported {
                    HStack {
                        Text("未检测到显示器")
                            .font(DSFont.cardTitle)
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                } else {
                    ForEach(Array(state.displays.enumerated()), id: \.element.id) { index, item in
                        if index > 0 {
                            Divider()
                                .opacity(0.6)
                        }

                        BrightnessContent(updates: updates.row(.display(item.id))) {
                            let display = state.currentDisplay(item)
                            VStack(alignment: .leading, spacing: 7) {
                                HStack(spacing: 6) {
                                    Image(systemName: display.isBuiltin ? "laptopcomputer" : "display")
                                        .font(.system(size: 13, weight: .regular))
                                        .foregroundStyle(.secondary)

                                    Text(display.name)
                                        .font(DSFont.cardTitle)
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                        .truncationMode(.tail)

                                    if display.mode != .native {
                                        Text(display.modeShortLabel)
                                            .font(DSFont.chip)
                                            .foregroundStyle(.secondary)
                                            .padding(.horizontal, 4)
                                            .padding(.vertical, 1)
                                            .background(
                                                RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                                                    .fill(.fill.tertiary)
                                            )
                                            .fixedSize(horizontal: true, vertical: false)
                                            .help(display.modeHelp)
                                    }

                                    Spacer(minLength: 4)

                                    Text(display.percentageText)
                                        .font(DSFont.percent)
                                        .foregroundStyle(.secondary)
                                }

                                DisplayBrightnessSlider(
                                    displayName: display.name,
                                    value: display.brightness,
                                    liveValue: { state.currentDisplay(item).brightness },
                                    isDarkWindow: isDark,
                                    reduceMotion: reduceMotion,
                                    isOnGlass: true
                                ) { nextValue in
                                    state.setDisplayBrightness(display.id, nextValue)
                                }
                            }
                        }
                    }

                    if state.keyboardBacklight.supported {
                        if !state.displays.isEmpty {
                            Divider()
                                .opacity(0.6)
                        }

                        BrightnessContent(updates: updates.row(.keyboard)) {
                            VStack(alignment: .leading, spacing: 7) {
                                HStack(spacing: 6) {
                                    Image(systemName: "keyboard")
                                        .font(.system(size: 13, weight: .regular))
                                        .foregroundStyle(.secondary)

                                    Text("键盘背光")
                                        .font(DSFont.cardTitle)
                                        .foregroundStyle(.primary)

                                    if state.keyboardBacklight.autoBrightnessSupported {
                                        KeyboardModeSwitch(
                                            isAuto: state.keyboardBacklight.autoBrightnessEnabled,
                                            isDark: isDark,
                                            reduceMotion: reduceMotion,
                                            isCompact: true,
                                            isOnGlass: true,
                                            onSelectAuto: state.setKeyboardAutoBrightness
                                        )
                                    }

                                    Spacer(minLength: 4)

                                    if state.keyboardBacklight.autoBrightnessEnabled && state.keyboardBacklight.isSaturated && state.keyboardBacklight.brightness <= 0.01 {
                                        Text("光线充足")
                                            .font(DSFont.chip)
                                            .foregroundStyle(.tertiary)
                                    }

                                    Text("\(Int((DisplayBrightnessMath.clamp(state.keyboardBacklight.brightness) * 100).rounded()))%")
                                        .font(DSFont.percent)
                                        .foregroundStyle(.secondary)
                                }

                                DisplayBrightnessSlider(
                                    displayName: "键盘背光",
                                    value: state.keyboardBacklight.brightness,
                                    liveValue: { state.keyboardBacklight.brightness },
                                    isDarkWindow: isDark,
                                    reduceMotion: reduceMotion,
                                    isOnGlass: true
                                ) { nextValue in
                                    state.setKeyboardBrightness(nextValue)
                                }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 12)
            .background(PopoverModuleSurface(isDark: isDark, reduceTransparency: reduceTransparency))

            PopoverTheaterModeCard(
                isActive: state.theaterMode,
                isDark: isDark,
                reduceTransparency: reduceTransparency,
                reduceMotion: reduceMotion
            ) {
                state.setTheaterMode(!state.theaterMode)
            }

            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    PopoverControlTile(
                        title: "自动亮度",
                        systemImage: state.autoBrightness.enabled ? "sun.max.fill" : "sun.max",
                        isActive: state.autoBrightness.enabled,
                        isEnabled: state.autoBrightness.canToggle,
                        isDark: isDark,
                        reduceTransparency: reduceTransparency,
                        reduceMotion: reduceMotion
                    ) {
                        state.setAutoBrightness(!state.autoBrightness.enabled)
                    } subtitle: {
                        Text(
                            state.autoBrightness.canToggle
                                ? (state.autoBrightness.enabled ? "开启" : "关闭")
                                : "不支持"
                        )
                        .font(DSFont.popoverSubtitle)
                        .foregroundStyle(state.autoBrightness.canToggle ? AnyShapeStyle(.secondary) : AnyShapeStyle(.tertiary))
                        .lineLimit(1)
                    } accessory: {
                        EmptyView()
                    }

                    PopoverControlTile(
                        title: "原彩显示",
                        systemImage: state.trueTone.enabled ? "sun.haze.fill" : "sun.haze",
                        isActive: state.trueTone.enabled,
                        isEnabled: state.trueTone.canToggle,
                        isDark: isDark,
                        reduceTransparency: reduceTransparency,
                        reduceMotion: reduceMotion
                    ) {
                        state.setTrueTone(!state.trueTone.enabled)
                    } subtitle: {
                        Text(
                            state.trueTone.canToggle
                                ? (state.trueTone.enabled ? "开启" : "关闭")
                                : (state.trueTone.supported ? "不可用" : "不支持")
                        )
                        .font(DSFont.popoverSubtitle)
                        .foregroundStyle(state.trueTone.canToggle ? AnyShapeStyle(.secondary) : AnyShapeStyle(.tertiary))
                        .lineLimit(1)
                    } accessory: {
                        EmptyView()
                    }
                }

                HStack(spacing: 10) {
                    PopoverControlTile(
                        title: "夜览",
                        systemImage: state.nightShift.enabled ? "moon.stars.fill" : "moon.stars",
                        isActive: state.nightShift.enabled,
                        isEnabled: state.nightShift.canToggle,
                        isDark: isDark,
                        reduceTransparency: reduceTransparency,
                        reduceMotion: reduceMotion
                    ) {
                        state.setNightShift(!state.nightShift.enabled)
                    } subtitle: {
                        Text(
                            state.nightShift.canToggle
                                ? (state.nightShift.enabled ? "开启" : "关闭")
                                : "不支持"
                        )
                        .font(DSFont.popoverSubtitle)
                        .foregroundStyle(state.nightShift.canToggle ? AnyShapeStyle(.secondary) : AnyShapeStyle(.tertiary))
                        .lineLimit(1)
                    } accessory: {
                        EmptyView()
                    }

                    PopoverControlTile(
                        title: "深色模式",
                        systemImage: "circle.lefthalf.filled",
                        isActive: state.systemDarkMode,
                        isEnabled: true,
                        isDark: isDark,
                        reduceTransparency: reduceTransparency,
                        reduceMotion: reduceMotion
                    ) {
                        state.setSystemDarkMode(!state.systemDarkMode)
                    } subtitle: {
                        Text(state.systemDarkMode ? "开启" : "关闭")
                            .font(DSFont.popoverSubtitle)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    } accessory: {
                        EmptyView()
                    }
                }

                HStack(spacing: 10) {
                    PopoverControlTile(
                        title: "屏幕常亮",
                        systemImage: state.awake ? "eye.fill" : "eye",
                        isActive: state.awake,
                        isEnabled: true,
                        isDark: isDark,
                        reduceTransparency: reduceTransparency,
                        reduceMotion: reduceMotion
                    ) {
                        state.setAwake(!state.awake)
                    } subtitle: {
                        AwakeStatusText(state, surface: .popover, visible: updates.isVisible)
                            .equatable()
                            .font(DSFont.popoverSubtitle)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    } accessory: {
                        PopoverDurationTrigger(
                            isAwake: state.awake,
                            selectedDuration: state.awakeDuration,
                            onActivate: state.activateAwakeWithDuration,
                            onTurnOff: { state.setAwake(false) }
                        )
                    }

                    PopoverControlTile(
                        title: "屏幕镜像",
                        systemImage: state.displayMirror.enabled ? "rectangle.on.rectangle.fill" : "rectangle.on.rectangle",
                        isActive: state.displayMirror.enabled,
                        isEnabled: state.displayMirror.canToggle,
                        isDark: isDark,
                        reduceTransparency: reduceTransparency,
                        reduceMotion: reduceMotion
                    ) {
                        state.setDisplayMirror(!state.displayMirror.enabled)
                    } subtitle: {
                        Text(state.mirrorLabel)
                            .font(DSFont.popoverSubtitle)
                            .foregroundStyle(state.displayMirror.canToggle ? AnyShapeStyle(.secondary) : AnyShapeStyle(.tertiary))
                            .lineLimit(1)
                    } accessory: {
                        EmptyView()
                    }
                    .help(state.mirrorExplanation)
                    .accessibilityHint(state.mirrorExplanation)
                }
            }

            PopoverMenuBarControlRow(
                mode: state.menuBarVisibility,
                isDark: isDark,
                reduceTransparency: reduceTransparency,
                reduceMotion: reduceMotion,
                onSelect: state.setMenuBarVisibility
            )

            HStack(spacing: 10) {
                PopoverQuickActionButton(
                    title: "屏幕清洁",
                    systemImage: "sparkles",
                    isEnabled: state.ready,
                    isDark: isDark,
                    reduceTransparency: reduceTransparency,
                    reduceMotion: reduceMotion,
                    action: state.clean
                )
                .help(state.ready ? "进入屏幕清洁模式" : state.listenerIssue)

                PopoverQuickActionButton(
                    title: "立即息屏",
                    systemImage: "moon.zzz",
                    isEnabled: true,
                    isDark: isDark,
                    reduceTransparency: reduceTransparency,
                    reduceMotion: reduceMotion,
                    action: state.sleepDisplays
                )
                .help(state.sleepExplanation)
            }
        }
    }
}
