import AppKit
import SwiftUI

enum Haptics {
    static func tick() {
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }

    static func tap() {
        NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
    }
}

struct InlineNoticeModel: Equatable, Identifiable {
    enum Kind: Equatable {
        case error
        case warning
        case info
    }

    enum Placement: Equatable {
        case screen
        case clean
        case general
    }

    let id = UUID()
    let kind: Kind
    let title: String
    let message: String
    let actionTitle: String?
    let actionURL: URL?
    let placement: Placement

    init(
        kind: Kind,
        title: String,
        message: String,
        actionTitle: String? = nil,
        actionURL: URL? = nil,
        placement: Placement
    ) {
        self.kind = kind
        self.title = title
        self.message = message
        self.actionTitle = actionTitle
        self.actionURL = actionURL
        self.placement = placement
    }
}

private struct WindowGlassBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .windowBackground
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

enum SettingsTab: Int, CaseIterable, Equatable {
    case display = 0
    case theater = 1
    case tools = 2

    var title: String {
        switch self {
        case .display: return "显示与亮度"
        case .theater: return "观影与场景"
        case .tools: return "工具与通用"
        }
    }

    var symbol: String {
        switch self {
        case .display: return "sun.max"
        case .theater: return "film"
        case .tools: return "slider.horizontal.3"
        }
    }
}

final class SettingsState: ObservableObject {
    @Published var selectedTab: SettingsTab = .display
    @Published var awake = false
    @Published var awakeSince: Date?
    @Published var awakeExpiresAt: Date?
    @Published var awakeDuration: TimeInterval?
    @Published var startup = false
    @Published var ready = false
    @Published var permissionGranted = false
    @Published var status = "正在检查权限"
    @Published var appAppearance: AppAppearanceMode = .system
    @Published var systemDarkMode = false
    @Published var systemDarkModeSwitching = false
    @Published var autoBrightness = DisplayFeatureStatus.unsupported
    @Published var trueTone = DisplayFeatureStatus.unsupported
    @Published var nightShift = DisplayFeatureStatus.unsupported
    @Published var displayMirror = DisplayFeatureStatus(supported: true, available: false, enabled: false)
    @Published var menuBarVisibility: MenuBarVisibilityMode = .alwaysShown
    @Published var keyboardBacklight = KeyboardBacklightStatus.unsupported
    @Published var menuBarMode = true
    @Published var theaterMode = false
    @Published var autoTheaterFullScreen = true
    @Published var windowMaximizeEnabled = true
    @Published var displays: [DisplayBrightnessItem] = []
    @Published var notice: InlineNoticeModel?

    var isDarkWindow: Bool {
        appAppearance.resolvesToDark(systemIsDark: systemDarkMode)
    }

    var setSystemDarkMode: (Bool) -> Void = { _ in }
    var setAutoBrightness: (Bool) -> Void = { _ in }
    var setTrueTone: (Bool) -> Void = { _ in }
    var setNightShift: (Bool) -> Void = { _ in }
    var setDisplayMirror: (Bool) -> Void = { _ in }
    var setMenuBarVisibility: (MenuBarVisibilityMode) -> Void = { _ in }
    var setKeyboardBrightness: (Double) -> Void = { _ in }
    var setKeyboardAutoBrightness: (Bool) -> Void = { _ in }
    var sleepDisplays: () -> Void = {}
    var setMenuBarMode: (Bool) -> Void = { _ in }
    var setTheaterMode: (Bool) -> Void = { _ in }
    var setAutoTheaterFullScreen: (Bool) -> Void = { _ in }
    var setWindowMaximizeEnabled: (Bool) -> Void = { _ in }
    var setAwake: (Bool) -> Void = { _ in }
    var setAwakeDuration: (TimeInterval?) -> Void = { _ in }
    var activateAwakeWithDuration: (TimeInterval?) -> Void = { _ in }
    var setStartup: (Bool) -> Void = { _ in }
    var setDisplayBrightness: (CGDirectDisplayID, Double) -> Void = { _, _ in }
    var refreshDisplays: () -> Void = {}
    var openMainWindow: () -> Void = {}
    var clean: () -> Void = {}
    var permissions: () -> Void = {}
    var recheck: () -> Void = {}
    var quit: () -> Void = {}
}

final class ObservableBox<Value: Equatable>: ObservableObject {
    @Published var value: Value

    init(_ initial: Value) {
        self.value = initial
    }
}

final class NativeMenuAnchorHolder: ObservableObject {
    weak var view: NSView?
}

private final class FlippedMenuAnchorView: NSView {
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

struct NativeMenuAnchorBridge: NSViewRepresentable {
    let holder: NativeMenuAnchorHolder

    func makeNSView(context: Context) -> NSView {
        let view = FlippedMenuAnchorView()
        holder.view = view
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        holder.view = nsView
    }
}

private final class MenuActionBox: NSObject {
    let handler: () -> Void

    init(_ handler: @escaping () -> Void) {
        self.handler = handler
    }

    @objc func invoke(_ sender: Any?) {
        handler()
    }
}

enum NativeDurationMenuPresenter {
    static func popUp(
        from anchorView: NSView?,
        selected: TimeInterval?,
        onSelect: @escaping (TimeInterval?) -> Void
    ) {
        guard let anchorView else { return }
        let menu = NSMenu()
        for preset in KeepAwakeFormat.presets {
            let box = MenuActionBox {
                Haptics.tick()
                onSelect(preset)
            }
            let item = NSMenuItem(
                title: KeepAwakeFormat.presetLabel(preset),
                action: #selector(MenuActionBox.invoke(_:)),
                keyEquivalent: ""
            )
            item.target = box
            item.representedObject = box
            item.state = selected == preset ? .on : .off
            menu.addItem(item)
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: anchorView.bounds.height + 4), in: anchorView)
    }

    static func popUpQuickAction(
        from anchorView: NSView?,
        isAwake: Bool,
        selected: TimeInterval?,
        onActivate: @escaping (TimeInterval?) -> Void,
        onTurnOff: @escaping () -> Void
    ) {
        guard let anchorView else { return }
        let menu = NSMenu()
        for preset in KeepAwakeFormat.presets {
            let label = KeepAwakeFormat.presetLabel(preset)
            let title = isAwake ? label : (preset == nil ? "开启：\(label)" : "开启 \(label)")
            let box = MenuActionBox {
                Haptics.tick()
                onActivate(preset)
            }
            let item = NSMenuItem(
                title: title,
                action: #selector(MenuActionBox.invoke(_:)),
                keyEquivalent: ""
            )
            item.target = box
            item.representedObject = box
            item.state = (isAwake && selected == preset) ? .on : .off
            menu.addItem(item)
        }
        if isAwake {
            menu.addItem(.separator())
            let offBox = MenuActionBox {
                Haptics.tick()
                onTurnOff()
            }
            let offItem = NSMenuItem(
                title: "关闭屏幕常亮",
                action: #selector(MenuActionBox.invoke(_:)),
                keyEquivalent: ""
            )
            offItem.target = offBox
            offItem.representedObject = offBox
            menu.addItem(offItem)
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: anchorView.bounds.height + 4), in: anchorView)
    }
}

struct TactileSegmentedControl: View {
    struct Segment {
        let title: String
        var symbol: String? = nil
    }

    let segments: [Segment]
    let selectedIndex: Int?
    let isEnabled: Bool
    let tint: DSTint
    let isDark: Bool
    let reduceMotion: Bool
    var isCompact: Bool = false
    var trackHeight: CGFloat = 24
    var fixedWidth: CGFloat? = nil
    let onSelect: (Int) -> Void

    @StateObject private var hoveredIndex = ObservableBox<Int?>(nil)

    var body: some View {
        let trackHeight = self.trackHeight
        let inset: CGFloat = 2
        let trackRadius: CGFloat = 7
        let thumbRadius: CGFloat = 5.5
        let trackFill = isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.06)
        let trackBorder = isDark ? Color.white.opacity(0.10) : Color.black.opacity(0.07)
        let thumbFill = isDark ? Color.white.opacity(0.20) : Color.white
        let thumbBorder = isDark ? Color.white.opacity(0.14) : Color.black.opacity(0.07)
        let count = max(1, segments.count)

        ZStack {
            RoundedRectangle(cornerRadius: trackRadius, style: .continuous)
                .fill(trackFill)
                .overlay(
                    RoundedRectangle(cornerRadius: trackRadius, style: .continuous)
                        .strokeBorder(trackBorder, lineWidth: 0.5)
                )

            GeometryReader { geo in
                let innerWidth = max(CGFloat(count), geo.size.width)
                let segmentWidth = innerWidth / CGFloat(count)
                let innerHeight = max(2, geo.size.height)

                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: thumbRadius, style: .continuous)
                        .fill(thumbFill)
                        .overlay(
                            RoundedRectangle(cornerRadius: thumbRadius, style: .continuous)
                                .strokeBorder(thumbBorder, lineWidth: 0.5)
                        )
                        .shadow(
                            color: Color.black.opacity(isDark ? 0.28 : 0.10),
                            radius: 1.5,
                            y: 0.5
                        )
                        .frame(width: segmentWidth, height: innerHeight)
                        .offset(x: CGFloat(selectedIndex ?? 0) * segmentWidth)
                        .opacity(selectedIndex == nil ? 0 : 1)

                    HStack(spacing: 0) {
                        ForEach(Array(segments.enumerated()), id: \.offset) { index, segment in
                            segmentButton(
                                segment: segment,
                                index: index,
                                isSelected: selectedIndex == index,
                                width: segmentWidth,
                                height: innerHeight
                            )
                        }
                    }
                }
            }
            .padding(inset)
        }
        .frame(width: fixedWidth, height: trackHeight)
        .frame(maxWidth: fixedWidth == nil ? .infinity : nil)
        .opacity(isEnabled ? 1 : 0.48)
        .disabled(!isEnabled)
        .animation(DSMotion.snappy(reduceMotion), value: selectedIndex)
    }

    private func segmentButton(
        segment: Segment,
        index: Int,
        isSelected: Bool,
        width: CGFloat,
        height: CGFloat
    ) -> some View {
        let isHovered = isEnabled && hoveredIndex.value == index
        let labelColor: Color = {
            if isSelected { return DSText.primary(isDark) }
            return isHovered ? DSText.primary(isDark) : DSText.secondary(isDark)
        }()

        return Button {
            Haptics.tick()
            if index != selectedIndex {
                onSelect(index)
            }
        } label: {
            HStack(spacing: 3) {
                if let symbol = segment.symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 11, weight: .regular))
                        .foregroundStyle(isSelected ? DSAccent.blue(isDark) : labelColor)
                }
                Text(segment.title)
                    .font(.system(size: isCompact ? 11 : 12, weight: .regular))
                    .lineLimit(1)
                    .foregroundStyle(labelColor)
            }
            .frame(width: width, height: height)
            .contentShape(RoundedRectangle(cornerRadius: 5.5, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            if hovering {
                hoveredIndex.value = index
            } else if hoveredIndex.value == index {
                hoveredIndex.value = nil
            }
        }
        .animation(.easeOut(duration: 0.14), value: isHovered)
    }
}

private struct CardSurface: View {
    let isDark: Bool
    let reduceTransparency: Bool

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: DSRadius.card, style: .continuous)
                .fill(reduceTransparency ? Color(nsColor: .controlBackgroundColor) : Color.white.opacity(0.84))
                .overlay(
                    RoundedRectangle(cornerRadius: DSRadius.card, style: .continuous)
                        .strokeBorder(Color.black.opacity(0.07), lineWidth: 0.5)
                )
                .opacity(isDark ? 0 : 1)

            RoundedRectangle(cornerRadius: DSRadius.card, style: .continuous)
                .fill(Color.white.opacity(reduceTransparency ? 0.09 : 0.055))
                .overlay(
                    RoundedRectangle(cornerRadius: DSRadius.card, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.09), lineWidth: 0.5)
                )
                .opacity(isDark ? 1 : 0)
        }
        .allowsHitTesting(false)
    }
}

private struct HairlineDivider: View {
    let isDark: Bool
    var leadingInset: CGFloat = 42

    var body: some View {
        Rectangle()
            .fill(isDark ? Color.white.opacity(0.07) : Color.black.opacity(0.06))
            .frame(height: 0.5)
            .padding(.leading, leadingInset)
            .padding(.trailing, 14)
    }
}

struct KeycapGroup: View {
    let keys: [String]
    let isDark: Bool

    var body: some View {
        HStack(spacing: 2) {
            ForEach(keys, id: \.self) { key in
                Text(key)
                    .font(DSFont.keycap)
                    .foregroundStyle(DSText.tertiary(isDark))
                    .frame(minWidth: 15, minHeight: 15)
                    .padding(.horizontal, 2)
                    .background(
                        RoundedRectangle(cornerRadius: DSRadius.keycap, style: .continuous)
                            .fill(isDark ? Color.white.opacity(0.06) : Color.black.opacity(0.045))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: DSRadius.keycap, style: .continuous)
                            .strokeBorder(
                                isDark ? Color.white.opacity(0.10) : Color.black.opacity(0.07),
                                lineWidth: 0.5
                            )
                    )
            }
        }
    }
}

private struct TactileCapsuleToggleStyle: ButtonStyle {
    let isOn: Bool
    let isDarkWindow: Bool
    let isHovered: Bool
    let reduceMotion: Bool

    func makeBody(configuration: Configuration) -> some View {
        let toggleW = DSSize.toggleWidth
        let toggleH = DSSize.toggleHeight
        let thumbH = DSSize.thumb
        let thumbW: CGFloat = (configuration.isPressed && !reduceMotion) ? DSSize.thumbPressed : DSSize.thumbWidth
        let offFill = isDarkWindow
            ? Color.white.opacity(isHovered ? 0.21 : 0.16)
            : Color.black.opacity(isHovered ? 0.16 : 0.12)
        let onFill = DSAccent.blue(isDarkWindow)

        ZStack {
            Capsule(style: .continuous)
                .fill(offFill)
                .opacity(isOn ? 0 : 1)

            Capsule(style: .continuous)
                .fill(onFill)
                .overlay(Capsule(style: .continuous).fill(Color.white.opacity(isHovered ? 0.08 : 0)))
                .opacity(isOn ? 1 : 0)

            Capsule(style: .continuous)
                .fill(Color.white)
                .shadow(
                    color: Color.black.opacity(isDarkWindow ? 0.30 : 0.16),
                    radius: 1.5,
                    y: 0.8
                )
                .frame(width: thumbW, height: thumbH)
                .frame(maxWidth: .infinity, alignment: isOn ? .trailing : .leading)
                .padding(2)
        }
        .frame(width: toggleW, height: toggleH)
        .clipShape(Capsule(style: .continuous))
        .contentShape(Capsule(style: .continuous))
        .animation(DSMotion.snappy(reduceMotion), value: isOn)
        .animation(DSMotion.press(reduceMotion), value: configuration.isPressed)
        .animation(.easeOut(duration: 0.14), value: isHovered)
    }
}

struct TactileCapsuleToggle: View {
    let title: String
    let isOn: Bool
    let isDarkWindow: Bool
    let reduceMotion: Bool
    let accessibilityId: String
    let action: (Bool) -> Void

    @StateObject private var hovered = ObservableBox(false)

    var body: some View {
        Button {
            Haptics.tick()
            action(!isOn)
        } label: {
            Text(title)
        }
        .buttonStyle(
            TactileCapsuleToggleStyle(
                isOn: isOn,
                isDarkWindow: isDarkWindow,
                isHovered: hovered.value,
                reduceMotion: reduceMotion
            )
        )
        .onHover { hovered.value = $0 }
        .accessibilityLabel(title)
        .accessibilityValue(isOn ? "已开启" : "已关闭")
        .accessibilityIdentifier(accessibilityId)
    }
}

private struct SecondaryPushButtonStyle: ButtonStyle {
    let isDarkWindow: Bool
    let isHovered: Bool
    let isEnabled: Bool
    let reduceMotion: Bool

    func makeBody(configuration: Configuration) -> some View {
        let pressed = isEnabled && configuration.isPressed
        let fill: Color = {
            if isDarkWindow {
                return Color.white.opacity(pressed ? 0.18 : (isHovered ? 0.14 : 0.10))
            } else {
                return Color.white.opacity(pressed ? 0.86 : (isHovered ? 1.0 : 0.96))
            }
        }()
        let border = isDarkWindow
            ? Color.white.opacity(isHovered ? 0.18 : 0.12)
            : Color.black.opacity(isHovered ? 0.18 : 0.12)

        configuration.label
            .font(DSFont.button)
            .foregroundStyle(isEnabled ? DSText.primary(isDarkWindow) : DSText.tertiary(isDarkWindow))
            .padding(.horizontal, 11)
            .frame(height: DSSize.pillHeight)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(fill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(border, lineWidth: 0.5)
            )
            .shadow(
                color: Color.black.opacity(isDarkWindow ? 0.20 : 0.05),
                radius: 1,
                y: 0.5
            )
            .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .opacity(isEnabled ? 1 : 0.52)
            .scaleEffect(pressed && !reduceMotion ? 0.97 : 1.0)
            .animation(DSMotion.press(reduceMotion), value: pressed)
            .animation(.easeOut(duration: 0.14), value: isHovered)
    }
}

private struct SecondaryPushButton: View {
    let title: String
    let isDarkWindow: Bool
    let reduceMotion: Bool
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled
    @StateObject private var hovered = ObservableBox(false)

    var body: some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            Text(title)
        }
        .buttonStyle(
            SecondaryPushButtonStyle(
                isDarkWindow: isDarkWindow,
                isHovered: hovered.value,
                isEnabled: isEnabled,
                reduceMotion: reduceMotion
            )
        )
        .onHover { hovered.value = $0 }
    }
}

private struct AccentPushButtonStyle: ButtonStyle {
    let isDarkWindow: Bool
    let isHovered: Bool
    let reduceMotion: Bool

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        configuration.label
            .font(DSFont.button)
            .foregroundStyle(Color.white)
            .padding(.horizontal, 12)
            .frame(height: DSSize.pillHeight)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(DSAccent.blue(isDarkWindow))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Color.white.opacity(isHovered && !pressed ? 0.10 : 0))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Color.black.opacity(pressed ? 0.10 : 0))
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .scaleEffect(pressed && !reduceMotion ? 0.97 : 1.0)
            .animation(DSMotion.press(reduceMotion), value: pressed)
            .animation(.easeOut(duration: 0.14), value: isHovered)
    }
}

private struct AccentPushButton: View {
    let title: String
    let isDarkWindow: Bool
    let reduceMotion: Bool
    let action: () -> Void

    @StateObject private var hovered = ObservableBox(false)

    var body: some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            Text(title)
        }
        .buttonStyle(
            AccentPushButtonStyle(
                isDarkWindow: isDarkWindow,
                isHovered: hovered.value,
                reduceMotion: reduceMotion
            )
        )
        .onHover { hovered.value = $0 }
    }
}

private struct DurationPopupButton: View {
    let selectedDuration: TimeInterval?
    let isDarkWindow: Bool
    let onSelect: (TimeInterval?) -> Void

    @StateObject private var hovered = ObservableBox(false)
    @StateObject private var anchor = NativeMenuAnchorHolder()

    var body: some View {
        let fill: Color = isDarkWindow
            ? Color.white.opacity(hovered.value ? 0.13 : 0.09)
            : Color.white.opacity(hovered.value ? 1.0 : 0.96)
        let border = isDarkWindow
            ? Color.white.opacity(hovered.value ? 0.18 : 0.12)
            : Color.black.opacity(hovered.value ? 0.18 : 0.12)

        Button {
            Haptics.tick()
            NativeDurationMenuPresenter.popUp(
                from: anchor.view,
                selected: selectedDuration,
                onSelect: onSelect
            )
        } label: {
            HStack(spacing: 4) {
                Text(KeepAwakeFormat.presetLabel(selectedDuration))
                    .font(DSFont.button)
                    .foregroundStyle(DSText.primary(isDarkWindow))
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(DSText.secondary(isDarkWindow))
            }
            .padding(.horizontal, 9)
            .frame(height: DSSize.pillHeight)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(fill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(border, lineWidth: 0.5)
            )
            .shadow(
                color: Color.black.opacity(isDarkWindow ? 0.18 : 0.04),
                radius: 1,
                y: 0.5
            )
            .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
        .background(NativeMenuAnchorBridge(holder: anchor))
        .onHover { hovered.value = $0 }
        .animation(.easeOut(duration: 0.14), value: hovered.value)
        .help("点击选择常亮时长")
        .accessibilityLabel("常亮时长：\(KeepAwakeFormat.presetLabel(selectedDuration))")
    }
}

private struct FooterLinkButtonStyle: ButtonStyle {
    let isDark: Bool
    let isHovered: Bool
    let isDestructive: Bool

    func makeBody(configuration: Configuration) -> some View {
        let activeHighlight = isHovered || configuration.isPressed
        let fillColor: Color = {
            if isDestructive && activeHighlight {
                return Color(red: 0.94, green: 0.30, blue: 0.28).opacity(configuration.isPressed ? 0.16 : 0.10)
            }
            let opacity: Double
            if isDark {
                opacity = configuration.isPressed ? 0.12 : (isHovered ? 0.07 : 0)
            } else {
                opacity = configuration.isPressed ? 0.08 : (isHovered ? 0.045 : 0)
            }
            return (isDark ? Color.white : Color.black).opacity(opacity)
        }()

        let textColor: Color = {
            if isDestructive && activeHighlight {
                return DSTint.danger.text(isDark)
            }
            return activeHighlight ? DSText.primary(isDark) : DSText.secondary(isDark)
        }()

        configuration.label
            .font(DSFont.button)
            .foregroundStyle(textColor)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(fillColor))
            .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .animation(.easeOut(duration: 0.14), value: isHovered)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

private struct FooterLinkButton: View {
    let title: String
    let isDark: Bool
    let isDestructive: Bool
    let action: () -> Void

    @StateObject private var hovered = ObservableBox(false)

    var body: some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            Text(title)
        }
        .buttonStyle(FooterLinkButtonStyle(isDark: isDark, isHovered: hovered.value, isDestructive: isDestructive))
        .onHover { hovered.value = $0 }
    }
}

enum SliderScrollDeltaMath {
    static func delta(
        scrollingDeltaX: CGFloat,
        scrollingDeltaY: CGFloat,
        hasPreciseDeltas: Bool,
        isDirectionInverted: Bool,
        momentumPhase: NSEvent.Phase
    ) -> Double? {
        guard momentumPhase.isEmpty else { return nil }
        let vertical = isDirectionInverted ? -scrollingDeltaY : scrollingDeltaY
        let horizontal = isDirectionInverted ? scrollingDeltaX : -scrollingDeltaX
        let primary = abs(horizontal) > abs(vertical) ? horizontal : vertical
        guard abs(primary) >= 0.001 else { return nil }
        if hasPreciseDeltas {
            return Double(primary) / 200.0
        }
        return (primary > 0 ? 1.0 : -1.0) / 32.0
    }
}

private final class SliderScrollCatcherNSView: NSView {
    var currentValue: Double = 0
    var onValueChange: (Double) -> Void = { _ in }
    private var lastEdge: Bool?
    private var monitor: Any?

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil {
            installMonitorIfNeeded()
        } else {
            removeMonitor()
        }
    }

    private func installMonitorIfNeeded() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            guard let self,
                  let targetWindow = self.window,
                  event.window === targetWindow,
                  !self.isHiddenOrHasHiddenAncestor else {
                return event
            }
            let localPoint = self.convert(event.locationInWindow, from: nil)
            guard self.bounds.insetBy(dx: -4, dy: -3).contains(localPoint) else {
                return event
            }
            if let delta = SliderScrollDeltaMath.delta(
                scrollingDeltaX: event.scrollingDeltaX,
                scrollingDeltaY: event.scrollingDeltaY,
                hasPreciseDeltas: event.hasPreciseScrollingDeltas,
                isDirectionInverted: event.isDirectionInvertedFromDevice,
                momentumPhase: event.momentumPhase
            ) {
                let next = DisplayBrightnessMath.clamp(self.currentValue + delta)
                self.currentValue = next
                let atEdge = next <= 0.0001 ? false : (next >= 0.9999 ? true : nil)
                if let atEdge, self.lastEdge != atEdge {
                    Haptics.tick()
                }
                self.lastEdge = atEdge
                self.onValueChange(next)
            }
            return nil
        }
    }

    private func removeMonitor() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }

    deinit {
        removeMonitor()
    }
}

struct SliderScrollWheelCatcher: NSViewRepresentable {
    let value: Double
    let onValueChange: (Double) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = SliderScrollCatcherNSView()
        view.currentValue = value
        view.onValueChange = onValueChange
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        guard let catcher = nsView as? SliderScrollCatcherNSView else { return }
        catcher.currentValue = value
        catcher.onValueChange = onValueChange
    }
}

struct DisplayBrightnessSlider: View {
    let displayName: String
    let value: Double
    let isDarkWindow: Bool
    let reduceMotion: Bool
    let onChange: (Double) -> Void

    @StateObject private var isHovered = ObservableBox(false)
    @StateObject private var isDragging = ObservableBox(false)
    @StateObject private var hitEdge = ObservableBox<Bool?>(nil)

    var body: some View {
        let clamped = DisplayBrightnessMath.clamp(value)
        let active = isHovered.value || isDragging.value
        let trackHeight: CGFloat = active ? 5.0 : 4.0
        let thumbSize: CGFloat = isDragging.value ? 16.0 : 15.0

        GeometryReader { geo in
            let totalWidth = max(thumbSize + 1, geo.size.width)
            let usableWidth = max(1, totalWidth - thumbSize)
            let thumbOffset = usableWidth * clamped
            let fillWidth = thumbOffset + thumbSize * 0.5

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(isDarkWindow ? Color.white.opacity(0.14) : Color.black.opacity(0.10))
                    .frame(height: trackHeight)

                Capsule()
                    .fill(DSAccent.blue(isDarkWindow))
                    .frame(width: min(totalWidth, max(trackHeight, fillWidth)), height: trackHeight)

                Circle()
                    .fill(Color.white)
                    .overlay(
                        Circle()
                            .stroke(Color.black.opacity(isDarkWindow ? 0.22 : 0.12), lineWidth: 0.5)
                    )
                    .shadow(
                        color: Color.black.opacity(isDarkWindow ? 0.35 : 0.15),
                        radius: active ? 2.5 : 1.5,
                        y: 1.0
                    )
                    .frame(width: thumbSize, height: thumbSize)
                    .offset(x: thumbOffset)
            }
            .frame(height: 18)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        isDragging.value = true
                        let raw = Double((drag.location.x - thumbSize * 0.5) / usableWidth)
                        let next = DisplayBrightnessMath.clamp(raw)
                        let atEdge = next <= 0.0001 ? false : (next >= 0.9999 ? true : nil)
                        if let atEdge, hitEdge.value != atEdge {
                            Haptics.tick()
                        }
                        hitEdge.value = atEdge
                        onChange(next)
                    }
                    .onEnded { _ in
                        isDragging.value = false
                        hitEdge.value = nil
                    }
            )
        }
        .frame(height: 18)
        .background(
            SliderScrollWheelCatcher(value: clamped, onValueChange: onChange)
        )
        .onHover { isHovered.value = $0 }
        .animation(DSMotion.press(reduceMotion), value: isDragging.value)
        .animation(.easeOut(duration: 0.14), value: isHovered.value)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(displayName) 亮度")
        .accessibilityValue("\(Int((clamped * 100).rounded()))%")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment:
                onChange(DisplayBrightnessMath.stepped(clamped, isUp: true))
            case .decrement:
                onChange(DisplayBrightnessMath.stepped(clamped, isUp: false))
            @unknown default:
                break
            }
        }
    }
}

private struct RowIcon: View {
    let systemName: String
    let isDark: Bool
    var isEnabled: Bool = true

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: 14, weight: .regular))
            .foregroundStyle(isEnabled ? DSText.secondary(isDark) : DSText.tertiary(isDark))
            .frame(width: 18, alignment: .center)
            .accessibilityHidden(true)
    }
}

private struct DisplayBrightnessRow: View {
    let item: DisplayBrightnessItem
    let isDarkWindow: Bool
    let reduceMotion: Bool
    let onChange: (Double) -> Void

    var body: some View {
        HStack(spacing: 10) {
            RowIcon(systemName: item.isBuiltin ? "laptopcomputer" : "display", isDark: isDarkWindow)

            HStack(spacing: 6) {
                Text(item.name)
                    .font(DSFont.rowTitle)
                    .foregroundStyle(DSText.primary(isDarkWindow))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .help(item.name)

                if item.mode != .native {
                    Text(item.mode.shortLabel)
                        .font(DSFont.chip)
                        .foregroundStyle(DSText.secondary(isDarkWindow))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(isDarkWindow ? Color.white.opacity(0.08) : Color.black.opacity(0.05))
                        )
                        .fixedSize(horizontal: true, vertical: false)
                        .help(item.mode.label)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 8) {
                DisplayBrightnessSlider(
                    displayName: item.name,
                    value: item.brightness,
                    isDarkWindow: isDarkWindow,
                    reduceMotion: reduceMotion,
                    onChange: onChange
                )
                .frame(width: 190)

                Text(item.percentageText)
                    .font(DSFont.percent)
                    .foregroundStyle(DSText.secondary(isDarkWindow))
                    .frame(width: 38, alignment: .trailing)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }
}

struct KeyboardModeSwitch: View {
    let isAuto: Bool
    let isDark: Bool
    let reduceMotion: Bool
    var isCompact: Bool = false
    let onSelectAuto: (Bool) -> Void

    @StateObject private var hoveredIndex = ObservableBox<Int?>(nil)

    var body: some View {
        let totalWidth: CGFloat = isCompact ? 74 : 78
        let height: CGFloat = isCompact ? 22 : 23
        let inset: CGFloat = 2
        let trackRadius: CGFloat = 5.5
        let thumbRadius: CGFloat = 4
        let trackFill = isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.06)
        let trackBorder = isDark ? Color.white.opacity(0.10) : Color.black.opacity(0.07)
        let thumbFill = isDark ? Color.white.opacity(0.20) : Color.white
        let thumbBorder = isDark ? Color.white.opacity(0.14) : Color.black.opacity(0.07)
        let segmentWidth = (totalWidth - inset * 2) / 2
        let innerHeight = height - inset * 2

        ZStack {
            RoundedRectangle(cornerRadius: trackRadius, style: .continuous)
                .fill(trackFill)
                .overlay(
                    RoundedRectangle(cornerRadius: trackRadius, style: .continuous)
                        .strokeBorder(trackBorder, lineWidth: 0.5)
                )

            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: thumbRadius, style: .continuous)
                    .fill(thumbFill)
                    .overlay(
                        RoundedRectangle(cornerRadius: thumbRadius, style: .continuous)
                            .strokeBorder(thumbBorder, lineWidth: 0.5)
                    )
                    .shadow(
                        color: Color.black.opacity(isDark ? 0.28 : 0.10),
                        radius: 1.5,
                        y: 0.5
                    )
                    .frame(width: segmentWidth, height: innerHeight)
                    .offset(x: isAuto ? 0 : segmentWidth)

                HStack(spacing: 0) {
                    modeButton(title: "自动", targetAuto: true, index: 0, width: segmentWidth, height: innerHeight)
                    modeButton(title: "手动", targetAuto: false, index: 1, width: segmentWidth, height: innerHeight)
                }
            }
            .padding(inset)
        }
        .frame(width: totalWidth, height: height)
        .animation(DSMotion.snappy(reduceMotion), value: isAuto)
        .help("切换键盘背光为自动（随环境光调节）或手动模式")
    }

    private func modeButton(
        title: String,
        targetAuto: Bool,
        index: Int,
        width: CGFloat,
        height: CGFloat
    ) -> some View {
        let isSelected = (isAuto == targetAuto)
        let isHovered = hoveredIndex.value == index
        let color: Color = {
            if isSelected {
                return (!isDark && isAuto) ? DSAccent.blue(false) : DSText.primary(isDark)
            }
            return isHovered ? DSText.primary(isDark) : DSText.secondary(isDark)
        }()

        return Button {
            Haptics.tick()
            if isAuto != targetAuto {
                onSelectAuto(targetAuto)
            }
        } label: {
            Text(title)
                .font(.system(size: 11, weight: .regular))
                .foregroundStyle(color)
                .frame(width: width, height: height)
                .contentShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            if hovering {
                hoveredIndex.value = index
            } else if hoveredIndex.value == index {
                hoveredIndex.value = nil
            }
        }
        .animation(.easeOut(duration: 0.14), value: isHovered)
    }
}

private struct KeyboardBacklightRow: View {
    let status: KeyboardBacklightStatus
    let isDarkWindow: Bool
    let reduceMotion: Bool
    let onChangeBrightness: (Double) -> Void
    let onToggleAuto: (Bool) -> Void

    var body: some View {
        HStack(spacing: 10) {
            RowIcon(systemName: "keyboard", isDark: isDarkWindow)

            HStack(spacing: 8) {
                Text("键盘背光")
                    .font(DSFont.rowTitle)
                    .foregroundStyle(DSText.primary(isDarkWindow))
                    .lineLimit(1)

                if status.autoBrightnessSupported {
                    KeyboardModeSwitch(
                        isAuto: status.autoBrightnessEnabled,
                        isDark: isDarkWindow,
                        reduceMotion: reduceMotion,
                        onSelectAuto: onToggleAuto
                    )
                }

                if status.autoBrightnessEnabled && status.isSaturated && status.brightness <= 0.01 {
                    Text("环境光充足已熄灭")
                        .font(DSFont.rowSubtitle)
                        .foregroundStyle(DSText.tertiary(isDarkWindow))
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 8) {
                DisplayBrightnessSlider(
                    displayName: "键盘背光",
                    value: status.brightness,
                    isDarkWindow: isDarkWindow,
                    reduceMotion: reduceMotion,
                    onChange: onChangeBrightness
                )
                .frame(width: 190)

                Text("\(Int((DisplayBrightnessMath.clamp(status.brightness) * 100).rounded()))%")
                    .font(DSFont.percent)
                    .foregroundStyle(DSText.secondary(isDarkWindow))
                    .frame(width: 38, alignment: .trailing)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }
}

private struct GroupedToggleRow<Subtitle: View>: View {
    let title: String
    let systemImage: String
    let isOn: Bool
    let isEnabled: Bool
    var keycaps: [String] = []
    var unavailableLabel: String? = nil
    let isDarkWindow: Bool
    let reduceMotion: Bool
    let accessibilityId: String
    let onToggle: (Bool) -> Void
    @ViewBuilder let subtitle: () -> Subtitle

    var body: some View {
        HStack(spacing: 10) {
            RowIcon(systemName: systemImage, isDark: isDarkWindow, isEnabled: isEnabled)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(title)
                        .font(DSFont.rowTitle)
                        .foregroundStyle(isEnabled ? DSText.primary(isDarkWindow) : DSText.secondary(isDarkWindow))
                        .lineLimit(1)

                    if !keycaps.isEmpty {
                        KeycapGroup(keys: keycaps, isDark: isDarkWindow)
                    }
                }

                subtitle()
            }

            Spacer(minLength: 10)

            if !isEnabled, let unavailableLabel {
                Text(unavailableLabel)
                    .font(DSFont.button)
                    .foregroundStyle(DSText.tertiary(isDarkWindow))
            } else {
                TactileCapsuleToggle(
                    title: title,
                    isOn: isOn,
                    isDarkWindow: isDarkWindow,
                    reduceMotion: reduceMotion,
                    accessibilityId: accessibilityId,
                    action: onToggle
                )
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .contentShape(Rectangle())
    }
}

private struct GroupedActionRow: View {
    let title: String
    let subtitle: String
    let systemImage: String
    let buttonTitle: String
    var keycaps: [String] = []
    let isEnabled: Bool
    let isDarkWindow: Bool
    let reduceMotion: Bool
    let action: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            RowIcon(systemName: systemImage, isDark: isDarkWindow, isEnabled: isEnabled)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(title)
                        .font(DSFont.rowTitle)
                        .foregroundStyle(isEnabled ? DSText.primary(isDarkWindow) : DSText.secondary(isDarkWindow))
                        .lineLimit(1)

                    if !keycaps.isEmpty {
                        KeycapGroup(keys: keycaps, isDark: isDarkWindow)
                    }
                }

                Text(subtitle)
                    .font(DSFont.rowSubtitle)
                    .foregroundStyle(isEnabled ? DSText.secondary(isDarkWindow) : DSText.tertiary(isDarkWindow))
                    .lineLimit(1)
            }

            Spacer(minLength: 10)

            SecondaryPushButton(
                title: buttonTitle,
                isDarkWindow: isDarkWindow,
                reduceMotion: reduceMotion,
                action: action
            )
            .disabled(!isEnabled)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }
}

private struct MenuBarControlRow: View {
    let mode: MenuBarVisibilityMode
    let isDarkWindow: Bool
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
        HStack(spacing: 10) {
            RowIcon(systemName: "menubar.rectangle", isDark: isDarkWindow)

            VStack(alignment: .leading, spacing: 2) {
                Text("顶部菜单栏")
                    .font(DSFont.rowTitle)
                    .foregroundStyle(DSText.primary(isDarkWindow))
                    .lineLimit(1)

                Text(mode == .desktopOnly ? "当前由系统设置为仅在桌面隐藏菜单栏" : "桌面与全屏应用下的菜单栏显示方式")
                    .font(DSFont.rowSubtitle)
                    .foregroundStyle(DSText.secondary(isDarkWindow))
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            TactileSegmentedControl(
                segments: [
                    TactileSegmentedControl.Segment(title: "常驻显示"),
                    TactileSegmentedControl.Segment(title: "仅全屏隐藏"),
                    TactileSegmentedControl.Segment(title: "自动隐藏")
                ],
                selectedIndex: selectedIndex,
                isEnabled: true,
                tint: .brightness,
                isDark: isDarkWindow,
                reduceMotion: reduceMotion,
                fixedWidth: 228
            ) { index in
                let nextMode: MenuBarVisibilityMode
                switch index {
                case 0: nextMode = .alwaysShown
                case 1: nextMode = .fullScreenOnly
                default: nextMode = .alwaysHidden
                }
                onSelect(nextMode)
            }
            .accessibilityIdentifier("menuBarVisibilityControl")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .help("切换 macOS 顶部菜单栏显示方式：常驻显示、仅全屏隐藏或自动隐藏")
    }
}

private struct InlineNotice: View {
    let notice: InlineNoticeModel
    let isDarkWindow: Bool
    let onDismiss: () -> Void

    private var symbolAndTint: (symbol: String, tint: DSTint) {
        switch notice.kind {
        case .error:
            return ("xmark.octagon.fill", .danger)
        case .warning:
            return ("exclamationmark.triangle.fill", .warning)
        case .info:
            return ("info.circle.fill", .info)
        }
    }

    var body: some View {
        let spec = symbolAndTint
        let tintColor = spec.tint.colors(isDarkWindow)[0]

        HStack(alignment: .top, spacing: 10) {
            Image(systemName: spec.symbol)
                .font(.system(size: 14, weight: .regular))
                .foregroundStyle(spec.tint.text(isDarkWindow))
                .padding(.top, 1)

            VStack(alignment: .leading, spacing: 2) {
                Text(notice.title)
                    .font(DSFont.rowTitle)
                    .foregroundStyle(DSText.primary(isDarkWindow))
                Text(notice.message)
                    .font(DSFont.rowSubtitle)
                    .foregroundStyle(DSText.secondary(isDarkWindow))
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 4)

            if let actionTitle = notice.actionTitle, let actionURL = notice.actionURL {
                FooterLinkButton(
                    title: actionTitle,
                    isDark: isDarkWindow,
                    isDestructive: false
                ) {
                    NSWorkspace.shared.open(actionURL)
                    onDismiss()
                }
            }

            Button {
                Haptics.tap()
                onDismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .regular))
                    .foregroundStyle(DSText.secondary(isDarkWindow))
                    .frame(width: 20, height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("关闭提示")
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: DSRadius.notice, style: .continuous)
                .fill(tintColor.opacity(isDarkWindow ? 0.15 : 0.08))
        )
        .overlay(
            RoundedRectangle(cornerRadius: DSRadius.notice, style: .continuous)
                .strokeBorder(tintColor.opacity(0.24), lineWidth: 0.5)
        )
        .transition(.move(edge: .top).combined(with: .opacity))
    }
}

private struct SettingsTabBar: View {
    @Binding var selectedTab: SettingsTab
    let isDarkWindow: Bool
    let reduceMotion: Bool

    @StateObject private var hoveredTab = ObservableBox<SettingsTab?>(nil)

    var body: some View {
        let tabs = SettingsTab.allCases
        let count = max(1, tabs.count)
        let selectedIndex = selectedTab.rawValue
        let trackHeight: CGFloat = 34
        let inset: CGFloat = 3
        let trackRadius: CGFloat = 8.5
        let thumbRadius: CGFloat = 6.5
        let trackFill = isDarkWindow ? Color.white.opacity(0.065) : Color.black.opacity(0.055)
        let trackBorder = isDarkWindow ? Color.white.opacity(0.09) : Color.black.opacity(0.065)
        let thumbFill = isDarkWindow ? Color.white.opacity(0.16) : Color.white
        let thumbBorder = isDarkWindow ? Color.white.opacity(0.13) : Color.black.opacity(0.07)

        ZStack {
            RoundedRectangle(cornerRadius: trackRadius, style: .continuous)
                .fill(trackFill)
                .overlay(
                    RoundedRectangle(cornerRadius: trackRadius, style: .continuous)
                        .strokeBorder(trackBorder, lineWidth: 0.5)
                )

            GeometryReader { geo in
                let innerWidth = max(CGFloat(count), geo.size.width)
                let segmentWidth = innerWidth / CGFloat(count)
                let innerHeight = max(2, geo.size.height)

                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: thumbRadius, style: .continuous)
                        .fill(thumbFill)
                        .overlay(
                            RoundedRectangle(cornerRadius: thumbRadius, style: .continuous)
                                .strokeBorder(thumbBorder, lineWidth: 0.5)
                        )
                        .shadow(
                            color: Color.black.opacity(isDarkWindow ? 0.28 : 0.09),
                            radius: 2.0,
                            y: 0.8
                        )
                        .frame(width: segmentWidth, height: innerHeight)
                        .offset(x: CGFloat(selectedIndex) * segmentWidth)

                    HStack(spacing: 0) {
                        ForEach(tabs, id: \.rawValue) { tab in
                            tabButton(
                                tab: tab,
                                isSelected: selectedTab == tab,
                                width: segmentWidth,
                                height: innerHeight
                            )
                        }
                    }
                }
            }
            .padding(inset)
        }
        .frame(height: trackHeight)
        .animation(DSMotion.snappy(reduceMotion), value: selectedTab)
    }

    private func tabButton(
        tab: SettingsTab,
        isSelected: Bool,
        width: CGFloat,
        height: CGFloat
    ) -> some View {
        let isHovered = hoveredTab.value == tab
        let labelColor: Color = {
            if isSelected { return DSText.primary(isDarkWindow) }
            return isHovered ? DSText.primary(isDarkWindow) : DSText.secondary(isDarkWindow)
        }()

        return Button {
            Haptics.tick()
            if selectedTab != tab {
                selectedTab = tab
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: tab.symbol)
                    .font(.system(size: 12, weight: .regular))
                    .foregroundStyle(isSelected ? DSAccent.blue(isDarkWindow) : labelColor)

                Text(tab.title)
                    .font(.system(size: 13, weight: .regular))
                    .foregroundStyle(labelColor)
                    .lineLimit(1)
            }
            .frame(width: width, height: height)
            .contentShape(RoundedRectangle(cornerRadius: 6.5, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            if hovering {
                hoveredTab.value = tab
            } else if hoveredTab.value == tab {
                hoveredTab.value = nil
            }
        }
        .animation(.easeOut(duration: 0.14), value: isHovered)
    }
}

struct SettingsView: View {
    @ObservedObject var state: SettingsState
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var switchingHint = ObservableBox(false)

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(DSFont.sectionHeader)
            .foregroundStyle(DSText.primary(state.isDarkWindow))
            .padding(.leading, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder
    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(spacing: 0, content: content)
            .clipShape(RoundedRectangle(cornerRadius: DSRadius.card, style: .continuous))
            .background(
                CardSurface(isDark: state.isDarkWindow, reduceTransparency: reduceTransparency)
            )
    }

    private var statusIndicator: some View {
        let dotColor = state.ready ? DSAccent.green(state.isDarkWindow) : Color.orange
        return HStack(spacing: 5) {
            Circle()
                .fill(dotColor)
                .frame(width: 6, height: 6)
            Text(state.ready ? "运行中" : "待授权")
                .font(DSFont.caption)
                .foregroundStyle(state.ready ? DSText.secondary(state.isDarkWindow) : DSTint.warning.text(state.isDarkWindow))
        }
        .help("关闭窗口后仍在后台运行")
    }

    private var header: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: DSRadius.headerBadge, style: .continuous)
                    .fill(DSAccent.blue(state.isDarkWindow).opacity(state.isDarkWindow ? 0.18 : 0.10))
                    .frame(width: 28, height: 28)

                Image(systemName: "display")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(DSAccent.blue(state.isDarkWindow))
            }
            .accessibilityHidden(true)

            Text("屏幕助手")
                .font(DSFont.appTitle)
                .foregroundStyle(DSText.primary(state.isDarkWindow))

            Spacer()

            statusIndicator
        }
    }

    private var permissionGuideCard: some View {
        card {
            HStack(spacing: 12) {
                RowIcon(systemName: "lock.shield", isDark: state.isDarkWindow)

                VStack(alignment: .leading, spacing: 2) {
                    if state.permissionGranted {
                        Text("键盘监听未就绪")
                            .font(DSFont.rowTitle)
                            .foregroundStyle(DSText.primary(state.isDarkWindow))
                        Text(state.status)
                            .font(DSFont.rowSubtitle)
                            .foregroundStyle(DSText.secondary(state.isDarkWindow))
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        Text("需要辅助功能权限")
                            .font(DSFont.rowTitle)
                            .foregroundStyle(DSText.primary(state.isDarkWindow))
                        Text("授权后即可启用亮度键微调与屏幕清洁；若已勾选仍无效，请移除后重新添加")
                            .font(DSFont.rowSubtitle)
                            .foregroundStyle(DSText.secondary(state.isDarkWindow))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Spacer(minLength: 10)

                if state.permissionGranted {
                    AccentPushButton(
                        title: "重新检测",
                        isDarkWindow: state.isDarkWindow,
                        reduceMotion: reduceMotion,
                        action: state.recheck
                    )
                    .help("重新检测键盘监听状态")
                } else {
                    AccentPushButton(
                        title: "前往授权",
                        isDarkWindow: state.isDarkWindow,
                        reduceMotion: reduceMotion,
                        action: state.permissions
                    )
                    .help("前往系统设置授予辅助功能权限")
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
    }

    private var displayTabContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text("亮度")
                        .font(DSFont.sectionHeader)
                        .foregroundStyle(DSText.primary(state.isDarkWindow))
                        .accessibilityAddTraits(.isHeader)

                    Spacer(minLength: 8)

                    Text(
                        state.ready
                            ? (state.displays.count > 1
                                ? "亮度键跟随鼠标屏幕 · 滑杆支持滚轮与双指滑动"
                                : "亮度键 1/64 格微调 · 滑杆支持滚轮与双指滑动")
                            : state.status
                    )
                    .font(DSFont.caption)
                    .foregroundStyle(state.ready ? DSText.secondary(state.isDarkWindow) : DSTint.warning.text(state.isDarkWindow))
                    .lineLimit(1)
                }
                .padding(.horizontal, 4)

                card {
                    if state.displays.isEmpty && !state.keyboardBacklight.supported {
                        HStack {
                            Text("未检测到支持调节的显示器")
                                .font(DSFont.rowTitle)
                                .foregroundStyle(DSText.secondary(state.isDarkWindow))
                            Spacer()
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                    } else {
                        ForEach(Array(state.displays.enumerated()), id: \.element.id) { index, display in
                            if index > 0 {
                                HairlineDivider(isDark: state.isDarkWindow)
                            }

                            DisplayBrightnessRow(
                                item: display,
                                isDarkWindow: state.isDarkWindow,
                                reduceMotion: reduceMotion
                            ) { nextValue in
                                state.setDisplayBrightness(display.id, nextValue)
                            }
                        }

                        if state.keyboardBacklight.supported {
                            if !state.displays.isEmpty {
                                HairlineDivider(isDark: state.isDarkWindow)
                            }

                            KeyboardBacklightRow(
                                status: state.keyboardBacklight,
                                isDarkWindow: state.isDarkWindow,
                                reduceMotion: reduceMotion,
                                onChangeBrightness: state.setKeyboardBrightness,
                                onToggleAuto: state.setKeyboardAutoBrightness
                            )
                        }
                    }
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                sectionHeader("显示与外观")

                card {
                    GroupedToggleRow(
                        title: "自动调节亮度",
                        systemImage: "sun.max",
                        isOn: state.autoBrightness.enabled,
                        isEnabled: state.autoBrightness.canToggle,
                        unavailableLabel: "不支持",
                        isDarkWindow: state.isDarkWindow,
                        reduceMotion: reduceMotion,
                        accessibilityId: "autoBrightnessToggle",
                        onToggle: state.setAutoBrightness
                    ) {
                        Text(state.autoBrightness.canToggle ? "根据当前环境光线自动调整内建屏幕亮度" : "当前显示器不支持自动调节亮度")
                            .font(DSFont.rowSubtitle)
                            .foregroundStyle(state.autoBrightness.canToggle ? DSText.secondary(state.isDarkWindow) : DSText.tertiary(state.isDarkWindow))
                            .lineLimit(1)
                    }

                    HairlineDivider(isDark: state.isDarkWindow)

                    GroupedToggleRow(
                        title: "原彩显示",
                        systemImage: "sun.haze",
                        isOn: state.trueTone.enabled,
                        isEnabled: state.trueTone.canToggle,
                        unavailableLabel: state.trueTone.supported ? "不可用" : "不支持",
                        isDarkWindow: state.isDarkWindow,
                        reduceMotion: reduceMotion,
                        accessibilityId: "trueToneToggle",
                        onToggle: state.setTrueTone
                    ) {
                        Text(
                            state.trueTone.canToggle
                                ? "自动适应环境光线，让色彩在不同光线下保持一致"
                                : (state.trueTone.supported ? "当前显示器暂不可用" : "当前设备不支持原彩显示")
                        )
                        .font(DSFont.rowSubtitle)
                        .foregroundStyle(state.trueTone.canToggle ? DSText.secondary(state.isDarkWindow) : DSText.tertiary(state.isDarkWindow))
                        .lineLimit(1)
                    }

                    HairlineDivider(isDark: state.isDarkWindow)

                    GroupedToggleRow(
                        title: "夜览",
                        systemImage: "moon.stars",
                        isOn: state.nightShift.enabled,
                        isEnabled: state.nightShift.canToggle,
                        unavailableLabel: "不支持",
                        isDarkWindow: state.isDarkWindow,
                        reduceMotion: reduceMotion,
                        accessibilityId: "nightShiftToggle",
                        onToggle: state.setNightShift
                    ) {
                        Text(state.nightShift.canToggle ? "将屏幕调为偏暖色温，减轻夜间用眼疲劳" : "当前设备不支持夜览")
                            .font(DSFont.rowSubtitle)
                            .foregroundStyle(state.nightShift.canToggle ? DSText.secondary(state.isDarkWindow) : DSText.tertiary(state.isDarkWindow))
                            .lineLimit(1)
                    }

                    HairlineDivider(isDark: state.isDarkWindow)

                    GroupedToggleRow(
                        title: "深色模式",
                        systemImage: "circle.lefthalf.filled",
                        isOn: state.systemDarkMode,
                        isEnabled: true,
                        isDarkWindow: state.isDarkWindow,
                        reduceMotion: reduceMotion,
                        accessibilityId: "systemDarkModeToggle",
                        onToggle: state.setSystemDarkMode
                    ) {
                        Text(switchingHint.value ? "正在切换系统外观…" : "切换 macOS 系统全局浅色与深色外观")
                            .font(DSFont.rowSubtitle)
                            .foregroundStyle(DSText.secondary(state.isDarkWindow))
                            .lineLimit(1)
                    }
                    .help("切换 macOS 深色模式")
                }
            }
        }
    }

    private var theaterTabContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                sectionHeader("一键观影")

                card {
                    HStack(spacing: 10) {
                        Image(systemName: state.theaterMode ? "film.fill" : "film")
                            .font(.system(size: 14, weight: .regular))
                            .foregroundStyle(state.theaterMode ? DSAccent.blue(state.isDarkWindow) : DSText.secondary(state.isDarkWindow))
                            .frame(width: 18, alignment: .center)
                            .accessibilityHidden(true)

                        VStack(alignment: .leading, spacing: 2) {
                            Text("一键观影模式")
                                .font(DSFont.rowTitle)
                                .foregroundStyle(DSText.primary(state.isDarkWindow))
                                .lineLimit(1)

                            Text(
                                state.theaterMode
                                    ? "观影模式已开启 · 关闭后自动恢复开启前的 7 项设置"
                                    : "开启深色与常亮，关闭原彩、夜览、自动亮度与背光并全屏隐藏菜单栏"
                            )
                            .font(DSFont.rowSubtitle)
                            .foregroundStyle(state.theaterMode ? DSAccent.blue(state.isDarkWindow) : DSText.secondary(state.isDarkWindow))
                            .lineLimit(1)
                        }

                        Spacer(minLength: 10)

                        TactileCapsuleToggle(
                            title: "一键观影模式",
                            isOn: state.theaterMode,
                            isDarkWindow: state.isDarkWindow,
                            reduceMotion: reduceMotion,
                            accessibilityId: "theaterModeToggle",
                            action: state.setTheaterMode
                        )
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .help("一键开启或退出观影模式")

                    HairlineDivider(isDark: state.isDarkWindow)

                    HStack(spacing: 10) {
                        RowIcon(systemName: "checklist", isDark: state.isDarkWindow)

                        VStack(alignment: .leading, spacing: 2) {
                            Text("联动状态范围")
                                .font(DSFont.rowTitle)
                                .foregroundStyle(DSText.primary(state.isDarkWindow))
                                .lineLimit(1)

                            Text("深色外观 · 关原彩与夜览 · 关自动亮度 · 键盘背光归零 · 全屏藏栏 · 屏幕常亮")
                                .font(DSFont.rowSubtitle)
                                .foregroundStyle(DSText.secondary(state.isDarkWindow))
                                .lineLimit(1)
                        }

                        Spacer(minLength: 8)

                        Text(state.theaterMode ? "已备份快照" : "7 项联动")
                            .font(DSFont.caption)
                            .foregroundStyle(state.theaterMode ? DSTint.brightness.text(state.isDarkWindow) : DSText.tertiary(state.isDarkWindow))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .fill(
                                        state.theaterMode
                                            ? DSAccent.blue(state.isDarkWindow).opacity(state.isDarkWindow ? 0.18 : 0.10)
                                            : (state.isDarkWindow ? Color.white.opacity(0.06) : Color.black.opacity(0.045))
                                    )
                            )
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)

                    HairlineDivider(isDark: state.isDarkWindow)

                    GroupedToggleRow(
                        title: "播放器全屏时自动开启",
                        systemImage: "play.tv",
                        isOn: state.autoTheaterFullScreen,
                        isEnabled: true,
                        isDarkWindow: state.isDarkWindow,
                        reduceMotion: reduceMotion,
                        accessibilityId: "autoTheaterToggle",
                        onToggle: state.setAutoTheaterFullScreen
                    ) {
                        Text("Apple TV、IINA、腾讯视频、爱奇艺等全屏时开启，退出播放器或手动关闭后恢复")
                            .font(DSFont.rowSubtitle)
                            .foregroundStyle(DSText.secondary(state.isDarkWindow))
                            .lineLimit(1)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                sectionHeader("桌面与多屏")

                card {
                    MenuBarControlRow(
                        mode: state.menuBarVisibility,
                        isDarkWindow: state.isDarkWindow,
                        reduceMotion: reduceMotion,
                        onSelect: state.setMenuBarVisibility
                    )

                    HairlineDivider(isDark: state.isDarkWindow)

                    GroupedToggleRow(
                        title: "屏幕镜像",
                        systemImage: "rectangle.on.rectangle",
                        isOn: state.displayMirror.enabled,
                        isEnabled: state.displayMirror.canToggle,
                        unavailableLabel: "仅单屏",
                        isDarkWindow: state.isDarkWindow,
                        reduceMotion: reduceMotion,
                        accessibilityId: "displayMirrorToggle",
                        onToggle: state.setDisplayMirror
                    ) {
                        Text(
                            state.displayMirror.canToggle
                                ? (state.displayMirror.enabled ? "当前正在将主屏幕画面镜像至外接显示器" : "当前为扩展桌面，开启后可镜像同步显示")
                                : "连接外接显示器后可切换镜像或扩展桌面"
                        )
                        .font(DSFont.rowSubtitle)
                        .foregroundStyle(state.displayMirror.canToggle ? DSText.secondary(state.isDarkWindow) : DSText.tertiary(state.isDarkWindow))
                        .lineLimit(1)
                    }
                }
            }
        }
    }

    private var toolsTabContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                sectionHeader("电源与实用工具")

                card {
                    HStack(spacing: 10) {
                        RowIcon(systemName: "eye", isDark: state.isDarkWindow)

                        VStack(alignment: .leading, spacing: 2) {
                            Text("屏幕常亮")
                                .font(DSFont.rowTitle)
                                .foregroundStyle(DSText.primary(state.isDarkWindow))
                                .lineLimit(1)

                            if state.awake, let since = state.awakeSince {
                                TimelineView(.periodic(from: .now, by: 30)) { context in
                                    let label: String = {
                                        if let expiresAt = state.awakeExpiresAt {
                                            return "剩余 \(KeepAwakeFormat.remaining(expiresAt.timeIntervalSince(context.date)))"
                                        }
                                        return "已常亮 \(KeepAwakeFormat.duration(context.date.timeIntervalSince(since)))"
                                    }()
                                    Text("正在阻止自动休眠 · \(label)")
                                        .font(DSFont.rowSubtitle)
                                        .foregroundStyle(DSAccent.blue(state.isDarkWindow))
                                        .lineLimit(1)
                                }
                            } else {
                                Text("阻止屏幕自动变暗或进入系统睡眠")
                                    .font(DSFont.rowSubtitle)
                                    .foregroundStyle(DSText.secondary(state.isDarkWindow))
                                    .lineLimit(1)
                            }
                        }

                        Spacer(minLength: 10)

                        HStack(spacing: 8) {
                            DurationPopupButton(
                                selectedDuration: state.awakeDuration,
                                isDarkWindow: state.isDarkWindow,
                                onSelect: state.setAwakeDuration
                            )

                            TactileCapsuleToggle(
                                title: "屏幕常亮",
                                isOn: state.awake,
                                isDarkWindow: state.isDarkWindow,
                                reduceMotion: reduceMotion,
                                accessibilityId: "keepAwakeToggle",
                                action: state.setAwake
                            )
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)

                    HairlineDivider(isDark: state.isDarkWindow)

                    GroupedToggleRow(
                        title: "窗口快捷铺满",
                        systemImage: "arrow.up.left.and.arrow.down.right",
                        isOn: state.windowMaximizeEnabled,
                        isEnabled: state.ready,
                        keycaps: ["⌘", "↩"],
                        isDarkWindow: state.isDarkWindow,
                        reduceMotion: reduceMotion,
                        accessibilityId: "windowMaximizeToggle",
                        onToggle: state.setWindowMaximizeEnabled
                    ) {
                        Text(state.ready ? "按 Command + 回车将当前窗口铺满屏幕，再次按下恢复原尺寸" : "需要辅助功能权限后方可使用")
                            .font(DSFont.rowSubtitle)
                            .foregroundStyle(state.ready ? DSText.secondary(state.isDarkWindow) : DSText.tertiary(state.isDarkWindow))
                            .lineLimit(1)
                    }
                    .disabled(!state.ready)
                    .help("按 ⌘↩ 将前台窗口铺满当前屏幕，再次按下恢复原窗口大小")

                    HairlineDivider(isDark: state.isDarkWindow)

                    GroupedActionRow(
                        title: "屏幕清洁模式",
                        subtitle: state.ready ? "临时屏蔽按键输入并全屏纯色显示，便于擦拭屏幕与键盘" : "需要辅助功能权限后方可使用",
                        systemImage: "sparkles",
                        buttonTitle: "开始清洁",
                        isEnabled: state.ready,
                        isDarkWindow: state.isDarkWindow,
                        reduceMotion: reduceMotion,
                        action: state.clean
                    )
                    .help(state.ready ? "进入屏幕清洁模式，长按按钮退出" : "请先开启辅助功能权限")

                    HairlineDivider(isDark: state.isDarkWindow)

                    GroupedActionRow(
                        title: "立即息屏",
                        subtitle: "立即关闭显示器背光而不中断后台任务，移动鼠标或按键唤醒",
                        systemImage: "moon.zzz",
                        buttonTitle: "立即息屏",
                        isEnabled: true,
                        isDarkWindow: state.isDarkWindow,
                        reduceMotion: reduceMotion,
                        action: state.sleepDisplays
                    )
                    .help("立即关闭显示器，移动鼠标或按键唤醒")
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                sectionHeader("通用")

                card {
                    GroupedToggleRow(
                        title: "在菜单栏中显示",
                        systemImage: "menubar.dock.rectangle",
                        isOn: state.menuBarMode,
                        isEnabled: true,
                        isDarkWindow: state.isDarkWindow,
                        reduceMotion: reduceMotion,
                        accessibilityId: "menuBarModeToggle",
                        onToggle: state.setMenuBarMode
                    ) {
                        Text(
                            state.menuBarMode
                                ? "在顶部菜单栏保留图标，左键打开面板，右键打开快捷菜单"
                                : "已隐藏顶部图标，关闭窗口后将在程序坞保留图标"
                        )
                        .font(DSFont.rowSubtitle)
                        .foregroundStyle(DSText.secondary(state.isDarkWindow))
                        .lineLimit(1)
                    }

                    HairlineDivider(isDark: state.isDarkWindow)

                    GroupedToggleRow(
                        title: "登录时自动打开",
                        systemImage: "power",
                        isOn: state.startup,
                        isEnabled: true,
                        isDarkWindow: state.isDarkWindow,
                        reduceMotion: reduceMotion,
                        accessibilityId: "startupToggle",
                        onToggle: state.setStartup
                    ) {
                        Text("进入系统桌面后自动在后台静默启动")
                            .font(DSFont.rowSubtitle)
                            .foregroundStyle(DSText.secondary(state.isDarkWindow))
                            .lineLimit(1)
                    }
                }
            }
        }
    }

    private var footer: some View {
        HStack {
            FooterLinkButton(
                title: "权限设置",
                isDark: state.isDarkWindow,
                isDestructive: false,
                action: state.permissions
            )
            .help("打开系统辅助功能权限设置")

            Spacer()

            FooterLinkButton(
                title: "退出屏幕助手",
                isDark: state.isDarkWindow,
                isDestructive: true,
                action: state.quit
            )
            .keyboardShortcut("q", modifiers: .command)
            .help("退出屏幕助手 (⌘Q)")
        }
        .padding(.horizontal, 2)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header

            SettingsTabBar(
                selectedTab: $state.selectedTab,
                isDarkWindow: state.isDarkWindow,
                reduceMotion: reduceMotion
            )

            if !state.ready {
                permissionGuideCard
                    .transition(.move(edge: .top).combined(with: .opacity))
            }

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    if let notice = state.notice {
                        InlineNotice(notice: notice, isDarkWindow: state.isDarkWindow) {
                            state.notice = nil
                        }
                    }

                    switch state.selectedTab {
                    case .display:
                        displayTabContent
                    case .theater:
                        theaterTabContent
                    case .tools:
                        toolsTabContent
                    }
                }
                .padding(.bottom, 2)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            footer
        }
        .animation(DSMotion.snappy(reduceMotion), value: state.ready)
        .animation(DSMotion.snappy(reduceMotion), value: state.notice)
        .padding(.horizontal, 22)
        .padding(.top, 14)
        .padding(.bottom, 16)
        .frame(width: DSLayout.mainWindowWidth)
        .frame(maxHeight: .infinity)
        .background {
            ZStack {
                WindowGlassBackground()
                Color(red: 0.955, green: 0.958, blue: 0.968)
                    .opacity(state.isDarkWindow ? 0 : (reduceTransparency ? 1 : 0.62))
                Color(red: 0.09, green: 0.095, blue: 0.105)
                    .opacity(state.isDarkWindow ? (reduceTransparency ? 1 : 0.94) : 0)
            }
            .ignoresSafeArea()
        }
        .environment(\.colorScheme, state.isDarkWindow ? .dark : .light)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.24), value: state.isDarkWindow)
        .task(id: state.systemDarkModeSwitching) {
            if state.systemDarkModeSwitching {
                try? await Task.sleep(for: .milliseconds(350))
                if !Task.isCancelled && state.systemDarkModeSwitching {
                    switchingHint.value = true
                }
            } else {
                switchingHint.value = false
            }
        }
        .task(id: state.notice?.id) {
            guard let notice = state.notice, notice.actionURL == nil else { return }
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled && state.notice?.id == notice.id {
                state.notice = nil
            }
        }
    }
}
