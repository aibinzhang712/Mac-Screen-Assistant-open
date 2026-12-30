import Cocoa
import ApplicationServices

struct ScreenBoundsSnapshot: Equatable {
    let frame: CGRect
    let visibleFrame: CGRect
    var displayID: CGDirectDisplayID?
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
                visibleFrame: cocoaRectToAX(screen.visibleFrame, primaryScreenHeight: primaryHeight),
                displayID: (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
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

    static func maximizationTarget(for windowFrame: CGRect, screens: [ScreenBoundsSnapshot]) -> ScreenBoundsSnapshot? {
        guard let screen = targetScreen(for: windowFrame, screens: screens),
              !framesApproximatelyEqual(windowFrame, screen.visibleFrame) else { return nil }
        return screen
    }

    static func framesApproximatelyEqual(_ lhs: CGRect, _ rhs: CGRect, tolerance: CGFloat = 1.0) -> Bool {
        abs(lhs.origin.x - rhs.origin.x) <= tolerance
            && abs(lhs.origin.y - rhs.origin.y) <= tolerance
            && abs(lhs.size.width - rhs.size.width) <= tolerance
            && abs(lhs.size.height - rhs.size.height) <= tolerance
    }

    static func isPartialWrite(_ actual: CGRect, from original: CGRect, to goal: CGRect) -> Bool {
        actual == CGRect(origin: goal.origin, size: original.size)
            || actual == CGRect(origin: original.origin, size: goal.size)
    }

    private static func squaredDistance(from point: CGPoint, to rect: CGRect) -> CGFloat {
        let clampedX = min(max(point.x, rect.minX), rect.maxX)
        let clampedY = min(max(point.y, rect.minY), rect.maxY)
        let dx = point.x - clampedX
        let dy = point.y - clampedY
        return dx * dx + dy * dy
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

    func processKeyEvent(type: CGEventType, keyCode: Int64, flags: CGEventFlags, isAutoRepeat: Bool,
                         canStart: () -> Bool = { true }) -> Decision {
        switch type {
        case .keyDown:
            guard WindowMaximizeKeyCode.isReturnOrEnter(keyCode) else { return .passThrough }
            if isAutoRepeat {
                return consumedKeyCodes.contains(keyCode) ? .consumeOnly : .passThrough
            }
            consumedKeyCodes.remove(keyCode)
            guard flags.intersection(Self.relevantModifiers) == .maskCommand, canStart() else { return .passThrough }
            consumedKeyCodes.insert(keyCode)
            return .consumeAndMaximize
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
    func captureTarget(excluding applications: [String: String]) -> MaximizeTarget?
    func maximizeWindow(_ target: MaximizeTarget, screens: [ScreenBoundsSnapshot],
                        isCurrent: () -> Bool) -> ScreenBoundsSnapshot?
}

struct MaximizeTarget {
    let pid: pid_t
    let window: AXUIElement
}

final class SystemWindowAccessibilityAdapter: WindowAccessibilityAdapting {
    private static let enhancedUserInterfaceAttribute = "AXEnhancedUserInterface" as CFString
    private static let fullScreenAttribute = "AXFullScreen" as CFString
    private static let messagingTimeoutSeconds: Float = 0.25
    private static let skippedRoles: Set<String> = ["AXSheet", "AXDrawer", "AXPopover"]

    func isAccessibilityTrusted() -> Bool { AXIsProcessTrusted() }

    func captureTarget(excluding applications: [String: String]) -> MaximizeTarget? {
        guard let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier > 0,
              app.bundleIdentifier.map({ applications[$0] == nil }) ?? true else { return nil }
        // Only this bounded lookup is done in the event tap. Never resolve a different
        // main/first window later if the original focus disappears.
        let element = AXUIElementCreateApplication(app.processIdentifier)
        guard AXUIElementSetMessagingTimeout(element, 0.035) == .success,
              let window = copyElementAttribute(element, attribute: kAXFocusedWindowAttribute as CFString)
        else { return nil }
        return MaximizeTarget(pid: app.processIdentifier, window: window)
    }

    func maximizeWindow(_ request: MaximizeTarget, screens: [ScreenBoundsSnapshot],
                        isCurrent: () -> Bool) -> ScreenBoundsSnapshot? {
        guard isCurrent(), isAccessibilityTrusted(), !screens.isEmpty,
              let application = NSRunningApplication(processIdentifier: request.pid) else { return nil }
        let appElement = AXUIElementCreateApplication(request.pid)
        AXUIElementSetMessagingTimeout(appElement, Self.messagingTimeoutSeconds)
        let windowElement = request.window
        AXUIElementSetMessagingTimeout(windowElement, Self.messagingTimeoutSeconds)

        func stillFocused() -> Bool {
            // System-wide AXFocusedApplication can fail with cannotComplete even
            // when the active app responds to AXFocusedWindow. Keep checking the
            // original process and window, including across blocking AX calls.
            guard isCurrent(), application.isActive, !application.isTerminated,
                  let focused = copyElementAttribute(appElement, attribute: kAXFocusedWindowAttribute as CFString),
                  CFEqual(focused, windowElement),
                  boolAttribute(windowElement, attribute: kAXMinimizedAttribute as CFString) != true,
                  boolAttribute(windowElement, attribute: Self.fullScreenAttribute) != true else { return false }
            return isCurrent() && application.isActive && !application.isTerminated
        }
        guard stillFocused(), stringAttribute(windowElement, attribute: kAXRoleAttribute as CFString) == kAXWindowRole as String,
              !Self.skippedRoles.contains(stringAttribute(windowElement, attribute: kAXSubroleAttribute as CFString) ?? "")
        else { return nil }
        guard isAttributeSettable(windowElement, attribute: kAXPositionAttribute as CFString),
              isAttributeSettable(windowElement, attribute: kAXSizeAttribute as CFString),
              let currentFrame = readAXFrame(of: windowElement),
              let target = WindowTilingMath.maximizationTarget(for: currentFrame, screens: screens) else {
            return nil
        }

        guard stillFocused() else { return nil }
        let changedEnhancedUI = boolAttribute(appElement, attribute: Self.enhancedUserInterfaceAttribute) == true
            && AXUIElementSetAttributeValue(appElement, Self.enhancedUserInterfaceAttribute, kCFBooleanFalse) == .success
        defer {
            if changedEnhancedUI {
                AXUIElementSetAttributeValue(appElement, Self.enhancedUserInterfaceAttribute, kCFBooleanTrue)
            }
        }

        var expected = currentFrame
        let destination = target.visibleFrame
        for attempt in 0..<2 {
            guard stillFocused(), let before = readAXFrame(of: windowElement),
                  WindowTilingMath.framesApproximatelyEqual(before, expected), isCurrent() else { return nil }
            let written = applyAXFrame(destination, to: windowElement, isCurrent: stillFocused)
            if written && attempt == 1 { Thread.sleep(forTimeInterval: 0.06) }
            guard let updated = readAXFrame(of: windowElement), stillFocused() else { return nil }
            if WindowTilingMath.framesApproximatelyEqual(updated, destination) { return target }
            expected = updated
            if !written { break }
        }

        // Restore only a stable partial write, never a frame changed since our last observation.
        guard expected != currentFrame, stillFocused(),
              let actual = readAXFrame(of: windowElement), actual == expected,
              WindowTilingMath.isPartialWrite(actual, from: currentFrame, to: destination),
              isCurrent() else { return nil }
        _ = applyAXFrame(currentFrame, to: windowElement, isCurrent: stillFocused)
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

    private func applyAXFrame(_ frame: CGRect, to windowElement: AXUIElement, isCurrent: () -> Bool) -> Bool {
        var origin = frame.origin
        var size = frame.size
        guard let position = AXValueCreate(.cgPoint, &origin),
              let dimensions = AXValueCreate(.cgSize, &size),
              isCurrent(),
              AXUIElementSetAttributeValue(windowElement, kAXPositionAttribute as CFString, position) == .success,
              isCurrent() else { return false }
        return AXUIElementSetAttributeValue(windowElement, kAXSizeAttribute as CFString, dimensions) == .success
    }
}

// A reset invalidates both queued operations and callbacks already returning to the UI.
private final class WindowShortcutSession: @unchecked Sendable {
    private let lock = NSLock()
    private var active = true
    var isActive: Bool { lock.withLock { active } }
    func invalidate() { lock.withLock { active = false } }
}

final class WindowMaximizeShortcutController {
    static let enabledDefaultsKey = "windowMaximizeShortcutEnabled"

    static let exclusionsDefaultsKey = "windowMaximizeShortcutExclusions"
    private var session = WindowShortcutSession()
    var exclusions: [String: String] {
        didSet {
            defaults.set(exclusions, forKey: Self.exclusionsDefaultsKey)
            cancelPendingRequests()
        }
    }
    private let filter = WindowMaximizeHotkeyFilter()
    private let adapter: WindowAccessibilityAdapting
    private let workerQueue = DispatchQueue(label: "com.local.nativebrightness.window-maximize", qos: .userInteractive)
    private let screenProvider: () -> [ScreenBoundsSnapshot]
    private let defaults: UserDefaults
    var onMaximized: (@MainActor (ScreenBoundsSnapshot) -> Void)?

    var isEnabled: Bool {
        didSet {
            defaults.set(isEnabled, forKey: Self.enabledDefaultsKey)
            if !isEnabled { cancelPendingRequests() }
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
        self.exclusions = defaults.dictionary(forKey: Self.exclusionsDefaultsKey) as? [String: String] ?? [:]
        if defaults.object(forKey: Self.enabledDefaultsKey) == nil {
            self.isEnabled = true
        } else {
            self.isEnabled = defaults.bool(forKey: Self.enabledDefaultsKey)
        }
    }

    func handleKeyEvent(type: CGEventType, event: CGEvent) -> Bool {
        let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
        var target: MaximizeTarget?
        let decision = filter.processKeyEvent(
            type: type,
            keyCode: keyCode,
            flags: event.flags,
            isAutoRepeat: event.getIntegerValueField(.keyboardEventAutorepeat) != 0
        ) {
            guard isEnabled else { return false }
            target = adapter.captureTarget(excluding: exclusions)
            return target != nil
        }
        switch decision {
        case .passThrough: return false
        case .consumeOnly: return true
        case .consumeAndMaximize:
            guard let target else { return false }
            let current = session
            let screens = screenProvider()
            workerQueue.async { [weak self, adapter] in
                guard current.isActive,
                      let screen = adapter.maximizeWindow(target, screens: screens, isCurrent: { current.isActive })
                else { return }
                DispatchQueue.main.async { [weak self] in
                    guard let self, current.isActive, self.isEnabled else { return }
                    self.onMaximized?(screen)
                }
            }
            return true
        }
    }

    func cancelPendingRequests() {
        session.invalidate()
        session = WindowShortcutSession()
    }

    func reset() {
        filter.reset()
        cancelPendingRequests()
    }
}
