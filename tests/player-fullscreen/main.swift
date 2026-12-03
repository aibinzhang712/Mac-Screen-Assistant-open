import Foundation

func check(_ condition: Bool, _ message: String = "Assertion failed") {
    precondition(condition, message)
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

// 6. PlayerFullScreenMonitor integration: auto state change is not misread as manual, while user turn-off suppresses until quit
do {
    final class MockDetector: PlayerFullScreenDetecting {
        var snapshot = PlayerFullScreenSnapshot(runningPlayerPIDs: [], fullScreenPlayerPIDs: [])
        func currentSnapshot() -> PlayerFullScreenSnapshot { snapshot }
    }

    let suiteName = "com.local.nativebrightness.test.player.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suiteName)!
    defer { defaults.removePersistentDomain(forName: suiteName) }

    let detector = MockDetector()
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
    detector.snapshot = PlayerFullScreenSnapshot(runningPlayerPIDs: [pidA], fullScreenPlayerPIDs: [pidA])
    monitor.evaluateNow()
    check(theaterActive == true)

    // Exit fullscreen / switch space while pidA runs -> stays on
    detector.snapshot = PlayerFullScreenSnapshot(runningPlayerPIDs: [pidA], fullScreenPlayerPIDs: [])
    monitor.evaluateNow()
    check(theaterActive == true)

    // User manually turns off Theater Mode -> stays off even if pidA re-enters fullscreen
    theaterActive = false
    monitor.notifyTheaterModeManuallyChanged(isActive: false)
    detector.snapshot = PlayerFullScreenSnapshot(runningPlayerPIDs: [pidA], fullScreenPlayerPIDs: [pidA])
    monitor.evaluateNow()
    check(theaterActive == false)

    // pidA quits -> clears suppression, then pidB enters fullscreen -> turns back on
    detector.snapshot = PlayerFullScreenSnapshot(runningPlayerPIDs: [], fullScreenPlayerPIDs: [])
    monitor.evaluateNow()
    detector.snapshot = PlayerFullScreenSnapshot(runningPlayerPIDs: [pidB], fullScreenPlayerPIDs: [pidB])
    monitor.evaluateNow()
    check(theaterActive == true)

    // pidB quits -> auto turns off Theater Mode
    detector.snapshot = PlayerFullScreenSnapshot(runningPlayerPIDs: [], fullScreenPlayerPIDs: [])
    monitor.evaluateNow()
    check(theaterActive == false)
}

print("PASS: PlayerFullScreenMonitor tests")
