import Foundation

func check(_ condition: Bool, _ message: String = "Assertion failed") {
    precondition(condition, message)
}

// Synthetic sessions only. No NSWorkspace or AX calls are needed for these scenarios.
func player(_ pid: pid_t, launch: TimeInterval = 1000) -> PlayerSession {
    PlayerSession(pid: pid, bundleID: "test.player", launchedAt: Date(timeIntervalSince1970: launch))
}

final class CountingPlayerDetector: PlayerFullScreenDetecting {
    var sessions: Set<PlayerSession> = []
    var fullScreen: Set<pid_t> = []
    var scans = 0
    var requests: [Set<pid_t>] = []
    var holdNext = false
    var pending: (() -> Void)?
    var heldQuery: PlayerWindowQuery?

    func runningSessions() -> Set<PlayerSession> {
        scans += 1
        return sessions
    }

    func fetchFullScreenPIDs(for candidates: Set<PlayerSession>, query: PlayerWindowQuery,
                             completion: @escaping (Set<pid_t>) -> Void) {
        let ids = Set(candidates.map(\.pid))
        requests.append(ids)
        let result = fullScreen.intersection(ids)
        if holdNext {
            holdNext = false
            heldQuery = query
            pending = { completion(result) }
        } else {
            completion(result)
        }
    }
}

// Isolated call-count measurement. No live applications, screens, notification
// observers, sleep transitions or functional test cases participate in this mode.
if CommandLine.arguments.contains("--measure-screen-sleep") {
    let name = "com.local.nativebrightness.measure.player.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: name)!
    let detector = CountingPlayerDetector()
    detector.sessions = [player(71)]
    let monitor = PlayerFullScreenMonitor(detector: detector, defaults: defaults,
                                         isTheaterModeActive: { false }, setTheaterMode: { _ in })
    for _ in 0..<40 { monitor.evaluateNow() }
    let awake = detector.requests.count
    let initialScans = detector.scans
    monitor.setScreensAsleep(true)
    for _ in 0..<40 { monitor.evaluateNow() }
    let asleep = detector.requests.count - awake
    let sleepScans = detector.scans - initialScans
    monitor.setScreensAsleep(false)
    let wake = detector.requests.count - awake - asleep
    let wakeScans = detector.scans - initialScans - sleepScans
    for _ in 0..<10 { monitor.setScreensAsleep(false) }
    let repeated = detector.requests.count - awake - asleep - wake
    monitor.stop()
    defaults.removePersistentDomain(forName: name)
    print("simulated_polls_per_phase=40 awake_queries=\(awake) asleep_queries=\(asleep) asleep_inventory_scans=\(sleepScans) wake_queries=\(wake) wake_inventory_scans=\(wakeScans) duplicate_wake_queries=\(repeated)")
    exit(0)
}

// 1. MediaPlayerMatcher recognizes Apple, international, and Chinese players without false positives
do {
    // Positive cases
    check(MediaPlayerMatcher.isKnownMediaPlayer(bundleIdentifier: "com.apple.TV", localizedName: "TV"))
    check(MediaPlayerMatcher.isKnownMediaPlayer(bundleIdentifier: "com.apple.QuickTimePlayerX", localizedName: "QuickTime Player"))
    check(MediaPlayerMatcher.isKnownMediaPlayer(bundleIdentifier: "com.colliderli.iina", localizedName: "IINA"))
    check(MediaPlayerMatcher.isKnownMediaPlayer(bundleIdentifier: "com.firecore.infuse", localizedName: "Infuse"))
    check(MediaPlayerMatcher.isKnownMediaPlayer(bundleIdentifier: "org.videolan.vlc", localizedName: "VLC"))
    check(MediaPlayerMatcher.isKnownMediaPlayer(bundleIdentifier: "com.tencent.tenvideo", localizedName: "腾讯视频"))
    check(MediaPlayerMatcher.isKnownMediaPlayer(bundleIdentifier: "com.iqiyi.player", localizedName: "爱奇艺"))
    check(MediaPlayerMatcher.isKnownMediaPlayer(bundleIdentifier: "com.youku.mac", localizedName: "优酷"))
    check(MediaPlayerMatcher.isKnownMediaPlayer(bundleIdentifier: "com.bilibili.bilibilipc", localizedName: "哔哩哔哩"))
    check(MediaPlayerMatcher.isKnownMediaPlayer(bundleIdentifier: "com.hunantv.osx.imgotv", localizedName: "芒果TV"))
    check(MediaPlayerMatcher.isKnownMediaPlayer(bundleIdentifier: "com.netease.cloudmusic.filmly", localizedName: "网易爆米花"))
    // Name-only fallback (case insensitive)
    check(MediaPlayerMatcher.isKnownMediaPlayer(bundleIdentifier: "unknown.id", localizedName: "IINA"))
    check(MediaPlayerMatcher.isKnownMediaPlayer(bundleIdentifier: nil, localizedName: "腾讯视频"))

    // Negative cases: must NOT match TencentMeeting, WeChat, Safari, Chrome, etc.
    check(!MediaPlayerMatcher.isKnownMediaPlayer(bundleIdentifier: "com.tencent.meeting", localizedName: "腾讯会议"))
    check(!MediaPlayerMatcher.isKnownMediaPlayer(bundleIdentifier: "com.tencent.xinWeChat", localizedName: "微信"))
    check(!MediaPlayerMatcher.isKnownMediaPlayer(bundleIdentifier: "com.tencent.WeWorkMac", localizedName: "企业微信"))
    check(!MediaPlayerMatcher.isKnownMediaPlayer(bundleIdentifier: "com.apple.Safari", localizedName: "Safari浏览器"))
    check(!MediaPlayerMatcher.isKnownMediaPlayer(bundleIdentifier: "com.google.Chrome", localizedName: "Google Chrome"))
}

// 2. PlayerFullScreenCoordinator: enter fullscreen -> auto enable; stay steady when switching apps or leaving fullscreen; exit ONLY when player process quits
do {
    let coordinator = PlayerFullScreenCoordinator(isAutoTriggerEnabled: true)
    var theaterActive = false
    let playerPID: pid_t = 1001
    let idlePlayerPID: pid_t = 2002

    // Player running in windowed mode -> idle
    check(
        coordinator.evaluate(
            snapshot: PlayerFullScreenSnapshot(runningPlayerPIDs: [playerPID], fullScreenPlayerPIDs: []),
            isTheaterModeActive: theaterActive
        ) == nil
    )

    // Player enters fullscreen -> enables theater mode
    let enterAction = coordinator.evaluate(
        snapshot: PlayerFullScreenSnapshot(runningPlayerPIDs: [playerPID], fullScreenPlayerPIDs: [playerPID]),
        isTheaterModeActive: theaterActive
    )
    check(enterAction == true)
    theaterActive = true
    check(coordinator.autoActivatedTheater == true)
    check(coordinator.trackedSessionPIDs == [playerPID])

    // Switching spaces / apps or exiting fullscreen while player process stays alive -> must remain ON
    check(
        coordinator.evaluate(
            snapshot: PlayerFullScreenSnapshot(runningPlayerPIDs: [playerPID], fullScreenPlayerPIDs: []),
            isTheaterModeActive: theaterActive
        ) == nil
    )
    check(coordinator.autoActivatedTheater == true)
    check(theaterActive == true)

    // Player quits completely -> disables theater mode even if another idle non-fullscreen player exists
    let exitAction = coordinator.evaluate(
        snapshot: PlayerFullScreenSnapshot(runningPlayerPIDs: [idlePlayerPID], fullScreenPlayerPIDs: []),
        isTheaterModeActive: theaterActive
    )
    check(exitAction == false)
    theaterActive = false
    check(coordinator.autoActivatedTheater == false)
    check(coordinator.trackedSessionPIDs.isEmpty)
}

// 3. Respects manual turn-off until the player process completely quits (no re-trigger on re-fullscreen in same session)
do {
    let coordinator = PlayerFullScreenCoordinator(isAutoTriggerEnabled: true)
    var theaterActive = false
    let playerPID: pid_t = 3001
    let relaunchedPID: pid_t = 3002

    check(
        coordinator.evaluate(
            snapshot: PlayerFullScreenSnapshot(runningPlayerPIDs: [playerPID], fullScreenPlayerPIDs: [playerPID]),
            isTheaterModeActive: theaterActive
        ) == true
    )
    theaterActive = true

    // User manually turns off Theater Mode
    theaterActive = false
    coordinator.recordManualTurnOff(
        snapshot: PlayerFullScreenSnapshot(runningPlayerPIDs: [playerPID], fullScreenPlayerPIDs: [playerPID])
    )
    check(coordinator.autoActivatedTheater == false)
    check(coordinator.suppressedPlayerPIDs.contains(playerPID))

    // Leaving fullscreen and re-entering fullscreen in same player process must NOT re-trigger
    check(
        coordinator.evaluate(
            snapshot: PlayerFullScreenSnapshot(runningPlayerPIDs: [playerPID], fullScreenPlayerPIDs: []),
            isTheaterModeActive: theaterActive
        ) == nil
    )
    check(
        coordinator.evaluate(
            snapshot: PlayerFullScreenSnapshot(runningPlayerPIDs: [playerPID], fullScreenPlayerPIDs: [playerPID]),
            isTheaterModeActive: theaterActive
        ) == nil
    )
    check(coordinator.suppressedPlayerPIDs.contains(playerPID))

    // Player quits completely -> clears suppression
    check(
        coordinator.evaluate(
            snapshot: PlayerFullScreenSnapshot(runningPlayerPIDs: [], fullScreenPlayerPIDs: []),
            isTheaterModeActive: theaterActive
        ) == nil
    )
    check(coordinator.suppressedPlayerPIDs.isEmpty)

    // Player relaunches and enters fullscreen -> triggers again
    check(
        coordinator.evaluate(
            snapshot: PlayerFullScreenSnapshot(runningPlayerPIDs: [relaunchedPID], fullScreenPlayerPIDs: [relaunchedPID]),
            isTheaterModeActive: theaterActive
        ) == true
    )
}

// 4. Does NOT turn off Theater Mode if user manually enabled it before fullscreen
do {
    let coordinator = PlayerFullScreenCoordinator(isAutoTriggerEnabled: true)
    let theaterActive = true
    let playerPID: pid_t = 4001

    check(
        coordinator.evaluate(
            snapshot: PlayerFullScreenSnapshot(runningPlayerPIDs: [playerPID], fullScreenPlayerPIDs: [playerPID]),
            isTheaterModeActive: theaterActive
        ) == nil
    )
    check(coordinator.autoActivatedTheater == false)
    check(
        coordinator.evaluate(
            snapshot: PlayerFullScreenSnapshot(runningPlayerPIDs: [], fullScreenPlayerPIDs: []),
            isTheaterModeActive: theaterActive
        ) == nil
    )
}

// 5. Disabled auto-trigger never activates Theater Mode
do {
    let coordinator = PlayerFullScreenCoordinator(isAutoTriggerEnabled: false)
    check(
        coordinator.evaluate(
            snapshot: PlayerFullScreenSnapshot(runningPlayerPIDs: [5001], fullScreenPlayerPIDs: [5001]),
            isTheaterModeActive: false
        ) == nil
    )
    check(coordinator.autoActivatedTheater == false)
}

// 6. PlayerFullScreenMonitor integration: auto state changes, suppression and quitting.
do {
    let suiteName = "com.local.nativebrightness.test.player.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suiteName)!
    defer { defaults.removePersistentDomain(forName: suiteName) }

    let detector = CountingPlayerDetector()
    var theaterActive = false
    var monitor: PlayerFullScreenMonitor!
    monitor = PlayerFullScreenMonitor(
        detector: detector,
        defaults: defaults,
        isTheaterModeActive: { theaterActive },
        setTheaterMode: { enabled in
            theaterActive = enabled
            monitor.notifyTheaterModeManuallyChanged(isActive: enabled)
        }
    )
    monitor.isEnabled = true

    let pidA: pid_t = 6001
    let pidB: pid_t = 6002

    // Enter fullscreen -> auto turns on
    detector.sessions = [player(pidA)]
    detector.fullScreen = [pidA]
    monitor.evaluateNow()
    check(theaterActive == true)

    // Exit fullscreen / switch space while pidA runs -> stays on
    detector.fullScreen = []
    monitor.evaluateNow()
    check(theaterActive == true)

    // User manually turns off Theater Mode -> stays off even if pidA re-enters fullscreen
    theaterActive = false
    monitor.notifyTheaterModeManuallyChanged(isActive: false)
    detector.fullScreen = [pidA]
    monitor.evaluateNow()
    check(theaterActive == false)

    // pidA quits -> clears suppression, then pidB enters fullscreen -> turns back on
    check(monitor.updateInventory(for: .terminated(pidA)))
    monitor.evaluateNow()
    check(monitor.updateInventory(for: .launched(player(pidB))))
    detector.fullScreen = [pidB]
    monitor.evaluateNow()
    check(theaterActive == true)

    // pidB quits -> auto turns off Theater Mode
    check(monitor.updateInventory(for: .terminated(pidB)))
    monitor.evaluateNow()
    check(theaterActive == false)
}

// 7. An idle second player can still trigger after a manual stop.
do {
    let c = PlayerFullScreenCoordinator()
    let first = PlayerFullScreenSnapshot(runningPlayerPIDs: [10, 20], fullScreenPlayerPIDs: [10])
    check(c.evaluate(snapshot: first, isTheaterModeActive: false) == true)
    c.recordManualTurnOff(snapshot: first)
    check(c.suppressedPlayerPIDs == [10])
    let next = PlayerFullScreenSnapshot(runningPlayerPIDs: [10, 20], fullScreenPlayerPIDs: [20])
    check(c.evaluate(snapshot: next, isTheaterModeActive: false) == true)
}

// 8. A restarted monitor verifies PID, bundle and launch date; disabling
// automatic control closes only a session the monitor owns.
do {
    let name = "com.local.nativebrightness.test.session.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: name)!
    defer { defaults.removePersistentDomain(forName: name) }
    let detector = CountingPlayerDetector()
    detector.sessions = [player(7)]
    detector.fullScreen = [7]
    var active = false
    func monitor() -> PlayerFullScreenMonitor {
        PlayerFullScreenMonitor(detector: detector, defaults: defaults,
                                isTheaterModeActive: { active }, setTheaterMode: { active = $0 })
    }
    let first = monitor()
    first.evaluateNow()
    check(active)
    let next = monitor()
    check(next.resumeAutomaticSession())
    detector.sessions = [player(7, launch: 1060)]
    check(!monitor().resumeAutomaticSession())
    next.isEnabled = false
    check(!active)
    active = true
    let manual = monitor()
    manual.isEnabled = true
    manual.isEnabled = false
    check(active)
}

// 9. Idle switches, windowed polling, tracked sessions and manual suppression.
// Count detector calls directly instead of relying on elapsed time or real apps.
do {
    let name = "com.local.nativebrightness.test.cost.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: name)!
    defer { defaults.removePersistentDomain(forName: name) }
    let detector = CountingPlayerDetector()
    var active = false
    let monitor = PlayerFullScreenMonitor(detector: detector, defaults: defaults,
                                          isTheaterModeActive: { active }, setTheaterMode: { active = $0 })
    monitor.evaluateNow()
    for _ in 0..<500 {
        check(!monitor.updateInventory(for: .activated(99)))
        check(!monitor.updateInventory(for: .changedSpace))
    }
    check(detector.scans == 1 && detector.requests.isEmpty)

    check(monitor.updateInventory(for: .launched(player(1))))
    for _ in 0..<40 { monitor.evaluateNow() }
    check(!active && detector.requests.count == 40 && detector.scans == 1)
    detector.fullScreen = [1]
    monitor.evaluateNow()
    check(active && detector.requests.count == 41 && detector.scans == 1)
    for _ in 0..<500 {
        check(!monitor.updateInventory(for: .activated(1)))
        check(!monitor.updateInventory(for: .changedSpace))
        check(!monitor.updateInventory(for: .activated(99)))
    }
    check(detector.requests.count == 41 && detector.scans == 1)

    // The second player may join, but no more window queries for the first.
    check(monitor.updateInventory(for: .launched(player(2))))
    detector.fullScreen = [2]
    monitor.evaluateNow()
    check(detector.requests.last == [2])
    check(monitor.updateInventory(for: .terminated(1)))
    monitor.evaluateNow()
    check(active && detector.requests.count == 42)
    active = false
    monitor.notifyTheaterModeManuallyChanged(isActive: false)
    check(!monitor.updateInventory(for: .activated(2)))
    monitor.evaluateNow()
    check(!active && detector.scans == 1 && detector.requests.count == 42)

    // A wake refresh must remove suppression when a PID belongs to a new launch.
    detector.sessions = [player(2, launch: 1100)]
    check(monitor.updateInventory(for: .woke))
    monitor.evaluateNow()
    check(active && detector.scans == 2 && detector.requests.count == 43)
    print("Simulated player monitor: 1 initial inventory scan, 0 idle/tracked window probes, 40 probes for 40 windowed polls, 1 wake rescan")
}

// 10. Old asynchronous detections cannot activate a terminated player.
do {
    let name = "com.local.nativebrightness.test.stale.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: name)!
    defer { defaults.removePersistentDomain(forName: name) }
    let detector = CountingPlayerDetector()
    detector.sessions = [player(17)]
    detector.fullScreen = [17]
    detector.holdNext = true
    var active = false
    let monitor = PlayerFullScreenMonitor(detector: detector, defaults: defaults,
                                          isTheaterModeActive: { active }, setTheaterMode: { active = $0 })
    monitor.evaluateNow()
    check(monitor.updateInventory(for: .terminated(17)))
    detector.pending?()
    monitor.evaluateNow()
    check(!active && detector.scans == 1 && detector.requests.count == 1)
    monitor.isEnabled = false
    check(!monitor.updateInventory(for: .launched(player(18))))
    detector.sessions = [player(18)]
    detector.fullScreen = [18]
    monitor.isEnabled = true
    check(active && detector.scans == 2 && detector.requests.last == [18])
}

// 11. A delayed pre-sleep response cannot displace a new wake query.
do {
    let name = "com.local.nativebrightness.test.sleep.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: name)!
    defer { defaults.removePersistentDomain(forName: name) }
    let detector = CountingPlayerDetector()
    detector.sessions = [player(41)]
    detector.fullScreen = [41]
    detector.holdNext = true
    var active = false
    let monitor = PlayerFullScreenMonitor(detector: detector, defaults: defaults,
                                          isTheaterModeActive: { active }, setTheaterMode: { active = $0 })
    monitor.evaluateNow()
    let old = detector.pending
    monitor.setScreensAsleep(true)
    check(detector.heldQuery?.isCancelled == true)
    check(!monitor.updateInventory(for: .changedSpace))
    check(!monitor.updateInventory(for: .activated(41)))
    check(!monitor.updateInventory(for: .woke))
    monitor.evaluateNow()
    check(detector.requests.count == 1)
    detector.holdNext = true
    monitor.setScreensAsleep(false)
    monitor.setScreensAsleep(false)
    old?()
    check(!active && detector.requests.count == 2)
    detector.pending?()
    check(active)
}

// 12. Retain automatic mode until its last tracked process exits, even asleep.
// New players are considered only on wake.
do {
    let name = "com.local.nativebrightness.test.sleepOwners.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: name)!
    defer { defaults.removePersistentDomain(forName: name) }
    let detector = CountingPlayerDetector()
    detector.sessions = [player(51), player(52)]
    detector.fullScreen = [51, 52]
    var active = false
    let monitor = PlayerFullScreenMonitor(detector: detector, defaults: defaults,
                                          isTheaterModeActive: { active }, setTheaterMode: { active = $0 })
    monitor.evaluateNow()
    monitor.setScreensAsleep(true)
    check(!monitor.updateInventory(for: .terminated(51)))
    check(active)
    check(!monitor.updateInventory(for: .launched(player(53))))
    check(!monitor.updateInventory(for: .terminated(52)))
    check(!active && detector.requests.count == 1)
    detector.sessions = [player(53)]
    detector.fullScreen = [53]
    monitor.setScreensAsleep(false)
    check(active && detector.requests.last == [53])
}

print("PASS: PlayerFullScreenMonitor tests")
