import AppKit
import SwiftUI

enum CleaningBackground: Equatable {
    case black
    case white
}

final class CleaningOverlayState: ObservableObject {
    @Published var hudVisible = true
    @Published var background: CleaningBackground = .black
}

private final class CleaningObservableBox<Value: Equatable>: ObservableObject {
    @Published var value: Value

    init(_ initial: Value) {
        self.value = initial
    }
}

private struct HoldToExitButton: View {
    let fg: Color
    let reduceMotion: Bool
    let onExit: () -> Void

    @StateObject private var holding = CleaningObservableBox(false)
    @StateObject private var hovered = CleaningObservableBox(false)

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "xmark")
                .font(.system(size: 12, weight: .regular))
            Text("按住退出清洁")
                .font(.system(size: 13, weight: .regular))
        }
        .foregroundStyle(fg.opacity(0.95))
        .padding(.horizontal, 22)
        .frame(height: 38)
        .background {
            ZStack(alignment: .leading) {
                Capsule(style: .continuous)
                    .fill(fg.opacity(hovered.value ? 0.22 : 0.13))
                Rectangle()
                    .fill(fg.opacity(0.28))
                    .scaleEffect(x: holding.value ? 1 : 0.001, y: 1, anchor: .leading)
            }
            .clipShape(Capsule(style: .continuous))
        }
        .overlay(
            Capsule(style: .continuous)
                .stroke(fg.opacity(hovered.value || holding.value ? 0.36 : 0.22), lineWidth: 3)
                .clipShape(Capsule(style: .continuous))
        )
        .scaleEffect(holding.value && !reduceMotion ? 0.97 : 1)
        .contentShape(Capsule())
        .animation(
            holding.value ? .linear(duration: 0.8) : .spring(response: 0.3, dampingFraction: 0.8),
            value: holding.value
        )
        .animation(.easeOut(duration: 0.16), value: hovered.value)
        .onHover { hovered.value = $0 }
        .onLongPressGesture(
            minimumDuration: 0.8,
            maximumDistance: 40,
            perform: {
                NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
                onExit()
            },
            onPressingChanged: { pressing in
                holding.value = pressing
            }
        )
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("退出清洁")
        .accessibilityHint("长按退出屏幕清洁模式并恢复键盘输入")
        .accessibilityAction {
            onExit()
        }
    }
}

struct CleaningOverlayView: View {
    @ObservedObject var state: CleaningOverlayState
    let onExit: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var fg: Color {
        state.background == .black ? .white : .black
    }

    @ViewBuilder
    private func backgroundSegment(_ mode: CleaningBackground, title: String, symbol: String) -> some View {
        let isSelected = state.background == mode

        Button {
            if state.background != mode {
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                state.background = mode
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .regular))
                Text(title)
                    .font(.system(size: 11, weight: .regular))
            }
            .foregroundStyle(fg.opacity(isSelected ? 0.92 : 0.56))
            .padding(.horizontal, 11)
            .padding(.vertical, 5)
            .background {
                if isSelected {
                    Capsule(style: .continuous)
                        .fill(fg.opacity(0.16))
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("清洁背景：\(title)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    var body: some View {
        ZStack {
            ZStack {
                Color.black.opacity(state.background == .black ? 1 : 0)
                Color.white.opacity(state.background == .white ? 1 : 0)
            }
            .ignoresSafeArea()
            .animation(reduceMotion ? .easeInOut(duration: 0.15) : .easeInOut(duration: 0.3), value: state.background)

            VStack(spacing: 14) {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 11, weight: .regular))
                        .foregroundStyle(fg.opacity(0.70))
                    Text("键盘已锁定")
                        .font(.system(size: 12, weight: .regular))
                        .foregroundStyle(fg.opacity(0.65))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background {
                    ZStack {
                        Capsule(style: .continuous)
                            .fill(fg.opacity(0.07))
                        Capsule(style: .continuous)
                            .stroke(fg.opacity(0.10), lineWidth: 2.4)
                            .clipShape(Capsule(style: .continuous))
                    }
                }

                HStack(spacing: 2) {
                    backgroundSegment(.black, title: "黑底", symbol: "circle.fill")
                    backgroundSegment(.white, title: "白底", symbol: "circle.lefthalf.filled")
                }
                .padding(3)
                .background {
                    ZStack {
                        Capsule(style: .continuous)
                            .fill(fg.opacity(0.07))
                        Capsule(style: .continuous)
                            .stroke(fg.opacity(0.10), lineWidth: 2.4)
                            .clipShape(Capsule(style: .continuous))
                    }
                }
                .help("黑底便于发现油污，白底便于发现灰尘")

                HoldToExitButton(fg: fg, reduceMotion: reduceMotion, onExit: onExit)

                Text("长按退出 · 鼠标静止 3 秒后自动隐藏")
                    .font(DSFont.caption)
                    .foregroundStyle(fg.opacity(0.48))
            }
            .animation(reduceMotion ? .easeInOut(duration: 0.15) : .easeInOut(duration: 0.3), value: state.background)
            .opacity(state.hudVisible ? 1 : 0)
            .scaleEffect(state.hudVisible || reduceMotion ? 1 : 0.95)
            .allowsHitTesting(state.hudVisible)
            .animation(
                reduceMotion
                    ? .easeInOut(duration: 0.2)
                    : (state.hudVisible
                        ? .spring(response: 0.32, dampingFraction: 0.82)
                        : .easeInOut(duration: 0.38)),
                value: state.hudVisible
            )
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
