import Foundation

/// Las revisiones de Ajustes › Verificación: cada una es un semáforo con su arreglo.
struct Check: Identifiable, Equatable, Sendable {
    enum Level: Int, Comparable, Sendable {
        case skipped, ok, warning, failure
        static func < (a: Level, b: Level) -> Bool { a.rawValue < b.rawValue }
    }

    enum Fix: Equatable, Sendable {
        case copy(String)
        case open(URL)
        case startServer
        case resetNetwork(serial: String)
    }

    let id: String
    let title: String
    let detail: String
    let level: Level
    var fix: Fix?
    var fixTitle: String?
}

enum Diagnostics {
    static let localNetworkSettings = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocalNetwork")!

    /// Corre todas las revisiones. Bloquea unos segundos (Bonjour y adb): llamar en segundo plano.
    static func run() -> [Check] {
        Tools.relocate()
        var checks: [Check] = []

        // 1. adb instalado.
        guard let adb = Tools.adb else {
            checks.append(Check(id: "adb", title: "adb instalado", detail: "No se encontró. Sin adb Tether no puede conectar.",
                                level: .failure, fix: .copy(Tools.installCommand(.adb)), fixTitle: "Copiar brew install"))
            checks.append(Check(id: "server", title: "Servidor de adb", detail: "Hace falta adb primero.", level: .skipped))
            checks.append(Check(id: "devices", title: "Teléfonos conectados", detail: "Hace falta adb primero.", level: .skipped))
            checks.append(Check(id: "proxy", title: "Proxy del teléfono", detail: "Hace falta adb primero.", level: .skipped))
            checks.append(network())
            checks.append(scrcpy())
            return checks
        }
        let version = ADB.version(at: adb)
        checks.append(Check(id: "adb", title: "adb instalado",
                            detail: [version.map { "Versión \($0)" }, abbreviate(adb)].compactMap { $0 }.joined(separator: " · "),
                            level: .ok))

        // 2. Varias copias de adb con versiones distintas.
        let copies = Tools.allADBs()
        let versions = Dictionary(grouping: copies, by: { ADB.version(at: $0) ?? "?" })
        if versions.count > 1 {
            let list = versions.keys.sorted().joined(separator: ", ")
            checks.append(Check(id: "copies", title: "Una sola versión de adb",
                                detail: "Hay \(copies.count) copias con versiones distintas (\(list)). Pueden reiniciarse el servidor una a otra.",
                                level: .warning))
        } else {
            checks.append(Check(id: "copies", title: "Una sola versión de adb",
                                detail: copies.count > 1 ? "\(copies.count) copias, todas iguales." : "Sin copias que choquen.",
                                level: .ok))
        }

        // 3. Servidor.
        let running = ADB.isServerRunning
        checks.append(running
            ? Check(id: "server", title: "Servidor de adb", detail: "Corriendo en el puerto 5037.", level: .ok)
            : Check(id: "server", title: "Servidor de adb", detail: "Apagado. Se enciende solo al conectar un teléfono.",
                    level: .warning, fix: .startServer, fixTitle: "Encender"))

        // 4. Teléfonos conectados por adb.
        let transports = running ? ADB.transports() : []
        let connected = transports.filter { $0.state == "device" }
        let unauthorized = transports.filter { $0.state == "unauthorized" }
        let offline = transports.filter { $0.state == "offline" }
        if !unauthorized.isEmpty {
            checks.append(Check(id: "devices", title: "Teléfonos conectados",
                                detail: "\(unauthorized.count) sin autorizar: desbloquea el teléfono y toca Permitir.", level: .warning))
        } else if !offline.isEmpty {
            checks.append(Check(id: "devices", title: "Teléfonos conectados",
                                detail: "\(offline.count) sin respuesta. Desconéctalo y vuelve a conectar.", level: .failure))
        } else if connected.isEmpty {
            checks.append(Check(id: "devices", title: "Teléfonos conectados", detail: "Ninguno por ahora.", level: .skipped))
        } else {
            checks.append(Check(id: "devices", title: "Teléfonos conectados",
                                detail: connected.count == 1 ? "1 conectado y autorizado." : "\(connected.count) conectados y autorizados.", level: .ok))
        }

        // 5. Proxy global puesto en algún teléfono conectado.
        if connected.isEmpty {
            checks.append(Check(id: "proxy", title: "Proxy del teléfono", detail: "Se revisa con un teléfono conectado.", level: .skipped))
        } else if let stuck = connected.lazy.compactMap({ t in ADB.globalProxy(serial: t.serial).map { (t.serial, $0) } }).first {
            checks.append(Check(id: "proxy", title: "Proxy del teléfono",
                                detail: "Tiene puesto \(stuck.1). Si no hay proxy en la Mac, el teléfono se queda sin internet.",
                                level: .warning, fix: .resetNetwork(serial: stuck.0), fixTitle: "Quitar proxy"))
        } else {
            checks.append(Check(id: "proxy", title: "Proxy del teléfono", detail: "Sin proxy global.", level: .ok))
        }

        checks.append(network())
        checks.append(scrcpy())
        return checks
    }

    /// Bonjour: si se ve algún teléfono, hay permiso de Red local y Depuración inalámbrica activa.
    private static func network() -> Check {
        let found = Bonjour.resolve(type: ADB.connectService, timeout: 2, settle: nil)
        if found.isEmpty {
            return Check(id: "network", title: "Red local", detail: "No se ve ningún teléfono. Revisa Depuración inalámbrica y el permiso de Red local.",
                         level: .warning, fix: .open(localNetworkSettings), fixTitle: "Abrir permisos")
        }
        return Check(id: "network", title: "Red local",
                     detail: found.count == 1 ? "1 teléfono anuncia Depuración inalámbrica." : "\(found.count) teléfonos anuncian Depuración inalámbrica.",
                     level: .ok)
    }

    private static func scrcpy() -> Check {
        guard let path = Tools.scrcpy else {
            return Check(id: "scrcpy", title: "scrcpy", detail: "No está instalado. Solo hace falta para Ver pantalla.",
                         level: .warning, fix: .copy(Tools.installCommand(.scrcpy)), fixTitle: "Copiar brew install")
        }
        let first = Shell.run(path, ["--version"], timeout: 4).output.split(separator: "\n").first.map(String.init) ?? ""
        let version = first.split(separator: " ").dropFirst().first.map { "Versión \($0) · " } ?? ""
        return Check(id: "scrcpy", title: "scrcpy", detail: version + abbreviate(path), level: .ok)
    }

    private static func abbreviate(_ path: String) -> String {
        (path as NSString).abbreviatingWithTildeInPath
    }
}
