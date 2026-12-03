import Foundation

func check(_ condition: Bool, _ message: String = "Assertion failed") {
    precondition(condition, message)
}

final class MockTheaterEnvironment: TheaterModeEnvironment {
    var darkMode = false
    var trueTone = DisplayFeatureStatus(supported: true, available: true, enabled: true)
    var autoBrightness = DisplayFeatureStatus(supported: true, available: true, enabled: true)
    var nightShift = DisplayFeatureStatus(supported: true, available: true, enabled: true)
    var keyboard = KeyboardBacklightStatus(
        supported: true,
        brightness: 0.45,
        autoBrightnessSupported: true,
        autoBrightnessEnabled: true,
        isSaturated: false
    )
    var menuBarMode: MenuBarVisibilityMode = .alwaysShown
    var awakeEnabled = false
    var awakePreset: TimeInterval? = 1800
    var awakeRemaining: TimeInterval? = nil

    var operations: [String] = []
    var trueToneWriteCount = 0
    var keyboardWriteCount = 0

    func syncStatesBeforeCapture() {
        operations.append("sync")
    }

    func isSystemDarkMode() -> Bool { darkMode }
    func trueToneStatus() -> DisplayFeatureStatus { trueTone }
    func autoBrightnessStatus() -> DisplayFeatureStatus { autoBrightness }
    func nightShiftStatus() -> DisplayFeatureStatus { nightShift }
    func keyboardBacklightStatus() -> KeyboardBacklightStatus { keyboard }
    func menuBarVisibilityMode() -> MenuBarVisibilityMode { menuBarMode }
    func keepAwakeSnapshot() -> (enabled: Bool, preset: TimeInterval?, remaining: TimeInterval?) {
        (awakeEnabled, awakePreset, awakeRemaining)
    }

    func setSystemDarkMode(_ enabled: Bool) {
        darkMode = enabled
        operations.append("dark:\(enabled)")
    }

    func setTrueTone(_ enabled: Bool) {
        trueToneWriteCount += 1
        trueTone = DisplayFeatureStatus(supported: trueTone.supported, available: trueTone.available, enabled: enabled)
        operations.append("trueTone:\(enabled)")
    }

    func setAutoBrightness(_ enabled: Bool) {
        autoBrightness = DisplayFeatureStatus(supported: autoBrightness.supported, available: autoBrightness.available, enabled: enabled)
        operations.append("autoBrightness:\(enabled)")
    }

    func setNightShift(_ enabled: Bool) {
        nightShift = DisplayFeatureStatus(supported: nightShift.supported, available: nightShift.available, enabled: enabled)
        operations.append("nightShift:\(enabled)")
    }

    func setKeyboardBrightness(_ value: Double) {
        keyboardWriteCount += 1
        keyboard = KeyboardBacklightStatus(
            supported: keyboard.supported,
            brightness: value,
            autoBrightnessSupported: keyboard.autoBrightnessSupported,
            autoBrightnessEnabled: keyboard.autoBrightnessEnabled,
            isSaturated: keyboard.isSaturated
        )
        operations.append("kbBrightness:\(value)")
    }

    func setKeyboardAutoBrightness(_ enabled: Bool) {
        keyboardWriteCount += 1
        keyboard = KeyboardBacklightStatus(
            supported: keyboard.supported,
            brightness: keyboard.brightness,
            autoBrightnessSupported: keyboard.autoBrightnessSupported,
            autoBrightnessEnabled: enabled,
            isSaturated: keyboard.isSaturated
        )
        operations.append("kbAuto:\(enabled)")
    }

    func setMenuBarVisibility(_ mode: MenuBarVisibilityMode) {
        menuBarMode = mode
        operations.append("menuBar:\(mode.rawValue)")
    }

    func applyKeepAwake(enabled: Bool, preset: TimeInterval?, activeDuration: TimeInterval?) {
        awakeEnabled = enabled
        awakePreset = preset
        awakeRemaining = activeDuration
        operations.append("awake:\(enabled):\(String(describing: preset)):\(String(describing: activeDuration))")
    }
}

func makeTempDefaults() -> (UserDefaults, String) {
    let suite = "com.local.nativebrightness.test.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    return (defaults, suite)
}

// 1. Enable captures all 7 items and applies theater settings; disable restores all 7 exactly
do {
    let (defaults, suite) = makeTempDefaults()
    defer { defaults.removePersistentDomain(forName: suite) }

    let env = MockTheaterEnvironment()
    let controller = TheaterModeController(environment: env, defaults: defaults)
    var activeHistory: [Bool] = []
    controller.onChange = { activeHistory.append($0) }

    check(!controller.isActive)
    controller.enable()
    check(controller.isActive)
    check(activeHistory == [true])

    check(env.darkMode == true)
    check(env.trueTone.enabled == false)
    check(env.autoBrightness.enabled == false)
    check(env.nightShift.enabled == false)
    check(env.keyboard.autoBrightnessEnabled == false)
    check(env.keyboard.brightness == 0.0)
    check(env.menuBarMode == .fullScreenOnly)
    check(env.awakeEnabled == true)
    check(env.awakePreset == nil)
    check(env.awakeRemaining == nil)

    controller.disable()
    check(!controller.isActive)
    check(activeHistory == [true, false])

    check(env.darkMode == false)
    check(env.trueTone.enabled == true)
    check(env.autoBrightness.enabled == true)
    check(env.nightShift.enabled == true)
    check(env.keyboard.autoBrightnessEnabled == true)
    check(abs(env.keyboard.brightness - 0.45) < 0.001)
    check(env.menuBarMode == .alwaysShown)
    check(env.awakeEnabled == false)
    check(env.awakePreset == 1800)
}

// 2. Manual tweaks during theater mode + repeated enable() do not overwrite initial snapshot
do {
    let (defaults, suite) = makeTempDefaults()
    defer { defaults.removePersistentDomain(forName: suite) }

    let env = MockTheaterEnvironment()
    env.keyboard = KeyboardBacklightStatus(supported: true, brightness: 0.28, autoBrightnessSupported: true, autoBrightnessEnabled: false)
    env.menuBarMode = .alwaysHidden
    let controller = TheaterModeController(environment: env, defaults: defaults)

    controller.enable()
    env.setKeyboardBrightness(0.65)
    env.setTrueTone(true)
    controller.enable() // idempotent no-op
    check(controller.isActive)
    check(abs((controller.snapshot?.keyboardBrightness ?? 0) - 0.28) < 0.001)

    controller.disable()
    check(!controller.isActive)
    check(env.keyboard.autoBrightnessEnabled == false)
    check(abs(env.keyboard.brightness - 0.28) < 0.001)
    check(env.trueTone.enabled == true)
    check(env.menuBarMode == .alwaysHidden)
}

// 3. Restores active timed keep-awake remaining duration (with >= 60s clamp)
do {
    let (defaults, suite) = makeTempDefaults()
    defer { defaults.removePersistentDomain(forName: suite) }

    let env = MockTheaterEnvironment()
    env.awakeEnabled = true
    env.awakePreset = 3600
    env.awakeRemaining = 1200
    let controller = TheaterModeController(environment: env, defaults: defaults)

    controller.enable()
    check(env.awakeEnabled == true)
    check(env.awakePreset == nil)
    check(env.awakeRemaining == nil)

    controller.disable()
    check(env.awakeEnabled == true)
    check(env.awakePreset == 3600)
    check(env.awakeRemaining == 1200)
}

// 4. Snapshot persistence across controller re-instantiation
do {
    let (defaults, suite) = makeTempDefaults()
    defer { defaults.removePersistentDomain(forName: suite) }

    let env1 = MockTheaterEnvironment()
    let c1 = TheaterModeController(environment: env1, defaults: defaults)
    c1.enable()
    check(c1.isActive)

    let env2 = MockTheaterEnvironment()
    env2.darkMode = true
    env2.menuBarMode = .fullScreenOnly
    let c2 = TheaterModeController(environment: env2, defaults: defaults)
    check(c2.isActive)
    c2.disable()
    check(!c2.isActive)
    check(env2.darkMode == false)
    check(env2.menuBarMode == .alwaysShown)
}

// 5. Unsupported features are safely skipped without writes
do {
    let (defaults, suite) = makeTempDefaults()
    defer { defaults.removePersistentDomain(forName: suite) }

    let env = MockTheaterEnvironment()
    env.trueTone = .unsupported
    env.keyboard = .unsupported
    let controller = TheaterModeController(environment: env, defaults: defaults)

    controller.enable()
    controller.disable()
    check(env.trueToneWriteCount == 0)
    check(env.keyboardWriteCount == 0)
}

print("PASS: TheaterModeController tests")
