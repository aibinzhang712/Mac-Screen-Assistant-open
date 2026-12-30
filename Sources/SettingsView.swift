import AppKit
import Combine
import SwiftUI
import UniformTypeIdentifiers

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

/// Only the row that displays the new value needs a SwiftUI invalidation.
/// Keep the latest target synchronous and leave hardware write scheduling untouched.
final class BrightnessRowUpdates: ObservableObject {
    let objectWillChange = ObservableObjectPublisher()
    private var dirty = false
    private var scheduled = false
    private var nextRefresh: TimeInterval = 0

    fileprivate func changed(on surface: ControlSurfaceUpdates) {
        dirty = true
        guard surface.isVisible, !scheduled else { return }
        // Queue even the first invalidation so a burst in this run-loop turn
        // paints once, with the final target rather than an intermediate step.
        let delay = max(0, nextRefresh - ProcessInfo.processInfo.systemUptime)
        scheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self, weak surface] in
            guard let self, let surface else { return }
            self.scheduled = false
            self.flush(on: surface)
        }
    }

    fileprivate func flush(on surface: ControlSurfaceUpdates) {
        guard dirty, surface.isVisible else { return }
        dirty = false
        nextRefresh = ProcessInfo.processInfo.systemUptime + surface.frameInterval
        objectWillChange.send()
    }
}

struct BrightnessContent<Content: View>: View {
    @ObservedObject var updates: BrightnessRowUpdates
    @ViewBuilder let content: () -> Content

    var body: some View { content() }
}

/// A retained hosting view can be off screen without receiving onDisappear.
/// Keep its local SwiftUI state, but detach from hardware updates until shown.
final class ControlSurfaceUpdates: ObservableObject {
    let objectWillChange = ObservableObjectPublisher()
    private var subscription: AnyCancellable?
    var isVisible: Bool { subscription != nil }

    enum Slider: Hashable {
        case display(CGDirectDisplayID)
        case keyboard
    }

    private var rows: [Slider: BrightnessRowUpdates] = [:]
    fileprivate private(set) var frameInterval: TimeInterval = 1 / 60

    func row(_ slider: Slider) -> BrightnessRowUpdates {
        if let row = rows[slider] { return row }
        let row = BrightnessRowUpdates()
        rows[slider] = row
        return row
    }

    fileprivate func brightnessChanged(_ slider: Slider) {
        rows[slider]?.changed(on: self)
    }

    fileprivate func retainDisplays(_ displays: [DisplayBrightnessItem]) {
        rows = rows.filter { key, _ in
            guard case let .display(id) = key else { return true }
            return displays.contains { $0.id == id }
        }
    }

    private var hiddenAtRevision: UInt64?

    fileprivate func setVisible(_ visible: Bool, source: SettingsState, hasTimedContent: Bool) {
        guard visible != isVisible else { return }
        // Switching subscriptions alone must not lay out both panels on every reopen.
        let stale = visible && hiddenAtRevision != nil && hiddenAtRevision != source.revision
        if hasTimedContent || stale { objectWillChange.send() }
        if visible {
            hiddenAtRevision = nil
            let fps = MainActor.assumeIsolated { NSScreen.main?.maximumFramesPerSecond ?? 60 }
            frameInterval = 1 / Double(max(60, fps))
            subscription = source.objectWillChange.sink { [weak self] _ in
                self?.objectWillChange.send()
            }
            // A panel may have closed between a drag event and its trailing update.
            for row in rows.values { row.flush(on: self) }
        } else {
            subscription = nil
            hiddenAtRevision = source.revision
        }
    }
}

final class SettingsState: ObservableObject {
    enum Surface: Equatable { case settings, desktop, popover }
    let settingsUpdates = ControlSurfaceUpdates()
    let desktopUpdates = ControlSurfaceUpdates()
    let popoverUpdates = ControlSurfaceUpdates()
    fileprivate private(set) var revision: UInt64 = 0
    private var revisionObserver: AnyCancellable?

    init() {
        revisionObserver = objectWillChange.sink { [weak self] _ in self?.revision &+= 1 }
    }

    func setVisible(_ surface: Surface, _ visible: Bool) {
        let updates: ControlSurfaceUpdates
        switch surface {
        case .settings: updates = settingsUpdates
        case .desktop: updates = desktopUpdates
        case .popover: updates = popoverUpdates
        }
        guard updates.isVisible != visible else { return }
        let hasTimer = awake && (awakeExpiresAt != nil || surface == .settings)
        updates.setVisible(visible, source: self, hasTimedContent: hasTimer || (surface == .settings && notice != nil))
        // AppKit delegates deliver all visibility changes synchronously on main.
        MainActor.assumeIsolated {
            SliderScrollCatcherNSView.setMonitoring(
                settingsUpdates.isVisible || desktopUpdates.isVisible || popoverUpdates.isVisible
            )
        }
    }

    weak var settingsWindow: NSWindow?
    var selectedTab: SettingsTab = .display {
        didSet {
            guard selectedTab != oldValue else { return }
            if settingsUpdates.isVisible { settingsUpdates.objectWillChange.send() }
            else { revision &+= 1 }
        }
    }
    @Published var awake = false
    @Published var awakeSince: Date?
    @Published var awakeExpiresAt: Date?
    @Published var awakeDuration: TimeInterval?
    @Published var startup = false
    @Published var startupSummary = StartupManager.Status.absent.detail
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
    @Published var displayMirrorSummary = ""
    @Published var windowMaximizeExclusions: [String: String] = [:]
    @Published var menuBarVisibility: MenuBarVisibilityMode = .alwaysShown
    var keyboardBacklight = KeyboardBacklightStatus.unsupported {
        didSet {
            guard keyboardBacklight != oldValue else { return }
            if keyboardBacklight.supported != oldValue.supported {
                objectWillChange.send()
            } else {
                brightnessChanged(.keyboard)
            }
        }
    }
    @Published var menuBarMode = true
    @Published var theaterMode = false
    @Published var autoTheaterFullScreen = true
    @Published var windowMaximizeEnabled = true
    var displays: [DisplayBrightnessItem] = [] {
        didSet {
            guard displays.elementsEqual(oldValue, by: { $0.id == $1.id }) else {
                for surface in [settingsUpdates, desktopUpdates, popoverUpdates] {
                    surface.retainDisplays(displays)
                }
                objectWillChange.send()
                return
            }
            for (previous, item) in zip(oldValue, displays) where item != previous {
                brightnessChanged(.display(item.id))
            }
        }
    }

    private func brightnessChanged(_ slider: ControlSurfaceUpdates.Slider) {
        revision &+= 1
        settingsUpdates.brightnessChanged(slider)
        desktopUpdates.brightnessChanged(slider)
        popoverUpdates.brightnessChanged(slider)
    }

    func currentDisplay(_ item: DisplayBrightnessItem) -> DisplayBrightnessItem {
        displays.first { $0.id == item.id } ?? item
    }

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
    var setWindowMaximizeExclusions: ([String: String]) -> Void = { _ in }
    var setWindowMaximizeEnabled: (Bool) -> Void = { _ in }
    var setAwake: (Bool) -> Void = { _ in }
    var setAwakeDuration: (TimeInterval?) -> Void = { _ in }
    var activateAwakeWithDuration: (TimeInterval?) -> Void = { _ in }
    var setStartup: (Bool) -> Void = { _ in }
    var setDisplayBrightness: (CGDirectDisplayID, Double) -> Void = { _, _ in }
    var openMainWindow: () -> Void = {}
    var clean: () -> Void = {}
    var permissions: () -> Void = {}
    var recheck: () -> Void = {}
    var quit: () -> Void = {}
}

extension SettingsState {
    var listenerLabel: String {
        ready ? "运行中" : (permissionGranted ? "未就绪" : "待授权")
    }
    var listenerIssue: String {
        permissionGranted ? "键盘监听未就绪" : "需要辅助功能权限"
    }
    var listenerAction: String {
        permissionGranted ? "重新检测" : "前往授权"
    }
    func resolveListenerIssue() {
        if permissionGranted { recheck() } else { permissions() }
    }
    var mirrorExplanation: String {
        if !displayMirrorSummary.isEmpty { return displayMirrorSummary }
        return displayMirror.canToggle ? (displayMirror.enabled ? "正在镜像" : "扩展桌面") : "连接外接显示器后可切换镜像或扩展桌面"
    }
    var mirrorLabel: String {
        guard displayMirror.canToggle else { return "不可用" }
        guard displayMirror.enabled else { return "扩展桌面" }
        return displayMirrorSummary.split(separator: "·").first.map {
            String($0).trimmingCharacters(in: .whitespaces)
        } ?? "镜像中"
    }
    var sleepExplanation: String { "关闭显示器，移动鼠标或按键唤醒。系统休眠遵循当前电源设置" }

}

/// The labels use whole minutes. Anchor refreshes to the timer's own boundaries
/// so changing another setting or moving a slider cannot postpone a tick.
struct AwakeStatusText: View, Equatable {
    let surface: SettingsState.Surface
    let visible: Bool
    let awake: Bool
    let since: Date?
    let expires: Date?
    let duration: TimeInterval?

    init(_ state: SettingsState, surface: SettingsState.Surface, visible: Bool) {
        self.surface = surface
        self.visible = visible
        awake = state.awake
        since = state.awakeSince
        expires = state.awakeExpiresAt
        duration = state.awakeDuration
    }

    private func label(at date: Date) -> String {
        guard awake else { return surface == .popover ? "关闭" : "已关闭" }
        if surface == .settings, let since {
            let detail = expires.map { "剩余 \(KeepAwakeFormat.remaining($0.timeIntervalSince(date)))" }
                ?? "已常亮 \(KeepAwakeFormat.duration(date.timeIntervalSince(since)))"
            return "正在阻止自动休眠 · \(detail)"
        }
        guard let expires else { return KeepAwakeFormat.presetLabel(duration) }
        let totalMinutes = Int(ceil(max(0, expires.timeIntervalSince(date)) / 60))
        if totalMinutes < 60 { return "剩 \(max(1, totalMinutes)) 分" }
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        return minutes == 0 ? "剩 \(hours) 小时" : String(format: "剩 %d:%02d", hours, minutes)
    }

    var body: some View {
        if visible, awake, let reference = expires ?? (surface == .settings ? since : nil) {
            let start = reference.addingTimeInterval(floor(Date().timeIntervalSince(reference) / 60) * 60)
            TimelineView(.periodic(from: start, by: 60)) { context in
                Text(label(at: context.date))
            }
        } else {
            Text(label(at: .now))
        }
    }
}

extension MenuBarVisibilityMode {
    static let panelModes: [Self] = [.alwaysShown, .fullScreenOnly, .alwaysHidden]
    var panelIndex: Int? { Self.panelModes.firstIndex(of: self) }
    var panelTitle: String {
        switch self {
        case .alwaysShown: return "常驻显示"
        case .fullScreenOnly: return "仅全屏隐藏"
        case .alwaysHidden: return "自动隐藏"
        case .desktopOnly: return "仅桌面隐藏"
        }
    }
    static var panelSegments: [TactileSegmentedControl.Segment] {
        panelModes.map { TactileSegmentedControl.Segment(title: $0.panelTitle) }
    }
}

private struct WindowShortcutExclusionMenu: View {
    let state: SettingsState
    @ObservedObject private var updates: ControlSurfaceUpdates

    init(state: SettingsState) {
        self.state = state
        self.updates = state.settingsUpdates
    }

    private func chooseApplication() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.message = "在所选应用中保留原有的 ⌘↩ 快捷键"
        panel.prompt = "排除"
        panel.begin { result in
            guard result == .OK else { return }
            var updated = state.windowMaximizeExclusions
            for url in panel.urls {
                guard let identifier = Bundle(url: url)?.bundleIdentifier else { continue }
                updated[identifier] = url.deletingPathExtension().lastPathComponent
            }
            state.setWindowMaximizeExclusions(updated)
        }
    }

    var body: some View {
        Menu {
            Button("选择应用…", action: chooseApplication)
            if !state.windowMaximizeExclusions.isEmpty {
                Divider()
                ForEach(state.windowMaximizeExclusions.keys.sorted(), id: \.self) { identifier in
                    Button("移除 " + (state.windowMaximizeExclusions[identifier] ?? identifier)) {
                        var updated = state.windowMaximizeExclusions
                        updated.removeValue(forKey: identifier)
                        state.setWindowMaximizeExclusions(updated)
                    }
                }
            }
        } label: {
            Text(state.windowMaximizeExclusions.isEmpty ? "排除应用" : "排除应用 (\(state.windowMaximizeExclusions.count))")
        }
        .fixedSize()
        .controlSize(.small)
        .help("在排除的应用中保留原有的 ⌘↩ 快捷键")
    }
}

final class ObservableBox<Value: Equatable>: ObservableObject {
    let objectWillChange = ObservableObjectPublisher()
    private var storage: Value
    var value: Value {
        get { storage }
        set {
            guard storage != newValue else { return }
            objectWillChange.send()
            storage = newValue
        }
    }

    init(_ initial: Value) {
        storage = initial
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
    var isOnGlass: Bool = false
    let onSelect: (Int) -> Void

    @StateObject private var hoveredIndex = ObservableBox<Int?>(nil)

    var body: some View {
        let trackHeight = self.trackHeight
        let inset: CGFloat = 2
        let trackRadius: CGFloat = 7
        let thumbRadius: CGFloat = 5.5
        let trackFill = isOnGlass
            ? Color.primary.opacity(isDark ? 0.09 : 0.07)
            : (isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.06))
        let trackBorder = isOnGlass
            ? Color.clear
            : (isDark ? Color.white.opacity(0.10) : Color.black.opacity(0.07))
        let thumbFill = isOnGlass
            ? (isDark ? Color.white.opacity(0.22) : Color.white.opacity(0.72))
            : (isDark ? Color.white.opacity(0.20) : Color.white)
        let thumbBorder = isOnGlass
            ? (isDark ? Color.white.opacity(0.12) : Color.white.opacity(0.45))
            : (isDark ? Color.white.opacity(0.14) : Color.black.opacity(0.07))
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
    var liveValue: () -> Double = { 0 }
    var onValueChange: (Double) -> Void = { _ in }
    private var lastEdge: Bool?

    // NSEvent's local monitors receive scroll events for every window. Install
    // just one, and only while a visible surface can receive wheel input.
    private static let attached = NSHashTable<SliderScrollCatcherNSView>.weakObjects()
    private static var monitor: Any?
    private static var monitoring = false

    static func setMonitoring(_ enabled: Bool) {
        monitoring = enabled
        updateMonitor()
    }

    private static func updateMonitor() {
        guard monitoring, attached.count > 0 else {
            if let monitor {
                NSEvent.removeMonitor(monitor)
                self.monitor = nil
            }
            return
        }
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { event in
            guard let window = event.window, window.isVisible else { return event }
            for slider in attached.allObjects where slider.window === window {
                if slider.handleScroll(event) { return nil }
            }
            return event
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil {
            Self.attached.add(self)
        } else {
            Self.attached.remove(self)
        }
        Self.updateMonitor()
    }

    private func handleScroll(_ event: NSEvent) -> Bool {
        guard !isHiddenOrHasHiddenAncestor else { return false }
        let area = visibleRect
        guard !area.isEmpty, area.insetBy(dx: -4, dy: -3).contains(convert(event.locationInWindow, from: nil))
        else { return false }
        guard let delta = SliderScrollDeltaMath.delta(
            scrollingDeltaX: event.scrollingDeltaX,
            scrollingDeltaY: event.scrollingDeltaY,
            hasPreciseDeltas: event.hasPreciseScrollingDeltas,
            isDirectionInverted: event.isDirectionInvertedFromDevice,
            momentumPhase: event.momentumPhase
        ) else { return true }
        let currentValue = liveValue()
        let next = DisplayBrightnessMath.clamp(currentValue + delta)
        guard next != currentValue else { return false }
        let edge = next <= 0.0001 ? false : (next >= 0.9999 ? true : nil)
        if let edge, lastEdge != edge { Haptics.tick() }
        lastEdge = edge
        onValueChange(next)
        return true
    }
}

struct SliderScrollWheelCatcher: NSViewRepresentable {
    let liveValue: () -> Double
    let onValueChange: (Double) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = SliderScrollCatcherNSView()
        view.liveValue = liveValue
        view.onValueChange = onValueChange
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        guard let catcher = nsView as? SliderScrollCatcherNSView else { return }
        catcher.liveValue = liveValue
        catcher.onValueChange = onValueChange
    }
}

struct DisplayBrightnessSlider: View {
    let displayName: String
    let value: Double
    let liveValue: () -> Double
    let isDarkWindow: Bool
    let reduceMotion: Bool
    var isOnGlass: Bool = false
    let onChange: (Double) -> Void

    @StateObject private var isHovered = ObservableBox(false)
    @StateObject private var isDragging = ObservableBox(false)
    @StateObject private var hitEdge = ObservableBox<Bool?>(nil)

    var body: some View {
        let clamped = DisplayBrightnessMath.clamp(value)
        let active = isHovered.value || isDragging.value
        let trackHeight: CGFloat = active ? 5.0 : 4.0
        let thumbSize: CGFloat = isDragging.value ? 16.0 : 15.0
        let trackInactiveFill: Color = isOnGlass
            ? (isDarkWindow ? Color.white.opacity(0.18) : Color.black.opacity(0.14))
            : (isDarkWindow ? Color.white.opacity(0.14) : Color.black.opacity(0.10))

        GeometryReader { geo in
            let totalWidth = max(thumbSize + 1, geo.size.width)
            let usableWidth = max(1, totalWidth - thumbSize)
            let thumbOffset = usableWidth * clamped
            let fillWidth = thumbOffset + thumbSize * 0.5

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(trackInactiveFill)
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
                        if next != liveValue() { onChange(next) }
                    }
                    .onEnded { _ in
                        isDragging.value = false
                        hitEdge.value = nil
                    }
            )
        }
        .frame(height: 18)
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
    let liveValue: () -> Double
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
                    Text(item.modeShortLabel)
                        .font(DSFont.chip)
                        .foregroundStyle(DSText.secondary(isDarkWindow))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(isDarkWindow ? Color.white.opacity(0.08) : Color.black.opacity(0.05))
                        )
                        .fixedSize(horizontal: true, vertical: false)
                        .help(item.modeHelp)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 8) {
                DisplayBrightnessSlider(
                    displayName: item.name,
                    value: item.brightness,
                    liveValue: liveValue,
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
    var isOnGlass: Bool = false
    let onSelectAuto: (Bool) -> Void

    @StateObject private var hoveredIndex = ObservableBox<Int?>(nil)

    var body: some View {
        let totalWidth: CGFloat = isCompact ? 74 : 78
        let height: CGFloat = isCompact ? 22 : 23
        let inset: CGFloat = 2
        let trackRadius: CGFloat = 5.5
        let thumbRadius: CGFloat = 4
        let trackFill = isOnGlass
            ? Color.primary.opacity(isDark ? 0.09 : 0.07)
            : (isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.06))
        let trackBorder = isOnGlass
            ? Color.clear
            : (isDark ? Color.white.opacity(0.10) : Color.black.opacity(0.07))
        let thumbFill = isOnGlass
            ? (isDark ? Color.white.opacity(0.22) : Color.white.opacity(0.72))
            : (isDark ? Color.white.opacity(0.20) : Color.white)
        let thumbBorder = isOnGlass
            ? (isDark ? Color.white.opacity(0.12) : Color.white.opacity(0.45))
            : (isDark ? Color.white.opacity(0.14) : Color.black.opacity(0.07))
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
    let liveValue: () -> Double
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
                    liveValue: liveValue,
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
    var shortcutSettings: SettingsState? = nil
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

            if let shortcutSettings {
                WindowShortcutExclusionMenu(state: shortcutSettings)
            }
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
                segments: MenuBarVisibilityMode.panelSegments,
                selectedIndex: mode.panelIndex,
                isEnabled: true,
                tint: .brightness,
                isDark: isDarkWindow,
                reduceMotion: reduceMotion,
                fixedWidth: 228
            ) { index in
                onSelect(MenuBarVisibilityMode.panelModes[index])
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

private struct SettingsTabBar: View, Equatable {
    let state: SettingsState
    let selectedTab: SettingsTab
    let isDarkWindow: Bool
    let reduceMotion: Bool

    @StateObject private var hoveredTab = ObservableBox<SettingsTab?>(nil)

    // Unrelated changes to status, timers and display features leave this strip intact.
    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.state === rhs.state && lhs.selectedTab == rhs.selectedTab &&
            lhs.isDarkWindow == rhs.isDarkWindow && lhs.reduceMotion == rhs.reduceMotion
    }

    private var selectionAnimation: Animation? {
        guard let window = state.settingsWindow, window.isVisible,
              !window.isMiniaturized, window.occlusionState.contains(.visible) else { return nil }
        return DSMotion.snappy(reduceMotion)
    }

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
                        .animation(selectionAnimation, value: selectedIndex)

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
                state.selectedTab = tab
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
            .animation(selectionAnimation, value: isSelected)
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
    let state: SettingsState
    @ObservedObject private var updates: ControlSurfaceUpdates

    init(state: SettingsState) {
        self.state = state
        self.updates = state.settingsUpdates
    }

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isDarkWindow: Bool {
        state.appAppearance.resolvesToDark(systemIsDark: colorScheme == .dark)
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(DSFont.sectionHeader)
            .foregroundStyle(DSText.primary(isDarkWindow))
            .padding(.leading, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder
    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(spacing: 0, content: content)
            .clipShape(RoundedRectangle(cornerRadius: DSRadius.card, style: .continuous))
            .background(
                CardSurface(isDark: isDarkWindow, reduceTransparency: reduceTransparency)
            )
    }

    private var statusIndicator: some View {
        let dotColor = state.ready ? DSAccent.green(isDarkWindow) : Color.orange
        return HStack(spacing: 5) {
            Circle()
                .fill(dotColor)
                .frame(width: 6, height: 6)
            Text(state.listenerLabel)
                .font(DSFont.caption)
                .foregroundStyle(state.ready ? DSText.secondary(isDarkWindow) : DSTint.warning.text(isDarkWindow))
        }
        .help("关闭窗口后仍在后台运行")
    }

    private var header: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: DSRadius.headerBadge, style: .continuous)
                    .fill(DSAccent.blue(isDarkWindow).opacity(isDarkWindow ? 0.18 : 0.10))
                    .frame(width: 28, height: 28)

                Image(systemName: "display")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(DSAccent.blue(isDarkWindow))
            }
            .accessibilityHidden(true)

            Text("屏幕助手")
                .font(DSFont.appTitle)
                .foregroundStyle(DSText.primary(isDarkWindow))

            Spacer()

            statusIndicator
        }
    }

    private var permissionGuideCard: some View {
        card {
            HStack(spacing: 12) {
                RowIcon(systemName: "lock.shield", isDark: isDarkWindow)

                VStack(alignment: .leading, spacing: 2) {
                    Text(state.listenerIssue)
                        .font(DSFont.rowTitle)
                        .foregroundStyle(DSText.primary(isDarkWindow))
                    Text(state.permissionGranted ? state.status : "授权后可用亮度键微调、窗口快捷铺满与屏幕清洁")
                        .font(DSFont.rowSubtitle)
                        .foregroundStyle(DSText.secondary(isDarkWindow))
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 10)
                AccentPushButton(
                    title: state.listenerAction,
                    isDarkWindow: isDarkWindow,
                    reduceMotion: reduceMotion,
                    action: state.resolveListenerIssue
                )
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
                        .foregroundStyle(DSText.primary(isDarkWindow))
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
                    .foregroundStyle(state.ready ? DSText.secondary(isDarkWindow) : DSTint.warning.text(isDarkWindow))
                    .lineLimit(1)
                }
                .padding(.horizontal, 4)

                card {
                    if state.displays.isEmpty && !state.keyboardBacklight.supported {
                        HStack {
                            Text("未检测到支持调节的显示器")
                                .font(DSFont.rowTitle)
                                .foregroundStyle(DSText.secondary(isDarkWindow))
                            Spacer()
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                    } else {
                        ForEach(Array(state.displays.enumerated()), id: \.element.id) { index, item in
                            if index > 0 {
                                HairlineDivider(isDark: isDarkWindow)
                            }

                            BrightnessContent(updates: updates.row(.display(item.id))) {
                                let display = state.currentDisplay(item)
                                DisplayBrightnessRow(
                                    item: display,
                                    liveValue: { state.currentDisplay(item).brightness },
                                    isDarkWindow: isDarkWindow,
                                    reduceMotion: reduceMotion
                                ) { nextValue in
                                    state.setDisplayBrightness(display.id, nextValue)
                                }
                            }
                        }

                        if state.keyboardBacklight.supported {
                            if !state.displays.isEmpty {
                                HairlineDivider(isDark: isDarkWindow)
                            }

                            BrightnessContent(updates: updates.row(.keyboard)) {
                                KeyboardBacklightRow(
                                    status: state.keyboardBacklight,
                                    liveValue: { state.keyboardBacklight.brightness },
                                    isDarkWindow: isDarkWindow,
                                    reduceMotion: reduceMotion,
                                    onChangeBrightness: state.setKeyboardBrightness,
                                    onToggleAuto: state.setKeyboardAutoBrightness
                                )
                            }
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
                        isDarkWindow: isDarkWindow,
                        reduceMotion: reduceMotion,
                        accessibilityId: "autoBrightnessToggle",
                        onToggle: state.setAutoBrightness
                    ) {
                        Text(state.autoBrightness.canToggle ? "根据环境光自动调节亮度，优先使用内建屏幕" : "当前显示器不支持自动调节亮度")
                            .font(DSFont.rowSubtitle)
                            .foregroundStyle(state.autoBrightness.canToggle ? DSText.secondary(isDarkWindow) : DSText.tertiary(isDarkWindow))
                            .lineLimit(1)
                    }

                    HairlineDivider(isDark: isDarkWindow)

                    GroupedToggleRow(
                        title: "原彩显示",
                        systemImage: "sun.haze",
                        isOn: state.trueTone.enabled,
                        isEnabled: state.trueTone.canToggle,
                        unavailableLabel: state.trueTone.supported ? "不可用" : "不支持",
                        isDarkWindow: isDarkWindow,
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
                        .foregroundStyle(state.trueTone.canToggle ? DSText.secondary(isDarkWindow) : DSText.tertiary(isDarkWindow))
                        .lineLimit(1)
                    }

                    HairlineDivider(isDark: isDarkWindow)

                    GroupedToggleRow(
                        title: "夜览",
                        systemImage: "moon.stars",
                        isOn: state.nightShift.enabled,
                        isEnabled: state.nightShift.canToggle,
                        unavailableLabel: "不支持",
                        isDarkWindow: isDarkWindow,
                        reduceMotion: reduceMotion,
                        accessibilityId: "nightShiftToggle",
                        onToggle: state.setNightShift
                    ) {
                        Text(state.nightShift.canToggle ? "将屏幕调为偏暖色温，减轻夜间用眼疲劳" : "当前设备不支持夜览")
                            .font(DSFont.rowSubtitle)
                            .foregroundStyle(state.nightShift.canToggle ? DSText.secondary(isDarkWindow) : DSText.tertiary(isDarkWindow))
                            .lineLimit(1)
                    }

                    HairlineDivider(isDark: isDarkWindow)

                    GroupedToggleRow(
                        title: "深色模式",
                        systemImage: "circle.lefthalf.filled",
                        isOn: state.systemDarkMode,
                        isEnabled: true,
                        isDarkWindow: isDarkWindow,
                        reduceMotion: reduceMotion,
                        accessibilityId: "systemDarkModeToggle",
                        onToggle: state.setSystemDarkMode
                    ) {
                        Text(state.systemDarkModeSwitching ? "正在切换系统外观…" : "切换 macOS 系统全局浅色与深色外观")
                            .font(DSFont.rowSubtitle)
                            .foregroundStyle(DSText.secondary(isDarkWindow))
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
                            .foregroundStyle(state.theaterMode ? DSAccent.blue(isDarkWindow) : DSText.secondary(isDarkWindow))
                            .frame(width: 18, alignment: .center)
                            .accessibilityHidden(true)

                        VStack(alignment: .leading, spacing: 2) {
                            Text("一键观影模式")
                                .font(DSFont.rowTitle)
                                .foregroundStyle(DSText.primary(isDarkWindow))
                                .lineLimit(1)

                            Text(
                                state.theaterMode
                                    ? "观影模式已开启 · 关闭后恢复本次更改的设置"
                                    : "联动可用的显示设置与屏幕常亮，全屏时隐藏菜单栏"
                            )
                            .font(DSFont.rowSubtitle)
                            .foregroundStyle(state.theaterMode ? DSAccent.blue(isDarkWindow) : DSText.secondary(isDarkWindow))
                            .lineLimit(1)
                        }

                        Spacer(minLength: 10)

                        TactileCapsuleToggle(
                            title: "一键观影模式",
                            isOn: state.theaterMode,
                            isDarkWindow: isDarkWindow,
                            reduceMotion: reduceMotion,
                            accessibilityId: "theaterModeToggle",
                            action: state.setTheaterMode
                        )
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .help("一键开启或退出观影模式")

                    HairlineDivider(isDark: isDarkWindow)

                    HStack(spacing: 10) {
                        RowIcon(systemName: "checklist", isDark: isDarkWindow)

                        VStack(alignment: .leading, spacing: 2) {
                            Text("联动状态范围")
                                .font(DSFont.rowTitle)
                                .foregroundStyle(DSText.primary(isDarkWindow))
                                .lineLimit(1)

                            Text("深色外观 · 关原彩与夜览 · 关自动亮度 · 键盘背光归零 · 全屏藏栏 · 屏幕常亮")
                                .font(DSFont.rowSubtitle)
                                .foregroundStyle(DSText.secondary(isDarkWindow))
                                .lineLimit(1)
                        }

                        Spacer(minLength: 8)

                        Text(state.theaterMode ? "已备份快照" : "7 项联动")
                            .font(DSFont.caption)
                            .foregroundStyle(state.theaterMode ? DSTint.brightness.text(isDarkWindow) : DSText.tertiary(isDarkWindow))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .fill(
                                        state.theaterMode
                                            ? DSAccent.blue(isDarkWindow).opacity(isDarkWindow ? 0.18 : 0.10)
                                            : (isDarkWindow ? Color.white.opacity(0.06) : Color.black.opacity(0.045))
                                    )
                            )
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)

                    HairlineDivider(isDark: isDarkWindow)

                    GroupedToggleRow(
                        title: "播放器全屏时自动开启",
                        systemImage: "play.tv",
                        isOn: state.autoTheaterFullScreen,
                        isEnabled: true,
                        isDarkWindow: isDarkWindow,
                        reduceMotion: reduceMotion,
                        accessibilityId: "autoTheaterToggle",
                        onToggle: state.setAutoTheaterFullScreen
                    ) {
                        Text("Apple TV、IINA、腾讯视频、爱奇艺等全屏时开启，退出播放器或手动关闭后恢复")
                            .font(DSFont.rowSubtitle)
                            .foregroundStyle(DSText.secondary(isDarkWindow))
                            .lineLimit(1)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                sectionHeader("桌面与多屏")

                card {
                    MenuBarControlRow(
                        mode: state.menuBarVisibility,
                        isDarkWindow: isDarkWindow,
                        reduceMotion: reduceMotion,
                        onSelect: state.setMenuBarVisibility
                    )

                    HairlineDivider(isDark: isDarkWindow)

                    GroupedToggleRow(
                        title: "屏幕镜像",
                        systemImage: "rectangle.on.rectangle",
                        isOn: state.displayMirror.enabled,
                        isEnabled: state.displayMirror.canToggle,
                        unavailableLabel: state.displayMirrorSummary.isEmpty ? "仅单屏" : "不可用",
                        isDarkWindow: isDarkWindow,
                        reduceMotion: reduceMotion,
                        accessibilityId: "displayMirrorToggle",
                        onToggle: state.setDisplayMirror
                    ) {
                        Text(state.mirrorExplanation)
                            .font(DSFont.rowSubtitle)
                            .foregroundStyle(state.displayMirror.canToggle ? DSText.secondary(isDarkWindow) : DSText.tertiary(isDarkWindow))
                            .fixedSize(horizontal: false, vertical: true)
                            .help(state.mirrorExplanation)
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
                        RowIcon(systemName: "eye", isDark: isDarkWindow)

                        VStack(alignment: .leading, spacing: 2) {
                            Text("屏幕常亮")
                                .font(DSFont.rowTitle)
                                .foregroundStyle(DSText.primary(isDarkWindow))
                                .lineLimit(1)

                            if state.awake, state.awakeSince != nil {
                                AwakeStatusText(state, surface: .settings, visible: updates.isVisible)
                                    .equatable()
                                    .font(DSFont.rowSubtitle)
                                    .foregroundStyle(DSAccent.blue(isDarkWindow))
                                    .lineLimit(1)
                            } else {
                                Text("阻止屏幕自动变暗或进入系统睡眠")
                                    .font(DSFont.rowSubtitle)
                                    .foregroundStyle(DSText.secondary(isDarkWindow))
                                    .lineLimit(1)
                            }
                        }

                        Spacer(minLength: 10)

                        HStack(spacing: 8) {
                            DurationPopupButton(
                                selectedDuration: state.awakeDuration,
                                isDarkWindow: isDarkWindow,
                                onSelect: state.setAwakeDuration
                            )

                            TactileCapsuleToggle(
                                title: "屏幕常亮",
                                isOn: state.awake,
                                isDarkWindow: isDarkWindow,
                                reduceMotion: reduceMotion,
                                accessibilityId: "keepAwakeToggle",
                                action: state.setAwake
                            )
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)

                    HairlineDivider(isDark: isDarkWindow)

                    GroupedToggleRow(
                        title: "窗口快捷铺满",
                        systemImage: "arrow.up.left.and.arrow.down.right",
                        isOn: state.windowMaximizeEnabled,
                        isEnabled: state.ready,
                        keycaps: ["⌘", "↩"],
                        shortcutSettings: state,
                        isDarkWindow: isDarkWindow,
                        reduceMotion: reduceMotion,
                        accessibilityId: "windowMaximizeToggle",
                        onToggle: state.setWindowMaximizeEnabled
                    ) {
                        Text(state.ready ? "铺满当前窗口，成功后显示提示并播放轻响" : state.listenerIssue)
                            .font(DSFont.rowSubtitle)
                            .foregroundStyle(state.ready ? DSText.secondary(isDarkWindow) : DSText.tertiary(isDarkWindow))
                            .lineLimit(1)
                    }
                    .disabled(!state.ready)
                    .help(state.ready ? "按 Command + 回车铺满当前窗口，重复按下保持最大化" : state.listenerIssue)

                    HairlineDivider(isDark: isDarkWindow)

                    GroupedActionRow(
                        title: "屏幕清洁模式",
                        subtitle: state.ready ? "临时屏蔽按键输入并全屏纯色显示，便于擦拭屏幕与键盘" : state.listenerIssue,
                        systemImage: "sparkles",
                        buttonTitle: "开始清洁",
                        isEnabled: state.ready,
                        isDarkWindow: isDarkWindow,
                        reduceMotion: reduceMotion,
                        action: state.clean
                    )
                    .help(state.ready ? "进入屏幕清洁模式，长按按钮退出" : state.listenerIssue)

                    HairlineDivider(isDark: isDarkWindow)

                    GroupedActionRow(
                        title: "立即息屏",
                        subtitle: state.sleepExplanation,
                        systemImage: "moon.zzz",
                        buttonTitle: "立即息屏",
                        isEnabled: true,
                        isDarkWindow: isDarkWindow,
                        reduceMotion: reduceMotion,
                        action: state.sleepDisplays
                    )
                    .help(state.sleepExplanation)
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
                        isDarkWindow: isDarkWindow,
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
                        .foregroundStyle(DSText.secondary(isDarkWindow))
                        .lineLimit(1)
                    }

                    HairlineDivider(isDark: isDarkWindow)

                    GroupedToggleRow(
                        title: "登录时自动打开",
                        systemImage: "power",
                        isOn: state.startup,
                        isEnabled: true,
                        isDarkWindow: isDarkWindow,
                        reduceMotion: reduceMotion,
                        accessibilityId: "startupToggle",
                        onToggle: state.setStartup
                    ) {
                        Text(state.startupSummary)
                            .font(DSFont.rowSubtitle)
                            .foregroundStyle(DSText.secondary(isDarkWindow))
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
                isDark: isDarkWindow,
                isDestructive: false,
                action: state.permissions
            )
            .help("打开系统辅助功能权限设置")

            Spacer()

            FooterLinkButton(
                title: "退出屏幕助手",
                isDark: isDarkWindow,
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
                state: state,
                selectedTab: state.selectedTab,
                isDarkWindow: isDarkWindow,
                reduceMotion: reduceMotion
            )
            .equatable()

            if !state.ready {
                permissionGuideCard
                    .transition(.move(edge: .top).combined(with: .opacity))
            }

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    if let notice = state.notice {
                        InlineNotice(notice: notice, isDarkWindow: isDarkWindow) {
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
        .frame(maxWidth: DSLayout.mainWindowWidth, maxHeight: .infinity)
        .background {
            ZStack {
                WindowGlassBackground()
                Color(red: 0.955, green: 0.958, blue: 0.968)
                    .opacity(isDarkWindow ? 0 : (reduceTransparency ? 1 : 0.62))
                Color(red: 0.09, green: 0.095, blue: 0.105)
                    .opacity(isDarkWindow ? (reduceTransparency ? 1 : 0.94) : 0)
            }
            .ignoresSafeArea()
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.24), value: isDarkWindow)
        .task(id: updates.isVisible ? state.notice?.id : nil) {
            guard updates.isVisible, let notice = state.notice, notice.actionURL == nil else { return }
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled && updates.isVisible && state.notice?.id == notice.id {
                state.notice = nil
            }
        }
    }
}
