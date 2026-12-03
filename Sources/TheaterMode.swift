import Foundation

struct TheaterModeSnapshot: Codable, Equatable {
    let systemDarkMode: Bool
    let trueToneEnabled: Bool?
    let autoBrightnessEnabled: Bool?
    let nightShiftEnabled: Bool?
    let keyboardSupported: Bool
    let keyboardAutoEnabled: Bool
    let keyboardBrightness: Double
    let menuBarVisibilityRawValue: Int
    let awakeEnabled: Bool
    let awakeDurationPreset: Double?
    let awakeRemainingSeconds: Double?
}

protocol TheaterModeEnvironment: AnyObject {
    func syncStatesBeforeCapture()
    func isSystemDarkMode() -> Bool
    func trueToneStatus() -> DisplayFeatureStatus
    func autoBrightnessStatus() -> DisplayFeatureStatus
    func nightShiftStatus() -> DisplayFeatureStatus
    func keyboardBacklightStatus() -> KeyboardBacklightStatus
    func menuBarVisibilityMode() -> MenuBarVisibilityMode
    func keepAwakeSnapshot() -> (enabled: Bool, preset: TimeInterval?, remaining: TimeInterval?)

    func setSystemDarkMode(_ enabled: Bool)
    func setTrueTone(_ enabled: Bool)
    func setAutoBrightness(_ enabled: Bool)
    func setNightShift(_ enabled: Bool)
    func setKeyboardBrightness(_ value: Double)
    func setKeyboardAutoBrightness(_ enabled: Bool)
    func setMenuBarVisibility(_ mode: MenuBarVisibilityMode)
    func applyKeepAwake(enabled: Bool, preset: TimeInterval?, activeDuration: TimeInterval?)
}

final class TheaterModeController {
    static let snapshotDefaultsKey = "theaterModeSnapshot"

    private let defaults: UserDefaults
    private let environment: TheaterModeEnvironment
    private(set) var snapshot: TheaterModeSnapshot?

    var isActive: Bool { snapshot != nil }
    var onChange: ((Bool) -> Void)?

    init(
        environment: TheaterModeEnvironment,
        defaults: UserDefaults = .standard
    ) {
        self.environment = environment
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.snapshotDefaultsKey),
           let decoded = try? JSONDecoder().decode(TheaterModeSnapshot.self, from: data) {
            self.snapshot = decoded
        } else {
            self.snapshot = nil
        }
    }

    func setEnabled(_ enabled: Bool) {
        if enabled {
            enable()
        } else {
            disable()
        }
    }

    func toggle() {
        setEnabled(!isActive)
    }

    func enable() {
        // Already in theater mode: keep the original pre-theater snapshot intact.
        guard snapshot == nil else { return }

        environment.syncStatesBeforeCapture()

        let dark = environment.isSystemDarkMode()
        let trueTone = environment.trueToneStatus()
        let autoBrightness = environment.autoBrightnessStatus()
        let nightShift = environment.nightShiftStatus()
        let keyboard = environment.keyboardBacklightStatus()
        let menuBar = environment.menuBarVisibilityMode()
        let awake = environment.keepAwakeSnapshot()

        let captured = TheaterModeSnapshot(
            systemDarkMode: dark,
            trueToneEnabled: trueTone.canToggle ? trueTone.enabled : nil,
            autoBrightnessEnabled: autoBrightness.canToggle ? autoBrightness.enabled : nil,
            nightShiftEnabled: nightShift.canToggle ? nightShift.enabled : nil,
            keyboardSupported: keyboard.supported,
            keyboardAutoEnabled: keyboard.autoBrightnessEnabled,
            keyboardBrightness: keyboard.brightness,
            menuBarVisibilityRawValue: menuBar.rawValue,
            awakeEnabled: awake.enabled,
            awakeDurationPreset: awake.preset,
            awakeRemainingSeconds: awake.remaining
        )

        snapshot = captured
        if let data = try? JSONEncoder().encode(captured) {
            defaults.set(data, forKey: Self.snapshotDefaultsKey)
        }
        onChange?(true)

        environment.setSystemDarkMode(true)
        if captured.trueToneEnabled != nil {
            environment.setTrueTone(false)
        }
        if captured.autoBrightnessEnabled != nil {
            environment.setAutoBrightness(false)
        }
        if captured.nightShiftEnabled != nil {
            environment.setNightShift(false)
        }
        if captured.keyboardSupported {
            environment.setKeyboardAutoBrightness(false)
            environment.setKeyboardBrightness(0.0)
        }
        environment.setMenuBarVisibility(.fullScreenOnly)
        environment.applyKeepAwake(enabled: true, preset: nil, activeDuration: nil)
    }

    func disable() {
        guard let snap = snapshot else { return }

        snapshot = nil
        defaults.removeObject(forKey: Self.snapshotDefaultsKey)
        onChange?(false)

        environment.setSystemDarkMode(snap.systemDarkMode)
        if let prevTrueTone = snap.trueToneEnabled, environment.trueToneStatus().canToggle {
            environment.setTrueTone(prevTrueTone)
        }
        if let prevAutoBrightness = snap.autoBrightnessEnabled, environment.autoBrightnessStatus().canToggle {
            environment.setAutoBrightness(prevAutoBrightness)
        }
        if let prevNightShift = snap.nightShiftEnabled, environment.nightShiftStatus().canToggle {
            environment.setNightShift(prevNightShift)
        }
        if snap.keyboardSupported && environment.keyboardBacklightStatus().supported {
            if snap.keyboardAutoEnabled {
                if snap.keyboardBrightness > 0.001 {
                    environment.setKeyboardBrightness(snap.keyboardBrightness)
                }
                environment.setKeyboardAutoBrightness(true)
            } else {
                environment.setKeyboardAutoBrightness(false)
                environment.setKeyboardBrightness(snap.keyboardBrightness)
            }
        }
        let restoredMenuBar = MenuBarVisibilityMode(rawValue: snap.menuBarVisibilityRawValue) ?? .alwaysShown
        environment.setMenuBarVisibility(restoredMenuBar)

        if snap.awakeEnabled {
            let activeDuration = snap.awakeRemainingSeconds.map { max(60.0, $0) }
            environment.applyKeepAwake(
                enabled: true,
                preset: snap.awakeDurationPreset,
                activeDuration: activeDuration
            )
        } else {
            environment.applyKeepAwake(
                enabled: false,
                preset: snap.awakeDurationPreset,
                activeDuration: nil
            )
        }
    }
}
