import AppKit
import SwiftUI

private struct DesktopPanelVibrancyView: NSViewRepresentable {
    let appAppearance: AppAppearanceMode

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .popover
        view.blendingMode = .behindWindow
        view.state = .active
        view.appearance = appAppearance.windowAppearance
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        let appearance = appAppearance.windowAppearance
        if nsView.appearance != appearance { nsView.appearance = appearance }
    }
}

private struct DesktopModuleCardSurface: View {
    let isDark: Bool
    let reduceTransparency: Bool
    var cornerRadius: CGFloat = 16

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        ZStack {
            shape
                .fill(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(reduceTransparency ? 1.0 : 0.82),
                            Color.white.opacity(reduceTransparency ? 0.96 : 0.70)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .overlay(
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [Color.white.opacity(0.92), Color.black.opacity(0.07)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.75
                    )
                )
                .shadow(color: Color.black.opacity(0.045), radius: 8, y: 2)
                .opacity(isDark ? 0 : 1)

            shape
                .fill(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(reduceTransparency ? 0.12 : 0.085),
                            Color.white.opacity(reduceTransparency ? 0.10 : 0.055)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .overlay(
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [Color.white.opacity(0.16), Color.white.opacity(0.05)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.75
                    )
                )
                .shadow(color: Color.black.opacity(0.20), radius: 8, y: 2)
                .opacity(isDark ? 1 : 0)
        }
        .allowsHitTesting(false)
    }
}

private struct DesktopTileButtonStyle: ButtonStyle {
    let reduceMotion: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.975 : 1.0)
            .animation(DSMotion.press(reduceMotion), value: configuration.isPressed)
    }
}

private struct ControlCenterBrightnessSlider: View {
    let displayName: String
    let value: Double
    let liveValue: () -> Double
    let isKeyboard: Bool
    let isDarkWindow: Bool
    let reduceMotion: Bool
    let onChange: (Double) -> Void

    @StateObject private var isHovered = ObservableBox(false)
    @StateObject private var isDragging = ObservableBox(false)
    @StateObject private var hitEdge = ObservableBox<Bool?>(nil)

    private var activeColors: [Color] {
        if isKeyboard {
            return isDarkWindow
                ? [Color(red: 0.42, green: 0.72, blue: 1.0), Color(red: 0.26, green: 0.58, blue: 0.98)]
                : [Color(red: 0.34, green: 0.65, blue: 0.99), Color(red: 0.18, green: 0.50, blue: 0.95)]
        }
        return DSTint.brightness.colors(isDarkWindow)
    }

    private var embeddedSymbol: String {
        let clamped = DisplayBrightnessMath.clamp(value)
        if isKeyboard {
            return clamped <= 0.01 ? "light.min" : "light.max"
        }
        if clamped <= 0.01 { return "sun.min" }
        if clamped < 0.55 { return "sun.min.fill" }
        return "sun.max.fill"
    }

    var body: some View {
        let clamped = DisplayBrightnessMath.clamp(value)
        let trackHeight: CGFloat = 26
        let knobSize: CGFloat = 20
        let inset: CGFloat = (trackHeight - knobSize) * 0.5
        let active = isHovered.value || isDragging.value

        GeometryReader { geo in
            let totalWidth = max(trackHeight + 4, geo.size.width)
            let usableWidth = max(1, totalWidth - knobSize - inset * 2)
            let knobOffsetX = inset + usableWidth * clamped
            let fillWidth = min(totalWidth, knobOffsetX + knobSize + inset)

            ZStack(alignment: .leading) {
                Capsule(style: .continuous)
                    .fill(isDarkWindow ? Color.white.opacity(0.12) : Color.black.opacity(0.08))

                Capsule(style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: activeColors,
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .overlay(
                        Capsule(style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.22), Color.clear],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                    )
                    .frame(width: max(trackHeight, fillWidth), height: trackHeight)

                Image(systemName: embeddedSymbol)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.92))
                    .frame(width: knobSize, height: knobSize)
                    .offset(x: inset)

                Circle()
                    .fill(Color.white)
                    .overlay(
                        Circle()
                            .stroke(Color.black.opacity(isDarkWindow ? 0.16 : 0.08), lineWidth: 0.5)
                    )
                    .shadow(
                        color: Color.black.opacity(isDragging.value ? 0.28 : (active ? 0.22 : 0.16)),
                        radius: isDragging.value ? 4.0 : 2.5,
                        y: 1.0
                    )
                    .frame(width: knobSize, height: knobSize)
                    .offset(x: knobOffsetX)
            }
            .frame(width: totalWidth, height: trackHeight)
            .clipShape(Capsule(style: .continuous))
            .overlay(
                Capsule(style: .continuous)
                    .stroke(
                        isDarkWindow ? Color.white.opacity(0.14) : Color.black.opacity(0.08),
                        lineWidth: 1.0
                    )
                    .clipShape(Capsule(style: .continuous))
            )
            .contentShape(Capsule(style: .continuous))
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        isDragging.value = true
                        let raw = Double((drag.location.x - (inset + knobSize * 0.5)) / usableWidth)
                        let next = DisplayBrightnessMath.clamp(raw)
                        let atEdge = next <= 0.0001 ? false : (next >= 0.9999 ? true : nil)
                        if let atEdge, hitEdge.value != atEdge {
                            Haptics.tick()
                        }
                        hitEdge.value = atEdge
                        if next != liveValue() { onChange(next) }
                    }
                    .onEnded { _ in
                        isDragging.value = false
                        hitEdge.value = nil
                    }
            )
        }
        .frame(height: trackHeight)
        .background(
            SliderScrollWheelCatcher(liveValue: liveValue, onValueChange: onChange)
        )
        .onHover { isHovered.value = $0 }
        .animation(DSMotion.press(reduceMotion), value: isDragging.value)
        .animation(.easeOut(duration: 0.14), value: isHovered.value)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(displayName) 亮度")
        .accessibilityValue("\(Int((clamped * 100).rounded()))%")
        .accessibilityAdjustableAction { direction in
            let clamped = DisplayBrightnessMath.clamp(liveValue())
            switch direction {
            case .increment:
                let next = DisplayBrightnessMath.stepped(clamped, isUp: true)
                if next != clamped { onChange(next) }
            case .decrement:
                let next = DisplayBrightnessMath.stepped(clamped, isUp: false)
                if next != clamped { onChange(next) }
            @unknown default:
                break
            }
        }
    }
}

private struct DesktopDurationTrigger: View {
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
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(hovered.value ? DSText.primary(isDark) : DSText.secondary(isDark))
                .frame(width: 22, height: 22)
                .background(
                    Circle()
                        .fill(
                            hovered.value
                                ? (isDark ? Color.white.opacity(0.14) : Color.black.opacity(0.08))
                                : (isDark ? Color.white.opacity(0.06) : Color.black.opacity(0.04))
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

private struct DesktopBentoTile<Subtitle: View, Accessory: View>: View {
    let title: String
    let systemImage: String
    let gradientColors: [Color]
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
        let shape = RoundedRectangle(cornerRadius: 15, style: .continuous)
        let primaryTint = gradientColors.first ?? DSAccent.blue(isDark)

        ZStack(alignment: .trailing) {
            Button {
                Haptics.tick()
                action()
            } label: {
                HStack(spacing: 9) {
                    ZStack {
                        Circle()
                            .fill(isDark ? Color.white.opacity(0.10) : Color.black.opacity(0.06))
                            .opacity(activeOn ? 0 : 1)

                        Circle()
                            .fill(
                                LinearGradient(
                                    colors: gradientColors,
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .overlay(
                                Circle()
                                    .stroke(Color.white.opacity(0.28), lineWidth: 1.0)
                                    .clipShape(Circle())
                            )
                            .shadow(color: primaryTint.opacity(isDark ? 0.42 : 0.32), radius: 5, y: 2)
                            .opacity(activeOn ? 1 : 0)

                        Image(systemName: systemImage)
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(
                                activeOn
                                    ? .white
                                    : (isEnabled ? DSText.primary(isDark) : DSText.tertiary(isDark))
                            )
                    }
                    .frame(width: 36, height: 36)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(isEnabled ? DSText.primary(isDark) : DSText.tertiary(isDark))
                            .lineLimit(1)

                        subtitle()
                    }

                    Spacer(minLength: 0)
                }
                .padding(.leading, 11)
                .padding(.trailing, hasAccessory ? 40 : 11)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, minHeight: 62, maxHeight: .infinity, alignment: .leading)
                .background {
                    ZStack {
                        DesktopModuleCardSurface(isDark: isDark, reduceTransparency: reduceTransparency, cornerRadius: 15)

                        shape
                            .fill(
                                isDark
                                    ? Color.white.opacity(hovered.value && isEnabled ? 0.05 : 0)
                                    : Color.white.opacity(hovered.value && isEnabled ? 0.20 : 0)
                            )
                            .allowsHitTesting(false)

                        shape
                            .fill(
                                LinearGradient(
                                    colors: [
                                        primaryTint.opacity(isDark ? 0.16 : 0.10),
                                        primaryTint.opacity(isDark ? 0.06 : 0.03)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .overlay(
                                shape.strokeBorder(
                                    primaryTint.opacity(isDark ? 0.30 : 0.22),
                                    lineWidth: 0.75
                                )
                            )
                            .opacity(activeOn ? 1 : 0)
                            .allowsHitTesting(false)
                    }
                }
                .contentShape(shape)
            }
            .buttonStyle(DesktopTileButtonStyle(reduceMotion: reduceMotion))
            .disabled(!isEnabled)

            if hasAccessory {
                accessory()
                    .padding(.trailing, 10)
            }
        }
        .opacity(isEnabled ? 1.0 : 0.65)
        .onHover { hovered.value = $0 }
        .animation(DSMotion.snappy(reduceMotion), value: activeOn)
        .animation(.easeOut(duration: 0.14), value: hovered.value)
    }
}

private struct DesktopActionBentoTile: View {
    let title: String
    let subtitle: String
    let systemImage: String
    let tint: DSTint
    let isEnabled: Bool
    let isDark: Bool
    let reduceTransparency: Bool
    let reduceMotion: Bool
    let action: () -> Void

    @StateObject private var hovered = ObservableBox(false)

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 15, style: .continuous)
        let accentColors = tint.colors(isDark)
        let primaryTint = accentColors.first ?? DSAccent.blue(isDark)

        Button {
            Haptics.tap()
            action()
        } label: {
            HStack(spacing: 9) {
                ZStack {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [
                                    primaryTint.opacity(isDark ? 0.24 : 0.16),
                                    (accentColors.last ?? primaryTint).opacity(isDark ? 0.14 : 0.08)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .overlay(
                            Circle()
                                .stroke(primaryTint.opacity(isDark ? 0.26 : 0.18), lineWidth: 1.0)
                                .clipShape(Circle())
                        )
                        .frame(width: 36, height: 36)

                    Image(systemName: systemImage)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(isEnabled ? tint.text(isDark) : DSText.tertiary(isDark))
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(isEnabled ? DSText.primary(isDark) : DSText.tertiary(isDark))
                        .lineLimit(1)

                    Text(subtitle)
                        .font(.system(size: 10.5, weight: .regular))
                        .foregroundStyle(isEnabled ? DSText.secondary(isDark) : DSText.tertiary(isDark))
                        .lineLimit(1)
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 62, maxHeight: .infinity, alignment: .leading)
            .background {
                ZStack {
                    DesktopModuleCardSurface(isDark: isDark, reduceTransparency: reduceTransparency, cornerRadius: 15)

                    shape
                        .fill(
                            isDark
                                ? Color.white.opacity(hovered.value && isEnabled ? 0.055 : 0)
                                : Color.white.opacity(hovered.value && isEnabled ? 0.22 : 0)
                        )
                        .allowsHitTesting(false)
                }
            }
            .contentShape(shape)
        }
        .buttonStyle(DesktopTileButtonStyle(reduceMotion: reduceMotion))
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1.0 : 0.62)
        .onHover { hovered.value = $0 }
        .animation(.easeOut(duration: 0.14), value: hovered.value)
    }
}

private struct DesktopTheaterModuleCard: View {
    let isTheaterActive: Bool
    let isAutoFullScreen: Bool
    let isDark: Bool
    let reduceTransparency: Bool
    let reduceMotion: Bool
    let onToggleTheater: () -> Void
    let onToggleAutoFullScreen: (Bool) -> Void

    @StateObject private var hovered = ObservableBox(false)

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        let nightColors = DSTint.night.colors(isDark)
        let primaryNight = nightColors.first ?? DSAccent.blue(isDark)

        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Button {
                    Haptics.tick()
                    onToggleTheater()
                } label: {
                    HStack(spacing: 10) {
                        ZStack {
                            Circle()
                                .fill(isDark ? Color.white.opacity(0.10) : Color.black.opacity(0.06))
                                .opacity(isTheaterActive ? 0 : 1)

                            Circle()
                                .fill(
                                    LinearGradient(
                                        colors: nightColors,
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                                .shadow(color: primaryNight.opacity(isDark ? 0.42 : 0.30), radius: 5, y: 2)
                                .opacity(isTheaterActive ? 1 : 0)

                            Image(systemName: isTheaterActive ? "film.fill" : "film")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(isTheaterActive ? .white : DSText.primary(isDark))
                        }
                        .frame(width: 36, height: 36)

                        VStack(alignment: .leading, spacing: 2) {
                            Text("一键观影模式")
                                .font(.system(size: 13.5, weight: .medium))
                                .foregroundStyle(DSText.primary(isDark))
                                .lineLimit(1)

                            Text(isTheaterActive ? "沉浸观影已开启 · 关闭自动恢复" : "深色 · 关原彩与背光 · 藏栏常亮")
                                .font(.system(size: 11.5, weight: .regular))
                                .foregroundStyle(isTheaterActive ? DSTint.night.text(isDark) : DSText.secondary(isDark))
                                .lineLimit(1)
                        }

                        Spacer(minLength: 4)
                    }
                    .padding(.leading, 14)
                    .padding(.trailing, 8)
                    .padding(.vertical, 11)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(DesktopTileButtonStyle(reduceMotion: reduceMotion))
                .onHover { hovered.value = $0 }

                TactileCapsuleToggle(
                    title: "一键观影模式",
                    isOn: isTheaterActive,
                    isDarkWindow: isDark,
                    reduceMotion: reduceMotion,
                    accessibilityId: "desktopTheaterToggle",
                    action: { _ in onToggleTheater() }
                )
                .padding(.trailing, 14)
            }
            .help("观影时联动可用的显示设置与屏幕常亮，全屏时隐藏菜单栏")

            Rectangle()
                .fill(isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.06))
                .frame(height: 0.5)
                .padding(.horizontal, 14)

            HStack(spacing: 8) {
                Image(systemName: "play.tv")
                    .font(.system(size: 12.5, weight: .regular))
                    .foregroundStyle(isAutoFullScreen ? DSTint.night.text(isDark) : DSText.secondary(isDark))

                Text("播放器全屏时自动开启")
                    .font(.system(size: 12, weight: .regular))
                    .foregroundStyle(DSText.secondary(isDark))
                    .lineLimit(1)

                Spacer(minLength: 6)

                TactileCapsuleToggle(
                    title: "播放器全屏时自动开启",
                    isOn: isAutoFullScreen,
                    isDarkWindow: isDark,
                    reduceMotion: reduceMotion,
                    accessibilityId: "desktopAutoTheaterToggle",
                    action: onToggleAutoFullScreen
                )
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .help("Apple TV、IINA、腾讯视频、爱奇艺等全屏时自动进入观影模式")
        }
        .background {
            ZStack {
                DesktopModuleCardSurface(isDark: isDark, reduceTransparency: reduceTransparency, cornerRadius: 16)

                shape
                    .fill(
                        isDark
                            ? Color.white.opacity(hovered.value ? 0.04 : 0)
                            : Color.white.opacity(hovered.value ? 0.16 : 0)
                    )
                    .allowsHitTesting(false)

                shape
                    .fill(
                        LinearGradient(
                            colors: [
                                primaryNight.opacity(isDark ? 0.16 : 0.10),
                                (nightColors.last ?? primaryNight).opacity(isDark ? 0.07 : 0.03)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .overlay(
                        shape.strokeBorder(
                            primaryNight.opacity(isDark ? 0.30 : 0.22),
                            lineWidth: 0.75
                        )
                    )
                    .opacity(isTheaterActive ? 1 : 0)
                    .allowsHitTesting(false)
            }
        }
        .animation(DSMotion.snappy(reduceMotion), value: isTheaterActive)
        .animation(.easeOut(duration: 0.14), value: hovered.value)
    }
}

private struct DesktopFooterPillButton: View {
    let title: String
    var systemImage: String? = nil
    let isDark: Bool
    let isDestructive: Bool
    let reduceTransparency: Bool
    let reduceMotion: Bool
    let action: () -> Void

    @StateObject private var hovered = ObservableBox(false)

    var body: some View {
        let fgColor: Color = {
            if isDestructive && hovered.value {
                return DSTint.danger.text(isDark)
            }
            return hovered.value ? DSText.primary(isDark) : DSText.secondary(isDark)
        }()

        let fillColor: Color = {
            if isDestructive && hovered.value {
                return Color(red: 0.94, green: 0.30, blue: 0.28).opacity(isDark ? 0.20 : 0.12)
            }
            if isDark {
                return Color.white.opacity(hovered.value ? 0.13 : (reduceTransparency ? 0.10 : 0.07))
            }
            return Color.white.opacity(hovered.value ? 0.92 : (reduceTransparency ? 0.95 : 0.68))
        }()

        let borderColor: Color = {
            if isDestructive && hovered.value {
                return Color(red: 0.94, green: 0.30, blue: 0.28).opacity(0.32)
            }
            return isDark ? Color.white.opacity(hovered.value ? 0.18 : 0.11) : Color.black.opacity(hovered.value ? 0.12 : 0.07)
        }()

        Button {
            Haptics.tap()
            action()
        } label: {
            HStack(spacing: 6) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 12, weight: .medium))
                }
                Text(title)
                    .font(.system(size: 12.5, weight: .medium))
            }
            .foregroundStyle(fgColor)
            .padding(.horizontal, 13)
            .frame(height: 28)
            .background(
                Capsule(style: .continuous)
                    .fill(fillColor)
            )
            .overlay(
                Capsule(style: .continuous)
                    .stroke(borderColor, lineWidth: 1.0)
                    .clipShape(Capsule(style: .continuous))
            )
            .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(DesktopTileButtonStyle(reduceMotion: reduceMotion))
        .onHover { hovered.value = $0 }
        .animation(.easeOut(duration: 0.14), value: hovered.value)
    }
}

private struct DesktopControlCenterContentView: View {
    let state: SettingsState
    @ObservedObject var updates: ControlSurfaceUpdates
    let isDark: Bool
    let reduceTransparency: Bool
    let reduceMotion: Bool

    let compact: Bool

    private var skyCyanColors: [Color] {
        [
            Color(red: 0.14, green: 0.68, blue: 0.96),
            Color(red: 0.06, green: 0.50, blue: 0.88)
        ]
    }

    private var headerSection: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: DSTint.brightness.colors(isDark),
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.32), lineWidth: 0.75)
                    )
                    .shadow(color: DSAccent.blue(isDark).opacity(isDark ? 0.35 : 0.25), radius: 6, y: 2)
                    .frame(width: 32, height: 32)

                Image(systemName: "display")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
            }

            VStack(alignment: .leading, spacing: 1) {
                Text("屏幕助手")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(DSText.primary(isDark))

                Text("快捷控制中心 · 1/64 级微调")
                    .font(.system(size: 11.5, weight: .regular))
                    .foregroundStyle(DSText.secondary(isDark))
            }

            Spacer()

            if state.ready {
                HStack(spacing: 6) {
                    Circle()
                        .fill(DSAccent.green(isDark))
                        .frame(width: 6.5, height: 6.5)

                    Text(state.listenerLabel)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(DSTint.success.text(isDark))
                }
                .padding(.horizontal, 11)
                .frame(height: 26)
                .background(
                    Capsule(style: .continuous)
                        .fill(DSAccent.green(isDark).opacity(isDark ? 0.16 : 0.12))
                )
                .overlay(
                    Capsule(style: .continuous)
                        .stroke(DSAccent.green(isDark).opacity(isDark ? 0.30 : 0.22), lineWidth: 1.0)
                        .clipShape(Capsule(style: .continuous))
                )
                .help("亮度键细调已启用")
            } else {
                Button {
                    Haptics.tap()
                    state.resolveListenerIssue()
                } label: {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(Color.orange)
                            .frame(width: 6.5, height: 6.5)

                        Text(state.listenerLabel + " · " + state.listenerAction)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(DSTint.warning.text(isDark))
                    }
                    .padding(.horizontal, 11)
                    .frame(height: 26)
                    .background(
                        Capsule(style: .continuous)
                            .fill(Color.orange.opacity(isDark ? 0.18 : 0.12))
                    )
                    .overlay(
                        Capsule(style: .continuous)
                            .stroke(Color.orange.opacity(isDark ? 0.34 : 0.25), lineWidth: 1.0)
                            .clipShape(Capsule(style: .continuous))
                    )
                    .contentShape(Capsule(style: .continuous))
                }
                .buttonStyle(.plain)
                .help(state.status)
            }
        }
    }

    @ViewBuilder
    private var displaySlidersList: some View {
        let rows = VStack(spacing: 12) {
            ForEach(Array(state.displays.enumerated()), id: \.element.id) { index, item in
                if index > 0 {
                    Rectangle()
                        .fill(isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.06))
                        .frame(height: 0.5)
                }

                BrightnessContent(updates: updates.row(.display(item.id))) {
                    let display = state.currentDisplay(item)
                    VStack(alignment: .leading, spacing: 7) {
                        HStack(spacing: 6) {
                            Image(systemName: display.isBuiltin ? "laptopcomputer" : "display")
                                .font(.system(size: 13, weight: .regular))
                                .foregroundStyle(DSText.secondary(isDark))

                            Text(display.name)
                                .font(.system(size: 13.5, weight: .medium))
                                .foregroundStyle(DSText.primary(isDark))
                                .lineLimit(1)
                                .truncationMode(.tail)

                            if display.mode != .native {
                                Text(display.modeShortLabel)
                                    .font(DSFont.chip)
                                    .foregroundStyle(DSText.secondary(isDark))
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1.5)
                                    .background(
                                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                                            .fill(isDark ? Color.white.opacity(0.09) : Color.black.opacity(0.06))
                                    )
                                    .fixedSize(horizontal: true, vertical: false)
                                    .help(display.modeHelp)
                            }

                            Spacer(minLength: 6)

                            Text(display.percentageText)
                                .font(.system(size: 12, weight: .medium).monospacedDigit())
                                .foregroundStyle(DSText.secondary(isDark))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(
                                    Capsule(style: .continuous)
                                        .fill(isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.055))
                                )
                        }

                        ControlCenterBrightnessSlider(
                            displayName: display.name,
                            value: display.brightness,
                            liveValue: { state.currentDisplay(item).brightness },
                            isKeyboard: false,
                            isDarkWindow: isDark,
                            reduceMotion: reduceMotion
                        ) { nextValue in
                            state.setDisplayBrightness(display.id, nextValue)
                        }
                    }
                }
            }
        }

        if !compact && state.displays.count > 2 {
            ScrollView(.vertical, showsIndicators: false) {
                rows
            }
            .frame(maxHeight: 158)
        } else {
            rows
        }
    }

    private var brightnessConsoleCard: some View {
        VStack(spacing: 12) {
            if state.displays.isEmpty && !state.keyboardBacklight.supported {
                HStack {
                    Text("未检测到支持调节的显示器")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(DSText.secondary(isDark))
                    Spacer()
                }
            } else {
                if !state.displays.isEmpty {
                    displaySlidersList
                }

                if state.keyboardBacklight.supported {
                    if !state.displays.isEmpty {
                        Rectangle()
                            .fill(isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.06))
                            .frame(height: 0.5)
                    }

                    BrightnessContent(updates: updates.row(.keyboard)) {
                        VStack(alignment: .leading, spacing: 7) {
                            HStack(spacing: 6) {
                                Image(systemName: "keyboard")
                                    .font(.system(size: 13, weight: .regular))
                                    .foregroundStyle(DSText.secondary(isDark))

                                Text("键盘背光")
                                    .font(.system(size: 13.5, weight: .medium))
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
                                    .font(.system(size: 12, weight: .medium).monospacedDigit())
                                    .foregroundStyle(DSText.secondary(isDark))
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(
                                        Capsule(style: .continuous)
                                            .fill(isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.055))
                                    )
                            }

                            ControlCenterBrightnessSlider(
                                displayName: "键盘背光",
                                value: state.keyboardBacklight.brightness,
                                liveValue: { state.keyboardBacklight.brightness },
                                isKeyboard: true,
                                isDarkWindow: isDark,
                                reduceMotion: reduceMotion
                            ) { nextValue in
                                state.setKeyboardBrightness(nextValue)
                            }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 13)
        .background(DesktopModuleCardSurface(isDark: isDark, reduceTransparency: reduceTransparency, cornerRadius: 16))
    }

    private var menuBarCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                Image(systemName: "menubar.rectangle")
                    .font(.system(size: 13, weight: .regular))
                    .foregroundStyle(DSText.secondary(isDark))

                Text("顶部菜单栏")
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(DSText.primary(isDark))
                    .lineLimit(1)

                Spacer(minLength: 6)

                Text(state.menuBarVisibility.panelTitle)
                    .font(.system(size: 11.5, weight: .regular))
                    .foregroundStyle(DSText.secondary(isDark))
                    .lineLimit(1)
            }

            TactileSegmentedControl(
                segments: MenuBarVisibilityMode.panelSegments,
                selectedIndex: state.menuBarVisibility.panelIndex,
                isEnabled: true,
                tint: .brightness,
                isDark: isDark,
                reduceMotion: reduceMotion,
                isCompact: false,
                trackHeight: 28,
                fixedWidth: nil
            ) { index in
                state.setMenuBarVisibility(MenuBarVisibilityMode.panelModes[index])
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(DesktopModuleCardSurface(isDark: isDark, reduceTransparency: reduceTransparency, cornerRadius: 16))
        .help("切换顶部菜单栏：常驻显示、仅全屏隐藏或自动隐藏")
    }

    private var rightBentoColumn: some View {
        let subtitleFont = Font.system(size: 11, weight: .regular)

        return VStack(spacing: 10) {
            HStack(spacing: 10) {
                DesktopBentoTile(
                    title: "自动亮度",
                    systemImage: state.autoBrightness.enabled ? "sun.max.fill" : "sun.max",
                    gradientColors: DSTint.brightness.colors(isDark),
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
                            ? (state.autoBrightness.enabled ? "已开启" : "已关闭")
                            : "不支持"
                    )
                    .font(subtitleFont)
                    .foregroundStyle(state.autoBrightness.canToggle ? DSText.secondary(isDark) : DSText.tertiary(isDark))
                    .lineLimit(1)
                } accessory: {
                    EmptyView()
                }

                DesktopBentoTile(
                    title: "原彩显示",
                    systemImage: state.trueTone.enabled ? "sun.haze.fill" : "sun.haze",
                    gradientColors: skyCyanColors,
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
                            ? (state.trueTone.enabled ? "已开启" : "已关闭")
                            : (state.trueTone.supported ? "不可用" : "不支持")
                    )
                    .font(subtitleFont)
                    .foregroundStyle(state.trueTone.canToggle ? DSText.secondary(isDark) : DSText.tertiary(isDark))
                    .lineLimit(1)
                } accessory: {
                    EmptyView()
                }
            }

            HStack(spacing: 10) {
                DesktopBentoTile(
                    title: "夜览",
                    systemImage: state.nightShift.enabled ? "moon.stars.fill" : "moon.stars",
                    gradientColors: DSTint.nightShift.colors(isDark),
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
                            ? (state.nightShift.enabled ? "暖色护眼" : "已关闭")
                            : "不支持"
                    )
                    .font(subtitleFont)
                    .foregroundStyle(state.nightShift.canToggle ? DSText.secondary(isDark) : DSText.tertiary(isDark))
                    .lineLimit(1)
                } accessory: {
                    EmptyView()
                }

                DesktopBentoTile(
                    title: "深色模式",
                    systemImage: "circle.lefthalf.filled",
                    gradientColors: DSTint.night.colors(isDark),
                    isActive: state.systemDarkMode,
                    isEnabled: true,
                    isDark: isDark,
                    reduceTransparency: reduceTransparency,
                    reduceMotion: reduceMotion
                ) {
                    state.setSystemDarkMode(!state.systemDarkMode)
                } subtitle: {
                    Text(state.systemDarkMode ? "已开启" : "已关闭")
                        .font(subtitleFont)
                        .foregroundStyle(DSText.secondary(isDark))
                        .lineLimit(1)
                } accessory: {
                    EmptyView()
                }
            }

            HStack(spacing: 10) {
                DesktopBentoTile(
                    title: "屏幕常亮",
                    systemImage: state.awake ? "eye.fill" : "eye",
                    gradientColors: DSTint.awake.colors(isDark),
                    isActive: state.awake,
                    isEnabled: true,
                    isDark: isDark,
                    reduceTransparency: reduceTransparency,
                    reduceMotion: reduceMotion
                ) {
                    state.setAwake(!state.awake)
                } subtitle: {
                    AwakeStatusText(state, surface: .desktop, visible: updates.isVisible)
                        .equatable()
                        .font(subtitleFont)
                        .foregroundStyle(DSText.secondary(isDark))
                        .lineLimit(1)
                } accessory: {
                    DesktopDurationTrigger(
                        isAwake: state.awake,
                        selectedDuration: state.awakeDuration,
                        isDark: isDark,
                        onActivate: state.activateAwakeWithDuration,
                        onTurnOff: { state.setAwake(false) }
                    )
                }

                DesktopBentoTile(
                    title: "屏幕镜像",
                    systemImage: state.displayMirror.enabled ? "rectangle.on.rectangle.fill" : "rectangle.on.rectangle",
                    gradientColors: DSTint.clean.colors(isDark),
                    isActive: state.displayMirror.enabled,
                    isEnabled: state.displayMirror.canToggle,
                    isDark: isDark,
                    reduceTransparency: reduceTransparency,
                    reduceMotion: reduceMotion
                ) {
                    state.setDisplayMirror(!state.displayMirror.enabled)
                } subtitle: {
                    Text(state.mirrorLabel)
                        .font(subtitleFont)
                        .foregroundStyle(state.displayMirror.canToggle ? DSText.secondary(isDark) : DSText.tertiary(isDark))
                        .lineLimit(1)
                } accessory: {
                    EmptyView()
                }
                .help(state.mirrorExplanation)
                .accessibilityHint(state.mirrorExplanation)
            }

            windowMaximizeBar

            HStack(spacing: 10) {
                DesktopActionBentoTile(
                    title: "屏幕清洁",
                    subtitle: state.ready ? "防误触擦屏" : state.listenerLabel,
                    systemImage: "sparkles",
                    tint: .clean,
                    isEnabled: state.ready,
                    isDark: isDark,
                    reduceTransparency: reduceTransparency,
                    reduceMotion: reduceMotion,
                    action: state.clean
                )
                .help(state.ready ? "进入屏幕清洁模式，长按按钮退出" : state.listenerIssue)

                DesktopActionBentoTile(
                    title: "立即息屏",
                    subtitle: "关闭显示器",
                    systemImage: "moon.zzz",
                    tint: .night,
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

    private var windowMaximizeBar: some View {
        let infoColors = DSTint.info.colors(isDark)
        let isActiveOn = state.windowMaximizeEnabled && state.ready

        return HStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(isDark ? Color.white.opacity(0.10) : Color.black.opacity(0.06))
                    .opacity(isActiveOn ? 0 : 1)

                Circle()
                    .fill(
                        LinearGradient(
                            colors: infoColors,
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .shadow(color: (infoColors.first ?? DSAccent.blue(isDark)).opacity(isDark ? 0.36 : 0.24), radius: 4, y: 1.5)
                    .opacity(isActiveOn ? 1 : 0)

                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(isActiveOn ? .white : (state.ready ? DSText.primary(isDark) : DSText.tertiary(isDark)))
            }
            .frame(width: 30, height: 30)

            HStack(spacing: 7) {
                Text("窗口快捷铺满")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(state.ready ? DSText.primary(isDark) : DSText.tertiary(isDark))
                    .lineLimit(1)

                KeycapGroup(keys: ["⌘", "↩"], isDark: isDark)
            }

            Spacer(minLength: 6)

            TactileCapsuleToggle(
                title: "窗口快捷铺满",
                isOn: state.windowMaximizeEnabled,
                isDarkWindow: isDark,
                reduceMotion: reduceMotion,
                accessibilityId: "desktopWindowMaximizeToggle",
                action: state.setWindowMaximizeEnabled
            )
            .disabled(!state.ready)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, minHeight: 48, maxHeight: .infinity, alignment: .leading)
        .background(DesktopModuleCardSurface(isDark: isDark, reduceTransparency: reduceTransparency, cornerRadius: 15))
        .opacity(state.ready ? 1.0 : 0.65)
        .help(state.ready ? "按 Command + 回车铺满当前窗口，重复按下保持最大化" : state.listenerIssue)
    }

    private var footerSection: some View {
        VStack(spacing: 11) {
            Rectangle()
                .fill(isDark ? Color.white.opacity(0.09) : Color.black.opacity(0.06))
                .frame(height: 0.5)

            HStack(spacing: 10) {
                DesktopFooterPillButton(
                    title: "打开主窗口",
                    systemImage: "macwindow",
                    isDark: isDark,
                    isDestructive: false,
                    reduceTransparency: reduceTransparency,
                    reduceMotion: reduceMotion,
                    action: state.openMainWindow
                )

                Spacer(minLength: 8)

                if !compact {
                    HStack(spacing: 5) {
                        KeycapGroup(keys: ["Esc"], isDark: isDark)
                        Text("或点击外部收起 · 滑杆支持滚轮微调")
                            .font(.system(size: 11, weight: .regular))
                            .foregroundStyle(DSText.tertiary(isDark))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                }

                DesktopFooterPillButton(
                    title: "退出",
                    isDark: isDark,
                    isDestructive: true,
                    reduceTransparency: reduceTransparency,
                    reduceMotion: reduceMotion,
                    action: state.quit
                )
            }
        }
    }

    private var leftColumn: some View {
        VStack(alignment: .leading, spacing: 10) {
            brightnessConsoleCard
            DesktopTheaterModuleCard(
                isTheaterActive: state.theaterMode,
                isAutoFullScreen: state.autoTheaterFullScreen,
                isDark: isDark,
                reduceTransparency: reduceTransparency,
                reduceMotion: reduceMotion,
                onToggleTheater: { state.setTheaterMode(!state.theaterMode) },
                onToggleAutoFullScreen: state.setAutoTheaterFullScreen
            )
            if !compact { Spacer(minLength: 0) }
            menuBarCard
        }
    }

    @ViewBuilder private var controls: some View {
        if compact {
            VStack(spacing: 10) {
                leftColumn
                rightBentoColumn
            }
        } else {
            HStack(alignment: .top, spacing: 14) {
                leftColumn
                    .frame(width: 352)
                    .frame(maxHeight: .infinity)
                rightBentoColumn
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            headerSection.fixedSize(horizontal: false, vertical: true)
            PanelScrollRegion { controls }
            footerSection.fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, compact ? 12 : 20)
        .padding(.vertical, 16)
    }
}

struct CenteredQuickControlSurfaceView: View {
    let state: SettingsState
    var panelWidth: CGFloat = DSLayout.centerQuickPanelWidth
    var maxPanelHeight: CGFloat = 900
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let isDark = state.appAppearance.resolvesToDark(systemIsDark: colorScheme == .dark)
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)

        ZStack {
            if !reduceTransparency {
                DesktopPanelVibrancyView(appAppearance: state.appAppearance)
            }

            LinearGradient(
                colors: [
                    Color.white.opacity(reduceTransparency ? 0.96 : 0.40),
                    Color.white.opacity(reduceTransparency ? 0.94 : 0.28)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .opacity(isDark ? 0 : 1)

            LinearGradient(
                colors: [
                    Color(red: 0.09, green: 0.095, blue: 0.115).opacity(reduceTransparency ? 0.96 : 0.56),
                    Color(red: 0.07, green: 0.075, blue: 0.09).opacity(reduceTransparency ? 0.98 : 0.70)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .opacity(isDark ? 1 : 0)

            DesktopControlCenterContentView(
                state: state,
                updates: state.desktopUpdates,
                isDark: isDark,
                reduceTransparency: reduceTransparency,
                reduceMotion: reduceMotion,
                compact: panelWidth < DSLayout.centerQuickPanelWidth
            )
        }
        .frame(width: panelWidth)
        .frame(maxHeight: maxPanelHeight)
        .clipShape(shape)
        .overlay(
            shape.strokeBorder(
                LinearGradient(
                    colors: isDark
                        ? [Color.white.opacity(0.24), Color.white.opacity(0.06)]
                        : [Color.white.opacity(0.86), Color.white.opacity(0.28)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: 1.0
            )
        )
        .overlay(
            shape.strokeBorder(
                isDark ? Color.black.opacity(0.32) : Color.black.opacity(0.10),
                lineWidth: 0.5
            )
        )
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: isDark)
    }
}
