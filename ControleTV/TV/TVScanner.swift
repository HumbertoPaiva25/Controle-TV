import Foundation
import Network

enum NetworkInfo {
    /// IPv4 e máscara da interface Wi-Fi (en0), em ordem de host.
    static func wifiIPv4() -> (ip: UInt32, mask: UInt32)? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }

        for pointer in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let interface = pointer.pointee
            guard let addr = interface.ifa_addr, let netmask = interface.ifa_netmask,
                  addr.pointee.sa_family == UInt8(AF_INET),
                  String(cString: interface.ifa_name) == "en0" else { continue }
            let ip = addr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) {
                UInt32(bigEndian: $0.pointee.sin_addr.s_addr)
            }
            let mask = netmask.withMemoryRebound(to: sockaddr_in.self, capacity: 1) {
                UInt32(bigEndian: $0.pointee.sin_addr.s_addr)
            }
            return (ip, mask)
        }
        return nil
    }

    /// Endereços da sub-rede (limitada a /24 para a busca ser rápida).
    static func hosts(ip: UInt32, mask: UInt32) -> [String] {
        let mask = max(mask, 0xFFFF_FF00)
        let network = ip & mask
        let broadcast = network | ~mask
        guard broadcast > network + 1 else { return [] }
        return (network + 1 ..< broadcast).filter { $0 != ip }.map(format)
    }

    static func format(_ value: UInt32) -> String {
        "\(value >> 24 & 0xFF).\(value >> 16 & 0xFF).\(value >> 8 & 0xFF).\(value & 0xFF)"
    }

    static func isPrivateAddress(_ host: String) -> Bool {
        let parts = host.split(separator: ".").compactMap { Int($0) }
        guard parts.count == 4 else { return host.hasSuffix(".local") }
        switch (parts[0], parts[1]) {
        case (10, _), (192, 168), (169, 254): return true
        case (172, let second): return (16...31).contains(second)
        default: return false
        }
    }

    static func isValidIPv4(_ text: String) -> Bool {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count == 4 && parts.allSatisfy { part in
            guard let value = Int(part), String(value) == part else { return false }
            return (0...255).contains(value)
        }
    }
}

enum PortProbe {
    /// Testa se uma porta TCP aceita conexão.
    static func isOpen(host: String, port: UInt16, timeout: TimeInterval = 1.2) async -> Bool {
        await withCheckedContinuation { continuation in
            let connection = NWConnection(host: NWEndpoint.Host(host),
                                          port: NWEndpoint.Port(rawValue: port)!,
                                          using: .tcp)
            let once = Once()
            let finish: @Sendable (Bool) -> Void = { result in
                guard once.claim() else { return }
                connection.cancel()
                continuation.resume(returning: result)
            }
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready: finish(true)
                case .failed, .cancelled, .waiting: finish(false)
                default: break
                }
            }
            connection.start(queue: .global(qos: .userInitiated))
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { finish(false) }
        }
    }
}

final class Once: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false

    func claim() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if done { return false }
        done = true
        return true
    }
}

/// Procura TVs LG webOS na rede, testando as portas 3001 e 3000 de cada endereço.
@MainActor
final class TVScanner: ObservableObject {
    @Published private(set) var found: [SavedTV] = []
    @Published private(set) var isScanning = false
    @Published private(set) var message: String?

    func scan() async {
        guard !isScanning else { return }
        guard let wifi = NetworkInfo.wifiIPv4() else {
            message = "Conecte o iPhone ao mesmo Wi-Fi da TV."
            return
        }
        message = nil
        isScanning = true
        found = []

        let hosts = NetworkInfo.hosts(ip: wifi.ip, mask: wifi.mask)
        await withTaskGroup(of: String?.self) { group in
            for host in hosts {
                group.addTask {
                    if await PortProbe.isOpen(host: host, port: 3001) { return host }
                    if await PortProbe.isOpen(host: host, port: 3000) { return host }
                    return nil
                }
            }
            for await host in group {
                if let host {
                    found.append(SavedTV(host: host, name: "TV LG"))
                }
            }
        }

        found.sort { $0.host.compare($1.host, options: .numeric) == .orderedAscending }
        isScanning = false
        if found.isEmpty {
            message = "Nenhuma TV LG encontrada. Confira se a TV está ligada e se o app tem acesso à rede local (Ajustes > Privacidade > Rede Local)."
        }
    }
}
