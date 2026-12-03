import Cocoa

func check(_ condition: Bool, _ message: String = "Assertion failed") {
    precondition(condition, message)
}

// 1. AppAppearanceMode persistence, legacy migration, and resolution
let suiteName = "com.local.nativebrightness.appearance-tests.\(UUID().uuidString)"
guard let defaults = UserDefaults(suiteName: suiteName) else {
    fatalError("Unable to create isolated UserDefaults suite")
}
defer { defaults.removePersistentDomain(forName: suiteName) }

check(AppAppearanceMode.load(from: defaults) == .system, "Missing preference should default to .system")

defaults.set("light", forKey: AppAppearanceMode.defaultsKey)
check(AppAppearanceMode.load(from: defaults) == .light, "Legacy light value should load as .light")

defaults.set("dark", forKey: AppAppearanceMode.defaultsKey)
check(AppAppearanceMode.load(from: defaults) == .dark, "Legacy dark value should load as .dark")

defaults.set("unexpected-value", forKey: AppAppearanceMode.defaultsKey)
check(AppAppearanceMode.load(from: defaults) == .system, "Unknown value should fall back to .system")

for mode in AppAppearanceMode.allCases {
    mode.save(to: defaults)
    check(AppAppearanceMode.load(from: defaults) == mode, "Round-trip persistence failed for \(mode)")
}

check(!AppAppearanceMode.light.resolvesToDark(systemIsDark: false))
check(!AppAppearanceMode.light.resolvesToDark(systemIsDark: true))
check(!AppAppearanceMode.system.resolvesToDark(systemIsDark: false))
check(AppAppearanceMode.system.resolvesToDark(systemIsDark: true))
check(AppAppearanceMode.dark.resolvesToDark(systemIsDark: false))
check(AppAppearanceMode.dark.resolvesToDark(systemIsDark: true))

check(AppAppearanceMode.system.windowAppearance == nil)
check(AppAppearanceMode.light.windowAppearance?.name == .aqua)
check(AppAppearanceMode.dark.windowAppearance?.name == .darkAqua)

// 2. SystemDarkModeError classification
check(
    SystemDarkModeError.classify(exitCode: 1, stderr: "execution error: Not authorized to send Apple events to System Events. (-1743)")
        == .automationPermissionDenied
)
check(
    SystemDarkModeError.classify(exitCode: 1, stderr: "NOT AUTHORIZED to perform action")
        == .automationPermissionDenied
)
check(
    SystemDarkModeError.classify(exitCode: 1, stderr: "不允许发送 Apple 事件到 System Events。")
        == .automationPermissionDenied
)
check(
    SystemDarkModeError.classify(exitCode: 1, stderr: "应用程序未被授权控制 System Events")
        == .automationPermissionDenied
)
check(
    SystemDarkModeError.classify(exitCode: 1, stderr: "  System Events timeout  \n")
        == .executionFailed("System Events timeout")
)
check(
    SystemDarkModeError.classify(exitCode: 2, stderr: "   ")
        == .executionFailed("")
)

// 3. SystemDarkModeController: initial sync, optimistic update, external sync, rapid coalescing, and rollback
do {
    var systemDark = true
    let controller = SystemDarkModeController(
        reader: { systemDark },
        executor: { _, completion in completion(.success(())) },
        observeSystemNotifications: false
    )
    check(controller.isDark == true, "Initial state should reflect reader")

    var observedChanges: [Bool] = []
    controller.onChange = { observedChanges.append($0) }
    systemDark = false
    controller.syncFromSystem()
    check(controller.isDark == false)
    check(observedChanges == [false])
}

// Optimistic update, isSwitching lifecycle, and ignoring mid-flight external sync
do {
    var systemDark = false
    var pendingCompletion: ((Result<Void, SystemDarkModeError>) -> Void)?
    let controller = SystemDarkModeController(
        reader: { systemDark },
        executor: { _, completion in pendingCompletion = completion },
        observeSystemNotifications: false
    )

    var changes: [Bool] = []
    var switchingStates: [Bool] = []
    controller.onChange = { changes.append($0) }
    controller.onSwitchingChange = { switchingStates.append($0) }

    controller.setDarkMode(true)
    check(controller.isDark == true, "Optimistic update should apply immediately")
    check(controller.isSwitching == true)
    check(changes == [true])
    check(switchingStates == [true])

    // Mid-flight sync should be ignored while switching
    systemDark = false
    controller.syncFromSystem()
    check(controller.isDark == true, "syncFromSystem must be ignored while switching")

    systemDark = true
    pendingCompletion?(.success(()))
    check(controller.isSwitching == false)
    check(controller.isDark == true)
    check(switchingStates == [true, false])
}

// Rapid double-toggle (false -> true -> false): executes [true, false] sequentially, ends false
do {
    var systemDark = false
    var executedTargets: [Bool] = []
    var completions: [(Result<Void, SystemDarkModeError>) -> Void] = []
    let controller = SystemDarkModeController(
        reader: { systemDark },
        executor: { target, completion in
            executedTargets.append(target)
            completions.append(completion)
        },
        observeSystemNotifications: false
    )

    controller.setDarkMode(true)
    controller.setDarkMode(false)
    check(controller.isDark == false)
    check(executedTargets == [true], "Second toggle should queue behind first in-flight switch")

    systemDark = true
    completions.removeFirst()(.success(()))
    check(controller.isSwitching == true, "Controller should stay switching while queued target runs")
    check(executedTargets == [true, false])

    systemDark = false
    completions.removeFirst()(.success(()))
    check(controller.isSwitching == false)
    check(controller.isDark == false)
}

// Rapid triple-toggle (false -> true -> false -> true): coalesces matching target, executes [true] once, ends true
do {
    var systemDark = false
    var executedTargets: [Bool] = []
    var completions: [(Result<Void, SystemDarkModeError>) -> Void] = []
    let controller = SystemDarkModeController(
        reader: { systemDark },
        executor: { target, completion in
            executedTargets.append(target)
            completions.append(completion)
        },
        observeSystemNotifications: false
    )

    controller.setDarkMode(true)
    controller.setDarkMode(false)
    controller.setDarkMode(true)
    check(controller.isDark == true)
    check(executedTargets == [true])

    systemDark = true
    completions.removeFirst()(.success(()))
    check(executedTargets == [true], "Coalesced final target matching in-flight target must not re-execute")
    check(controller.isSwitching == false)
    check(controller.isDark == true)
}

// Failure rollback (automationPermissionDenied): reverts isDark to reader truth, resets isSwitching, delivers error
do {
    let systemDark = false
    var changes: [Bool] = []
    var switchingStates: [Bool] = []
    var errors: [SystemDarkModeError] = []
    var pendingCompletion: ((Result<Void, SystemDarkModeError>) -> Void)?

    let controller = SystemDarkModeController(
        reader: { systemDark },
        executor: { _, completion in pendingCompletion = completion },
        observeSystemNotifications: false
    )
    controller.onChange = { changes.append($0) }
    controller.onSwitchingChange = { switchingStates.append($0) }
    controller.onError = { errors.append($0) }

    controller.setDarkMode(true)
    check(controller.isDark == true)

    pendingCompletion?(.failure(.automationPermissionDenied))
    check(controller.isSwitching == false)
    check(controller.isDark == false, "Failure should roll back to actual system appearance")
    check(changes == [true, false])
    check(switchingStates == [true, false])
    check(errors == [.automationPermissionDenied])
}

// Turn-off Dark Mode (true -> false): ignores stale true sync mid-flight and settles on false
do {
    var systemDark = true
    var pendingCompletion: ((Result<Void, SystemDarkModeError>) -> Void)?
    let controller = SystemDarkModeController(
        reader: { systemDark },
        executor: { _, completion in pendingCompletion = completion },
        observeSystemNotifications: false
    )
    check(controller.isDark == true)

    var changes: [Bool] = []
    var switchingStates: [Bool] = []
    controller.onChange = { changes.append($0) }
    controller.onSwitchingChange = { switchingStates.append($0) }

    controller.setDarkMode(false)
    check(controller.isDark == false, "Turning Dark Mode off should optimistically update to false")
    check(controller.isSwitching == true)
    check(changes == [false])
    check(switchingStates == [true])

    // Late notification still reporting Dark (SLS: 1) before WindowServer settles must be ignored
    systemDark = true
    controller.syncFromSystem()
    check(controller.isDark == false, "Stale true sync during turn-off must not revert isDark back to true")

    systemDark = false
    pendingCompletion?(.success(()))
    check(controller.isSwitching == false)
    check(controller.isDark == false)
    check(switchingStates == [true, false])
}

// Rapid toggle starting from Dark (true -> false -> true -> false): executes [false, true, false] and ends false
do {
    var systemDark = true
    var executedTargets: [Bool] = []
    var completions: [(Result<Void, SystemDarkModeError>) -> Void] = []
    let controller = SystemDarkModeController(
        reader: { systemDark },
        executor: { target, completion in
            executedTargets.append(target)
            completions.append(completion)
        },
        observeSystemNotifications: false
    )

    controller.setDarkMode(false)
    controller.setDarkMode(true)
    controller.setDarkMode(false)
    check(controller.isDark == false)
    check(executedTargets == [false], "Only initial target false should start immediately while queued flips coalesce")

    systemDark = false
    completions.removeFirst()(.success(()))
    check(controller.isSwitching == false, "Coalesced final target matching in-flight false must not re-execute")
    check(controller.isDark == false)
    check(executedTargets == [false])
}

// Turn-off failure rollback (true -> false fails): reverts isDark to true and delivers error
do {
    let systemDark = true
    var changes: [Bool] = []
    var errors: [SystemDarkModeError] = []
    var pendingCompletion: ((Result<Void, SystemDarkModeError>) -> Void)?
    let controller = SystemDarkModeController(
        reader: { systemDark },
        executor: { _, completion in pendingCompletion = completion },
        observeSystemNotifications: false
    )
    controller.onChange = { changes.append($0) }
    controller.onError = { errors.append($0) }

    controller.setDarkMode(false)
    check(controller.isDark == false)

    pendingCompletion?(.failure(.executionFailed("turn-off failed")))
    check(controller.isSwitching == false)
    check(controller.isDark == true, "Failed turn-off should roll back to actual Dark state")
    check(changes == [false, true])
    check(errors == [.executionFailed("turn-off failed")])
}

print("PASS: appearance persistence, error classification, optimistic sync, coalescing, and rollback verified")
