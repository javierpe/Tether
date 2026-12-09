import Foundation

/// El mDNS integrado de adb no siempre ve los teléfonos (`adb mdns services` salía vacío), así que se
/// descubren con Bonjour de macOS y a adb solo se le pasa `ip:puerto`.
///
/// `NetService` está deprecado pero es la vía que no abre un TCP al servicio de vinculación (abrirlo
/// podría romper la sesión de pairing). Cada llamada usa su propia instancia y el RunLoop del hilo
/// que la llama. Bloquea: siempre en segundo plano.
final class Bonjour: NSObject, NetServiceBrowserDelegate, NetServiceDelegate {
    struct Service: Sendable { let name: String; let address: String }

    private var pending: [NetService] = []
    private var results: [Service] = []
    private var firstResultAt: Date?

    /// Busca y resuelve servicios de un tipo; devuelve nombre e IPv4:puerto.
    /// `settle`: segundos a esperar después del primer resultado; `nil` espera todo el `timeout`.
    static func resolve(type: String, timeout: TimeInterval, settle: TimeInterval? = 0.4) -> [Service] {
        Bonjour().run(type: type, timeout: timeout, settle: settle)
    }

    private func run(type: String, timeout: TimeInterval, settle: TimeInterval?) -> [Service] {
        let browser = NetServiceBrowser()
        browser.delegate = self
        browser.searchForServices(ofType: type, inDomain: "local.")
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.1))
            if let settle, let first = firstResultAt, Date().timeIntervalSince(first) > settle { break }
        }
        browser.stop()
        pending.forEach { $0.stop() }
        return results
    }

    func netServiceBrowser(_ browser: NetServiceBrowser, didFind service: NetService, moreComing: Bool) {
        service.delegate = self
        pending.append(service)
        service.resolve(withTimeout: 3)
    }

    func netServiceDidResolveAddress(_ sender: NetService) {
        guard sender.port > 0, let ip = sender.addresses?.lazy.compactMap(Bonjour.ipv4).first else { return }
        let address = "\(ip):\(sender.port)"
        guard !results.contains(where: { $0.address == address }) else { return }
        results.append(Service(name: sender.name, address: address))
        if firstResultAt == nil { firstResultAt = Date() }
    }

    private static func ipv4(_ data: Data) -> String? {
        data.withUnsafeBytes { raw -> String? in
            guard let base = raw.baseAddress, raw.count >= MemoryLayout<sockaddr_in>.size else { return nil }
            guard base.assumingMemoryBound(to: sockaddr.self).pointee.sa_family == sa_family_t(AF_INET) else { return nil }
            var addr = base.assumingMemoryBound(to: sockaddr_in.self).pointee.sin_addr
            var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
            guard inet_ntop(AF_INET, &addr, &buffer, socklen_t(INET_ADDRSTRLEN)) != nil else { return nil }
            return String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        }
    }
}
