import Cocoa
import ApplicationServices

enum MediaPlayerMatcher {
    static let knownBundleIDs: Set<String> = [
        // Apple & International
        "com.apple.tv",
        "com.apple.quicktimeplayerx",
        "com.colliderli.iina",
        "com.firecore.infuse",
        "org.videolan.vlc",
        "com.movist.movistpro",
        "com.movist.movist",
        "io.mpv",
        "tv.plex.player.macos",
        "tv.plex.desktop",
        "com.oka.vidhub",
        "com.iuuapp.senplayer",
        "com.mac.omniplayer",
        "com.eltima.elmedia6",
        "org.xbmc.kodi",
        "org.jellyfin.jellyfinmediaplayer",
        // Chinese Mainstream Players
        "com.tencent.tenvideo",
        "com.iqiyi.player",
        "com.qiyi.iyi",
        "com.youku.mac",
        "tv.danmaku.bili",
        "com.bilibili.bilibilipc",
        "com.hunantv.osx.imgotv",
        "com.mgtv.pc",
        "com.netease.cloudmusic.filmly"
    ]

    static let knownAppNames: Set<String> = [
        "tv",
        "apple tv",
        "quicktime player",
        "iina",
        "infuse",
        "vlc",
        "movist pro",
        "movist",
        "mpv",
        "vidhub",
        "senplayer",
        "omniplayer",
        "elmedia player",
        "kodi",
        "jellyfin media player",
        "plex",
        "腾讯视频",
        "qqlive",
        "爱奇艺",
        "iqiyi",
        "优酷",
        "youku",
        "哔哩哔哩",
        "bilibili",
        "芒果tv",
        "mangotv",
        "网易爆米花",
        "filmly"
    ]

    static func isKnownMediaPlayer(
        bundleIdentifier: String?,
        localizedName: String?,
        executableName: String? = nil
    ) -> Bool {
        if let bundleID = bundleIdentifier?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
           !bundleID.isEmpty,
           knownBundleIDs.contains(bundleID) {
            return true
        }
        if let name = normalizedName(localizedName), knownAppNames.contains(name) {
            return true
        }
        if let exec = normalizedName(executableName), knownAppNames.contains(exec) {
            return true
        }
        return false
    }

    private static func normalizedName(_ raw: String?) -> String? {
        guard var trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !trimmed.isEmpty else {
            return nil
        }
        if trimmed.hasSuffix(".app") {
            trimmed.removeLast(4)
        }
        return trimmed
    }
}

struct PlayerFullScreenSnapshot: Equatable {
    let runningPlayerPIDs: Set<pid_t>
    let fullScreenPlayerPIDs: Set<pid_t>

    var hasRunningPlayers: Bool { !runningPlayerPIDs.isEmpty }
    var anyPlayerInFullScreen: Bool { !fullScreenPlayerPIDs.isEmpty }
}

struct PlayerSession: Hashable, Codable {
    let pid: pid_t
    let bundleID: String
    // Processes without a launch date can participate until this app quits,
    // but cannot prove their identity after a relaunch.
    let launchedAt: Date?

    static func matching(_ app: NSRunningApplication) -> PlayerSession? {
        guard !app.isTerminated, app.processIdentifier > 0,
              MediaPlayerMatcher.isKnownMediaPlayer(
                bundleIdentifier: app.bundleIdentifier,
                localizedName: app.localizedName,
                executableName: app.executableURL?.lastPathComponent
              ) else { return nil }
        return PlayerSession(pid: app.processIdentifier,
                             bundleID: app.bundleIdentifier ?? app.executableURL?.lastPathComponent ?? "",
                             launchedAt: app.launchDate)
    }
}

enum PlayerWorkspaceEvent {
    case launched(PlayerSession)
    case terminated(pid_t)
    case activated(pid_t)
    case changedSpace
    case woke
}

// The monitor owns query identity on main. The worker only needs a thread-safe
// cancellation flag between individual synchronous AX and CG calls.
final class PlayerWindowQuery: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false

    var isCancelled: Bool { lock.withLock { cancelled } }
    func cancel() { lock.withLock { cancelled = true } }
}

protocol PlayerFullScreenDetecting: AnyObject {
    func runningSessions() -> Set<PlayerSession>
    func fetchFullScreenPIDs(for candidates: Set<PlayerSession>, query: PlayerWindowQuery,
                             completion: @escaping (Set<pid_t>) -> Void)
}

final class SystemPlayerFullScreenDetector: PlayerFullScreenDetecting {
    private static let fullScreenAttribute = "AXFullScreen" as CFString
    private let queue = DispatchQueue(label: "com.local.nativebrightness.player-windows", qos: .utility)

    private struct Screen {
        let frame: CGRect
        let visibleFrame: CGRect
        let topInset: CGFloat
    }

    func runningSessions() -> Set<PlayerSession> {
        Set(NSWorkspace.shared.runningApplications.compactMap(PlayerSession.matching))
    }

    func fetchFullScreenPIDs(for candidates: Set<PlayerSession>, query: PlayerWindowQuery,
                             completion: @escaping (Set<pid_t>) -> Void) {
        guard !candidates.isEmpty else { completion([]); return }
        queue.async {
            guard !query.isCancelled else { return }
            let trusted = AXIsProcessTrusted()
            var confirmed: Set<pid_t> = []
            var fallback: Set<pid_t> = []
            for player in candidates {
                guard !query.isCancelled else { return }
                let value = trusted ? Self.hasAXFullScreenWindow(pid: player.pid, query: query) : nil
                if value == true {
                    confirmed.insert(player.pid)
                } else if value == nil || ["io.mpv", "org.videolan.vlc"].contains(player.bundleID.lowercased()) {
                    fallback.insert(player.pid)
                }
            }
            let matches = confirmed
            let unresolved = fallback
            DispatchQueue.main.async {
                guard !query.isCancelled else { return }
                guard !unresolved.isEmpty else { completion(matches); return }
                // Query AppKit screen geometry only when AX could not decide.
                let screens = Self.screenFrames()
                self.queue.async {
                    guard !query.isCancelled else { return }
                    let extra = Self.fullScreenCGWindowPIDs(for: unresolved, screens: screens, query: query)
                    DispatchQueue.main.async { completion(matches.union(extra)) }
                }
            }
        }
    }

    private static func screenFrames() -> [Screen] {
        let screens = NSScreen.screens
        let top = screens.first?.frame.maxY ?? 0
        func flipped(_ frame: CGRect) -> CGRect {
            CGRect(x: frame.minX, y: top - frame.maxY, width: frame.width, height: frame.height)
        }
        return screens.map {
            Screen(frame: flipped($0.frame), visibleFrame: flipped($0.visibleFrame), topInset: $0.safeAreaInsets.top)
        }
    }

    private static func hasAXFullScreenWindow(pid: pid_t, query: PlayerWindowQuery) -> Bool? {
        let appElement = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appElement, 0.25)
        var windowsRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windowsRef) == .success,
              let windows = windowsRef as? [AXUIElement] else { return nil }
        var known: Bool?
        for window in windows {
            guard !query.isCancelled else { return nil }
            AXUIElementSetMessagingTimeout(window, 0.20)
            var fullScreenRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(window, fullScreenAttribute, &fullScreenRef) == .success,
               let full = fullScreenRef as? Bool {
                if full { return true }
                known = false
            }
        }
        return known
    }

    private static func fullScreenCGWindowPIDs(for matchingPIDs: Set<pid_t>, screens: [Screen],
                                              query: PlayerWindowQuery) -> Set<pid_t> {
        guard let windowList = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else {
            return []
        }

        guard !query.isCancelled else { return [] }
        var hitPIDs: Set<pid_t> = []
        for info in windowList {
            guard let pidNum = info[kCGWindowOwnerPID as String] as? NSNumber else {
                continue
            }
            let pid = pid_t(pidNum.int32Value)
            guard matchingPIDs.contains(pid), !hitPIDs.contains(pid),
                  let layer = (info[kCGWindowLayer as String] as? NSNumber)?.intValue,
                  layer == 0,
                  let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict) else {
                continue
            }

            for screen in screens {
                // Ordinary maximization matches the usable frame. A borderless
                // player can still use every pixel outside that frame.
                let usable = screen.visibleFrame
                if usable != screen.frame && abs(bounds.minX - usable.minX) <= 1 &&
                    abs(bounds.minY - usable.minY) <= 1 && abs(bounds.width - usable.width) <= 1 &&
                    abs(bounds.height - usable.height) <= 1 { continue }
                let widthMatch = abs(bounds.width - screen.frame.width) <= 2
                    && abs(bounds.minX - screen.frame.minX) <= 2
                guard widthMatch else { continue }

                let fullHeightMatch = abs(bounds.height - screen.frame.height) <= 2
                    && abs(bounds.minY - screen.frame.minY) <= 2
                let notchHeightMatch = screen.topInset > 0
                    && abs(bounds.height - (screen.frame.height - screen.topInset)) <= 2
                    && abs(bounds.minY - (screen.frame.minY + screen.topInset)) <= 2

                if fullHeightMatch || notchHeightMatch {
                    hitPIDs.insert(pid)
                    if hitPIDs.count == matchingPIDs.count { return hitPIDs }
                    break
                }
            }
        }
        return hitPIDs
    }
}

final class PlayerFullScreenCoordinator {
    var isAutoTriggerEnabled: Bool {
        didSet {
            if !isAutoTriggerEnabled {
                reset()
            }
        }
    }

    private(set) var autoActivatedTheater = false
    private(set) var trackedSessionPIDs: Set<pid_t> = []
    private(set) var suppressedPlayerPIDs: Set<pid_t> = []

    init(isAutoTriggerEnabled: Bool = true) {
        self.isAutoTriggerEnabled = isAutoTriggerEnabled
    }

    func reset() {
        autoActivatedTheater = false
        trackedSessionPIDs.removeAll()
        suppressedPlayerPIDs.removeAll()
    }

    func resume(tracked: Set<pid_t>) {
        guard isAutoTriggerEnabled, !tracked.isEmpty else { return }
        trackedSessionPIDs = tracked
        autoActivatedTheater = true
    }

    func forgetProcess(_ pid: pid_t) {
        trackedSessionPIDs.remove(pid)
        suppressedPlayerPIDs.remove(pid)
    }

    func beginManualTurnOff() {
        suppressedPlayerPIDs.formUnion(trackedSessionPIDs)
        trackedSessionPIDs.removeAll()
        autoActivatedTheater = false
    }

    func recordManualTurnOff(snapshot: PlayerFullScreenSnapshot) {
        guard isAutoTriggerEnabled else {
            reset()
            return
        }
        beginManualTurnOff()
        suppressedPlayerPIDs.formUnion(snapshot.fullScreenPlayerPIDs)
        suppressedPlayerPIDs.formIntersection(snapshot.runningPlayerPIDs)
    }

    func evaluate(snapshot: PlayerFullScreenSnapshot, isTheaterModeActive: Bool) -> Bool? {
        guard isAutoTriggerEnabled else {
            reset()
            return nil
        }

        // Clear suppression records once those player processes have exited.
        suppressedPlayerPIDs.formIntersection(snapshot.runningPlayerPIDs)

        if autoActivatedTheater {
            if !isTheaterModeActive {
                recordManualTurnOff(snapshot: snapshot)
                return nil
            }

            let eligibleFullScreen = snapshot.fullScreenPlayerPIDs.subtracting(suppressedPlayerPIDs)
            trackedSessionPIDs.formIntersection(snapshot.runningPlayerPIDs)
            trackedSessionPIDs.formUnion(eligibleFullScreen)

            let trackedStillRunning = !trackedSessionPIDs.isDisjoint(with: snapshot.runningPlayerPIDs)
            if trackedStillRunning {
                // Keep Theater Mode steady across app switches, Spaces, and windowed browsing
                // until the player process itself terminates.
                return nil
            }

            trackedSessionPIDs.removeAll()
            autoActivatedTheater = false
            return false
        }

        let eligibleFullScreen = snapshot.fullScreenPlayerPIDs.subtracting(suppressedPlayerPIDs)
        if !eligibleFullScreen.isEmpty && !isTheaterModeActive {
            autoActivatedTheater = true
            trackedSessionPIDs = eligibleFullScreen
            return true
        }
        return nil
    }
}

final class PlayerFullScreenMonitor {
    static let enabledDefaultsKey = "autoTheaterOnPlayerFullScreen"

    private let defaults: UserDefaults
    private let detector: PlayerFullScreenDetecting
    private let coordinator: PlayerFullScreenCoordinator
    private let isTheaterModeActive: () -> Bool
    private let setTheaterMode: (Bool) -> Void

    private var workspaceObservers: [NSObjectProtocol] = []
    // Main-thread inventory. Polls and activation changes never enumerate all apps.
    private var inventory: [pid_t: PlayerSession]?
    private var pollTimer: Timer?
    private var isApplyingAutoChange = false
    private static let sessionsKey = "autoTheaterPlayerSessions"
    private var currentQuery: PlayerWindowQuery?
    private var screensAsleep = false
    private var lastScreenWake = -Double.infinity
    private var needsRefresh = false
    private var manualTurnOffPending = false
    private var generation = 0
    private var scheduledRefresh: DispatchWorkItem?

    var isEnabled: Bool {
        didSet {
            defaults.set(isEnabled, forKey: Self.enabledDefaultsKey)
            guard isEnabled != oldValue else { return }
            let finishSession = coordinator.autoActivatedTheater && isTheaterModeActive()
            cancelPending()
            inventory = nil
            coordinator.isAutoTriggerEnabled = isEnabled
            if !isEnabled {
                defaults.removeObject(forKey: Self.sessionsKey)
                if finishSession { applyAutoChange(false) }
            } else {
                evaluateNow()
            }
        }
    }

    init(
        detector: PlayerFullScreenDetecting = SystemPlayerFullScreenDetector(),
        defaults: UserDefaults = .standard,
        isTheaterModeActive: @escaping () -> Bool,
        setTheaterMode: @escaping (Bool) -> Void
    ) {
        self.detector = detector
        self.defaults = defaults
        self.isTheaterModeActive = isTheaterModeActive
        self.setTheaterMode = setTheaterMode

        let initialEnabled = defaults.object(forKey: Self.enabledDefaultsKey) == nil
            ? true
            : defaults.bool(forKey: Self.enabledDefaultsKey)
        self.isEnabled = initialEnabled
        self.coordinator = PlayerFullScreenCoordinator(isAutoTriggerEnabled: initialEnabled)
    }

    func resumeAutomaticSession() -> Bool {
        guard isEnabled, let data = defaults.data(forKey: Self.sessionsKey),
              let saved = try? JSONDecoder().decode(Set<PlayerSession>.self, from: data) else { return false }
        let live = players()
        let remaining = saved.filter { $0.launchedAt != nil && live[$0.pid] == $0 }
        guard !remaining.isEmpty else {
            defaults.removeObject(forKey: Self.sessionsKey)
            return false
        }
        coordinator.resume(tracked: Set(remaining.map(\.pid)))
        return true
    }

    private func saveSession() {
        let ids = coordinator.trackedSessionPIDs
        guard !ids.isEmpty else {
            defaults.removeObject(forKey: Self.sessionsKey)
            return
        }
        let sessions = players().values.filter { ids.contains($0.pid) && $0.launchedAt != nil }
        if let data = try? JSONEncoder().encode(sessions) {
            defaults.set(data, forKey: Self.sessionsKey)
        }
    }

    private func players() -> [pid_t: PlayerSession] {
        if let inventory { return inventory }
        let current = detector.runningSessions().reduce(into: [pid_t: PlayerSession]()) {
            $0[$1.pid] = $1
        }
        inventory = current
        return current
    }

    private var needsDetection: Bool {
        manualTurnOffPending || coordinator.autoActivatedTheater || !isTheaterModeActive()
    }

    private func isCandidate(_ pid: pid_t) -> Bool {
        !coordinator.trackedSessionPIDs.contains(pid) && !coordinator.suppressedPlayerPIDs.contains(pid)
    }

    // Returns true only for events which can change automatic theater ownership.
    // A tracked player stays active in windowed mode until its process exits.
    func updateInventory(for event: PlayerWorkspaceEvent) -> Bool {
        guard isEnabled else { return false }
        let before = coordinator.trackedSessionPIDs
        switch event {
        case .woke:
            guard !screensAsleep else { return false }
            let previous = inventory
            inventory = nil
            guard needsDetection else { return false }
            let current = players()
            for (pid, old) in previous ?? [:] where current[pid] != old {
                coordinator.forgetProcess(pid)
            }
        case .launched(let player):
            if let old = inventory?[player.pid], old != player {
                coordinator.forgetProcess(player.pid)
            }
            inventory?[player.pid] = player
        case .terminated(let pid):
            guard inventory?.removeValue(forKey: pid) != nil else { return false }
            coordinator.forgetProcess(pid)
        case .activated(let pid):
            return !screensAsleep && inventory?[pid] != nil && isCandidate(pid) && needsDetection
        case .changedSpace:
            return !screensAsleep && inventory?.keys.contains(where: isCandidate) == true && needsDetection
        }
        if before != coordinator.trackedSessionPIDs { saveSession() }
        // Results from a previous process generation must not take over a new one.
        generation += 1
        if screensAsleep {
            finishEndedSessionWhileAsleep()
            return false
        }
        return needsDetection
    }

    private func finishEndedSessionWhileAsleep() {
        // A pending debounced exit can also straddle the sleep notification.
        // Do not wait for the display to wake to release an automatic assertion.
        guard coordinator.autoActivatedTheater, coordinator.trackedSessionPIDs.isEmpty else { return }
        let snapshot = PlayerFullScreenSnapshot(runningPlayerPIDs: Set((inventory ?? [:]).keys), fullScreenPlayerPIDs: [])
        if coordinator.evaluate(snapshot: snapshot, isTheaterModeActive: isTheaterModeActive()) == false {
            applyAutoChange(false)
        }
    }

    func setScreensAsleep(_ asleep: Bool) {
        guard screensAsleep != asleep else { return }
        screensAsleep = asleep
        if asleep {
            cancelPending(preserveManualTurnOff: true)
            finishEndedSessionWhileAsleep()
        } else {
            lastScreenWake = ProcessInfo.processInfo.systemUptime
            if updateInventory(for: .woke) { evaluateNow() }
        }
    }

    private func scheduleRefresh() {
        guard isEnabled, !screensAsleep else { return }
        scheduledRefresh?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.evaluateNow() }
        scheduledRefresh = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1, execute: item)
    }

    private func cancelPending(preserveManualTurnOff: Bool = false) {
        generation += 1
        currentQuery?.cancel()
        currentQuery = nil
        needsRefresh = false
        if !preserveManualTurnOff { manualTurnOffPending = false }
        scheduledRefresh?.cancel()
        scheduledRefresh = nil
        stopPolling()
    }

    private func applyAutoChange(_ active: Bool) {
        isApplyingAutoChange = true
        defer { isApplyingAutoChange = false }
        setTheaterMode(active)
    }

    func start() {
        guard workspaceObservers.isEmpty else { return }
        let center = NSWorkspace.shared.notificationCenter
        let names: [Notification.Name] = [
            NSWorkspace.didActivateApplicationNotification,
            NSWorkspace.activeSpaceDidChangeNotification,
            NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification,
            NSWorkspace.screensDidSleepNotification,
            NSWorkspace.screensDidWakeNotification,
            NSWorkspace.didWakeNotification
        ]
        workspaceObservers = names.map { name in
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                guard let self else { return }
                if name == NSWorkspace.screensDidSleepNotification || name == NSWorkspace.screensDidWakeNotification {
                    self.setScreensAsleep(name == NSWorkspace.screensDidSleepNotification)
                    return
                }
                guard self.isEnabled else { return }
                let event: PlayerWorkspaceEvent
                if name == NSWorkspace.activeSpaceDidChangeNotification {
                    event = .changedSpace
                } else if name == NSWorkspace.didWakeNotification {
                    // System and screen wake notifications can arrive in either order.
                    guard !self.screensAsleep,
                          ProcessInfo.processInfo.systemUptime - self.lastScreenWake > 1 else { return }
                    event = .woke
                } else {
                    guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
                    switch name {
                    case NSWorkspace.didActivateApplicationNotification:
                        event = .activated(app.processIdentifier)
                    case NSWorkspace.didTerminateApplicationNotification:
                        event = .terminated(app.processIdentifier)
                    default:
                        guard let player = PlayerSession.matching(app) else { return }
                        event = .launched(player)
                    }
                }
                if self.updateInventory(for: event) { self.scheduleRefresh() }
            }
        }
        evaluateNow()
    }

    func stop() {
        cancelPending()
        screensAsleep = false
        lastScreenWake = -Double.infinity
        inventory = nil
        guard !workspaceObservers.isEmpty else { return }
        let center = NSWorkspace.shared.notificationCenter
        for observer in workspaceObservers {
            center.removeObserver(observer)
        }
        workspaceObservers.removeAll()
    }

    func notifyTheaterModeManuallyChanged(isActive: Bool) {
        guard isEnabled, !isApplyingAutoChange else { return }
        cancelPending()
        defaults.removeObject(forKey: Self.sessionsKey)
        if !isActive {
            // Release ownership immediately. A second manual activation while AX
            // is busy must not be closed by a stale automatic-session callback.
            coordinator.beginManualTurnOff()
            manualTurnOffPending = true
            evaluateNow()
        }
    }

    func evaluateNow() {
        guard isEnabled, !screensAsleep else { return }
        if currentQuery != nil {
            needsRefresh = true
            return
        }
        guard needsDetection else { stopPolling(); return }
        let live = players()
        let pids = Set(live.keys)
        let candidates = Set(live.values.filter { isCandidate($0.pid) })
        let query = PlayerWindowQuery()
        currentQuery = query
        let token = generation
        let finish: (Set<pid_t>) -> Void = { [weak self] fullScreen in
            guard let self, self.currentQuery === query, !self.screensAsleep else { return }
            self.currentQuery = nil
            if self.needsRefresh {
                self.needsRefresh = false
                self.evaluateNow()
                return
            }
            guard self.isEnabled, self.generation == token else { return }
            let snapshot = PlayerFullScreenSnapshot(runningPlayerPIDs: pids, fullScreenPlayerPIDs: fullScreen)
            if self.manualTurnOffPending {
                self.manualTurnOffPending = false
                self.coordinator.recordManualTurnOff(snapshot: snapshot)
            } else {
                let previous = self.coordinator.trackedSessionPIDs
                let action = self.coordinator.evaluate(
                    snapshot: snapshot, isTheaterModeActive: self.isTheaterModeActive()
                )
                if action != nil || previous != self.coordinator.trackedSessionPIDs { self.saveSession() }
                if let action { self.applyAutoChange(action) }
            }
            self.updatePollingState(for: snapshot)
        }
        if candidates.isEmpty {
            finish([])
        } else {
            detector.fetchFullScreenPIDs(for: candidates, query: query, completion: finish)
        }
    }

    private func updatePollingState(for snapshot: PlayerFullScreenSnapshot) {
        let hasUnsuppressedRunningPlayers = !snapshot.runningPlayerPIDs
            .subtracting(coordinator.suppressedPlayerPIDs)
            .isEmpty
        let shouldPoll = isEnabled
            && !screensAsleep
            && !coordinator.autoActivatedTheater
            && !isTheaterModeActive()
            && hasUnsuppressedRunningPlayers
        if shouldPoll {
            ensurePolling()
        } else {
            stopPolling()
        }
    }

    private func ensurePolling() {
        guard pollTimer == nil else { return }
        let timer = Timer(timeInterval: 1.5, repeats: true) { [weak self] _ in
            guard let self, self.currentQuery == nil else { return }
            self.evaluateNow()
        }
        // A query already ran on wake. Wait a full period before the next one.
        timer.fireDate = Date().addingTimeInterval(timer.timeInterval)
        timer.tolerance = 0.25
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }

    private func stopPolling() {
        pollTimer?.invalidate()
        pollTimer = nil
    }

    deinit {
        stop()
    }
}
