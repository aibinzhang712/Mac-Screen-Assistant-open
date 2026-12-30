import Cocoa
import ApplicationServices

/// Event taps, key ownership and cleanup are confined to the main run loop.
final class KeyboardMonitor {
    enum Status: Equatable {
        case unauthorized, paused, unavailable, ready
        var message: String {
            switch self {
            case .unauthorized: return "请开启辅助功能权限，以启用亮度键、窗口快捷键与清洁"
            case .paused: return "键盘监听已暂停，点击重新检测可恢复"
            case .unavailable: return "键盘监听未就绪，请重新检测"
            case .ready: return "亮度键细调已启用"
            }
        }
    }

    private let brightness: DisplayBrightnessController
    private let maximize: WindowMaximizeShortcutController
    private let cleaning: CleaningSession
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var userPaused = false
    private var modifiedPresses: [Int: CGEventFlags] = [:]
    private var lastStatus: Status?
    var onStatus: ((Status) -> Void)? {
        didSet { if let lastStatus { onStatus?(lastStatus) } }
    }
    var isReady: Bool {
        guard let tap, CFMachPortIsValid(tap) else { return false }
        return CGEvent.tapIsEnabled(tap: tap)
    }

    init(brightness: DisplayBrightnessController, maximize: WindowMaximizeShortcutController, cleaning: CleaningSession) {
        self.brightness = brightness
        self.maximize = maximize
        self.cleaning = cleaning
    }

    func resetKeys() {
        modifiedPresses.removeAll()
        brightness.resetBrightnessKeys()
        maximize.reset()
    }

    private func publish(_ status: Status) {
        guard lastStatus != status else { return }
        lastStatus = status
        onStatus?(status)
    }

    func stop() {
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
        source = nil
        tap = nil
        resetKeys()
        cleaning.end(immediately: true)
    }

    func refresh(userRequested: Bool = false) {
        guard AXIsProcessTrusted() else {
            if tap != nil || cleaning.isActive { stop() }
            publish(.unauthorized)
            return
        }
        if userRequested { userPaused = false }
        if userPaused { publish(.paused); return }
        if isReady { publish(.ready); return }
        if tap != nil { stop() }

        let callback: CGEventTapCallBack = { _, type, event, context in
            guard let context else { return Unmanaged.passUnretained(event) }
            let monitor = Unmanaged<KeyboardMonitor>.fromOpaque(context).takeUnretainedValue()
            return monitor.handle(type, event) ? nil : Unmanaged.passUnretained(event)
        }
        let mask = [CGEventType.keyDown, .keyUp, .flagsChanged].reduce(CGEventMask(1) << 14) {
            $0 | (CGEventMask(1) << $1.rawValue)
        }
        guard let newTap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                               options: .defaultTap, eventsOfInterest: mask, callback: callback,
                                               userInfo: Unmanaged.passUnretained(self).toOpaque()) else {
            publish(.unavailable)
            return
        }
        guard let newSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, newTap, 0) else {
            CFMachPortInvalidate(newTap)
            publish(.unavailable)
            return
        }
        tap = newTap
        source = newSource
        CFRunLoopAddSource(CFRunLoopGetMain(), newSource, .commonModes)
        CGEvent.tapEnable(tap: newTap, enable: true)
        if !isReady { stop(); publish(.unavailable) } else { publish(.ready) }
    }

    private func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            userPaused = type == .tapDisabledByUserInput
            resetKeys()
            publish(userPaused ? .paused : .unavailable)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.cleaning.end(immediately: true)
                self.refresh()
            }
            return false
        }
        if cleaning.isActive { return true }
        if type == .keyDown || type == .keyUp {
            return maximize.handleKeyEvent(type: type, event: event)
        }
        guard type.rawValue == 14, let nsEvent = NSEvent(cgEvent: event), nsEvent.subtype.rawValue == 8 else { return false }
        let key = (nsEvent.data1 >> 16) & 0xffff
        guard key == 2 || key == 3 else { return false }
        let action = (nsEvent.data1 >> 8) & 0xff
        guard action == 0xA || action == 0xB else { return false }
        let down = action == 0xA
        let modifiers: CGEventFlags = [.maskShift, .maskAlternate, .maskCommand, .maskControl]
        if down && modifiedPresses[key] == nil { modifiedPresses[key] = event.flags.intersection(modifiers) }
        guard let original = modifiedPresses[key] else { return false }
        if !down { modifiedPresses.removeValue(forKey: key) }
        event.flags = event.flags.subtracting(modifiers).union(original)
        guard original.isEmpty else { return false }
        switch brightness.handleBrightnessKey(isUp: key == 2, isKeyDown: down, mouseLocation: NSEvent.mouseLocation) {
        case .passToSystemWithFineModifiers:
            event.flags = event.flags.union([.maskShift, .maskAlternate])
            return false
        case .consumedByExternalDisplay:
            return true
        }
    }
}
