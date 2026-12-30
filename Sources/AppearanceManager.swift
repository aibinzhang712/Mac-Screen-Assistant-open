import Cocoa

enum AppAppearanceMode: Equatable {
    case system

    var windowAppearance: NSAppearance? { nil }

    func resolvesToDark(systemIsDark: Bool) -> Bool { systemIsDark }

    static func migrateLegacyPreference(in defaults: UserDefaults = .standard) {
        if defaults.object(forKey: "windowAppearance") != nil {
            defaults.removeObject(forKey: "windowAppearance")
        }
    }
}

enum SystemDarkModeError: LocalizedError, Equatable {
    case automationPermissionDenied
    case executionFailed(String)

    var errorDescription: String? {
        switch self {
        case .automationPermissionDenied:
            return "请在系统设置的“隐私与安全 → 自动化”中，允许“屏幕助手”控制“System Events”，即可切换系统深色模式。"
        case .executionFailed(let detail):
            return detail.isEmpty ? "系统未能切换深色模式，请稍后重试。" : "系统未能切换深色模式：\(detail)"
        }
    }

    static func classify(exitCode: Int32, stderr: String) -> SystemDarkModeError {
        let trimmed = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.contains("-1743")
            || trimmed.range(of: "not authorized", options: .caseInsensitive) != nil
            || trimmed.contains("不允许发送 Apple 事件")
            || trimmed.contains("未被授权") {
            return .automationPermissionDenied
        }
        return .executionFailed(trimmed)
    }
}

private final class SkyLightThemeBridge {
    static let shared = SkyLightThemeBridge()

    private typealias GetThemeFn = @convention(c) () -> UInt32
    private typealias SetThemeFn = @convention(c) (UInt32) -> Void
    private typealias GetAutoFn = @convention(c) () -> Bool
    private typealias SetAutoFn = @convention(c) (Bool) -> Void

    private let getThemeFn: GetThemeFn?
    private let setThemeFn: SetThemeFn?
    private let getAutoFn: GetAutoFn?
    private let setAutoFn: SetAutoFn?

    private init() {
        if let handle = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY) {
            getThemeFn = dlsym(handle, "SLSGetAppearanceThemeLegacy").map { unsafeBitCast($0, to: GetThemeFn.self) }
            setThemeFn = dlsym(handle, "SLSSetAppearanceThemeLegacy").map { unsafeBitCast($0, to: SetThemeFn.self) }
            getAutoFn = dlsym(handle, "SLSGetAppearanceThemeSwitchesAutomatically").map { unsafeBitCast($0, to: GetAutoFn.self) }
            setAutoFn = dlsym(handle, "SLSSetAppearanceThemeSwitchesAutomatically").map { unsafeBitCast($0, to: SetAutoFn.self) }
        } else {
            getThemeFn = nil
            setThemeFn = nil
            getAutoFn = nil
            setAutoFn = nil
        }
    }

    var isAvailable: Bool {
        getThemeFn != nil && setThemeFn != nil
    }

    func getDarkMode() -> Bool? {
        getThemeFn.map { $0() == 1 }
    }

    var automaticAppearance: Bool? {
        // Never disable a preference that we cannot reliably read and restore.
        guard setAutoFn != nil, let getAutoFn else { return nil }
        return getAutoFn()
    }

    func restoreAutomaticAppearance() {
        guard automaticAppearance == false else { return }
        setAutoFn?(true)
    }

    func applyDarkMode(_ enabled: Bool) -> Bool {
        guard let setThemeFn else { return false }
        if getAutoFn?() == true {
            setAutoFn?(false)
        }
        setThemeFn(enabled ? 1 : 0)
        return true
    }
}

final class SystemDarkModeController {
    typealias Reader = () -> Bool
    typealias Executor = (_ enabled: Bool, _ completion: @escaping (Result<Void, SystemDarkModeError>) -> Void) -> Void

    private static let queue = DispatchQueue(label: "com.local.nativebrightness.system-dark-mode", qos: .userInitiated)
    private static let themeChangedNotification = Notification.Name("AppleInterfaceThemeChangedNotification")

    private let reader: Reader
    private let executor: Executor
    private var distributedObserver: NSObjectProtocol?
    private var effectiveAppearanceObservation: NSKeyValueObservation?
    private var restoreAutomaticWhenSettled = false
    private var pendingTarget: Bool?

    private(set) var isDark: Bool
    private(set) var isSwitching = false

    var onChange: ((Bool) -> Void)?
    var onSwitchingChange: ((Bool) -> Void)?
    var onError: ((SystemDarkModeError) -> Void)?

    init(
        reader: @escaping Reader = SystemDarkModeController.readSystemDarkModeFromPreferences,
        executor: @escaping Executor = SystemDarkModeController.defaultExecutor,
        observeSystemNotifications: Bool = true
    ) {
        self.reader = reader
        self.executor = executor
        self.isDark = reader()

        if observeSystemNotifications {
            distributedObserver = DistributedNotificationCenter.default().addObserver(
                forName: Self.themeChangedNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.syncFromSystem()
            }
        }
    }

    static func readSystemDarkModeFromPreferences() -> Bool {
        if let skyLightDark = SkyLightThemeBridge.shared.getDarkMode() {
            return skyLightDark
        }
        CFPreferencesAppSynchronize(kCFPreferencesAnyApplication)
        let value = CFPreferencesCopyAppValue("AppleInterfaceStyle" as CFString, kCFPreferencesAnyApplication)
        return (value as? String)?.caseInsensitiveCompare("Dark") == .orderedSame
    }

    static func defaultExecutor(enabled: Bool, completion: @escaping (Result<Void, SystemDarkModeError>) -> Void) {
        guard SkyLightThemeBridge.shared.isAvailable else {
            fallbackOsascriptExecutor(enabled: enabled, completion: completion)
            return
        }

        Self.queue.async {
            guard SkyLightThemeBridge.shared.applyDarkMode(enabled) else {
                fallbackOsascriptExecutor(enabled: enabled, completion: completion)
                return
            }

            let start = DispatchTime.now()
            let minSettleSeconds = 0.16
            let retryThresholdSeconds = 0.20
            let maxWaitSeconds = 0.32
            let pollIntervalSeconds = 0.025

            func schedulePoll(retried: Bool) {
                Self.queue.asyncAfter(deadline: .now() + pollIntervalSeconds) {
                    let elapsed = Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000_000.0
                    let settled = (SkyLightThemeBridge.shared.getDarkMode() == enabled)

                    if settled && elapsed >= minSettleSeconds {
                        DispatchQueue.main.async {
                            completion(.success(()))
                        }
                        return
                    }

                    if !retried && !settled && elapsed >= retryThresholdSeconds {
                        _ = SkyLightThemeBridge.shared.applyDarkMode(enabled)
                        schedulePoll(retried: true)
                        return
                    }

                    if elapsed >= maxWaitSeconds {
                        if settled {
                            DispatchQueue.main.async {
                                completion(.success(()))
                            }
                        } else {
                            fallbackOsascriptExecutor(enabled: enabled, completion: completion)
                        }
                        return
                    }

                    schedulePoll(retried: retried)
                }
            }

            schedulePoll(retried: false)
        }
    }

    private static func fallbackOsascriptExecutor(enabled: Bool, completion: @escaping (Result<Void, SystemDarkModeError>) -> Void) {
        queue.async {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = [
                "-e",
                "tell application id \"com.apple.systemevents\" to tell appearance preferences to set dark mode to \(enabled ? "true" : "false")"
            ]
            process.standardOutput = FileHandle.nullDevice
            let stderrPipe = Pipe()
            process.standardError = stderrPipe

            do {
                try process.run()
                let errorData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()

                let result: Result<Void, SystemDarkModeError>
                if process.terminationStatus == 0 {
                    result = .success(())
                } else {
                    let stderr = String(data: errorData, encoding: .utf8) ?? ""
                    result = .failure(SystemDarkModeError.classify(exitCode: process.terminationStatus, stderr: stderr))
                }
                DispatchQueue.main.async {
                    completion(result)
                }
            } catch {
                DispatchQueue.main.async {
                    completion(.failure(.executionFailed(error.localizedDescription)))
                }
            }
        }
    }

    func startObservingAppAppearance(_ app: NSApplication) {
        effectiveAppearanceObservation?.invalidate()
        effectiveAppearanceObservation = app.observe(\.effectiveAppearance, options: [.new]) { [weak self] _, _ in
            DispatchQueue.main.async {
                self?.syncFromSystem()
            }
        }
    }

    func syncFromSystem() {
        guard !isSwitching else { return }
        let current = reader()
        if current != isDark {
            isDark = current
            onChange?(current)
        }
    }

    var automaticAppearance: Bool? {
        SkyLightThemeBridge.shared.automaticAppearance
    }

    func restoreAutomaticAppearance() {
        if isSwitching {
            pendingTarget = nil
            restoreAutomaticWhenSettled = true
            return
        }
        SkyLightThemeBridge.shared.restoreAutomaticAppearance()
        syncFromSystem()
    }

    func setDarkMode(_ enabled: Bool) {
        restoreAutomaticWhenSettled = false
        isDark = enabled
        onChange?(enabled)

        if isSwitching {
            pendingTarget = enabled
            return
        }
        executeSwitch(to: enabled)
    }

    private func executeSwitch(to target: Bool) {
        let wasSwitching = isSwitching
        isSwitching = true
        pendingTarget = nil
        if !wasSwitching {
            onSwitchingChange?(true)
        }

        executor(target) { [weak self] result in
            let finish = {
                guard let self else { return }
                if let next = self.pendingTarget {
                    self.pendingTarget = nil
                    let shouldRetrySameTarget: Bool
                    if case .failure = result, next == target {
                        shouldRetrySameTarget = true
                    } else {
                        shouldRetrySameTarget = false
                    }
                    if next != target || shouldRetrySameTarget {
                        self.executeSwitch(to: next)
                        return
                    }
                }

                self.isSwitching = false
                self.onSwitchingChange?(false)
                if self.restoreAutomaticWhenSettled {
                    self.restoreAutomaticWhenSettled = false
                    self.restoreAutomaticAppearance()
                    return
                }

                if case .failure(let error) = result {
                    let actual = self.reader()
                    self.isDark = actual
                    self.onChange?(actual)
                    self.onError?(error)
                }
            }

            if Thread.isMainThread {
                finish()
            } else {
                DispatchQueue.main.async(execute: finish)
            }
        }
    }

    deinit {
        if let distributedObserver {
            DistributedNotificationCenter.default().removeObserver(distributedObserver)
        }
        effectiveAppearanceObservation?.invalidate()
    }
}
