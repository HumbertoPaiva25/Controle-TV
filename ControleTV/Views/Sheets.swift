import SwiftUI

/// Teclado: o que você digita aparece na hora no campo de texto da TV.
struct KeyboardSheet: View {
    @EnvironmentObject private var tv: LGTVClient
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Text("Abra um campo de texto na TV (como a busca do YouTube) e digite aqui.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                TextField("Digite…", text: $text)
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .focused($focused)
                    .submitLabel(.send)
                    .onSubmit { tv.sendEnter() }
                    .onChange(of: text) { old, new in sync(from: old, to: new) }

                HStack(spacing: 12) {
                    Button {
                        text = "" // o onChange apaga o texto na TV
                    } label: {
                        Label("Limpar", systemImage: "xmark.circle")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)

                    Button {
                        tv.sendEnter()
                    } label: {
                        Label("Enviar", systemImage: "return")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                }
                Spacer()
            }
            .padding()
            .navigationTitle("Teclado")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("OK") { dismiss() } }
            }
            .onAppear { focused = true }
        }
    }

    /// Manda para a TV só a diferença entre o texto antigo e o novo.
    private func sync(from old: String, to new: String) {
        let common = zip(old, new).prefix(while: { $0.0 == $0.1 }).count
        tv.deleteCharacters(old.count - common)
        tv.insertText(String(new.dropFirst(common)))
    }
}

/// Teclado numérico e botões coloridos.
struct NumberPadSheet: View {
    @EnvironmentObject private var tv: LGTVClient

    private let keys = ["1", "2", "3", "4", "5", "6", "7", "8", "9", "DASH", "0", "ENTER"]
    private let colors: [(String, Color)] = [("RED", .red), ("GREEN", .green), ("YELLOW", .yellow), ("BLUE", .blue)]

    var body: some View {
        VStack(spacing: 18) {
            Text("Números").font(.headline).padding(.top, 20)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 3), spacing: 14) {
                ForEach(keys, id: \.self) { key in
                    RemoteButton(action: { tv.button(key) }) {
                        Group {
                            switch key {
                            case "DASH": Text("–")
                            case "ENTER": Image(systemName: "checkmark")
                            default: Text(key)
                            }
                        }
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 56)
                        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.surfaceHigh))
                    }
                }
            }
            HStack(spacing: 14) {
                ForEach(colors, id: \.0) { item in
                    RemoteButton(action: { tv.button(item.0) }) {
                        Capsule().fill(item.1).frame(height: 22)
                    }
                }
            }
            Spacer()
        }
        .padding(.horizontal, 24)
        .presentationDetents([.medium])
        .presentationBackground(Theme.background)
    }
}

/// Apps instalados na TV, com o ícone de cada um.
struct AppsSheet: View {
    @EnvironmentObject private var tv: LGTVClient
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                if tv.apps.isEmpty {
                    ProgressView().padding(.top, 60)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 16)], spacing: 20) {
                    ForEach(tv.apps) { app in
                        Button {
                            Haptics.tap()
                            tv.launch(app)
                            dismiss()
                        } label: {
                            VStack(spacing: 8) {
                                AsyncImage(url: app.icon) { image in
                                    image.resizable().scaledToFit()
                                } placeholder: {
                                    Image(systemName: "app.fill")
                                        .font(.system(size: 30))
                                        .foregroundStyle(Theme.accent)
                                }
                                .frame(width: 80, height: 80)
                                .background(RoundedRectangle(cornerRadius: 18).fill(Theme.surfaceHigh))
                                .clipShape(RoundedRectangle(cornerRadius: 18))

                                Text(app.title)
                                    .font(.caption)
                                    .lineLimit(1)
                                    .foregroundStyle(.primary)
                            }
                        }
                    }
                }
                .padding()
            }
            .navigationTitle("Apps da TV")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("OK") { dismiss() } }
            }
            .task { if tv.apps.isEmpty { await tv.loadApps() } }
        }
    }
}

/// Entradas: HDMI, TV ao vivo etc.
struct InputsSheet: View {
    @EnvironmentObject private var tv: LGTVClient
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if tv.inputs.isEmpty {
                    Text("Nenhuma entrada encontrada.").foregroundStyle(.secondary)
                }
                ForEach(tv.inputs) { input in
                    Button {
                        Haptics.tap()
                        tv.switchInput(input)
                        dismiss()
                    } label: {
                        Label(input.label, systemImage: "cable.connector")
                    }
                }
            }
            .navigationTitle("Entradas")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("OK") { dismiss() } }
            }
            .task { await tv.loadInputs() }
        }
        .presentationDetents([.medium, .large])
    }
}
