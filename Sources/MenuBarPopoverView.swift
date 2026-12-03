import AppKit
import SwiftUI

private struct PopoverModuleSurface: View {
    let isDark: Bool
    let reduceTransparency: Bool
    var cornerRadius: CGFloat = 12

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(
                isDark
                    ? Color.white.opacity(reduceTransparency ? 0.11 : 0.065)
                    : Color.white.opacity(reduceTransparency ? 1.0 : 0.88)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        isDark ? Color.white.opacity(0.09) : Color.black.opacity(0.06),
                        lineWidth: 0.5
                    )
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
        let tileBg: Color = {
            if isDark {
                return Color.white.opacity(reduceTransparency ? 0.11 : (hovered.value && isEnabled ? 0.11 : 0.065))
            }
            return Color.white.opacity(reduceTransparency ? 1.0 : (hovered.value && isEnabled ? 0.96 : 0.86))
        }()
        let borderColor = isDark ? Color.white.opacity(0.09) : Color.black.opacity(0.06)
        let circleFill: Color = {
            if activeOn {
                return DSAccent.blue(isDark)
            }
            return isDark ? Color.white.opacity(0.10) : Color.black.opacity(0.06)
        }()
        let iconColor: Color = activeOn
            ? .white
            : (isEnabled ? DSText.primary(isDark) : DSText.tertiary(isDark))

        ZStack(alignment: .trailing) {
            Button {
                Haptics.tick()
                action()
            } label: {
                HStack(spacing: 10) {
                    ZStack {
                        Circle()
                            .fill(circleFill)
                            .frame(width: 32, height: 32)

                        Image(systemName: systemImage)
                            .font(.system(size: 14, weight: .regular))
                            .foregroundStyle(iconColor)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                            .font(DSFont.cardTitle)
                            .foregroundStyle(isEnabled ? DSText.primary(isDark) : DSText.tertiary(isDark))
                            .lineLimit(1)

                        subtitle()
                    }

                    Spacer(minLength: 0)
                }
                .padding(.leading, 11)
                .padding(.trailing, hasAccessory ? 38 : 11)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                .background(
                    shape.fill(tileBg)
                )
                .overlay(
                    shape.strokeBorder(borderColor, lineWidth: 0.5)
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
    let isDark: Bool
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
                .foregroundStyle(hovered.value ? DSText.primary(isDark) : DSText.secondary(isDark))
                .frame(width: 22, height: 22)
                .background(
                    Circle()
                        .fill(
                            hovered.value
                                ? (isDark ? Color.white.opacity(0.12) : Color.black.opacity(0.06))
                                : Color.clear
                        )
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

    private var selectedIndex: Int? {
        switch mode {
        case .alwaysShown: return 0
        case .fullScreenOnly: return 1
        case .alwaysHidden: return 2
        case .desktopOnly: return nil
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 6) {
                Image(systemName: "menubar.rectangle")
                    .font(.system(size: 13, weight: .regular))
                    .foregroundStyle(DSText.secondary(isDark))

                Text("顶部菜单栏")
                    .font(DSFont.cardTitle)
                    .foregroundStyle(DSText.primary(isDark))
                    .lineLimit(1)

                Spacer(minLength: 4)

                if mode == .desktopOnly {
                    Text("仅桌面隐藏")
                        .font(DSFont.popoverSubtitle)
                        .foregroundStyle(DSText.secondary(isDark))
                        .lineLimit(1)
                }
            }

            TactileSegmentedControl(
                segments: [
                    TactileSegmentedControl.Segment(title: "常驻显示"),
                    TactileSegmentedControl.Segment(title: "仅全屏隐藏"),
                    TactileSegmentedControl.Segment(title: "自动隐藏")
                ],
                selectedIndex: selectedIndex,
                isEnabled: true,
                tint: .brightness,
                isDark: isDark,
                reduceMotion: reduceMotion,
                isCompact: false,
                trackHeight: 26,
                fixedWidth: nil
            ) { index in
                let nextMode: MenuBarVisibilityMode
                switch index {
                case 0: nextMode = .alwaysShown
                case 1: nextMode = .fullScreenOnly
                default: nextMode = .alwaysHidden
                }
                onSelect(nextMode)
            }
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 11)
        .background(PopoverModuleSurface(isDark: isDark, reduceTransparency: reduceTransparency))
        .help("切换顶部菜单栏：常驻显示、仅全屏隐藏或自动隐藏")
    }
}

private struct PopoverQuickActionButton: View {
    let title: String
    let systemImage: String
    let isEnabled: Bool
    let isDark: Bool
    let reduceTransparency: Bool
    let reduceMotion: Bool
    let action: () -> Void

    @StateObject private var hovered = ObservableBox(false)

    var body: some View {
        let fill: Color = {
            if isDark {
                return Color.white.opacity(reduceTransparency ? 0.11 : (hovered.value && isEnabled ? 0.11 : 0.065))
            }
            return Color.white.opacity(reduceTransparency ? 1.0 : (hovered.value && isEnabled ? 0.96 : 0.86))
        }()

        Button {
            Haptics.tap()
            action()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: systemImage)
                    .font(.system(size: 13, weight: .regular))
                    .foregroundStyle(isEnabled ? DSText.secondary(isDark) : DSText.tertiary(isDark))

                Text(title)
                    .font(DSFont.rowTitle)
                    .foregroundStyle(isEnabled ? DSText.primary(isDark) : DSText.tertiary(isDark))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 38)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(fill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(
                        isDark ? Color.white.opacity(0.09) : Color.black.opacity(0.06),
                        lineWidth: 0.5
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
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
    let isDark: Bool
    let isDestructive: Bool
    let action: () -> Void

    @StateObject private var hovered = ObservableBox(false)

    var body: some View {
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
                    ? DSTint.danger.text(isDark)
                    : (hovered.value ? DSText.primary(isDark) : DSText.secondary(isDark))
            )
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(
                        isDestructive && hovered.value
                            ? Color(red: 0.94, green: 0.30, blue: 0.28).opacity(0.12)
                            : (isDark ? Color.white.opacity(hovered.value ? 0.10 : 0) : Color.black.opacity(hovered.value ? 0.06 : 0))
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovered.value = $0 }
        .animation(.easeOut(duration: 0.14), value: hovered.value)
    }
}

private struct PopoverTheaterModeCard: View {
    let isActive: Bool
    let isDark: Bool
    let reduceTransparency: Bool
    let reduceMotion: Bool
    let action: () -> Void

    @StateObject private var hovered = ObservableBox(false)

    var body: some View {
        let cardBg: Color = {
            if isDark {
                return Color.white.opacity(reduceTransparency ? 0.11 : (hovered.value ? 0.11 : 0.065))
            }
            return Color.white.opacity(reduceTransparency ? 1.0 : (hovered.value ? 0.96 : 0.86))
        }()
        let borderColor = isDark ? Color.white.opacity(0.09) : Color.black.opacity(0.06)
        let circleFill: Color = isActive
            ? DSAccent.blue(isDark)
            : (isDark ? Color.white.opacity(0.10) : Color.black.opacity(0.06))
        let iconColor: Color = isActive ? .white : DSText.primary(isDark)

        Button {
            Haptics.tick()
            action()
        } label: {
            HStack(spacing: 10) {
                ZStack {
                    Circle()
                        .fill(circleFill)
                        .frame(width: 32, height: 32)

                    Image(systemName: isActive ? "film.fill" : "film")
                        .font(.system(size: 14, weight: .regular))
                        .foregroundStyle(iconColor)
                        .contentTransition(.symbolEffect(.replace))
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("一键观影模式")
                        .font(DSFont.cardTitle)
                        .foregroundStyle(DSText.primary(isDark))
                        .lineLimit(1)

                    Text(isActive ? "已开启 · 关闭后恢复观影前状态" : "深色 · 关原彩与背光 · 藏栏常亮")
                        .font(DSFont.popoverSubtitle)
                        .foregroundStyle(isActive ? DSAccent.blue(isDark) : DSText.secondary(isDark))
                        .lineLimit(1)
                }

                Spacer(minLength: 6)

                ZStack(alignment: isActive ? .trailing : .leading) {
                    Capsule(style: .continuous)
                        .fill(isActive ? DSAccent.blue(isDark) : (isDark ? Color.white.opacity(0.16) : Color.black.opacity(0.12)))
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
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(cardBg)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(borderColor, lineWidth: 0.5)
            )
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(PopoverTileButtonStyle(reduceMotion: reduceMotion))
        .onHover { hovered.value = $0 }
        .animation(DSMotion.snappy(reduceMotion), value: isActive)
        .animation(.easeOut(duration: 0.14), value: hovered.value)
        .accessibilityLabel("一键观影模式")
        .accessibilityValue(isActive ? "已开启" : "已关闭")
        .help("一键切换观影模式：开启深色与常亮，关闭原彩、夜览、自动亮度与键盘背光并全屏隐藏菜单栏")
    }
}

struct MenuBarPopoverView: View {
    @ObservedObject var state: SettingsState
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let tileColumns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10)
    ]

    private func compactKeepAwakeSubtitle(now: Date) -> String {
        guard state.awake else { return "关闭" }
        guard let expiresAt = state.awakeExpiresAt else {
            return KeepAwakeFormat.presetLabel(state.awakeDuration)
        }
        let totalMinutes = Int(ceil(max(0, expiresAt.timeIntervalSince(now)) / 60))
        if totalMinutes < 60 {
            return "剩 \(max(1, totalMinutes)) 分"
        }
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        return minutes == 0 ? "剩 \(hours) 小时" : String(format: "剩 %d:%02d", hours, minutes)
    }

    var body: some View {
        let isDark = state.isDarkWindow

        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 6) {
                Text("屏幕助手")
                    .font(DSFont.popoverTitle)
                    .foregroundStyle(DSText.primary(isDark))

                Spacer()

                HStack(spacing: 5) {
                    Circle()
                        .fill(state.ready ? DSAccent.green(isDark) : Color.orange)
                        .frame(width: 6, height: 6)
                    Text(state.ready ? "运行中" : "待授权")
                        .font(DSFont.popoverSubtitle)
                        .foregroundStyle(state.ready ? DSText.secondary(isDark) : DSTint.warning.text(isDark))
                }
                .help(state.ready ? "亮度键细调已启用" : state.status)
            }
            .padding(.horizontal, 2)

            if !state.ready {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 12, weight: .regular))
                        .foregroundStyle(DSTint.warning.text(isDark))
                    Text(state.permissionGranted ? "键盘监听未就绪" : "需要辅助功能权限")
                        .font(DSFont.popoverSubtitle)
                        .foregroundStyle(DSText.primary(isDark))
                        .lineLimit(1)
                    Spacer()
                    Button(state.permissionGranted ? "重新检测" : "去授权") {
                        Haptics.tap()
                        if state.permissionGranted {
                            state.recheck()
                        } else {
                            state.permissions()
                        }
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
                            .foregroundStyle(DSText.secondary(isDark))
                        Spacer()
                    }
                } else {
                    ForEach(Array(state.displays.enumerated()), id: \.element.id) { index, display in
                        if index > 0 {
                            Rectangle()
                                .fill(isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.06))
                                .frame(height: 0.5)
                        }

                        VStack(alignment: .leading, spacing: 7) {
                            HStack(spacing: 6) {
                                Image(systemName: display.isBuiltin ? "laptopcomputer" : "display")
                                    .font(.system(size: 13, weight: .regular))
                                    .foregroundStyle(DSText.secondary(isDark))

                                Text(display.name)
                                    .font(DSFont.cardTitle)
                                    .foregroundStyle(DSText.primary(isDark))
                                    .lineLimit(1)
                                    .truncationMode(.tail)

                                if display.mode != .native {
                                    Text(display.mode.shortLabel)
                                        .font(DSFont.chip)
                                        .foregroundStyle(DSText.secondary(isDark))
                                        .padding(.horizontal, 4)
                                        .padding(.vertical, 1)
                                        .background(
                                            RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                                                .fill(isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.05))
                                        )
                                        .fixedSize(horizontal: true, vertical: false)
                                        .help(display.mode.label)
                                }

                                Spacer(minLength: 4)

                                Text(display.percentageText)
                                    .font(DSFont.percent)
                                    .foregroundStyle(DSText.secondary(isDark))
                            }

                            DisplayBrightnessSlider(
                                displayName: display.name,
                                value: display.brightness,
                                isDarkWindow: isDark,
                                reduceMotion: reduceMotion
                            ) { nextValue in
                                state.setDisplayBrightness(display.id, nextValue)
                            }
                        }
                    }

                    if state.keyboardBacklight.supported {
                        if !state.displays.isEmpty {
                            Rectangle()
                                .fill(isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.06))
                                .frame(height: 0.5)
                        }

                        VStack(alignment: .leading, spacing: 7) {
                            HStack(spacing: 6) {
                                Image(systemName: "keyboard")
                                    .font(.system(size: 13, weight: .regular))
                                    .foregroundStyle(DSText.secondary(isDark))

                                Text("键盘背光")
                                    .font(DSFont.cardTitle)
                                    .foregroundStyle(DSText.primary(isDark))

                                if state.keyboardBacklight.autoBrightnessSupported {
                                    KeyboardModeSwitch(
                                        isAuto: state.keyboardBacklight.autoBrightnessEnabled,
                                        isDark: isDark,
                                        reduceMotion: reduceMotion,
                                        isCompact: true,
                                        onSelectAuto: state.setKeyboardAutoBrightness
                                    )
                                }

                                Spacer(minLength: 4)

                                if state.keyboardBacklight.autoBrightnessEnabled && state.keyboardBacklight.isSaturated && state.keyboardBacklight.brightness <= 0.01 {
                                    Text("光线充足")
                                        .font(DSFont.chip)
                                        .foregroundStyle(DSText.tertiary(isDark))
                                }

                                Text("\(Int((DisplayBrightnessMath.clamp(state.keyboardBacklight.brightness) * 100).rounded()))%")
                                    .font(DSFont.percent)
                                    .foregroundStyle(DSText.secondary(isDark))
                            }

                            DisplayBrightnessSlider(
                                displayName: "键盘背光",
                                value: state.keyboardBacklight.brightness,
                                isDarkWindow: isDark,
                                reduceMotion: reduceMotion
                            ) { nextValue in
                                state.setKeyboardBrightness(nextValue)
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

            LazyVGrid(columns: tileColumns, spacing: 10) {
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
                    .foregroundStyle(state.autoBrightness.canToggle ? DSText.secondary(isDark) : DSText.tertiary(isDark))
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
                    .foregroundStyle(state.trueTone.canToggle ? DSText.secondary(isDark) : DSText.tertiary(isDark))
                    .lineLimit(1)
                } accessory: {
                    EmptyView()
                }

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
                    .foregroundStyle(state.nightShift.canToggle ? DSText.secondary(isDark) : DSText.tertiary(isDark))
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
                        .foregroundStyle(DSText.secondary(isDark))
                        .lineLimit(1)
                } accessory: {
                    EmptyView()
                }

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
                    TimelineView(.periodic(from: .now, by: 30)) { context in
                        Text(compactKeepAwakeSubtitle(now: context.date))
                            .font(DSFont.popoverSubtitle)
                            .foregroundStyle(DSText.secondary(isDark))
                            .lineLimit(1)
                    }
                } accessory: {
                    PopoverDurationTrigger(
                        isAwake: state.awake,
                        selectedDuration: state.awakeDuration,
                        isDark: isDark,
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
                    Text(
                        state.displayMirror.canToggle
                            ? (state.displayMirror.enabled ? "镜像中" : "扩展桌面")
                            : "仅单屏"
                    )
                    .font(DSFont.popoverSubtitle)
                    .foregroundStyle(state.displayMirror.canToggle ? DSText.secondary(isDark) : DSText.tertiary(isDark))
                    .lineLimit(1)
                } accessory: {
                    EmptyView()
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
                .help(state.ready ? "进入屏幕清洁模式" : "请先开启辅助功能权限")

                PopoverQuickActionButton(
                    title: "立即息屏",
                    systemImage: "moon.zzz",
                    isEnabled: true,
                    isDark: isDark,
                    reduceTransparency: reduceTransparency,
                    reduceMotion: reduceMotion,
                    action: state.sleepDisplays
                )
                .help("立即关闭显示器，移动鼠标或按键唤醒")
            }

            Rectangle()
                .fill(isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.06))
                .frame(height: 0.5)
                .padding(.top, 1)

            HStack {
                PopoverFooterButton(
                    title: "打开主窗口",
                    systemImage: "macwindow",
                    isDark: isDark,
                    isDestructive: false,
                    action: state.openMainWindow
                )

                Spacer()

                PopoverFooterButton(
                    title: "退出",
                    isDark: isDark,
                    isDestructive: true,
                    action: state.quit
                )
            }
        }
        .padding(14)
        .frame(width: DSLayout.popoverWidth)
        .background(
            (isDark
                ? Color(red: 0.12, green: 0.125, blue: 0.135).opacity(reduceTransparency ? 1.0 : 0.92)
                : Color(red: 0.94, green: 0.945, blue: 0.955).opacity(reduceTransparency ? 1.0 : 0.94))
            .ignoresSafeArea()
        )
        .environment(\.colorScheme, isDark ? .dark : .light)
    }
}
