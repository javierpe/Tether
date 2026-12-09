import Foundation

struct ADBError: Error, Equatable, Sendable {
    let title: String
    let message: String
    init(_ message: String, title: String = "No se pudo completar") {
        self.title = title
        self.message = message
    }
}

/// Comandos de adb. Todos bloquean (con límite de tiempo): llamar en segundo plano.
enum ADB {
    static let connectService = "_adb-tls-connect._tcp."
    static let pairingService = "_adb-tls-pairing._tcp."
    static let missing = ADBError("Tether necesita adb (Android Platform-Tools). Instálalo con brew install android-platform-tools o con Android Studio.", title: "Falta adb")

    /// ¿Está corriendo el servidor de adb? (puerto 5037). Evita arrancarlo solo para consultar.
    static var isServerRunning: Bool {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = in_port_t(5037).bigEndian
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")
        let result = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        return result == 0
    }

    @discardableResult
    static func run(_ args: [String], timeout: TimeInterval = 10) -> String {
        guard let path = Tools.adb else { return "" }
        return Shell.run(path, args, timeout: timeout).output
    }

    /// Pares (serial, estado) de `adb devices`.
    static func transports() -> [(serial: String, state: String)] {
        run(["devices"], timeout: 6).split(separator: "\n").dropFirst().compactMap { line in
            let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            guard parts.count >= 2 else { return nil }
            return (String(parts[0]), String(parts[1]))
        }
    }

    static func isWireless(_ serial: String) -> Bool {
        serial.contains(":") || serial.contains("_adb-tls-connect")
    }

    /// "adb-45221FDAS0082N-VKdlZ4" o "adb-45221FDAS0082N-VKdlZ4._adb-tls-connect._tcp" → "45221FDAS0082N".
    static func hardwareID(fromServiceName name: String) -> String? {
        let instance = name.components(separatedBy: "._adb").first ?? name
        guard instance.hasPrefix("adb-") else { return nil }
        let rest = instance.dropFirst(4)
        guard let dash = rest.lastIndex(of: "-") else { return String(rest) }
        return String(rest[..<dash])
    }

    /// Versión legible: "37.0.3" de "Version 37.0.3-12345".
    static func version(at path: String) -> String? {
        let output = Shell.run(path, ["version"], timeout: 4).output
        guard let line = output.split(separator: "\n").first(where: { $0.hasPrefix("Version ") }) else { return nil }
        return line.dropFirst("Version ".count).split(separator: "-").first.map(String.init)
    }

    static func connect(address: String) -> Result<Void, ADBError> {
        guard Tools.adb != nil else { return .failure(missing) }
        run(["start-server"])
        let output = run(["connect", address], timeout: 8)
        if output.contains("connected to") { return .success(()) } // también "already connected to"
        let detail = output.trimmingCharacters(in: .whitespacesAndNewlines)
        return .failure(ADBError("""
        Revisa que el teléfono siga con Depuración inalámbrica activada y en la misma red Wi‑Fi.

        adb: \(detail.isEmpty ? "sin respuesta" : detail)
        """, title: "No se pudo conectar"))
    }

    /// `adb pair`; devuelve el número de serie del teléfono vinculado.
    static func pair(address: String, code: String) -> Result<String, ADBError> {
        guard Tools.adb != nil else { return .failure(missing) }
        run(["start-server"])
        let output = run(["pair", address, code], timeout: 15)
        if output.contains("Successfully paired") {
            // "Successfully paired to 1.2.3.4:5 [guid=adb-SERIAL-xxxx]"
            let guid = output.components(separatedBy: "guid=").last?.components(separatedBy: "]").first ?? ""
            return .success(hardwareID(fromServiceName: guid) ?? "")
        }
        let detail = output.trimmingCharacters(in: .whitespacesAndNewlines)
        return .failure(ADBError("""
        Revisa que la pantalla de vinculación siga abierta en el teléfono y que el código y la IP:PUERTO \
        sean los que muestra. Si la pantalla se cerró, ábrela de nuevo: el código cambia.

        adb: \(detail.isEmpty ? "sin respuesta" : detail)
        """, title: "No se pudo vincular"))
    }

    /// Después de vincular: espera a que el teléfono anuncie su puerto de conexión y conecta.
    static func connectPaired(id: String) -> Result<String, ADBError> {
        for _ in 0..<6 {
            let services = Bonjour.resolve(type: connectService, timeout: 2)
            // Sin serie conocida solo se adivina si hay un único teléfono anunciándose
            // (antes conectaba al primero que viera, aunque fuera otro).
            let match = services.first { hardwareID(fromServiceName: $0.name) == id }
                ?? (id.isEmpty && services.count == 1 ? services.first : nil)
            if let match, case .success = connect(address: match.address) {
                return .success(Names.lookup(id)?.name ?? deviceName(serial: match.address))
            }
            // adb a veces conecta solo después de vincular.
            if !id.isEmpty, let serial = transports().first(where: { $0.state == "device" && hardwareID(fromServiceName: $0.serial) == id })?.serial {
                return .success(deviceName(serial: serial))
            }
            Thread.sleep(forTimeInterval: 1)
        }
        return .failure(ADBError("El teléfono quedó vinculado, pero no se pudo conectar. Conéctalo desde la lista en unos segundos.",
                                 title: "Vinculado sin conectar"))
    }

    static func deviceName(serial: String) -> String {
        let name = run(["-s", serial, "shell", "settings get global device_name"], timeout: 6).trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty, name != "null" { return name }
        let model = run(["-s", serial, "shell", "getprop ro.product.model"], timeout: 6).trimmingCharacters(in: .whitespacesAndNewlines)
        return model.isEmpty ? serial : model
    }

    /// Proxy global del teléfono, o nil si no tiene.
    static func globalProxy(serial: String) -> String? {
        let proxy = run(["-s", serial, "shell", "settings get global http_proxy"], timeout: 6).trimmingCharacters(in: .whitespacesAndNewlines)
        return (proxy.isEmpty || proxy == ":0" || proxy == "null") ? nil : proxy
    }

    /// Quita el proxy global y las redirecciones de adb. Los certificados de usuario no se pueden
    /// borrar por adb sin root: se abre en el teléfono la pantalla de Android que pide confirmarlo.
    static func resetNetwork(serial: String, clearUserCertificates: Bool) -> Result<Void, ADBError> {
        let script = [
            "settings delete global global_http_proxy_host",
            "settings delete global global_http_proxy_port",
            "settings delete global global_http_proxy_exclusion_list",
            "settings delete global global_proxy_pac_url",
            "settings put global http_proxy :0",
        ].joined(separator: "; ")
        run(["-s", serial, "shell", script])
        run(["-s", serial, "reverse", "--remove-all"])

        if let proxy = globalProxy(serial: serial) {
            return .failure(ADBError("No se pudo quitar el proxy (quedó \"\(proxy)\")."))
        }
        if clearUserCertificates {
            // Enciende la pantalla: si está apagada, el diálogo de Android no se ve.
            run(["-s", serial, "shell", "input keyevent KEYCODE_WAKEUP; am start -a com.android.credentials.RESET"])
        }
        return .success(())
    }

    static func startServer() { run(["start-server"]) }

    static func killServer() {
        if isServerRunning { run(["kill-server"], timeout: 4) }
        for _ in 0..<10 where isServerRunning { Thread.sleep(forTimeInterval: 0.2) }
        guard isServerRunning else { return }
        // No respondió: termina el proceso del servidor a la fuerza.
        _ = Shell.run("/usr/bin/pkill", ["-9", "-f", "adb.*fork-server"], timeout: 3)
    }
}
