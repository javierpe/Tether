import Foundation

/// Un teléfono, agrupado por su número de serie aunque tenga varios transportes de adb.
struct Device: Identifiable, Equatable, Sendable {
    enum State: Sendable { case connected, unauthorized, offline, available }

    let id: String              // número de serie del hardware (ro.serialno)
    var name: String            // nombre del dispositivo (Ajustes → Acerca del teléfono)
    var model: String
    var state: State
    var transports: [String]    // seriales de adb (ip:puerto, mDNS o USB)
    /// Conectado solo por USB (sin ningún transporte inalámbrico).
    var isUSB: Bool
    var address: String?        // ip:puerto anunciado por Bonjour (para conectar)

    var statusText: String {
        switch state {
        case .connected: isUSB ? "Conectado por USB" : "Conectado por Wi‑Fi"
        case .unauthorized: "Falta permitir la depuración"
        case .offline: "Sin respuesta"
        case .available: "Disponible en la red"
        }
    }

    /// Segunda línea de la tarjeta: modelo y estado, sin repetir el nombre.
    var subtitle: String {
        model == name || state != .connected ? statusText : "\(model) · \(isUSB ? "USB" : "Wi‑Fi")"
    }

    var hasWirelessTransport: Bool { transports.contains(where: ADB.isWireless) }

    /// Transporte preferido para comandos: ip:puerto, luego mDNS, luego USB.
    var primaryTransport: String? {
        transports.first { $0.contains(":") && !$0.contains("_adb-tls") } ?? transports.first
    }
}
