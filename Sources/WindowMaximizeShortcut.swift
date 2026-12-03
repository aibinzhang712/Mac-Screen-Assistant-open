import Cocoa
import ApplicationServices

struct ScreenBoundsSnapshot: Equatable {
    let frame: CGRect
    let visibleFrame: CGRect
}

enum WindowMaximizeKeyCode {
    static let returnKey: Int64 = 36
    static let keypadEnter: Int64 = 76

    static func isReturnOrEnter(_ keyCode: Int64) -> Bool {
        keyCode == returnKey || keyCode == keypadEnter
    }
}

enum WindowTilingMath {
    static func cocoaRectToAX(_ cocoaRect: NSRect, primaryScreenHeight: CGFloat) -> CGRect {
        CGRect(
            x: cocoaRect.origin.x,
            y: primaryScreenHeight - cocoaRect.maxY,
            width: cocoaRect.width,
            height: cocoaRect.height
        )
    }

    static func screenSnapshots(from screens: [NSScreen]) -> [ScreenBoundsSnapshot] {
        guard let primary = screens.first else { return [] }
        let primaryHeight = primary.frame.maxY
        return screens.map { screen in
            ScreenBoundsSnapshot(
                frame: cocoaRectToAX(screen.frame, primaryScreenHeight: primaryHeight),
                visibleFrame: cocoaRectToAX(screen.visibleFrame, primaryScreenHeight: primaryHeight)
            )
        }
    }

    static func targetScreen(for windowFrame: CGRect, screens: [ScreenBoundsSnapshot]) -> ScreenBoundsSnapshot? {
        guard !screens.isEmpty else { return nil }

        var bestScreen: ScreenBoundsSnapshot?
        var bestArea: CGFloat = 0

        for screen in screens {
            let overlap = screen.frame.intersection(windowFrame)
            let area = overlap.isNull ? 0 : overlap.width * overlap.height
            if area > bestArea {
                bestArea = area
                bestScreen = screen
            }
        }

        if let bestScreen {
            return bestScreen
        }

        let center = CGPoint(x: windowFrame.midX, y: windowFrame.midY)
        return screens.min { lhs, rhs in
            squaredDistance(from: center, to: lhs.frame) < squaredDistance(from: center, to: rhs.frame)
        }
    }

    static func maximizedAXFrame(for windowFrame: CGRect, screens: [ScreenBoundsSnapshot]) -> CGRect? {
        targetScreen(for: windowFrame, screens: screens)?.visibleFrame
    }

    static func framesApproximatelyEqual(_ lhs: CGRect, _ rhs: CGRect, tolerance: CGFloat = 1.0) -> Bool {
        abs(lhs.origin.x - rhs.origin.x) <= tolerance
            && abs(lhs.origin.y - rhs.origin.y) <= tolerance
            && abs(lhs.size.width - rhs.size.width) <= tolerance
            && abs(lhs.size.height - rhs.size.height) <= tolerance
    }

    private static func squaredDistance(from point: CGPoint, to rect: CGRect) -> CGFloat {
        let clampedX = min(max(point.x, rect.minX), rect.maxX)
        let clampedY = min(max(point.y, rect.minY), rect.maxY)
        let dx = point.x - clampedX
        let dy = point.y - clampedY
        return dx * dx + dy * dy
    }
}

struct WindowRestoreIdentity: Equatable, Hashable {
    let pid: pid_t
    let windowID: Int?
    let fallbackTitle: String?
}

struct WindowRestoreRecord: Equatable {
    let identity: WindowRestoreIdentity
    let originalFrame: CGRect
    let maximizedFrame: CGRect
}

final class WindowRestoreTracker {
    private let maxEntries: Int
    private var records: [WindowRestoreRecord] = []

    init(maxEntries: Int = 16) {
        self.maxEntries = maxEntries
    }

    func nextFrame(
        for identity: WindowRestoreIdentity,
        currentFrame: CGRect,
        targetMaximizedFrame: CGRect,
        tolerance: CGFloat = 2.0
    ) -> CGRect {
        if WindowTilingMath.framesApproximatelyEqual(currentFrame, targetMaximizedFrame, tolerance: tolerance),
           let idx = records.lastIndex(where: { $0.identity == identity }),
           !WindowTilingMath.framesApproximatelyEqual(records[idx].originalFrame, targetMaximizedFrame, tolerance: tolerance) {
            let original = records[idx].originalFrame
            records.remove(at: idx)
            return original
        }

        records.removeAll { $0.identity == identity }
        records.append(
            WindowRestoreRecord(
                identity: identity,
                originalFrame: currentFrame,
                maximizedFrame: targetMaximizedFrame
            )
        )
        if records.count > maxEntries {
            records.removeFirst(records.count - maxEntries)
        }
        return targetMaximizedFrame
    }
}

final class WindowMaximizeHotkeyFilter {
    private static let relevantModifiers: CGEventFlags = [
        .maskCommand,
        .maskShift,
        .maskAlternate,
        .maskControl
    ]

    private var consumedKeyCodes: Set<Int64> = []

    enum Decision: Equatable {
        case passThrough
        case consumeAndMaximize
        case consumeOnly
    }

    func processKeyEvent(type: CGEventType, keyCode: Int64, flags: CGEventFlags, isAutoRepeat: Bool) -> Decision {
        switch type {
        case .keyDown:
            guard WindowMaximizeKeyCode.isReturnOrEnter(keyCode) else { return .passThrough }
            guard flags.intersection(Self.relevantModifiers) == .maskCommand else { return .passThrough }
            consumedKeyCodes.insert(keyCode)
            return isAutoRepeat ? .consumeOnly : .consumeAndMaximize
        case .keyUp:
            guard consumedKeyCodes.remove(keyCode) != nil else { return .passThrough }
            return .consumeOnly
        default:
            return .passThrough
        }
    }

    func reset() {
        consumedKeyCodes.removeAll()
    }
}

protocol WindowAccessibilityAdapting {
    func isAccessibilityTrusted() -> Bool
    func frontmostApplicationPID() -> pid_t?
    func maximizeWindow(forApplicationPID pid: pid_t?, screens: [ScreenBoundsSnapshot])
}

final class SystemWindowAccessibilityAdapter: WindowAccessibilityAdapting {
    private typealias AXUIElementGetWindowFn = @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError

    private static let axGetWindowFn: AXUIElementGetWindowFn? = {
        guard let handle = dlopen("/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices", RTLD_LAZY),
              let sym = dlsym(handle, "_AXUIElementGetWindow") else {
            return nil
        }
        return unsafeBitCast(sym, to: AXUIElementGetWindowFn.self)
    }()

    private static let enhancedUserInterfaceAttribute = "AXEnhancedUserInterface" as CFString
    private static let fullScreenAttribute = "AXFullScreen" as CFString
    private static let messagingTimeoutSeconds: Float = 0.5
    private static let skippedSubroles: Set<String> = [
        "AXSheet",
        "AXDrawer",
        "AXPopover"
    ]

    private let restoreTracker = WindowRestoreTracker()

    func isAccessibilityTrusted() -> Bool {
        AXIsProcessTrusted()
    }

    func frontmostApplicationPID() -> pid_t? {
        if let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier {
            return pid
        }
        let systemWide = AXUIElementCreateSystemWide()
        var appRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(systemWide, kAXFocusedApplicationAttribute as CFString, &appRef) == .success,
              let appRef else {
            return nil
        }
        var pid: pid_t = 0
        let appElement = appRef as! AXUIElement
        guard AXUIElementGetPid(appElement, &pid) == .success, pid > 0 else {
            return nil
        }
        return pid
    }

    func maximizeWindow(forApplicationPID pid: pid_t?, screens: [ScreenBoundsSnapshot]) {
        guard isAccessibilityTrusted(), !screens.isEmpty else { return }

        guard let appElement = resolveAppElement(pid: pid) else { return }
        AXUIElementSetMessagingTimeout(appElement, Self.messagingTimeoutSeconds)

        guard let windowElement = resolveTargetWindow(in: appElement) else { return }
        AXUIElementSetMessagingTimeout(windowElement, Self.messagingTimeoutSeconds)

        if boolAttribute(windowElement, attribute: kAXMinimizedAttribute as CFString) == true { return }
        if boolAttribute(windowElement, attribute: Self.fullScreenAttribute) == true { return }
        guard isAttributeSettable(windowElement, attribute: kAXPositionAttribute as CFString),
              isAttributeSettable(windowElement, attribute: kAXSizeAttribute as CFString) else {
            return
        }
        guard let currentFrame = readAXFrame(of: windowElement),
              let maximizedFrame = WindowTilingMath.maximizedAXFrame(for: currentFrame, screens: screens) else {
            return
        }

        let resolvedPID = resolvePID(for: appElement, fallback: pid)
        let identity = resolveWindowIdentity(for: windowElement, pid: resolvedPID)
        let destinationFrame = restoreTracker.nextFrame(
            for: identity,
            currentFrame: currentFrame,
            targetMaximizedFrame: maximizedFrame
        )
        if WindowTilingMath.framesApproximatelyEqual(currentFrame, destinationFrame, tolerance: 1.0) {
            return
        }

        let hadEnhancedUI = boolAttribute(appElement, attribute: Self.enhancedUserInterfaceAttribute) == true
        if hadEnhancedUI {
            AXUIElementSetAttributeValue(appElement, Self.enhancedUserInterfaceAttribute, kCFBooleanFalse)
        }
        defer {
            if hadEnhancedUI {
                AXUIElementSetAttributeValue(appElement, Self.enhancedUserInterfaceAttribute, kCFBooleanTrue)
            }
        }

        applyAXFrame(destinationFrame, to: windowElement)
        if let updatedFrame = readAXFrame(of: windowElement),
           !WindowTilingMath.framesApproximatelyEqual(updatedFrame, destinationFrame, tolerance: 1.0) {
            applyAXFrame(destinationFrame, to: windowElement)
        }
    }

    private func resolvePID(for appElement: AXUIElement, fallback: pid_t?) -> pid_t {
        var resolved: pid_t = 0
        if AXUIElementGetPid(appElement, &resolved) == .success, resolved > 0 {
            return resolved
        }
        return fallback ?? 0
    }

    private func resolveWindowIdentity(for windowElement: AXUIElement, pid: pid_t) -> WindowRestoreIdentity {
        if let getWindow = Self.axGetWindowFn {
            var windowID: CGWindowID = 0
            if getWindow(windowElement, &windowID) == .success, windowID != 0 {
                return WindowRestoreIdentity(pid: pid, windowID: Int(windowID), fallbackTitle: nil)
            }
        }
        let title = stringAttribute(windowElement, attribute: kAXTitleAttribute as CFString)
        return WindowRestoreIdentity(pid: pid, windowID: nil, fallbackTitle: title)
    }

    private func resolveAppElement(pid: pid_t?) -> AXUIElement? {
        if let pid {
            return AXUIElementCreateApplication(pid)
        }
        let systemWide = AXUIElementCreateSystemWide()
        var appRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(systemWide, kAXFocusedApplicationAttribute as CFString, &appRef) == .success,
              let appRef else {
            return nil
        }
        return (appRef as! AXUIElement)
    }

    private func resolveTargetWindow(in appElement: AXUIElement) -> AXUIElement? {
        if let focused = copyElementAttribute(appElement, attribute: kAXFocusedWindowAttribute as CFString) {
            if let subrole = stringAttribute(focused, attribute: kAXSubroleAttribute as CFString),
               Self.skippedSubroles.contains(subrole),
               let main = copyElementAttribute(appElement, attribute: kAXMainWindowAttribute as CFString) {
                return main
            }
            return focused
        }
        if let main = copyElementAttribute(appElement, attribute: kAXMainWindowAttribute as CFString) {
            return main
        }
        var windowsRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windowsRef) == .success,
           let windows = windowsRef as? [AXUIElement] {
            return windows.first
        }
        return nil
    }

    private func copyElementAttribute(_ element: AXUIElement, attribute: CFString) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute, &value) == .success,
              let value,
              CFGetTypeID(value) == AXUIElementGetTypeID() else {
            return nil
        }
        return (value as! AXUIElement)
    }

    private func boolAttribute(_ element: AXUIElement, attribute: CFString) -> Bool? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute, &value) == .success else { return nil }
        return value as? Bool
    }

    private func stringAttribute(_ element: AXUIElement, attribute: CFString) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute, &value) == .success else { return nil }
        return value as? String
    }

    private func isAttributeSettable(_ element: AXUIElement, attribute: CFString) -> Bool {
        var settable = DarwinBoolean(false)
        guard AXUIElementIsAttributeSettable(element, attribute, &settable) == .success else {
            return false
        }
        return settable.boolValue
    }

    private func readAXFrame(of windowElement: AXUIElement) -> CGRect? {
        var posRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(windowElement, kAXPositionAttribute as CFString, &posRef) == .success,
              AXUIElementCopyAttributeValue(windowElement, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let posRef,
              let sizeRef,
              CFGetTypeID(posRef) == AXValueGetTypeID(),
              CFGetTypeID(sizeRef) == AXValueGetTypeID() else {
            return nil
        }

        var origin = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(posRef as! AXValue, .cgPoint, &origin),
              AXValueGetValue(sizeRef as! AXValue, .cgSize, &size) else {
            return nil
        }
        return CGRect(origin: origin, size: size)
    }

    private func applyAXFrame(_ frame: CGRect, to windowElement: AXUIElement) {
        var origin = frame.origin
        if let posValue = AXValueCreate(.cgPoint, &origin) {
            AXUIElementSetAttributeValue(windowElement, kAXPositionAttribute as CFString, posValue)
        }
        var size = frame.size
        if let sizeValue = AXValueCreate(.cgSize, &size) {
            AXUIElementSetAttributeValue(windowElement, kAXSizeAttribute as CFString, sizeValue)
        }
    }
}

final class WindowMaximizeShortcutController {
    static let enabledDefaultsKey = "windowMaximizeShortcutEnabled"

    private let filter = WindowMaximizeHotkeyFilter()
    private let adapter: WindowAccessibilityAdapting
    private let workerQueue = DispatchQueue(label: "com.local.nativebrightness.window-maximize", qos: .userInteractive)
    private let screenProvider: () -> [ScreenBoundsSnapshot]
    private let defaults: UserDefaults

    var isEnabled: Bool {
        didSet {
            defaults.set(isEnabled, forKey: Self.enabledDefaultsKey)
            if !isEnabled {
                reset()
            }
        }
    }

    init(
        adapter: WindowAccessibilityAdapting = SystemWindowAccessibilityAdapter(),
        screenProvider: @escaping () -> [ScreenBoundsSnapshot] = { WindowTilingMath.screenSnapshots(from: NSScreen.screens) },
        defaults: UserDefaults = .standard
    ) {
        self.adapter = adapter
        self.screenProvider = screenProvider
        self.defaults = defaults
        if defaults.object(forKey: Self.enabledDefaultsKey) == nil {
            self.isEnabled = true
        } else {
            self.isEnabled = defaults.bool(forKey: Self.enabledDefaultsKey)
        }
    }

    func handleKeyEvent(type: CGEventType, event: CGEvent) -> Bool {
        guard isEnabled else {
            filter.reset()
            return false
        }
        let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
        let isAutoRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
        let decision = filter.processKeyEvent(
            type: type,
            keyCode: keyCode,
            flags: event.flags,
            isAutoRepeat: isAutoRepeat
        )
        switch decision {
        case .passThrough:
            return false
        case .consumeOnly:
            return true
        case .consumeAndMaximize:
            DispatchQueue.main.async { [weak self] in
                self?.triggerMaximizeFromMainThread()
            }
            return true
        }
    }

    func reset() {
        filter.reset()
    }

    private func triggerMaximizeFromMainThread() {
        let screens = screenProvider()
        let pid = adapter.frontmostApplicationPID()
        workerQueue.async { [adapter] in
            adapter.maximizeWindow(forApplicationPID: pid, screens: screens)
        }
    }
}
