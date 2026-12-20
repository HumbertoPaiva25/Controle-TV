import SwiftUI

/// Área de toque. Dois modos:
/// - Deslizar: cada arrasto vira seta; toque = OK.
/// - Ponteiro: move o cursor "Magic Remote" da LG; toque = clique.
struct TouchpadView: View {
    @EnvironmentObject private var tv: LGTVClient
    @State private var pointerMode = false
    @State private var anchor: CGSize = .zero
    @State private var last: CGSize = .zero
    @State private var moved = false

    private let step: CGFloat = 45

    var body: some View {
        VStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 28)
                    .fill(Theme.surface)
                    .overlay(
                        RoundedRectangle(cornerRadius: 28)
                            .strokeBorder(Theme.accent.opacity(0.5), lineWidth: 1)
                    )
                VStack(spacing: 8) {
                    Image(systemName: pointerMode ? "cursorarrow.motionlines" : "hand.draw")
                        .font(.system(size: 34))
                    Text(pointerMode ? "Arraste para mover o cursor\nToque para clicar"
                                     : "Deslize para navegar\nToque para OK")
                        .font(.footnote)
                        .multilineTextAlignment(.center)
                }
                .foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
            .gesture(drag)

            Picker("Modo", selection: $pointerMode) {
                Text("Deslizar").tag(false)
                Text("Ponteiro").tag(true)
            }
            .pickerStyle(.segmented)
            .frame(width: 220)
        }
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                let t = value.translation
                if abs(t.width) > 8 || abs(t.height) > 8 { moved = true }
                if pointerMode {
                    let dx = Int((t.width - last.width) * 1.6)
                    let dy = Int((t.height - last.height) * 1.6)
                    if dx != 0 || dy != 0 {
                        tv.move(dx: dx, dy: dy)
                        last = t
                    }
                } else {
                    let dx = t.width - anchor.width
                    let dy = t.height - anchor.height
                    if abs(dx) >= step, abs(dx) >= abs(dy) {
                        tv.button(dx > 0 ? "RIGHT" : "LEFT")
                        anchor.width += dx > 0 ? step : -step
                        Haptics.tap()
                    } else if abs(dy) >= step {
                        tv.button(dy > 0 ? "DOWN" : "UP")
                        anchor.height += dy > 0 ? step : -step
                        Haptics.tap()
                    }
                }
            }
            .onEnded { _ in
                if !moved {
                    Haptics.strong()
                    if pointerMode { tv.click() } else { tv.button("ENTER") }
                }
                anchor = .zero
                last = .zero
                moved = false
            }
    }
}
