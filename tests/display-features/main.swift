import Foundation

func check(_ condition: Bool, _ message: String = "Assertion failed") {
    precondition(condition, message)
}

final class MockDisplayFeaturesAdapter: DisplayFeaturesAdapting {
    var onKeyboardBacklightChanged: (() -> Void)?
    var onMenuBarVisibilityChanged: (() -> Void)?
    var autoBrightness = DisplayFeatureStatus(supported: true, available: true, enabled: false)
    var trueTone = DisplayFeatureStatus(supported: true, available: true, enabled: true)
    var nightShift = DisplayFeatureStatus(supported: true, available: true, enabled: false)
    var displayMirror = DisplayFeatureStatus(supported: true, available: true, enabled: false)
    var menuBarVisibility: MenuBarVisibilityMode = .alwaysShown
    var keyboardBacklight = KeyboardBacklightStatus(
        supported: true,
        brightness: 0.4,
        autoBrightnessSupported: true,
        autoBrightnessEnabled: true
    )

    var setAutoBrightnessResult = true
    var setTrueToneResult = true
    var setNightShiftResult = true
    var setDisplayMirrorResult = true
    var setMenuBarVisibilityResult = true
    var setKeyboardBrightnessResult = true
    var setKeyboardAutoBrightnessResult = true
    var sleepDisplaysResult = true

    var autoBrightnessWriteCount = 0
    var trueToneWriteCount = 0
    var nightShiftWriteCount = 0
    var displayMirrorWriteCount = 0
    var menuBarVisibilityWriteCount = 0
    var keyboardBrightnessWriteCount = 0
    var keyboardAutoWriteCount = 0
    var sleepCalls = 0

    func displayStatuses() -> (auto: DisplayFeatureStatus, mirror: DisplayFeatureStatus) {
        (autoBrightness, displayMirror)
    }

    var autoBrightnessDisplayKey: String? = "builtin-test"
    func setAutoBrightness(_ enabled: Bool, matching key: String?) -> Bool {
        guard key == autoBrightnessDisplayKey else { return false }
        autoBrightnessWriteCount += 1
        guard setAutoBrightnessResult else { return false }
        autoBrightness = DisplayFeatureStatus(supported: autoBrightness.supported, available: autoBrightness.available, enabled: enabled)
        return true
    }

    func trueToneStatus() -> DisplayFeatureStatus { trueTone }

    func setTrueTone(_ enabled: Bool) -> Bool {
        trueToneWriteCount += 1
        guard setTrueToneResult else { return false }
        trueTone = DisplayFeatureStatus(supported: trueTone.supported, available: trueTone.available, enabled: enabled)
        return true
    }

    func nightShiftStatus() -> DisplayFeatureStatus { nightShift }

    func setNightShift(_ enabled: Bool) -> Bool {
        nightShiftWriteCount += 1
        guard setNightShiftResult else { return false }
        nightShift = DisplayFeatureStatus(supported: nightShift.supported, available: nightShift.available, enabled: enabled)
        return true
    }


    func setDisplayMirror(_ enabled: Bool) -> Bool {
        displayMirrorWriteCount += 1
        guard setDisplayMirrorResult else { return false }
        displayMirror = DisplayFeatureStatus(supported: displayMirror.supported, available: displayMirror.available, enabled: enabled)
        return true
    }

    func menuBarVisibilityMode() -> MenuBarVisibilityMode { menuBarVisibility }

    func setMenuBarVisibilityMode(_ mode: MenuBarVisibilityMode) -> Bool {
        menuBarVisibilityWriteCount += 1
        guard setMenuBarVisibilityResult else { return false }
        menuBarVisibility = mode
        return true
    }

    func keyboardBacklightStatus() -> KeyboardBacklightStatus { keyboardBacklight }

    func setKeyboardBrightness(_ value: Double) -> Bool {
        keyboardBrightnessWriteCount += 1
        guard setKeyboardBrightnessResult else { return false }
        keyboardBacklight = KeyboardBacklightStatus(
            supported: keyboardBacklight.supported,
            brightness: value,
            autoBrightnessSupported: keyboardBacklight.autoBrightnessSupported,
            autoBrightnessEnabled: keyboardBacklight.autoBrightnessEnabled
        )
        return true
    }

    func setKeyboardAutoBrightness(_ enabled: Bool) -> Bool {
        keyboardAutoWriteCount += 1
        guard setKeyboardAutoBrightnessResult else { return false }
        keyboardBacklight = KeyboardBacklightStatus(
            supported: keyboardBacklight.supported,
            brightness: keyboardBacklight.brightness,
            autoBrightnessSupported: keyboardBacklight.autoBrightnessSupported,
            autoBrightnessEnabled: enabled
        )
        return true
    }

    func sleepDisplays(completion: @escaping (Bool) -> Void) {
        sleepCalls += 1
        completion(sleepDisplaysResult)
    }
}

// 1. Initial state reading
do {
    let adapter = MockDisplayFeaturesAdapter()
    let controller = DisplayFeaturesController(adapter: adapter)
    check(controller.state.autoBrightness == DisplayFeatureStatus(supported: true, available: true, enabled: false))
    check(controller.state.trueTone == DisplayFeatureStatus(supported: true, available: true, enabled: true))
    check(controller.state.nightShift == DisplayFeatureStatus(supported: true, available: true, enabled: false))
    check(controller.state.displayMirror == DisplayFeatureStatus(supported: true, available: true, enabled: false))
    check(controller.state.menuBarVisibility == .alwaysShown)
    check(controller.state.keyboardBacklight.brightness == 0.4)
    check(controller.state.keyboardBacklight.autoBrightnessEnabled == true)
}

// 2. Successful toggling across all features
do {
    let adapter = MockDisplayFeaturesAdapter()
    let controller = DisplayFeaturesController(adapter: adapter)
    var states: [DisplayFeaturesState] = []
    controller.onChange = { states.append($0) }

    controller.setAutoBrightness(true)
    controller.setTrueTone(false)
    controller.setNightShift(true)
    controller.setDisplayMirror(true)
    controller.setMenuBarVisibility(.fullScreenOnly)
    check(controller.state.menuBarVisibility == .fullScreenOnly)
    controller.setMenuBarVisibility(.alwaysHidden)
    check(controller.state.menuBarVisibility == .alwaysHidden)
    controller.setMenuBarVisibility(.alwaysShown)
    check(controller.state.menuBarVisibility == .alwaysShown)
    // Dragging brightness while Auto is ON switches to manual first
    controller.setKeyboardBrightness(0.75)
    check(controller.state.keyboardBacklight.brightness == 0.75)
    check(controller.state.keyboardBacklight.autoBrightnessEnabled == false)
    check(adapter.keyboardAutoWriteCount == 1)

    // Turning Auto back ON restores automatic mode
    controller.setKeyboardAutoBrightness(true)

    check(controller.state.autoBrightness.enabled == true)
    check(controller.state.trueTone.enabled == false)
    check(controller.state.nightShift.enabled == true)
    check(controller.state.displayMirror.enabled == true)
    check(controller.state.menuBarVisibility == .alwaysShown)
    check(controller.state.keyboardBacklight.autoBrightnessEnabled == true)
    check(adapter.keyboardAutoWriteCount == 2)
    check(states.count == 9)

    controller.sleepDisplays()
    check(adapter.sleepCalls == 1)
}

// 3. Failure handling: re-syncs actual state and emits error
do {
    let adapter = MockDisplayFeaturesAdapter()
    adapter.setAutoBrightnessResult = false
    adapter.setTrueToneResult = false
    adapter.setNightShiftResult = false
    adapter.setDisplayMirrorResult = false
    adapter.setMenuBarVisibilityResult = false
    adapter.setKeyboardAutoBrightnessResult = false
    adapter.sleepDisplaysResult = false
    let controller = DisplayFeaturesController(adapter: adapter)

    var errors: [(String, String)] = []
    controller.onError = { title, message in
        errors.append((title, message))
    }

    controller.setAutoBrightness(true)
    controller.setTrueTone(false)
    controller.setNightShift(true)
    controller.setDisplayMirror(true)
    controller.setMenuBarVisibility(.fullScreenOnly)
    controller.setKeyboardAutoBrightness(false)
    controller.sleepDisplays()

    check(errors.count == 7)
    check(controller.state.autoBrightness.enabled == false)
    check(controller.state.trueTone.enabled == true)
    check(controller.state.nightShift.enabled == false)
    check(controller.state.displayMirror.enabled == false)
    check(controller.state.menuBarVisibility == .alwaysShown)
    check(controller.state.keyboardBacklight.autoBrightnessEnabled == true)
}

// 4. Unsupported / unavailable guard behavior
do {
    let adapter = MockDisplayFeaturesAdapter()
    adapter.autoBrightness = .unsupported
    adapter.trueTone = DisplayFeatureStatus(supported: true, available: false, enabled: false)
    adapter.nightShift = .unsupported
    adapter.displayMirror = DisplayFeatureStatus(supported: true, available: false, enabled: false)
    adapter.keyboardBacklight = .unsupported
    let controller = DisplayFeaturesController(adapter: adapter)

    controller.setAutoBrightness(true)
    controller.setTrueTone(true)
    controller.setNightShift(true)
    controller.setDisplayMirror(true)
    controller.setKeyboardBrightness(0.5)
    controller.setKeyboardAutoBrightness(true)

    check(adapter.autoBrightnessWriteCount == 0)
    check(adapter.trueToneWriteCount == 0)
    check(adapter.nightShiftWriteCount == 0)
    check(adapter.displayMirrorWriteCount == 0)
    check(adapter.keyboardBrightnessWriteCount == 0)
    check(adapter.keyboardAutoWriteCount == 0)
}

// 5. External system state sync
do {
    let adapter = MockDisplayFeaturesAdapter()
    let controller = DisplayFeaturesController(adapter: adapter)
    var notifications = 0
    controller.onChange = { _ in notifications += 1 }

    controller.syncFromSystem()
    check(notifications == 0)

    adapter.nightShift = DisplayFeatureStatus(supported: true, available: true, enabled: true)
    controller.syncFromSystem()
    check(notifications == 1)
    check(controller.state.nightShift.enabled == true)

    adapter.menuBarVisibility = .fullScreenOnly
    controller.syncFromSystem()
    check(notifications == 2)
    check(controller.state.menuBarVisibility == .fullScreenOnly)
}

// 6. Live notification callback sync (keyboard backlight + menu bar visibility)
do {
    let adapter = MockDisplayFeaturesAdapter()
    let controller = DisplayFeaturesController(adapter: adapter)
    var updatedBrightness: Double?
    var updatedMenuBarVisibility: MenuBarVisibilityMode?
    controller.onChange = { state in
        updatedBrightness = state.keyboardBacklight.brightness
        updatedMenuBarVisibility = state.menuBarVisibility
    }

    adapter.keyboardBacklight = KeyboardBacklightStatus(
        supported: true,
        brightness: 0.62,
        autoBrightnessSupported: true,
        autoBrightnessEnabled: true,
        isSaturated: false
    )
    adapter.onKeyboardBacklightChanged?()
    check(updatedBrightness == 0.62)
    check(controller.state.keyboardBacklight.brightness == 0.62)

    adapter.menuBarVisibility = .desktopOnly
    adapter.onMenuBarVisibilityChanged?()
    check(updatedMenuBarVisibility == .desktopOnly)
    check(controller.state.menuBarVisibility == .desktopOnly)
}

// 7. Pure MenuBarVisibilityMode mapping & rawValue checks
do {
    check(MenuBarVisibilityMode.alwaysHidden.rawValue == 0)
    check(MenuBarVisibilityMode.desktopOnly.rawValue == 1)
    check(MenuBarVisibilityMode.fullScreenOnly.rawValue == 2)
    check(MenuBarVisibilityMode.alwaysShown.rawValue == 3)

    check(MenuBarVisibilityMode(hidesOnDesktop: true, hidesInFullScreen: true) == .alwaysHidden)
    check(MenuBarVisibilityMode(hidesOnDesktop: true, hidesInFullScreen: false) == .desktopOnly)
    check(MenuBarVisibilityMode(hidesOnDesktop: false, hidesInFullScreen: true) == .fullScreenOnly)
    check(MenuBarVisibilityMode(hidesOnDesktop: false, hidesInFullScreen: false) == .alwaysShown)

    check(MenuBarVisibilityMode.alwaysHidden.hidesOnDesktop && MenuBarVisibilityMode.alwaysHidden.hidesInFullScreen)
    check(MenuBarVisibilityMode.desktopOnly.hidesOnDesktop && !MenuBarVisibilityMode.desktopOnly.hidesInFullScreen)
    check(!MenuBarVisibilityMode.fullScreenOnly.hidesOnDesktop && MenuBarVisibilityMode.fullScreenOnly.hidesInFullScreen)
    check(!MenuBarVisibilityMode.alwaysShown.hidesOnDesktop && !MenuBarVisibilityMode.alwaysShown.hidesInFullScreen)
}

// A topological change between displaying the control and clicking it never redirects a write.
do {
    let adapter = MockDisplayFeaturesAdapter()
    let controller = DisplayFeaturesController(adapter: adapter)
    adapter.autoBrightnessDisplayKey = "external-1"
    controller.setAutoBrightness(true)
    check(adapter.autoBrightnessWriteCount == 0)
    controller.setAutoBrightness(true)
    check(adapter.autoBrightnessWriteCount == 1)
}

// Preserve automatic mode on failures and never write brightness after a failed mode switch.
do {
    let adapter = MockDisplayFeaturesAdapter()
    let controller = DisplayFeaturesController(adapter: adapter)
    adapter.setKeyboardAutoBrightnessResult = false
    controller.setKeyboardBrightness(0.6)
    check(adapter.keyboardBrightnessWriteCount == 0)
    check(controller.state.keyboardBacklight.autoBrightnessEnabled)
    adapter.setKeyboardAutoBrightnessResult = true
    adapter.setKeyboardBrightnessResult = false
    controller.setKeyboardBrightness(0.6)
    check(adapter.keyboardBrightnessWriteCount == 1)
    check(controller.state.keyboardBacklight.autoBrightnessEnabled)
    check(controller.state.keyboardBacklight.brightness == 0.4)
}

// No real mirror or sleep commands are sent by these layout fixtures.
do {
    typealias Plan = SystemDisplayFeaturesAdapter.MirrorPlan
    func plan(_ ids: [UInt32], _ primary: UInt32, _ mirrors: [UInt32: UInt32] = [:],
              inactive: Set<UInt32> = []) -> Plan? {
        Plan.resolve(awake: ids, primary: primary,
                     mirrorSource: { mirrors[$0] }, isActive: { !inactive.contains($0) })
    }
    check(plan([1], 1) == nil)
    check(plan([1,2,3], 2, inactive: [3]) == Plan(source: 2, targets: [1], mirrored: false, mixed: false))
    check(plan([1,2,3], 1, [2:2,3:2]) == Plan(source: 2, targets: [3], mirrored: true, mixed: true))
    check(plan([1,2,3,4], 4, [1:1,2:1,3:3,4:3]) == Plan(source: 3, targets: [4], mirrored: true, mixed: true))
    check(plan([2,3], 2, [2:1,3:1]) == nil)
    check(plan([1,2], 1, inactive: [1]) == nil)
}

print("PASS: DisplayFeaturesController tests")
