import Cocoa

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
        WindowTilingMath.maximizedAXFrame(for: CGRect(x: 100, y: 100, width: 800, height: 600), screens: screens),
        primary.visibleFrame,
        "Window inside primary screen should maximize to primary visibleFrame"
    )

    checkRectNear(
        WindowTilingMath.maximizedAXFrame(for: CGRect(x: 1700, y: 0, width: 900, height: 700), screens: screens),
        right.visibleFrame,
        "Window inside external screen should maximize to external visibleFrame"
    )

    // Straddling window: 300px on primary, 700px on right -> picks right
    checkRectNear(
        WindowTilingMath.maximizedAXFrame(for: CGRect(x: 1212, y: 100, width: 1000, height: 600), screens: screens),
        right.visibleFrame,
        "Straddling window should maximize onto screen with largest overlap"
    )

    // Off-screen window closest to right screen
    checkRectNear(
        WindowTilingMath.maximizedAXFrame(for: CGRect(x: 4500, y: 200, width: 600, height: 400), screens: screens),
        right.visibleFrame,
        "Off-screen window should fall back to nearest screen"
    )

    check(WindowTilingMath.maximizedAXFrame(for: CGRect(x: 0, y: 0, width: 100, height: 100), screens: []) == nil)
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
    let semaphore = DispatchSemaphore(value: 0)

    func isAccessibilityTrusted() -> Bool { trusted }
    func frontmostApplicationPID() -> pid_t? { pid }
    func maximizeWindow(forApplicationPID pid: pid_t?, screens: [ScreenBoundsSnapshot]) {
        calls.append((pid, screens))
        semaphore.signal()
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

    guard let down = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(WindowMaximizeKeyCode.returnKey), keyDown: true),
          let up = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(WindowMaximizeKeyCode.returnKey), keyDown: false) else {
        fatalError("Unable to create synthetic CGEvent")
    }
    down.flags = .maskCommand
    up.flags = .maskCommand

    check(controller.handleKeyEvent(type: .keyDown, event: down) == true, "Cmd+Return keyDown should be consumed")
    check(controller.handleKeyEvent(type: .keyUp, event: up) == true, "Matching keyUp should be consumed")

    let deadline = Date().addingTimeInterval(1.0)
    while mock.calls.isEmpty && Date() < deadline {
        RunLoop.main.run(until: Date().addingTimeInterval(0.02))
    }
    check(mock.calls.count == 1, "Expected 1 maximize call, got \(mock.calls.count)")
    check(mock.calls[0].pid == 4242)
    check(mock.calls[0].screens == expectedScreens)

    // When disabled, passes through Cmd+Return without dispatching maximize
    controller.isEnabled = false
    check(controller.handleKeyEvent(type: .keyDown, event: down) == false, "Disabled controller must pass through Cmd+Return")
    check(controller.handleKeyEvent(type: .keyUp, event: up) == false)

    // Persistence round-trip
    let reloaded = WindowMaximizeShortcutController(adapter: mock, screenProvider: { expectedScreens }, defaults: defaults)
    check(reloaded.isEnabled == false)
}

// 5. WindowRestoreTracker: maximize -> press again restores -> drag away & press maximizes again
do {
    let tracker = WindowRestoreTracker()
    let id = WindowRestoreIdentity(pid: 100, windowID: 77, fallbackTitle: nil)
    let original = CGRect(x: 120, y: 100, width: 800, height: 600)
    let maximized = CGRect(x: 0, y: 25, width: 1512, height: 957)

    // First press: maximizes
    checkRectNear(
        tracker.nextFrame(for: id, currentFrame: original, targetMaximizedFrame: maximized),
        maximized,
        "First press should maximize window"
    )

    // Second press while still maximized: restores original frame
    checkRectNear(
        tracker.nextFrame(for: id, currentFrame: maximized, targetMaximizedFrame: maximized),
        original,
        "Second press at maximized frame should restore original frame"
    )

    // Third press while back at original: maximizes again
    checkRectNear(
        tracker.nextFrame(for: id, currentFrame: original, targetMaximizedFrame: maximized),
        maximized,
        "Pressing after restore should maximize again"
    )

    // User drags window manually; pressing maximizes with updated original frame
    let dragged = CGRect(x: 200, y: 140, width: 700, height: 500)
    checkRectNear(
        tracker.nextFrame(for: id, currentFrame: dragged, targetMaximizedFrame: maximized),
        maximized,
        "Pressing after manual resize/move should maximize"
    )
    checkRectNear(
        tracker.nextFrame(for: id, currentFrame: maximized, targetMaximizedFrame: maximized),
        dragged,
        "Second press should restore to dragged frame"
    )
}

print("PASS: window maximize shortcut tests")
