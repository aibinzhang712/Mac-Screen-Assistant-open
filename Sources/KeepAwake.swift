import Cocoa
import IOKit.pwr_mgt

/// Owns every power assertion; releasing this object or quitting restores system policy.
final class KeepAwakeController {
    private(set) var enabled = false
    private(set) var assertions: [IOPMAssertionID] = []
    private(set) var startedAt: Date?
    private(set) var expiresAt: Date?
    private var activityAssertion: IOPMAssertionID = 0
    private var heartbeat: Timer?
    private var expiryTimer: Timer?
    private var observers: [NSObjectProtocol] = []
    private var displayAsleep = false
    private var systemAsleep = false
    var onFailure: ((String) -> Void)?
    var onExpire: (() -> Void)?

    init() {
        let center = NSWorkspace.shared.notificationCenter
        observers = [
            center.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in self?.displayAsleep = true },
            center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in self?.systemAsleep = true },
            center.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in self?.displayAsleep = false },
            center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in self?.systemAsleep = false }
        ]
    }

    func start() throws {
        try start(duration: nil)
    }

    func start(duration: TimeInterval?) throws {
        if !enabled {
            do {
                for type in [kIOPMAssertionTypePreventUserIdleDisplaySleep, kIOPMAssertionTypePreventUserIdleSystemSleep] {
                    var id: IOPMAssertionID = 0
                    let result = IOPMAssertionCreateWithName(type as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn), "ScreenHelper Keep Awake" as CFString, &id)
                    guard result == kIOReturnSuccess else { throw failure(result) }
                    assertions.append(id)
                }
                try declareActivity()
                enabled = true
                startedAt = Date()
                // Local user activity also postpones automatic screen saver activation.
                let timer = Timer(timeInterval: 15, repeats: true) { [weak self] _ in
                    guard let self, self.enabled, !self.displayAsleep, !self.systemAsleep else { return }
                    do { try self.declareActivity() }
                    catch { self.stop(); self.onFailure?(error.localizedDescription) }
                }
                RunLoop.main.add(timer, forMode: .common)
                heartbeat = timer
            } catch {
                stop()
                throw error
            }
        }
        scheduleExpiry(duration)
    }

    private func scheduleExpiry(_ duration: TimeInterval?) {
        expiryTimer?.invalidate()
        expiryTimer = nil
        guard let duration else {
            expiresAt = nil
            return
        }
        let target = Date().addingTimeInterval(duration)
        expiresAt = target
        let timer = Timer(fire: target, interval: 0, repeats: false) { [weak self] _ in
            guard let self, self.enabled else { return }
            self.stop()
            self.onExpire?()
        }
        RunLoop.main.add(timer, forMode: .common)
        expiryTimer = timer
    }

    private func declareActivity() throws {
        let result = IOPMAssertionDeclareUserActivity("ScreenHelper Screen Saver Prevention" as CFString, kIOPMUserActiveLocal, &activityAssertion)
        guard result == kIOReturnSuccess else { throw failure(result) }
    }

    func stop() {
        heartbeat?.invalidate(); heartbeat = nil
        expiryTimer?.invalidate(); expiryTimer = nil
        for id in assertions { IOPMAssertionRelease(id) }
        assertions.removeAll()
        if activityAssertion != 0 { IOPMAssertionRelease(activityAssertion); activityAssertion = 0 }
        enabled = false
        startedAt = nil
        expiresAt = nil
    }

    private func failure(_ code: IOReturn) -> NSError {
        NSError(domain: "ScreenHelper.Power", code: Int(code), userInfo: [NSLocalizedDescriptionKey: "系统未能启用屏幕常亮（\(code)），请稍后重试。"])
    }

    deinit {
        stop()
        for observer in observers { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
    }
}

enum KeepAwakeFormat {
    static let presets: [TimeInterval?] = [nil, 1800, 3600, 7200]

    static func presetLabel(_ duration: TimeInterval?) -> String {
        guard let duration else { return "不限时" }
        switch Int(duration.rounded()) {
        case 1800: return "30 分钟"
        case 3600: return "1 小时"
        case 7200: return "2 小时"
        default: return Self.duration(duration)
        }
    }

    static func duration(_ seconds: TimeInterval) -> String {
        let totalMinutes = Int(floor(max(0, seconds) / 60))
        return formatMinutes(totalMinutes)
    }

    static func remaining(_ seconds: TimeInterval) -> String {
        let totalMinutes = Int(ceil(max(0, seconds) / 60))
        return formatMinutes(totalMinutes)
    }

    static func subtitle(now: Date, since: Date?, expiresAt: Date?) -> String {
        guard let since else {
            return "防止 Mac 自动息屏或进入屏保"
        }
        let elapsed = duration(now.timeIntervalSince(since))
        guard let expiresAt else {
            return "已常亮 \(elapsed) · 不限时"
        }
        let left = remaining(expiresAt.timeIntervalSince(now))
        return "已常亮 \(elapsed) · 剩余 \(left)"
    }

    private static func formatMinutes(_ totalMinutes: Int) -> String {
        if totalMinutes < 1 {
            return "不到 1 分钟"
        }
        if totalMinutes < 60 {
            return "\(totalMinutes) 分钟"
        }
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        if minutes == 0 {
            return "\(hours) 小时"
        }
        return String(format: "%d 小时 %02d 分", hours, minutes)
    }
}
