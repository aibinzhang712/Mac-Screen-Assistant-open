import AppKit
import SwiftUI

private final class MaximizePanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private struct MaximizeIslandLayout {
    let frame: CGRect
    let cameraWidth: CGFloat

    // Prefer the physical notch, including when the window is on another display.
    init?(target: ScreenBoundsSnapshot) {
        let screens = NSScreen.screens
        for screen in screens {
            let height = screen.safeAreaInsets.top
            guard height >= 24, let left = screen.auxiliaryTopLeftArea,
                  let right = screen.auxiliaryTopRightArea, right.minX > left.maxX else { continue }
            cameraWidth = right.minX - left.maxX
            let wing: CGFloat = 132
            frame = CGRect(x: left.maxX - wing, y: screen.frame.maxY - height,
                           width: cameraWidth + 2 * wing, height: height)
            return
        }

        guard let screen = screens.first(where: {
            ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == target.displayID
        }) ?? NSScreen.main else { return nil }
        cameraWidth = 0
        let area = screen.visibleFrame
        frame = CGRect(x: round(area.midX - 96), y: area.maxY - 44, width: 192, height: 34)
    }
}

private struct MaximizeIslandView: View {
    let layout: MaximizeIslandLayout
    @ObservedObject var expanded: ObservableBox<Bool>
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var animation: Animation? {
        guard !reduceMotion else { return nil }
        return expanded.value
            ? .spring(response: 0.44, dampingFraction: 0.75)
            : .spring(response: 0.36, dampingFraction: 0.91)
    }

    var body: some View {
        let attached = layout.cameraWidth > 0
        let width = layout.frame.width
        let height = layout.frame.height
        let restingWidth = attached ? layout.cameraWidth : width * 0.75
        let travel = expanded.value ? 0 : (width - restingWidth) / 2
        let topRadius: CGFloat = attached ? 0 : height / 2
        let bottomRadius: CGFloat = attached ? 10 : height / 2

        HStack(spacing: 7) {
            HStack(spacing: 7) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(Color(nsColor: .systemGreen))
                Text("窗口已最大化")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .offset(x: travel)
            Spacer(minLength: layout.cameraWidth)
            HStack(spacing: 5) {
                Image(systemName: "command")
                Image(systemName: "return")
            }
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(.white.opacity(0.85))
            .offset(x: -travel)
            .accessibilityHidden(true)
        }
        .padding(.horizontal, 15)
        .frame(width: width, height: height)
        .opacity(expanded.value ? 1 : 0)
        .frame(width: expanded.value ? width : restingWidth)
        .background(.black)
        .clipShape(UnevenRoundedRectangle(
            topLeadingRadius: topRadius, bottomLeadingRadius: bottomRadius,
            bottomTrailingRadius: bottomRadius, topTrailingRadius: topRadius
        ))
        .opacity(attached || expanded.value ? 1 : 0)
        .animation(animation, value: expanded.value)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .environment(\.colorScheme, .dark)
    }
}

final class WindowMaximizeFeedback {
    private var panel: MaximizePanel?
    private var presentation: Task<Void, Never>?
    private var sound: NSSound?

    @MainActor
    func show(on target: ScreenBoundsSnapshot) {
        hideImmediately()
        presentIsland(on: target)
        if sound == nil {
            sound = Bundle.main.url(forResource: "copy-minimal", withExtension: "wav", subdirectory: "Sounds")
                .flatMap { NSSound(contentsOf: $0, byReference: true) }
                ?? NSSound(named: NSSound.Name("Glass"))
            sound?.volume = 0.72
        }
        sound?.play()
    }

    @MainActor
    private func presentIsland(on target: ScreenBoundsSnapshot) {
        guard let layout = MaximizeIslandLayout(target: target) else { return }
        let expanded = ObservableBox(false)
        // Leave room for the spring to overshoot the final width.
        let bounds = layout.frame.insetBy(dx: -12, dy: 0)
        let panel = MaximizePanel(contentRect: bounds, styleMask: [.borderless, .nonactivatingPanel],
                                  backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.animationBehavior = .none
        panel.level = .screenSaver
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        let host = NSHostingView(rootView: MaximizeIslandView(layout: layout, expanded: expanded))
        host.sizingOptions = []
        host.safeAreaRegions = []
        host.autoresizingMask = [.width, .height]
        panel.contentView = host
        panel.setFrame(bounds, display: true)
        self.panel = panel
        panel.orderFrontRegardless()

        presentation = Task { @MainActor [weak self] in
            guard !Task.isCancelled else { return }
            expanded.value = true
            do {
                try await Task.sleep(for: .milliseconds(2600))
                expanded.value = false
                if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                    try await Task.sleep(for: .milliseconds(400))
                }
            } catch { return }
            self?.hideImmediately()
        }
    }

    func hideImmediately() {
        presentation?.cancel()
        presentation = nil
        panel?.orderOut(nil)
        panel = nil
        if sound?.isPlaying == true { sound?.stop() }
    }
}
