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

protocol PlayerFullScreenDetecting: AnyObject {
    func currentSnapshot() -> PlayerFullScreenSnapshot
}

final class SystemPlayerFullScreenDetector: PlayerFullScreenDetecting {
    private static let fullScreenAttribute = "AXFullScreen" as CFString

    func currentSnapshot() -> PlayerFullScreenSnapshot {
        let matchingPIDs: Set<pid_t> = Set(
            NSWorkspace.shared.runningApplications.compactMap { app in
                guard !app.isTerminated,
                      MediaPlayerMatcher.isKnownMediaPlayer(
                        bundleIdentifier: app.bundleIdentifier,
                        localizedName: app.localizedName,
                        executableName: app.executableURL?.lastPathComponent
                      ) else {
                    return nil
                }
                return app.processIdentifier
            }
        )

        guard !matchingPIDs.isEmpty else {
            return PlayerFullScreenSnapshot(runningPlayerPIDs: [], fullScreenPlayerPIDs: [])
        }

        var fullScreenPIDs: Set<pid_t> = []
        if AXIsProcessTrusted() {
            for pid in matchingPIDs where hasAXFullScreenWindow(pid: pid) {
                fullScreenPIDs.insert(pid)
            }
        }

        fullScreenPIDs.formUnion(fullScreenCGWindowPIDs(for: matchingPIDs))

        return PlayerFullScreenSnapshot(
            runningPlayerPIDs: matchingPIDs,
            fullScreenPlayerPIDs: fullScreenPIDs
        )
    }

    private func hasAXFullScreenWindow(pid: pid_t) -> Bool {
        let appElement = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appElement, 0.25)

        var windowsRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windowsRef) == .success,
              let windows = windowsRef as? [AXUIElement] else {
            return false
        }

        for window in windows {
            AXUIElementSetMessagingTimeout(window, 0.20)
            var fullScreenRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(window, Self.fullScreenAttribute, &fullScreenRef) == .success,
               (fullScreenRef as? Bool) == true {
                return true
            }
        }
        return false
    }

    private func fullScreenCGWindowPIDs(for matchingPIDs: Set<pid_t>) -> Set<pid_t> {
        let screens = NSScreen.screens
        guard let primaryHeight = screens.first?.frame.maxY, !screens.isEmpty else {
            return []
        }
        guard let windowList = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else {
            return []
        }

        let cgScreens: [(frame: CGRect, topInset: CGFloat)] = screens.map { screen in
            let cgRect = CGRect(
                x: screen.frame.minX,
                y: primaryHeight - screen.frame.maxY,
                width: screen.frame.width,
                height: screen.frame.height
            )
            return (cgRect, screen.safeAreaInsets.top)
        }

        var hitPIDs: Set<pid_t> = []
        for info in windowList {
            guard let pidNum = info[kCGWindowOwnerPID as String] as? NSNumber else {
                continue
            }
            let pid = pid_t(pidNum.int32Value)
            guard matchingPIDs.contains(pid),
                  let layer = (info[kCGWindowLayer as String] as? NSNumber)?.intValue,
                  layer == 0,
                  let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict) else {
                continue
            }

            for screen in cgScreens {
                let widthMatch = bounds.width >= screen.frame.width - 2
                    && abs(bounds.minX - screen.frame.minX) <= 2
                guard widthMatch else { continue }

                let fullHeightMatch = bounds.height >= screen.frame.height - 2
                    && abs(bounds.minY - screen.frame.minY) <= 2
                let notchHeightMatch = screen.topInset > 0
                    && bounds.height >= (screen.frame.height - screen.topInset - 2)
                    && abs(bounds.minY - (screen.frame.minY + screen.topInset)) <= 2

                if fullHeightMatch || notchHeightMatch {
                    hitPIDs.insert(pid)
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

    func recordManualTurnOff(snapshot: PlayerFullScreenSnapshot) {
        guard isAutoTriggerEnabled else {
            reset()
            return
        }
        if autoActivatedTheater || !snapshot.runningPlayerPIDs.isEmpty {
            suppressedPlayerPIDs.formUnion(trackedSessionPIDs)
            suppressedPlayerPIDs.formUnion(snapshot.runningPlayerPIDs)
        }
        suppressedPlayerPIDs.formIntersection(snapshot.runningPlayerPIDs)
        trackedSessionPIDs.removeAll()
        autoActivatedTheater = false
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
                suppressedPlayerPIDs.formUnion(trackedSessionPIDs)
                suppressedPlayerPIDs.formUnion(snapshot.runningPlayerPIDs)
                suppressedPlayerPIDs.formIntersection(snapshot.runningPlayerPIDs)
                trackedSessionPIDs.removeAll()
                autoActivatedTheater = false
                return nil
            }

            let eligibleFullScreen = snapshot.fullScreenPlayerPIDs.subtracting(suppressedPlayerPIDs)
            trackedSessionPIDs.formUnion(eligibleFullScreen)

            let trackedStillRunning = !trackedSessionPIDs.isDisjoint(with: snapshot.runningPlayerPIDs)
            if trackedStillRunning {
                // Keep Theater Mode steady across app switches, Spaces, and windowed browsing
                // until the player process itself terminates.
                return nil
            }

            if !eligibleFullScreen.isEmpty {
                trackedSessionPIDs = eligibleFullScreen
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
    private var pollTimer: Timer?
    private var isApplyingAutoChange = false

    var isEnabled: Bool {
        didSet {
            defaults.set(isEnabled, forKey: Self.enabledDefaultsKey)
            coordinator.isAutoTriggerEnabled = isEnabled
            if !isEnabled {
                stopPolling()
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

    func start() {
        guard workspaceObservers.isEmpty else { return }
        let center = NSWorkspace.shared.notificationCenter
        let names: [Notification.Name] = [
            NSWorkspace.didActivateApplicationNotification,
            NSWorkspace.activeSpaceDidChangeNotification,
            NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification
        ]
        workspaceObservers = names.map { name in
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.evaluateNow()
            }
        }
        evaluateNow()
    }

    func stop() {
        stopPolling()
        let center = NSWorkspace.shared.notificationCenter
        for observer in workspaceObservers {
            center.removeObserver(observer)
        }
        workspaceObservers.removeAll()
    }

    func notifyTheaterModeManuallyChanged(isActive: Bool) {
        guard isEnabled, !isApplyingAutoChange else { return }
        if !isActive {
            let snapshot = detector.currentSnapshot()
            coordinator.recordManualTurnOff(snapshot: snapshot)
            updatePollingState(for: snapshot)
        } else {
            stopPolling()
        }
    }

    func evaluateNow() {
        guard isEnabled else {
            stopPolling()
            return
        }

        let snapshot = detector.currentSnapshot()
        if let action = coordinator.evaluate(
            snapshot: snapshot,
            isTheaterModeActive: isTheaterModeActive()
        ) {
            isApplyingAutoChange = true
            setTheaterMode(action)
            isApplyingAutoChange = false
        }
        updatePollingState(for: snapshot)
    }

    private func updatePollingState(for snapshot: PlayerFullScreenSnapshot) {
        let hasUnsuppressedRunningPlayers = !snapshot.runningPlayerPIDs
            .subtracting(coordinator.suppressedPlayerPIDs)
            .isEmpty
        let shouldPoll = isEnabled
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
            self?.evaluateNow()
        }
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
