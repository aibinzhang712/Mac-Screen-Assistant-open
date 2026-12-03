import Cocoa

func check(_ condition: Bool, _ message: String = "Assertion failed") {
    precondition(condition, message)
}

// 1. Duration formatting (floor)
check(KeepAwakeFormat.duration(0) == "不到 1 分钟")
check(KeepAwakeFormat.duration(59) == "不到 1 分钟")
check(KeepAwakeFormat.duration(60) == "1 分钟")
check(KeepAwakeFormat.duration(3599) == "59 分钟")
check(KeepAwakeFormat.duration(3600) == "1 小时")
check(KeepAwakeFormat.duration(3900) == "1 小时 05 分")

// 2. Remaining formatting (ceil)
check(KeepAwakeFormat.remaining(61) == "2 分钟")
check(KeepAwakeFormat.remaining(60) == "1 分钟")
check(KeepAwakeFormat.remaining(0) == "不到 1 分钟")

// 3. Preset labels
check(KeepAwakeFormat.presets.count == 4)
check(KeepAwakeFormat.presetLabel(nil) == "不限时")
check(KeepAwakeFormat.presetLabel(1800) == "30 分钟")
check(KeepAwakeFormat.presetLabel(3600) == "1 小时")
check(KeepAwakeFormat.presetLabel(7200) == "2 小时")

// 4. Subtitle branches
let now = Date(timeIntervalSince1970: 100_000)
check(KeepAwakeFormat.subtitle(now: now, since: nil, expiresAt: nil) == "防止 Mac 自动息屏或进入屏保")
check(KeepAwakeFormat.subtitle(now: now, since: now.addingTimeInterval(-3900), expiresAt: nil) == "已常亮 1 小时 05 分 · 不限时")
check(KeepAwakeFormat.subtitle(now: now, since: now.addingTimeInterval(-120), expiresAt: now.addingTimeInterval(61)) == "已常亮 2 分钟 · 剩余 2 分钟")

// 5. Real controller timed expiry
let controller = KeepAwakeController()
var expiredCalled = false
controller.onExpire = {
    expiredCalled = true
}

do {
    try controller.start(duration: 1)
    check(controller.enabled)
    check(controller.assertions.count == 2)
    check(controller.startedAt != nil)
    check(controller.expiresAt != nil)

    RunLoop.current.run(until: Date().addingTimeInterval(2))
    check(expiredCalled, "onExpire should be called after timer fires")
    check(!controller.enabled, "controller should be disabled after expiry")
    check(controller.assertions.isEmpty, "assertions should be released after expiry")
    check(controller.startedAt == nil && controller.expiresAt == nil)

    // 6. Switch from timed to unlimited keeps startedAt and clears expiresAt
    try controller.start(duration: 60)
    let firstStart = controller.startedAt
    check(firstStart != nil && controller.expiresAt != nil)

    try controller.start(duration: nil)
    check(controller.enabled)
    check(controller.startedAt == firstStart, "startedAt should stay unchanged when switching duration")
    check(controller.expiresAt == nil, "expiresAt should clear when switching to unlimited")

    controller.stop()
    check(!controller.enabled && controller.assertions.isEmpty)
} catch {
    fputs("KeepAwake test failed: \(error)\n", stderr)
    exit(1)
}

print("PASS: KeepAwake formatting, timed expiry, and duration switch verified")
