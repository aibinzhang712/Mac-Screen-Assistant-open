import Foundation

enum TheaterModeSource: String, Codable { case manual, automatic }
enum TheaterModePhase: String, Codable { case preparing, active, restoring }
enum TheaterSetting: String, Codable, CaseIterable {
    // Release the temporary power assertion before any other work.
    case awake, appearance, trueTone, autoBrightness, nightShift, keyboard, menuBar

    var title: String {
        switch self {
        case .awake: return "屏幕常亮"
        case .appearance: return "系统外观"
        case .trueTone: return "原彩"
        case .autoBrightness: return "自动亮度"
        case .nightShift: return "夜览"
        case .keyboard: return "键盘背光"
        case .menuBar: return "菜单栏"
        }
    }
}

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

    // Optional fields allow reading snapshots created before recovery was journaled.
    var source: TheaterModeSource?
    var phase: TheaterModePhase?
    var automaticAppearance: Bool?
    var autoBrightnessDisplayKey: String?
    var pending: Set<TheaterSetting>?
    var failures: [String: String]?

    var changedSettings: Set<TheaterSetting> {
        var items: Set<TheaterSetting> = []
        if !awakeEnabled || awakeRemainingSeconds != nil { items.insert(.awake) }
        if automaticAppearance == true || (automaticAppearance == false && !systemDarkMode) { items.insert(.appearance) }
        if trueToneEnabled == true { items.insert(.trueTone) }
        if autoBrightnessEnabled == true { items.insert(.autoBrightness) }
        if nightShiftEnabled == true { items.insert(.nightShift) }
        if keyboardSupported && (keyboardAutoEnabled || keyboardBrightness > 0) { items.insert(.keyboard) }
        if menuBarVisibilityRawValue != MenuBarVisibilityMode.fullScreenOnly.rawValue { items.insert(.menuBar) }
        return items
    }
}

protocol TheaterModeEnvironment: AnyObject {
    func syncStatesBeforeCapture()
    func isSystemDarkMode() -> Bool
    var automaticAppearance: Bool? { get }
    var appearanceSwitching: Bool { get }
    var autoBrightnessDisplayKey: String? { get }
    func trueToneStatus() -> DisplayFeatureStatus
    func autoBrightnessStatus() -> DisplayFeatureStatus
    func nightShiftStatus() -> DisplayFeatureStatus
    func keyboardBacklightStatus() -> KeyboardBacklightStatus
    func menuBarVisibilityMode() -> MenuBarVisibilityMode
    func keepAwakeSnapshot() -> (enabled: Bool, preset: TimeInterval?, remaining: TimeInterval?)

    func setSystemDarkMode(_ enabled: Bool)
    func restoreAutomaticAppearance()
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
    private var generation = 0
    private var verifying = false

    var hasSession: Bool { snapshot != nil }
    var ownsTemporaryAwake: Bool {
        guard let snap = snapshot, snap.phase != .restoring else { return false }
        return (snap.pending ?? snap.changedSettings).contains(.awake)
    }
    var isActive: Bool { snapshot != nil && (snapshot?.phase == nil || snapshot?.phase == .active) }
    var onChange: ((Bool) -> Void)?
    var onManualChange: ((Bool) -> Void)?
    var onNotice: ((String) -> Void)?

    init(environment: TheaterModeEnvironment, defaults: UserDefaults = .standard) {
        self.environment = environment
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.snapshotDefaultsKey) {
            snapshot = try? JSONDecoder().decode(TheaterModeSnapshot.self, from: data)
        }
    }

    @discardableResult
    private func save(_ value: TheaterModeSnapshot) -> Bool {
        guard let data = try? JSONEncoder().encode(value) else {
            onNotice?("无法备份观影设置，请稍后重试。")
            return false
        }
        defaults.set(data, forKey: Self.snapshotDefaultsKey)
        snapshot = value
        return true
    }

    // Returns true when the session owns the launch-time power decision.
    func resumeAtLaunch(automaticSessionIsCurrent: () -> Bool) -> Bool {
        guard let snap = snapshot else { return false }
        if snap.phase == .restoring || snap.phase == .preparing {
            disable(source: .automatic)
            return snap.pending?.contains(.awake) != false
        }
        guard let source = snap.source else {
            onNotice?("发现旧版观影快照，已暂停不限时常亮。关闭观影可恢复已记录的设置，原外观策略需在系统设置中确认。")
            return true
        }
        if source == .automatic && !automaticSessionIsCurrent() {
            disable(source: .automatic)
            return snap.pending?.contains(.awake) != false
        }
        environment.applyKeepAwake(enabled: true, preset: nil, activeDuration: nil)
        return true
    }

    func setEnabled(_ enabled: Bool, source: TheaterModeSource = .manual) {
        if snapshot?.phase == .restoring {
            if !verifying { disable(source: source) }
        } else if enabled {
            enable(source: source)
        } else {
            disable(source: source)
        }
    }

    func toggle() { setEnabled(!hasSession) }

    func enable(source: TheaterModeSource = .manual) {
        guard snapshot == nil else { return }
        environment.syncStatesBeforeCapture()
        let tone = environment.trueToneStatus()
        let brightness = environment.autoBrightnessStatus()
        let night = environment.nightShiftStatus()
        let keyboard = environment.keyboardBacklightStatus()
        let awake = environment.keepAwakeSnapshot()
        var snap = TheaterModeSnapshot(
            systemDarkMode: environment.isSystemDarkMode(),
            trueToneEnabled: tone.canToggle ? tone.enabled : nil,
            autoBrightnessEnabled: brightness.canToggle && environment.autoBrightnessDisplayKey != nil ? brightness.enabled : nil,
            nightShiftEnabled: night.canToggle ? night.enabled : nil,
            keyboardSupported: keyboard.supported,
            keyboardAutoEnabled: keyboard.autoBrightnessEnabled,
            keyboardBrightness: keyboard.brightness,
            menuBarVisibilityRawValue: environment.menuBarVisibilityMode().rawValue,
            awakeEnabled: awake.enabled,
            awakeDurationPreset: awake.preset,
            awakeRemainingSeconds: awake.remaining,
            source: source, phase: .preparing,
            automaticAppearance: environment.appearanceSwitching ? nil : environment.automaticAppearance,
            autoBrightnessDisplayKey: environment.autoBrightnessDisplayKey
        )
        snap.pending = snap.changedSettings
        guard save(snap) else { return }
        if source == .manual { onManualChange?(true) }
        applyAndVerify(snap)
    }

    func disable(source: TheaterModeSource = .manual) {
        guard var snap = snapshot else { return }
        let firstAttempt = snap.phase != .restoring
        snap.phase = .restoring
        if snap.pending == nil { snap.pending = snap.changedSettings }
        guard save(snap) else { return }
        if firstAttempt && source == .manual { onManualChange?(false) }
        applyAndVerify(snap)
    }

    // A user's new selection while recovering supersedes this setting's old target.
    func noteUserChange(_ item: TheaterSetting) {
        guard var snap = snapshot, snap.phase == .restoring || snap.phase == .preparing,
              snap.pending?.remove(item) != nil else { return }
        snap.failures?[item.rawValue] = nil
        if save(snap), snap.phase == .restoring, snap.pending?.isEmpty == true { finishRecovery() }
    }

    private func applyAndVerify(_ snap: TheaterModeSnapshot) {
        generation += 1
        verifying = true
        environment.syncStatesBeforeCapture()
        for item in TheaterSetting.allCases where snap.pending?.contains(item) == true {
            guard snapshot?.pending?.contains(item) == true else { continue }
            // A previous process may have released its power assertion without
            // clearing its unlimited preference. Always reconcile both together.
            if item == .awake || !matches(item, snap) { apply(item, snap) }
        }
        verify(generation, attempt: 0)
    }

    private func apply(_ item: TheaterSetting, _ snap: TheaterModeSnapshot) {
        let restoring = snap.phase == .restoring
        switch item {
        case .awake:
            environment.applyKeepAwake(
                enabled: !restoring || snap.awakeEnabled,
                preset: restoring ? snap.awakeDurationPreset : nil,
                activeDuration: restoring && snap.awakeEnabled ? snap.awakeRemainingSeconds.map { max(60, $0) } : nil
            )
        case .appearance:
            guard environment.automaticAppearance != nil else { return }
            if restoring && snap.automaticAppearance == true {
                environment.restoreAutomaticAppearance()
            } else {
                environment.setSystemDarkMode(restoring ? snap.systemDarkMode : true)
            }
        case .trueTone:
            if environment.trueToneStatus().canToggle { environment.setTrueTone(restoring) }
        case .autoBrightness:
            if sameDisplay(snap) && environment.autoBrightnessStatus().canToggle {
                environment.setAutoBrightness(restoring)
            }
        case .nightShift:
            if environment.nightShiftStatus().canToggle { environment.setNightShift(restoring) }
        case .keyboard:
            guard environment.keyboardBacklightStatus().supported else { return }
            if restoring && snap.keyboardAutoEnabled {
                guard environment.keyboardBacklightStatus().autoBrightnessSupported else { return }
                if snap.keyboardBrightness > 0.001 { environment.setKeyboardBrightness(snap.keyboardBrightness) }
                environment.setKeyboardAutoBrightness(true)
            } else {
                if environment.keyboardBacklightStatus().autoBrightnessEnabled {
                    environment.setKeyboardAutoBrightness(false)
                    guard !environment.keyboardBacklightStatus().autoBrightnessEnabled else { return }
                }
                environment.setKeyboardBrightness(restoring ? snap.keyboardBrightness : 0)
            }
        case .menuBar:
            if let mode = MenuBarVisibilityMode(rawValue: snap.menuBarVisibilityRawValue) {
                environment.setMenuBarVisibility(restoring ? mode : .fullScreenOnly)
            }
        }
    }

    private func sameDisplay(_ snap: TheaterModeSnapshot) -> Bool {
        guard let key = environment.autoBrightnessDisplayKey else { return false }
        return snap.autoBrightnessDisplayKey == key || (snap.source == nil && snap.autoBrightnessDisplayKey == nil && key.hasPrefix("builtin-"))
    }

    private func matches(_ item: TheaterSetting, _ snap: TheaterModeSnapshot) -> Bool {
        let restoring = snap.phase == .restoring
        switch item {
        case .awake:
            let actual = environment.keepAwakeSnapshot()
            if !restoring { return actual.enabled && actual.remaining == nil }
            guard actual.enabled == snap.awakeEnabled, actual.preset == snap.awakeDurationPreset else { return false }
            if let remaining = snap.awakeRemainingSeconds, let current = actual.remaining {
                return abs(current - max(60, remaining)) < 3
            }
            return actual.remaining == nil && snap.awakeRemainingSeconds == nil
        case .appearance:
            guard !environment.appearanceSwitching, let automatic = environment.automaticAppearance else { return false }
            if restoring && snap.automaticAppearance == true { return automatic }
            return !automatic && environment.isSystemDarkMode() == (restoring ? snap.systemDarkMode : true)
        case .trueTone, .autoBrightness, .nightShift:
            let status: DisplayFeatureStatus
            if item == .autoBrightness {
                guard sameDisplay(snap) else { return false }
                status = environment.autoBrightnessStatus()
            } else {
                status = item == .trueTone ? environment.trueToneStatus() : environment.nightShiftStatus()
            }
            return status.canToggle && status.enabled == restoring
        case .keyboard:
            let keyboard = environment.keyboardBacklightStatus()
            guard keyboard.supported else { return false }
            if restoring && snap.keyboardAutoEnabled { return keyboard.autoBrightnessEnabled }
            return !keyboard.autoBrightnessEnabled && abs(keyboard.brightness - (restoring ? snap.keyboardBrightness : 0)) < 0.005
        case .menuBar:
            let mode = restoring ? MenuBarVisibilityMode(rawValue: snap.menuBarVisibilityRawValue) : .fullScreenOnly
            return environment.menuBarVisibilityMode() == mode
        }
    }

    // Deferred writes (appearance, keyboard and the menu popover) must settle before
    // acknowledging them. Only re-read on a timer, never replay stale writes.
    private func verify(_ token: Int, attempt: Int) {
        guard token == generation, var snap = snapshot, let items = snap.pending else { return }
        environment.syncStatesBeforeCapture()
        let restoring = snap.phase == .restoring
        let outstanding = items.filter { !matches($0, snap) }
        if restoring {
            snap.pending = outstanding
            if outstanding.isEmpty { finishRecovery(); return }
            snap.failures = Dictionary(uniqueKeysWithValues: outstanding.map {
                ($0.rawValue, reason($0, snap))
            })
            save(snap)
        }
        let delays: [TimeInterval] = [0.2, 0.5, 1.0]
        if !outstanding.isEmpty && attempt < delays.count {
            DispatchQueue.main.asyncAfter(deadline: .now() + delays[attempt]) { [weak self] in
                self?.verify(token, attempt: attempt + 1)
            }
            return
        }
        verifying = false
        let names = TheaterSetting.allCases.filter { outstanding.contains($0) }.map(\.title).joined(separator: "、")
        if restoring {
            onChange?(false)
            onNotice?("尚未恢复\(names)，已保留快照。设备可用后再点一次观影开关即可重试。")
        } else {
            // Drop failed writes only when we can positively identify the original
            // state. An unavailable device or an in-flight write still needs recovery.
            var original = snap
            original.phase = .restoring
            for item in outstanding where matches(item, original) { snap.pending?.remove(item) }
            snap.phase = .active
            save(snap)
            onChange?(true)
            var warnings: [String] = []
            if !names.isEmpty { warnings.append("未能确认\(names)已切换。") }
            if snap.automaticAppearance == nil { warnings.append("未能读取系统外观策略，已保留当前外观。") }
            if !warnings.isEmpty { onNotice?(warnings.joined()) }
        }
    }

    private func reason(_ item: TheaterSetting, _ snap: TheaterModeSnapshot) -> String {
        switch item {
        case .autoBrightness where !sameDisplay(snap): return "原显示器当前不可用"
        case .appearance where environment.appearanceSwitching: return "系统仍在切换外观"
        case .keyboard where !environment.keyboardBacklightStatus().supported: return "键盘当前不可用"
        default: return "系统未确认原设置已恢复"
        }
    }

    private func finishRecovery() {
        generation += 1
        verifying = false
        snapshot = nil
        defaults.removeObject(forKey: Self.snapshotDefaultsKey)
        onChange?(false)
    }
}
