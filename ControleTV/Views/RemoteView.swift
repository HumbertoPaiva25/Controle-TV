import SwiftUI

struct RemoteView: View {
    @EnvironmentObject private var tv: LGTVClient
    @State private var useTouchpad = false
    @State private var sheet: SheetKind?

    enum SheetKind: String, Identifiable {
        case devices, keyboard, numbers, apps, inputs
        var id: String { rawValue }
    }

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()

            VStack(spacing: 18) {
                header

                controls
            }
            .padding(.horizontal, 22)
            .padding(.top, 8)

            statusOverlay
        }
        .sheet(item: $sheet) { kind in
            switch kind {
            case .devices: DevicesView()
            case .keyboard: KeyboardSheet()
            case .numbers: NumberPadSheet()
            case .apps: AppsSheet()
            case .inputs: InputsSheet()
            }
        }
        .onAppear {
            if let last = tv.lastTV {
                if tv.state == .idle { tv.connect(to: last) }
            } else {
                sheet = .devices
            }
        }
    }

    private var controls: some View {
            VStack(spacing: 18) {
                Picker("Modo", selection: $useTouchpad) {
                    Image(systemName: "circle.grid.cross").tag(false)
                    Image(systemName: "hand.draw").tag(true)
                }
                .pickerStyle(.segmented)
                .frame(width: 140)

                Group {
                    if useTouchpad {
                        TouchpadView()
                    } else {
                        DPadView { tv.button($0) }
                    }
                }
                .frame(height: 230)

                HStack {
                    CircleIconButton(systemName: "arrow.uturn.backward") { tv.button("BACK") }
                    Spacer()
                    CircleIconButton(systemName: "house.fill") { tv.button("HOME") }
                    Spacer()
                    CircleIconButton(systemName: "gearshape.fill") { tv.button("MENU") }
                    Spacer()
                    CircleIconButton(systemName: "xmark") { tv.button("EXIT") }
                }

                HStack(alignment: .center) {
                    RockerControl(title: "VOL", upSymbol: "plus", downSymbol: "minus",
                                  up: { tv.volumeUp() }, down: { tv.volumeDown() })
                    Spacer()
                    VStack(spacing: 14) {
                        CircleIconButton(systemName: "speaker.slash.fill", size: 52) { tv.mute() }
                        CircleIconButton(systemName: "info", size: 52) { tv.button("INFO") }
                    }
                    Spacer()
                    RockerControl(title: "CH", upSymbol: "chevron.up", downSymbol: "chevron.down",
                                  up: { tv.channelUp() }, down: { tv.channelDown() })
                }
                .padding(.horizontal, 12)

                HStack {
                    CircleIconButton(systemName: "backward.fill", size: 48) { tv.rewind() }
                    Spacer()
                    CircleIconButton(systemName: "play.fill", size: 48) { tv.play() }
                    Spacer()
                    CircleIconButton(systemName: "pause.fill", size: 48) { tv.pause() }
                    Spacer()
                    CircleIconButton(systemName: "forward.fill", size: 48) { tv.fastForward() }
                }
                .padding(.horizontal, 8)

                bottomBar
            }
            .allowsHitTesting(tv.isConnected)
            .opacity(tv.isConnected ? 1 : 0.45)
    }

    private var header: some View {
        HStack {
            CircleIconButton(systemName: "power", size: 48, tint: Theme.power) { tv.powerOff() }
            Spacer()
            Button {
                sheet = .devices
            } label: {
                HStack(spacing: 6) {
                    Circle()
                        .fill(tv.isConnected ? Color.green : Color.orange)
                        .frame(width: 8, height: 8)
                    Text(tv.current?.name ?? "Escolher TV")
                        .font(.headline)
                        .lineLimit(1)
                    Image(systemName: "chevron.down").font(.caption.weight(.bold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Capsule().fill(Theme.surface))
            }
            Spacer()
            CircleIconButton(systemName: "rectangle.on.rectangle", size: 48) { sheet = .inputs }
        }
    }

    private var bottomBar: some View {
        HStack {
            bottomItem("keyboard", "Teclado") { sheet = .keyboard }
            bottomItem("circle.grid.3x3.fill", "Números") { sheet = .numbers }
            bottomItem("square.grid.2x2.fill", "Apps") { sheet = .apps }
            bottomItem("display", "Tela off") { tv.screenOff() }
        }
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 22).fill(Theme.surface))
    }

    private func bottomItem(_ symbol: String, _ title: String, action: @escaping () -> Void) -> some View {
        RemoteButton(action: action) {
            VStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 20))
                Text(title).font(.caption2)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 48)
        }
    }

    @ViewBuilder
    private var statusOverlay: some View {
        switch tv.state {
        case .connecting:
            statusCard(icon: nil, title: "Conectando à TV…", detail: tv.current?.host, button: nil)
        case .waitingForPairing:
            statusCard(icon: "tv.badge.wifi", title: "Aceite na TV",
                       detail: "Um aviso apareceu na tela da TV. Use o controle original para escolher Aceitar. Isso só acontece na primeira vez.",
                       button: nil)
        case .failed(let message):
            statusCard(icon: "wifi.exclamationmark", title: "Sem conexão", detail: message,
                       button: ("Tentar de novo", { tv.reconnect() }))
        case .idle where tv.current == nil && sheet == nil:
            statusCard(icon: "tv", title: "Nenhuma TV escolhida", detail: nil,
                       button: ("Escolher TV", { sheet = .devices }))
        default:
            EmptyView()
        }
    }

    private func statusCard(icon: String?, title: String, detail: String?,
                            button: (String, () -> Void)?) -> some View {
        VStack(spacing: 14) {
            if let icon {
                Image(systemName: icon).font(.system(size: 40)).foregroundStyle(Theme.accent)
            } else {
                ProgressView().controlSize(.large)
            }
            Text(title).font(.title3.weight(.semibold))
            if let detail {
                Text(detail).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            if let button {
                Button(button.0, action: button.1)
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.accent)
            }
            Button("Trocar de TV") { sheet = .devices }
                .font(.footnote)
        }
        .padding(24)
        .frame(maxWidth: 320)
        .background(RoundedRectangle(cornerRadius: 24).fill(Theme.surfaceHigh))
        .shadow(radius: 30)
    }
}
