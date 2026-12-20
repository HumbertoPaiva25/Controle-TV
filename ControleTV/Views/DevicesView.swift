import SwiftUI

/// Lista de TVs: salvas, encontradas no Wi-Fi e por IP manual.
struct DevicesView: View {
    @EnvironmentObject private var tv: LGTVClient
    @Environment(\.dismiss) private var dismiss
    @StateObject private var scanner = TVScanner()
    @State private var manualIP = ""

    var body: some View {
        NavigationStack {
            List {
                if !tv.saved.isEmpty {
                    Section("Minhas TVs") {
                        ForEach(tv.saved) { item in
                            row(item, saved: true)
                        }
                        .onDelete { offsets in
                            offsets.map { tv.saved[$0] }.forEach { tv.forget($0) }
                        }
                    }
                }

                Section {
                    ForEach(scanner.found.filter { found in !tv.saved.contains { $0.host == found.host } }) { item in
                        row(item, saved: false)
                    }
                    if scanner.isScanning {
                        HStack(spacing: 12) {
                            ProgressView()
                            Text("Procurando TVs no Wi-Fi…").foregroundStyle(.secondary)
                        }
                    } else if let message = scanner.message {
                        Text(message).font(.footnote).foregroundStyle(.secondary)
                    }
                } header: {
                    HStack {
                        Text("Encontradas na rede")
                        Spacer()
                        Button("Procurar de novo") { Task { await scanner.scan() } }
                            .font(.caption)
                            .disabled(scanner.isScanning)
                    }
                }

                Section {
                    HStack {
                        TextField("Ex.: 192.168.0.25", text: $manualIP)
                            .keyboardType(.decimalPad)
                        Button("Conectar") {
                            connect(SavedTV(host: manualIP, name: "TV LG"))
                        }
                        .disabled(!NetworkInfo.isValidIPv4(manualIP))
                    }
                } header: {
                    Text("Conectar pelo IP")
                } footer: {
                    Text("Na TV: Configurações > Geral > Rede > Wi-Fi > Configurações avançadas mostra o endereço IP.")
                }
            }
            .navigationTitle("Escolher TV")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fechar") { dismiss() }
                }
            }
            .task { await scanner.scan() }
        }
    }

    private func row(_ item: SavedTV, saved: Bool) -> some View {
        Button {
            connect(item)
        } label: {
            HStack(spacing: 14) {
                Image(systemName: "tv")
                    .font(.title3)
                    .foregroundStyle(Theme.accent)
                    .frame(width: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name).foregroundStyle(.primary)
                    Text(item.host).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if tv.current?.host == item.host && tv.isConnected {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                }
            }
        }
    }

    private func connect(_ item: SavedTV) {
        Haptics.tap()
        tv.connect(to: item)
        dismiss()
    }
}
