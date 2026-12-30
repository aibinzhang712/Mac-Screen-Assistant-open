import Cocoa
import SwiftUI

private final class CleaningWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

/// Owns the overlays and the single hide/unhide pair for one cleaning session.
final class CleaningSession {
    private var windows: [CGDirectDisplayID: CleaningWindow] = [:]
    private let state = CleaningOverlayState()
    private var mouseMonitor: Any?
    private var hideTimer: Timer?
    private var cursorHidden = false
    private var exiting = false
    private var generation = 0
    var onEnded: (() -> Void)?
    var isActive: Bool { !windows.isEmpty }

    private func setCursorHidden(_ hidden: Bool) {
        guard hidden != cursorHidden else { return }
        if hidden { NSCursor.hide() } else { NSCursor.unhide() }
        cursorHidden = hidden
    }

    private func reveal() {
        guard isActive, !exiting else { return }
        setCursorHidden(false)
        if !state.hudVisible { state.hudVisible = true }
        let deadline = Date(timeIntervalSinceNow: 3)
        if let hideTimer, hideTimer.isValid {
            hideTimer.fireDate = deadline
            return
        }
        let timer = Timer(fire: deadline, interval: 0, repeats: false) { [weak self] _ in
            guard let self, self.isActive, !self.exiting else { return }
            self.state.hudVisible = false
            self.setCursorHidden(true)
        }
        RunLoop.main.add(timer, forMode: .common)
        hideTimer = timer
    }

    func begin() {
        guard !isActive else { return }
        generation &+= 1
        state.hudVisible = true
        state.background = .black
        NSApp.activate(ignoringOtherApps: true)
        guard reconcile(entering: true) else { return }
        mouseMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged,
                       .leftMouseDown, .rightMouseDown, .scrollWheel]
        ) { [weak self] event in
            self?.reveal()
            return event
        }
        guard mouseMonitor != nil else { end(immediately: true); return }
        reveal()
    }

    func screensChanged() {
        guard isActive, !exiting else { return }
        if reconcile(entering: false) { reveal() } else { end(immediately: true) }
    }

    private func reconcile(entering: Bool) -> Bool {
        let screens = NSScreen.screens
        var frames: [CGDirectDisplayID: NSRect] = [:]
        for screen in screens {
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
                  !screen.frame.isEmpty, frames[number.uint32Value] == nil else { return false }
            frames[number.uint32Value] = screen.frame
        }
        guard !frames.isEmpty else { return false }
        let animate = entering && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        for (id, frame) in frames {
            if let window = windows[id] {
                window.setFrame(frame, display: true)
                continue
            }
            let panel = CleaningWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
            panel.isReleasedWhenClosed = false
            panel.acceptsMouseMovedEvents = true
            panel.backgroundColor = .black
            panel.isOpaque = true
            panel.alphaValue = animate ? 0 : 1
            panel.level = .screenSaver
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            let overlay = NSHostingView(rootView: CleaningOverlayView(state: state) { [weak self] in
                self?.end()
            })
            overlay.frame = NSRect(origin: .zero, size: frame.size)
            overlay.autoresizingMask = [.width, .height]
            panel.contentView = overlay
            windows[id] = panel
            panel.makeKeyAndOrderFront(nil)
        }
        for id in Set(windows.keys).subtracting(frames.keys) { windows.removeValue(forKey: id)?.close() }
        if animate { fade(to: 1, duration: 0.24, completion: {}) }
        return true
    }

    private func fade(to alpha: CGFloat, duration: TimeInterval, completion: @escaping () -> Void) {
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = duration
            context.timingFunction = CAMediaTimingFunction(name: alpha == 0 ? .easeIn : .easeOut)
            for panel in windows.values { panel.animator().alphaValue = alpha }
        }, completionHandler: completion)
    }

    func end(immediately: Bool = false) {
        setCursorHidden(false)
        guard isActive, !exiting || immediately else { return }
        exiting = true
        generation &+= 1
        hideTimer?.invalidate()
        hideTimer = nil
        if let mouseMonitor { NSEvent.removeMonitor(mouseMonitor); self.mouseMonitor = nil }
        let token = generation
        let finish = { [weak self] in
            guard let self, token == self.generation else { return }
            let panels = Array(self.windows.values)
            self.windows.removeAll()
            for panel in panels { panel.orderOut(nil); panel.close() }
            self.exiting = false
            self.onEnded?()
        }
        if immediately || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            finish()
        } else {
            fade(to: 0, duration: 0.18, completion: finish)
        }
    }
}
