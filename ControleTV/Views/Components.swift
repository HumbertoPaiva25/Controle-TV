import SwiftUI
import UIKit

enum Theme {
    static let background = Color(red: 0.05, green: 0.06, blue: 0.09)
    static let surface = Color(red: 0.12, green: 0.13, blue: 0.17)
    static let surfaceHigh = Color(red: 0.18, green: 0.19, blue: 0.24)
    static let accent = Color(red: 0.16, green: 0.62, blue: 1.0)
    static let accentDark = Color(red: 0.07, green: 0.38, blue: 0.85)
    static let power = Color(red: 1.0, green: 0.31, blue: 0.31)
}

@MainActor
enum Haptics {
    private static let light = UIImpactFeedbackGenerator(style: .light)
    private static let medium = UIImpactFeedbackGenerator(style: .medium)

    static func tap() { light.impactOccurred() }
    static func strong() { medium.impactOccurred() }
}

/// Botão de controle: vibra ao tocar e, se `repeats`, repete enquanto você segura.
struct RemoteButton<Label: View>: View {
    var repeats = false
    let action: () -> Void
    @ViewBuilder let label: () -> Label

    @State private var pressed = false
    @State private var repeatTask: Task<Void, Never>?

    var body: some View {
        label()
            .scaleEffect(pressed ? 0.92 : 1)
            .opacity(pressed ? 0.75 : 1)
            .animation(.easeOut(duration: 0.12), value: pressed)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        guard !pressed else { return }
                        pressed = true
                        Haptics.tap()
                        action()
                        guard repeats else { return }
                        repeatTask = Task {
                            try? await Task.sleep(for: .milliseconds(450))
                            while !Task.isCancelled {
                                action()
                                Haptics.tap()
                                try? await Task.sleep(for: .milliseconds(130))
                            }
                        }
                    }
                    .onEnded { _ in
                        pressed = false
                        repeatTask?.cancel()
                        repeatTask = nil
                    }
            )
    }
}

/// Botão redondo com ícone SF Symbol.
struct CircleIconButton: View {
    let systemName: String
    var size: CGFloat = 56
    var tint: Color = .white
    var background: Color = Theme.surface
    var repeats = false
    let action: () -> Void

    var body: some View {
        RemoteButton(repeats: repeats, action: action) {
            Image(systemName: systemName)
                .font(.system(size: size * 0.36, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: size, height: size)
                .background(Circle().fill(background))
        }
    }
}

/// Pílula vertical com + e − (volume e canal).
struct RockerControl: View {
    let title: String
    let upSymbol: String
    let downSymbol: String
    let up: () -> Void
    let down: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            RemoteButton(repeats: true, action: up) {
                Image(systemName: upSymbol)
                    .font(.system(size: 20, weight: .bold))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            RemoteButton(repeats: true, action: down) {
                Image(systemName: downSymbol)
                    .font(.system(size: 20, weight: .bold))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .foregroundStyle(.white)
        .frame(width: 70, height: 140)
        .background(Capsule().fill(Theme.surface))
    }
}

/// Direcional circular com OK no centro.
struct DPadView: View {
    let press: (String) -> Void

    var body: some View {
        GeometryReader { geo in
            let size = min(geo.size.width, geo.size.height)
            let offset = size * 0.34
            ZStack {
                Circle()
                    .fill(LinearGradient(colors: [Theme.accent, Theme.accentDark],
                                         startPoint: .top, endPoint: .bottom))
                    .shadow(color: Theme.accent.opacity(0.35), radius: 18)

                arrow("chevron.up", "UP").offset(y: -offset)
                arrow("chevron.down", "DOWN").offset(y: offset)
                arrow("chevron.left", "LEFT").offset(x: -offset)
                arrow("chevron.right", "RIGHT").offset(x: offset)

                RemoteButton(action: { press("ENTER") }) {
                    Text("OK")
                        .font(.system(size: size * 0.11, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: size * 0.38, height: size * 0.38)
                        .background(Circle().fill(Theme.background.opacity(0.35)))
                }
            }
            .frame(width: size, height: size)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func arrow(_ symbol: String, _ key: String) -> some View {
        RemoteButton(repeats: true, action: { press(key) }) {
            Image(systemName: symbol)
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 60, height: 60)
        }
    }
}
