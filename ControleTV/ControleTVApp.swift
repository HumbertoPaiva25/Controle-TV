import SwiftUI

@main
struct ControleTVApp: App {
    @StateObject private var tv = LGTVClient()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RemoteView()
                .environmentObject(tv)
                .preferredColorScheme(.dark)
                .tint(Theme.accent)
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                // Ao voltar para o app, reconecta se a conexão caiu.
                if case .failed = tv.state { tv.reconnect() }
                if tv.state == .idle, tv.current != nil { tv.reconnect() }
            case .background:
                tv.disconnect()
            default:
                break
            }
        }
    }
}
