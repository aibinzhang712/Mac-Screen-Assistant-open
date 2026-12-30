import Cocoa
import ApplicationServices

func check(_ condition: Bool, _ message: String = "Assertion failed") {
    precondition(condition, message)
}

func checkRectNear(_ lhs: CGRect?, _ rhs: CGRect, tolerance: CGFloat = 0.01, _ message: String = "") {
    guard let lhs else {
        fatalError("Expected non-nil rect \(rhs): \(message)")
    }
    precondition(
        WindowTilingMath.framesApproximatelyEqual(lhs, rhs, tolerance: tolerance),
        "\(message) (got \(lhs), expected \(rhs))"
    )
}

// 1. Cocoa to AX coordinate conversion across multi-display layouts
do {
    let primaryHeight: CGFloat = 982

    // Primary screen with menu bar (25pt at top) and bottom Dock (60pt at bottom)
    let primaryVisibleCocoa = NSRect(x: 0, y: 60, width: 1512, height: 897)
    checkRectNear(
        WindowTilingMath.cocoaRectToAX(primaryVisibleCocoa, primaryScreenHeight: primaryHeight),
        CGRect(x: 0, y: 25, width: 1512, height: 897),
        "Primary visibleFrame should start right below menu bar and stop above Dock"
    )

    // Secondary screen above primary
    let aboveVisibleCocoa = NSRect(x: 0, y: 982, width: 2560, height: 1415)
    checkRectNear(
        WindowTilingMath.cocoaRectToAX(aboveVisibleCocoa, primaryScreenHeight: primaryHeight),
        CGRect(x: 0, y: -1415, width: 2560, height: 1415),
        "Screen above primary should map to negative AX Y coordinates"
    )

    // Secondary screen below primary with left Dock (70pt)
    let belowVisibleCocoa = NSRect(x: 70, y: -1440, width: 2490, height: 1415)
    checkRectNear(
        WindowTilingMath.cocoaRectToAX(belowVisibleCocoa, primaryScreenHeight: primaryHeight),
        CGRect(x: 70, y: 1007, width: 2490, height: 1415),
        "Screen below primary should account for menu bar offset and left Dock"
    )
}

// 2. Target screen selection by largest intersection and off-screen fallback
do {
    let primary = ScreenBoundsSnapshot(
        frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
        visibleFrame: CGRect(x: 0, y: 25, width: 1512, height: 957)
    )
    let right = ScreenBoundsSnapshot(
        frame: CGRect(x: 1512, y: -458, width: 2560, height: 1440),
        visibleFrame: CGRect(x: 1512, y: -433, width: 2560, height: 1415)
    )
    let screens = [primary, right]

    checkRectNear(
        WindowTilingMath.maximizationTarget(for: CGRect(x: 100, y: 100, width: 800, height: 600), screens: screens)?.visibleFrame,
        primary.visibleFrame,
        "Window inside primary screen should maximize to primary visibleFrame"
    )

    checkRectNear(
        WindowTilingMath.maximizationTarget(for: CGRect(x: 1700, y: 0, width: 900, height: 700), screens: screens)?.visibleFrame,
        right.visibleFrame,
        "Window inside external screen should maximize to external visibleFrame"
    )

    // Straddling window: 300px on primary, 700px on right -> picks right
    checkRectNear(
        WindowTilingMath.maximizationTarget(for: CGRect(x: 1212, y: 100, width: 1000, height: 600), screens: screens)?.visibleFrame,
        right.visibleFrame,
        "Straddling window should maximize onto screen with largest overlap"
    )

    // Off-screen window closest to right screen
    checkRectNear(
        WindowTilingMath.maximizationTarget(for: CGRect(x: 4500, y: 200, width: 600, height: 400), screens: screens)?.visibleFrame,
        right.visibleFrame,
        "Off-screen window should fall back to nearest screen"
    )

    check(WindowTilingMath.maximizationTarget(for: CGRect(x: 0, y: 0, width: 100, height: 100), screens: []) == nil)
}

// 3. Hotkey filter: Command+Return / KeypadEnter, modifier isolation, autorepeat, keyUp pairing, reset
do {
    let filter = WindowMaximizeHotkeyFilter()

    // Plain Return passes through
    check(filter.processKeyEvent(type: .keyDown, keyCode: WindowMaximizeKeyCode.returnKey, flags: [], isAutoRepeat: false) == .passThrough)
    check(filter.processKeyEvent(type: .keyUp, keyCode: WindowMaximizeKeyCode.returnKey, flags: [], isAutoRepeat: false) == .passThrough)

    // Cmd+Shift+Return, Cmd+Opt+Return, Cmd+Ctrl+Return pass through
    check(filter.processKeyEvent(type: .keyDown, keyCode: WindowMaximizeKeyCode.returnKey, flags: [.maskCommand, .maskShift], isAutoRepeat: false) == .passThrough)
    check(filter.processKeyEvent(type: .keyDown, keyCode: WindowMaximizeKeyCode.returnKey, flags: [.maskCommand, .maskAlternate], isAutoRepeat: false) == .passThrough)
    check(filter.processKeyEvent(type: .keyDown, keyCode: WindowMaximizeKeyCode.returnKey, flags: [.maskCommand, .maskControl], isAutoRepeat: false) == .passThrough)

    // Other key with Command passes through
    check(filter.processKeyEvent(type: .keyDown, keyCode: 0, flags: [.maskCommand], isAutoRepeat: false) == .passThrough)

    // Command + Return triggers maximize & consumes keyDown + repeat + matching keyUp (even if Command released before keyUp)
    check(filter.processKeyEvent(type: .keyDown, keyCode: WindowMaximizeKeyCode.returnKey, flags: [.maskCommand], isAutoRepeat: false) == .consumeAndMaximize)
    check(filter.processKeyEvent(type: .keyDown, keyCode: WindowMaximizeKeyCode.returnKey, flags: [.maskCommand], isAutoRepeat: true) == .consumeOnly)
    check(filter.processKeyEvent(type: .keyUp, keyCode: WindowMaximizeKeyCode.returnKey, flags: [], isAutoRepeat: false) == .consumeOnly)
    // The first down owns all repeats even if Command changes mid-press.
    check(filter.processKeyEvent(type: .keyDown, keyCode: 36, flags: .maskCommand, isAutoRepeat: false) == .consumeAndMaximize)
    check(filter.processKeyEvent(type: .keyDown, keyCode: 36, flags: [], isAutoRepeat: true) == .consumeOnly)
    check(filter.processKeyEvent(type: .keyUp, keyCode: 36, flags: [], isAutoRepeat: false) == .consumeOnly)
    check(filter.processKeyEvent(type: .keyDown, keyCode: 36, flags: [], isAutoRepeat: false) == .passThrough)
    check(filter.processKeyEvent(type: .keyDown, keyCode: 36, flags: .maskCommand, isAutoRepeat: true) == .passThrough)
    check(filter.processKeyEvent(type: .keyUp, keyCode: 36, flags: .maskCommand, isAutoRepeat: false) == .passThrough)
    // Subsequent normal Return keyUp passes through
    check(filter.processKeyEvent(type: .keyUp, keyCode: WindowMaximizeKeyCode.returnKey, flags: [], isAutoRepeat: false) == .passThrough)

    // Caps Lock + NumericPad + Fn flags do not block Command+KeypadEnter
    check(
        filter.processKeyEvent(
            type: .keyDown,
            keyCode: WindowMaximizeKeyCode.keypadEnter,
            flags: [.maskCommand, .maskAlphaShift, .maskNumericPad, .maskSecondaryFn],
            isAutoRepeat: false
        ) == .consumeAndMaximize
    )
    check(filter.processKeyEvent(type: .keyUp, keyCode: WindowMaximizeKeyCode.keypadEnter, flags: [.maskNumericPad], isAutoRepeat: false) == .consumeOnly)

    // Reset clears consumed key state
    check(filter.processKeyEvent(type: .keyDown, keyCode: WindowMaximizeKeyCode.returnKey, flags: [.maskCommand], isAutoRepeat: false) == .consumeAndMaximize)
    filter.reset()
    check(filter.processKeyEvent(type: .keyUp, keyCode: WindowMaximizeKeyCode.returnKey, flags: [], isAutoRepeat: false) == .passThrough)
}

// 4. Controller dispatches maximize on Command+Return using mock adapter
final class MockWindowAccessibilityAdapter: WindowAccessibilityAdapting {
    var trusted = true
    var pid: pid_t? = 4242
    var calls: [(pid: pid_t?, screens: [ScreenBoundsSnapshot])] = []
    var windowFrames: [CGRect] = []

    func isAccessibilityTrusted() -> Bool { trusted }
    func captureTarget(excluding applications: [String: String]) -> MaximizeTarget? {
        guard trusted, let pid, applications["example.app"] == nil else { return nil }
        return MaximizeTarget(pid: pid, window: AXUIElementCreateApplication(pid))
    }
    func maximizeWindow(_ target: MaximizeTarget, screens: [ScreenBoundsSnapshot],
                        isCurrent: () -> Bool) -> ScreenBoundsSnapshot? {
        guard isCurrent() else { return nil }
        calls.append((target.pid, screens))
        return WindowTilingMath.maximizationTarget(for: windowFrames.removeFirst(), screens: screens)
    }
}

do {
    let suite = "com.local.nativebrightness.window-maximize-tests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }

    let mock = MockWindowAccessibilityAdapter()
    let expectedScreens = [
        ScreenBoundsSnapshot(
            frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            visibleFrame: CGRect(x: 0, y: 25, width: 1512, height: 957)
        )
    ]
    let controller = WindowMaximizeShortcutController(adapter: mock, screenProvider: { expectedScreens }, defaults: defaults)
    check(controller.isEnabled == true)
    mock.windowFrames = [
        CGRect(x: 120, y: 100, width: 800, height: 600),
        expectedScreens[0].visibleFrame,
        CGRect(x: 200, y: 140, width: 700, height: 500)
    ]
    var feedback: [ScreenBoundsSnapshot] = []
    controller.onMaximized = { screen in
        check(Thread.isMainThread)
        feedback.append(screen)
    }

    guard let down = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(WindowMaximizeKeyCode.returnKey), keyDown: true),
          let up = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(WindowMaximizeKeyCode.returnKey), keyDown: false) else {
        fatalError("Unable to create synthetic CGEvent")
    }
    down.flags = .maskCommand
    up.flags = .maskCommand

    // First press maximizes, the second is a no-op, a manual resize allows maximizing again.
    for _ in 0..<3 {
        check(controller.handleKeyEvent(type: .keyDown, event: down), "Cmd+Return keyDown should be consumed")
        check(controller.handleKeyEvent(type: .keyUp, event: up), "Matching keyUp should be consumed")
    }
    let deadline = Date().addingTimeInterval(1.0)
    while feedback.count < 2 && Date() < deadline {
        RunLoop.main.run(until: Date().addingTimeInterval(0.02))
    }
    check(feedback == [expectedScreens[0], expectedScreens[0]], "Only actual maximizations should produce feedback")
    check(mock.calls.count == 3)
    check(mock.calls.allSatisfy { $0.pid == 4242 && $0.screens == expectedScreens })

    controller.exclusions = ["example.app": "Example"]
    check(!controller.handleKeyEvent(type: .keyDown, event: down))
    check(!controller.handleKeyEvent(type: .keyUp, event: up))
    controller.exclusions = [:]
    mock.pid = nil
    check(!controller.handleKeyEvent(type: .keyDown, event: down))
    check(!controller.handleKeyEvent(type: .keyUp, event: up))
    mock.pid = 4242

    // When disabled, passes through Cmd+Return without dispatching maximize
    controller.isEnabled = false
    check(controller.handleKeyEvent(type: .keyDown, event: down) == false, "Disabled controller must pass through Cmd+Return")
    check(controller.handleKeyEvent(type: .keyUp, event: up) == false)

    // Persistence round-trip
    let reloaded = WindowMaximizeShortcutController(adapter: mock, screenProvider: { expectedScreens }, defaults: defaults)
    check(reloaded.isEnabled == false)
}

// 5. A maximized window has no next action, even with small frame rounding differences.
do {
    let screen = ScreenBoundsSnapshot(
        frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
        visibleFrame: CGRect(x: 0, y: 25, width: 1512, height: 957)
    )
    check(WindowTilingMath.maximizationTarget(for: screen.visibleFrame, screens: [screen]) == nil)
    let rounded = screen.visibleFrame.offsetBy(dx: 0.5, dy: -0.5)
    check(WindowTilingMath.maximizationTarget(for: rounded, screens: [screen]) == nil)
    let resized = screen.visibleFrame.insetBy(dx: 50, dy: 50)
    check(WindowTilingMath.maximizationTarget(for: resized, screens: [screen]) == screen)
    let moved = CGRect(origin: screen.visibleFrame.origin, size: resized.size)
    check(WindowTilingMath.isPartialWrite(moved, from: resized, to: screen.visibleFrame))
    check(!WindowTilingMath.isPartialWrite(moved.offsetBy(dx: 10, dy: 10), from: resized, to: screen.visibleFrame))
}

print("PASS: window maximize shortcut tests")
