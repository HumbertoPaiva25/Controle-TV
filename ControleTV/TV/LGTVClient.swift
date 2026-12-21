import Foundation
import SwiftUI

/// Uma TV salva no app.
struct SavedTV: Codable, Identifiable, Hashable {
    var host: String
    var name: String
    var id: String { host }
}

struct TVApp: Identifiable, Hashable {
    let id: String
    let title: String
    let icon: URL?
}

struct TVInput: Identifiable, Hashable {
    let id: String
    let label: String
}

enum TVError: LocalizedError {
    case notConnected
    case timeout
    case tv(String)

    var errorDescription: String? {
        switch self {
        case .notConnected: return "A TV não está conectada."
        case .timeout: return "A TV não respondeu."
        case .tv(let message): return message
        }
    }
}

/// Cliente para TVs LG webOS (protocolo SSAP via WebSocket).
/// webOS recente (como o webOS 25) usa wss na porta 3001 com certificado próprio.
/// Modelos antigos usam ws na porta 3000. O cliente tenta as duas.
@MainActor
final class LGTVClient: ObservableObject {
    enum State: Equatable {
        case idle
        case connecting
        case waitingForPairing
        case connected
        case failed(String)
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var current: SavedTV?
    @Published private(set) var saved: [SavedTV] = []
    @Published private(set) var apps: [TVApp] = []
    @Published private(set) var inputs: [TVInput] = []

    private let session: URLSession
    private var socket: URLSessionWebSocketTask?
    private var pointer: URLSessionWebSocketTask?
    private var isSecure = false
    private var pending: [String: CheckedContinuation<[String: Any], Error>] = [:]
    private var counter = 0
    private var connectionID = UUID()
    private var pingTask: Task<Void, Never>?

    private let defaults = UserDefaults.standard
    private let savedKey = "savedTVs"
    private let lastKey = "lastTVHost"

    init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 10
        session = URLSession(configuration: config, delegate: LocalTrustDelegate(), delegateQueue: nil)
        if let data = defaults.data(forKey: savedKey),
           let list = try? JSONDecoder().decode([SavedTV].self, from: data) {
            saved = list
        }
    }

    var isConnected: Bool { state == .connected }

    var lastTV: SavedTV? {
        guard let host = defaults.string(forKey: lastKey) else { return nil }
        return saved.first { $0.host == host }
    }

    // MARK: - Conexão

    func connect(to tv: SavedTV) {
        disconnect()
        current = tv
        state = .connecting
        let id = UUID()
        connectionID = id

        Task {
            let urls = [URL(string: "wss://\(tv.host):3001/")!, URL(string: "ws://\(tv.host):3000/")!]
            for url in urls {
                guard connectionID == id else { return }
                let task = session.webSocketTask(with: url)
                task.maximumMessageSize = 8 * 1024 * 1024
                task.resume()
                socket = task
                isSecure = url.scheme == "wss"
                var opened = false
                do {
                    try await task.send(.string(registerMessage(clientKey: clientKey(for: tv.host))))
                    opened = true
                    try await receiveLoop(task, id: id)
                    return
                } catch {
                    guard connectionID == id else { return }
                    task.cancel(with: .goingAway, reason: nil)
                    if opened && (state == .connected || state == .waitingForPairing) {
                        connectionLost()
                        return
                    }
                    if case .failed = state { return }
                }
            }
            if connectionID == id {
                state = .failed("Não consegui falar com a TV. Confira se ela está ligada e no mesmo Wi-Fi do iPhone.")
            }
        }
    }

    func reconnect() {
        if let tv = current ?? lastTV { connect(to: tv) }
    }

    func disconnect() {
        connectionID = UUID()
        pingTask?.cancel()
        pingTask = nil
        socket?.cancel(with: .goingAway, reason: nil)
        pointer?.cancel(with: .goingAway, reason: nil)
        socket = nil
        pointer = nil
        failPending(TVError.notConnected)
        state = .idle
    }

    func forget(_ tv: SavedTV) {
        saved.removeAll { $0.host == tv.host }
        persistSaved()
        defaults.removeObject(forKey: "lg.clientKey.\(tv.host)")
        if current?.host == tv.host {
            disconnect()
            current = nil
        }
    }

    private func connectionLost() {
        pingTask?.cancel()
        socket = nil
        pointer = nil
        failPending(TVError.notConnected)
        state = .failed("A conexão com a TV caiu.")
    }

    private func receiveLoop(_ task: URLSessionWebSocketTask, id: UUID) async throws {
        while true {
            let message = try await task.receive()
            guard connectionID == id else { return }
            switch message {
            case .string(let text): handle(Data(text.utf8))
            case .data(let data): handle(data)
            @unknown default: break
            }
        }
    }

    private func handle(_ data: Data) {
        guard let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return }
        let type = obj["type"] as? String
        let id = obj["id"] as? String
        let payload = obj["payload"] as? [String: Any] ?? [:]

        if id == "register_0" {
            switch type {
            case "response":
                if payload["pairingType"] as? String == "PROMPT" { state = .waitingForPairing }
            case "registered":
                if let key = payload["client-key"] as? String, let host = current?.host {
                    defaults.set(key, forKey: "lg.clientKey.\(host)")
                }
                didRegister()
            case "error" where (obj["error"] as? String ?? "").contains("blacklisted certificate") && !useUnsigned:
                // Firmwares novos (webOS 25/26) bloqueiam o manifesto assinado. Tenta sem a parte "signed".
                useUnsigned = true
                defaults.set(true, forKey: "lg.unsigned")
                if let socket, let host = current?.host {
                    socket.send(.string(registerMessage(clientKey: clientKey(for: host)))) { _ in }
                }
            case "error":
                if let host = current?.host { defaults.removeObject(forKey: "lg.clientKey.\(host)") }
                state = .failed("A TV recusou o pareamento. Toque em tentar de novo e aceite o pedido na tela da TV.")
            default:
                break
            }
            return
        }

        if let id, let continuation = pending.removeValue(forKey: id) {
            if type == "error" {
                continuation.resume(throwing: TVError.tv(obj["error"] as? String ?? "Erro da TV"))
            } else {
                continuation.resume(returning: payload)
            }
        }
    }

    private func didRegister() {
        state = .connected
        if let tv = current {
            defaults.set(tv.host, forKey: lastKey)
            if !saved.contains(where: { $0.host == tv.host }) {
                saved.append(tv)
                persistSaved()
            }
            Task {
                await openPointer()
                if let info = try? await request("ssap://system/getSystemInfo"),
                   let model = info["modelName"] as? String, !model.isEmpty {
                    var updated = tv
                    updated.name = "LG \(model)"
                    updateSaved(updated)
                }
                await loadApps()
                await loadInputs()
            }
        }
        pingTask?.cancel()
        pingTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(15))
                self?.socket?.sendPing { _ in }
            }
        }
    }

    private func updateSaved(_ tv: SavedTV) {
        current = tv
        if let index = saved.firstIndex(where: { $0.host == tv.host }) {
            saved[index] = tv
        } else {
            saved.append(tv)
        }
        persistSaved()
    }

    private func persistSaved() {
        if let data = try? JSONEncoder().encode(saved) { defaults.set(data, forKey: savedKey) }
    }

    private func clientKey(for host: String) -> String? {
        defaults.string(forKey: "lg.clientKey.\(host)")
    }

    private func failPending(_ error: Error) {
        let all = pending
        pending.removeAll()
        all.values.forEach { $0.resume(throwing: error) }
    }

    // MARK: - Requisições SSAP

    @discardableResult
    func request(_ uri: String, _ payload: [String: Any]? = nil) async throws -> [String: Any] {
        guard let socket, state == .connected else { throw TVError.notConnected }
        counter += 1
        let id = "req_\(counter)"
        var obj: [String: Any] = ["type": "request", "id": id, "uri": uri]
        if let payload { obj["payload"] = payload }
        let text = String(decoding: try JSONSerialization.data(withJSONObject: obj), as: UTF8.self)

        return try await withCheckedThrowingContinuation { continuation in
            pending[id] = continuation
            Task {
                do {
                    try await socket.send(.string(text))
                } catch {
                    pending.removeValue(forKey: id)?.resume(throwing: error)
                }
            }
            Task {
                try? await Task.sleep(for: .seconds(8))
                pending.removeValue(forKey: id)?.resume(throwing: TVError.timeout)
            }
        }
    }

    /// Envia sem esperar resposta.
    func fire(_ uri: String, _ payload: [String: Any]? = nil) {
        Task { try? await request(uri, payload) }
    }

    // MARK: - Ponteiro e botões (socket de entrada)

    private func openPointer() async {
        guard let response = try? await request("ssap://com.webos.service.networkinput/getPointerInputSocket"),
              var path = response["socketPath"] as? String else { return }
        if isSecure, path.hasPrefix("ws://") {
            path = path.replacingOccurrences(of: "ws://", with: "wss://")
                .replacingOccurrences(of: ":3000/", with: ":3001/")
        }
        guard let url = URL(string: path) else { return }
        let task = session.webSocketTask(with: url)
        task.resume()
        pointer = task
        Task { [weak self] in
            while true {
                do { _ = try await task.receive() } catch {
                    if self?.pointer === task { self?.pointer = nil }
                    break
                }
            }
        }
    }

    private func sendPointer(_ text: String) {
        guard isConnected else { return }
        if let pointer {
            pointer.send(.string(text)) { _ in }
        } else {
            Task {
                await openPointer()
                pointer?.send(.string(text)) { _ in }
            }
        }
    }

    /// Botão do controle físico: UP, DOWN, LEFT, RIGHT, ENTER, BACK, HOME, MENU, EXIT,
    /// MUTE, VOLUMEUP, VOLUMEDOWN, CHANNELUP, CHANNELDOWN, 0-9, DASH, INFO, RED, GREEN...
    func button(_ name: String) {
        sendPointer("type:button\nname:\(name)\n\n")
    }

    func move(dx: Int, dy: Int) {
        guard dx != 0 || dy != 0 else { return }
        sendPointer("type:move\ndx:\(dx)\ndy:\(dy)\ndown:0\n\n")
    }

    func click() {
        sendPointer("type:click\n\n")
    }

    func scroll(dx: Int, dy: Int) {
        sendPointer("type:scroll\ndx:\(dx)\ndy:\(dy)\n\n")
    }

    // MARK: - Comandos

    func volumeUp() { fire("ssap://audio/volumeUp") }
    func volumeDown() { fire("ssap://audio/volumeDown") }
    func mute() { button("MUTE") }
    func channelUp() { fire("ssap://tv/channelUp") }
    func channelDown() { fire("ssap://tv/channelDown") }
    func play() { fire("ssap://media.controls/play") }
    func pause() { fire("ssap://media.controls/pause") }
    func rewind() { fire("ssap://media.controls/rewind") }
    func fastForward() { fire("ssap://media.controls/fastForward") }
    func powerOff() { fire("ssap://system/turnOff") }
    func screenOff() { fire("ssap://com.webos.service.tvpower/power/turnOffScreen") }

    func launch(_ app: TVApp) { fire("ssap://system.launcher/launch", ["id": app.id]) }
    func switchInput(_ input: TVInput) { fire("ssap://tv/switchInput", ["inputId": input.id]) }

    func insertText(_ text: String) {
        guard !text.isEmpty else { return }
        fire("ssap://com.webos.service.ime/insertText", ["text": text, "replace": 0])
    }

    func deleteCharacters(_ count: Int) {
        guard count > 0 else { return }
        fire("ssap://com.webos.service.ime/deleteCharacters", ["count": count])
    }

    func sendEnter() { fire("ssap://com.webos.service.ime/sendEnterKey") }

    func loadApps() async {
        guard let response = try? await request("ssap://com.webos.applicationManager/listLaunchPoints"),
              let points = response["launchPoints"] as? [[String: Any]] else { return }
        apps = points.compactMap { point in
            guard let id = point["id"] as? String, let title = point["title"] as? String else { return nil }
            let icon = (point["largeIcon"] as? String) ?? (point["icon"] as? String)
            return TVApp(id: id, title: title, icon: icon.flatMap(URL.init(string:)))
        }
    }

    func loadInputs() async {
        guard let response = try? await request("ssap://tv/getExternalInputList"),
              let devices = response["devices"] as? [[String: Any]] else { return }
        inputs = devices.compactMap { device in
            guard let id = device["id"] as? String else { return nil }
            return TVInput(id: id, label: (device["label"] as? String) ?? id)
        }
    }

    // MARK: - Registro

    private lazy var useUnsigned = defaults.bool(forKey: "lg.unsigned")

    private func registerMessage(clientKey: String?) -> String {
        var payload = Self.registrationPayload
        if useUnsigned, var manifest = payload["manifest"] as? [String: Any] {
            manifest.removeValue(forKey: "signed")
            manifest["appVersion"] = "1.0"
            var permissions = manifest["permissions"] as? [String] ?? []
            permissions += ["CONTROL_INPUT_TEXT", "CONTROL_MOUSE_AND_KEYBOARD"]
            manifest["permissions"] = permissions
            payload["manifest"] = manifest
        }
        if let clientKey { payload["client-key"] = clientKey }
        let obj: [String: Any] = ["type": "register", "id": "register_0", "payload": payload]
        let data = (try? JSONSerialization.data(withJSONObject: obj)) ?? Data()
        return String(decoding: data, as: UTF8.self)
    }

    /// Manifesto público usado por apps de controle para LG webOS.
    private static let registrationPayload: [String: Any] = [
        "forcePairing": false,
        "pairingType": "PROMPT",
        "manifest": [
            "manifestVersion": 1,
            "appVersion": "1.1",
            "signed": [
                "created": "20140509",
                "appId": "com.lge.test",
                "vendorId": "com.lge",
                "localizedAppNames": ["": "LG Remote App", "ko-KR": "리모컨 앱", "zxx-XX": "ЛГ Rэмotэ AПП"],
                "localizedVendorNames": ["": "LG Electronics"],
                "permissions": [
                    "TEST_SECURE", "CONTROL_INPUT_TEXT", "CONTROL_MOUSE_AND_KEYBOARD", "READ_INSTALLED_APPS",
                    "READ_LGE_SDX", "READ_NOTIFICATIONS", "SEARCH", "WRITE_SETTINGS", "WRITE_NOTIFICATION_ALERT",
                    "CONTROL_POWER", "READ_CURRENT_CHANNEL", "READ_RUNNING_APPS", "READ_UPDATE_INFO",
                    "UPDATE_FROM_REMOTE_APP", "READ_LGE_TV_INPUT_EVENTS", "READ_TV_CURRENT_TIME",
                ],
                "serial": "2f930e2d2cfe083771f68e4fe7bb07",
            ] as [String: Any],
            "permissions": [
                "LAUNCH", "LAUNCH_WEBAPP", "APP_TO_APP", "CLOSE", "TEST_OPEN", "TEST_PROTECTED", "CONTROL_AUDIO",
                "CONTROL_DISPLAY", "CONTROL_INPUT_JOYSTICK", "CONTROL_INPUT_MEDIA_RECORDING",
                "CONTROL_INPUT_MEDIA_PLAYBACK", "CONTROL_INPUT_TV", "CONTROL_POWER", "READ_APP_STATUS",
                "READ_CURRENT_CHANNEL", "READ_INPUT_DEVICE_LIST", "READ_NETWORK_STATE", "READ_RUNNING_APPS",
                "READ_TV_CHANNEL_LIST", "WRITE_NOTIFICATION_TOAST", "READ_POWER_STATE", "READ_COUNTRY_INFO",
                "READ_SETTINGS", "CONTROL_TV_SCREEN", "CONTROL_TV_STANBY", "CONTROL_FAVORITE_GROUP",
                "CONTROL_USER_INFO", "CHECK_BLUETOOTH_DEVICE", "CONTROL_BLUETOOTH", "CONTROL_TIMER_INFO",
                "STB_INTERNAL_CONNECTION", "CONTROL_RECORDING", "READ_RECORDING_STATE", "WRITE_RECORDING_LIST",
                "READ_RECORDING_LIST", "READ_RECORDING_SCHEDULE", "WRITE_RECORDING_SCHEDULE",
                "READ_STORAGE_DEVICE_LIST", "READ_TV_PROGRAM_INFO", "CONTROL_BOX_CHANNEL", "READ_TV_ACR_AUTH_TOKEN",
                "READ_TV_CONTENT_STATE", "READ_TV_CURRENT_TIME", "ADD_LAUNCHER_CHANNEL", "SET_CHANNEL_SKIP",
                "RELEASE_CHANNEL_SKIP", "CONTROL_CHANNEL_BLOCK", "DELETE_SELECT_CHANNEL", "CONTROL_CHANNEL_GROUP",
                "SCAN_TV_CHANNELS", "CONTROL_TV_POWER", "CONTROL_WOL",
            ],
            "signatures": [
                [
                    "signatureVersion": 1,
                    "signature": "eyJhbGdvcml0aG0iOiJSU0EtU0hBMjU2Iiwia2V5SWQiOiJ0ZXN0LXNpZ25pbmctY2VydCIsInNpZ25hdHVyZVZlcnNpb24iOjF9.hrVRgjCwXVvE2OOSpDZ58hR+59aFNwYDyjQgKk3auukd7pcegmE2CzPCa0bJ0ZsRAcKkCTJrWo5iDzNhMBWRyaMOv5zWSrthlf7G128qvIlpMT0YNY+n/FaOHE73uLrS/g7swl3/qH/BGFG2Hu4RlL48eb3lLKqTt2xKHdCs6Cd4RMfJPYnzgvI4BNrFUKsjkcu+WD4OO2A27Pq1n50cMchmcaXadJhGrOqH5YmHdOCj5NSHzJYrsW0HPlpuAx/ECMeIZYDh6RMqaFM2DXzdKX9NmmyqzJ3o/0lkk/N97gfVRLW5hA29yeAwaCViZNCP8iC9aO0q9fQojoa7NQnAtw==",
                ] as [String: Any],
            ],
        ] as [String: Any],
    ]
}

/// A TV usa um certificado próprio (autoassinado) na porta 3001.
/// Aceitamos o certificado só para endereços da rede local.
final class LocalTrustDelegate: NSObject, URLSessionDelegate {
    func urlSession(_ session: URLSession,
                    didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        if challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
           let trust = challenge.protectionSpace.serverTrust,
           NetworkInfo.isPrivateAddress(challenge.protectionSpace.host) {
            completionHandler(.useCredential, URLCredential(trust: trust))
        } else {
            completionHandler(.performDefaultHandling, nil)
        }
    }
}
