import AppKit
import SwiftUI

private final class ExternalBrightnessHUDState: ObservableObject {
    @Published var displayName = ""
    @Published var modeLabel = ""
    @Published var brightness: Double = 1.0
    @Published var percentageText = "100%"
    @Published var isVisible = false
}

private struct ExternalBrightnessHUDView: View {
    @ObservedObject var state: ExternalBrightnessHUDState
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isDark: Bool { colorScheme == .dark }

    private var sunSymbol: String {
        if state.brightness <= 0.01 { return "sun.min" }
        if state.brightness < 0.55 { return "sun.min.fill" }
        return "sun.max.fill"
    }

    var body: some View {
        let clamped = DisplayBrightnessMath.clamp(state.brightness)

        HStack(spacing: 11) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(DSAccent.blue(isDark).opacity(isDark ? 0.22 : 0.14))
                    .frame(width: 32, height: 32)

                Image(systemName: sunSymbol)
                    .font(.system(size: 15, weight: .regular))
                    .foregroundStyle(DSAccent.blue(isDark))
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(state.displayName)
                        .font(.system(size: 12, weight: .regular))
                        .foregroundStyle(DSText.primary(isDark))
                        .lineLimit(1)
                        .truncationMode(.tail)

                    Text(state.modeLabel)
                        .font(DSFont.chip)
                        .foregroundStyle(DSText.secondary(isDark))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(isDark ? Color.white.opacity(0.09) : Color.black.opacity(0.06))
                        )
                        .fixedSize(horizontal: true, vertical: false)

                    Spacer(minLength: 4)

                    Text(state.percentageText)
                        .font(DSFont.percent)
                        .foregroundStyle(DSText.secondary(isDark))
                }

                GeometryReader { geo in
                    let width = max(0, geo.size.width)
                    let fillWidth = max(4, width * clamped)

                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(isDark ? Color.white.opacity(0.14) : Color.black.opacity(0.10))

                        if clamped > 0.001 {
                            Capsule()
                                .fill(DSAccent.blue(isDark))
                                .frame(width: min(width, fillWidth))
                        }
                    }
                }
                .frame(height: 4)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .frame(width: 260, height: 56)
        .background {
            ZStack {
                if !reduceTransparency {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color.clear)
                        .glassEffect(.regular, in: .rect(cornerRadius: 16))
                }

                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(
                        isDark
                            ? Color(red: 0.10, green: 0.11, blue: 0.14).opacity(reduceTransparency ? 0.96 : 0.80)
                            : Color.white.opacity(reduceTransparency ? 0.96 : 0.72)
                    )

                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: isDark
                                ? [.white.opacity(0.18), .white.opacity(0.06)]
                                : [.white.opacity(0.88), .black.opacity(0.08)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.75
                    )
            }
            .shadow(
                color: Color.black.opacity(isDark ? 0.42 : 0.14),
                radius: 14,
                y: 5
            )
        }
        .padding(18)
        .opacity(state.isVisible ? 1 : 0)
        .scaleEffect(state.isVisible || reduceMotion ? 1 : 0.95)
        .animation(reduceMotion ? .easeOut(duration: 0.14) : .spring(response: 0.24, dampingFraction: 0.82), value: state.isVisible)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.08), value: clamped)
    }
}

final class ExternalBrightnessHUDController {
    private let hudState = ExternalBrightnessHUDState()
    private var panel: NSPanel?
    private var hideTimer: Timer?
    private var orderOutWorkItem: DispatchWorkItem?
    private let windowSize = NSSize(width: 296, height: 92)

    func show(for item: DisplayBrightnessItem, appearance: NSAppearance? = nil) {
        guard let targetScreen = NSScreen.screens.first(where: {
            ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == item.id
        }) else {
            return
        }

        let panel = ensurePanel()
        if panel.appearance != appearance { panel.appearance = appearance }

        orderOutWorkItem?.cancel()
        orderOutWorkItem = nil

        if hudState.displayName != item.name { hudState.displayName = item.name }
        if hudState.modeLabel != item.modeShortLabel { hudState.modeLabel = item.modeShortLabel }
        if hudState.brightness != item.brightness { hudState.brightness = item.brightness }
        let percent = item.percentageText
        if hudState.percentageText != percent { hudState.percentageText = percent }

        let frame = targetScreen.frame
        let origin = NSPoint(
            x: round(frame.midX - windowSize.width / 2),
            y: round(frame.minY + 54)
        )
        let target = NSRect(origin: origin, size: windowSize)
        if panel.frame != target { panel.setFrame(target, display: false) }
        if !panel.isVisible { panel.orderFrontRegardless() }
        if !hudState.isVisible { hudState.isVisible = true }

        let deadline = Date(timeIntervalSinceNow: 1.25)
        if let hideTimer, hideTimer.isValid {
            hideTimer.fireDate = deadline
            return
        }
        let timer = Timer(fire: deadline, interval: 0, repeats: false) { [weak self] _ in
            self?.fadeOut()
        }
        RunLoop.main.add(timer, forMode: .common)
        hideTimer = timer
    }

    func hideImmediately() {
        hideTimer?.invalidate()
        hideTimer = nil
        orderOutWorkItem?.cancel()
        orderOutWorkItem = nil
        hudState.isVisible = false
        panel?.orderOut(nil)
    }

    private func fadeOut() {
        hideTimer?.invalidate()
        hideTimer = nil
        hudState.isVisible = false

        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.hudState.isVisible else { return }
            self.panel?.orderOut(nil)
        }
        orderOutWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
    }

    private func ensurePanel() -> NSPanel {
        if let panel {
            return panel
        }
        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: windowSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]

        let hosting = NSHostingView(rootView: ExternalBrightnessHUDView(state: hudState))
        hosting.frame = NSRect(origin: .zero, size: windowSize)
        hosting.autoresizingMask = [.width, .height]
        panel.contentView = hosting

        self.panel = panel
        return panel
    }
}
