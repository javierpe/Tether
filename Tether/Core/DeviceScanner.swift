import Foundation
import Synchronization

/// Junta lo que dice `adb devices` con lo que anuncia Bonjour y lo agrupa por número de serie.
final class DeviceScanner: Sendable {
    private struct Info: Sendable { let id: String; let name: String; let model: String }
    private let infoCache = Mutex<[String: Info]>([:])   // transporte → info

    func scan() -> [Device] {
        guard Tools.adb != nil else { return [] }
        var byID: [String: Device] = [:]
        var order: [String] = []

        func add(_ device: Device) {
            if var existing = byID[device.id] {
                existing.transports += device.transports
                if existing.state != .connected { existing.state = device.state }
                // Solo USB si TODOS sus transportes son USB (antes mandaba el primero y, con USB
                // y Wi‑Fi a la vez, se escondía Desconectar).
                existing.isUSB = existing.isUSB && device.isUSB
                byID[device.id] = existing
            } else {
                byID[device.id] = device
                order.append(device.id)
            }
        }

        if ADB.isServerRunning {
            let transports = ADB.transports()
            // Olvida la info de transportes que ya no existen: un ip:puerto puede volver a usarlo
            // otro teléfono y antes se le ponía la identidad del anterior.
            let live = Set(transports.map(\.serial))
            infoCache.withLock { cache in cache = cache.filter { live.contains($0.key) } }

            for (serial, state) in transports {
                let usb = !ADB.isWireless(serial)
                if state == "device", let info = info(for: serial) {
                    add(Device(id: info.id, name: info.name, model: info.model, state: .connected,
                               transports: [serial], isUSB: usb, address: nil))
                } else {
                    let id = ADB.hardwareID(fromServiceName: serial) ?? serial
                    let known = Names.lookup(id)
                    add(Device(id: id, name: known?.name ?? id, model: known?.model ?? "Android",
                               state: state == "unauthorized" ? .unauthorized : .offline,
                               transports: [serial], isUSB: usb, address: nil))
                }
            }
        }

        // Teléfonos vinculados que anuncian Depuración inalámbrica pero no están conectados.
        for service in Bonjour.resolve(type: ADB.connectService, timeout: 1.5, settle: nil) {
            let id = ADB.hardwareID(fromServiceName: service.name) ?? service.name
            if var existing = byID[id] {
                existing.address = existing.address ?? service.address
                byID[id] = existing
                continue
            }
            let known = Names.lookup(id)
            add(Device(id: id, name: known?.name ?? "Android \(id.suffix(4))", model: known?.model ?? "Android",
                       state: .available, transports: [], isUSB: false, address: service.address))
        }

        return order.compactMap { byID[$0] }
    }

    private func info(for serial: String) -> Info? {
        if let cached = infoCache.withLock({ $0[serial] }) { return cached }
        let lines = ADB.run(["-s", serial, "shell", "getprop ro.serialno; settings get global device_name; getprop ro.product.model"], timeout: 6)
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard lines.count >= 3, !lines[0].isEmpty else { return nil }
        let model = lines[2].isEmpty ? "Android" : lines[2]
        let name = (lines[1].isEmpty || lines[1] == "null") ? model : lines[1]
        let info = Info(id: lines[0], name: name, model: model)
        infoCache.withLock { $0[serial] = info }
        Names.remember(id: info.id, name: name, model: model)
        return info
    }
}

/// Recuerda nombre y modelo por número de serie para mostrarlos aunque el teléfono no esté conectado.
enum Names {
    struct Known: Identifiable, Equatable, Sendable { let id: String; let name: String; let model: String }
    private static let key = "knownDevices"

    private static var stored: [String: [String]] {
        UserDefaults.standard.dictionary(forKey: key) as? [String: [String]] ?? [:]
    }

    static func remember(id: String, name: String, model: String) {
        var all = stored
        guard all[id] != [name, model] else { return }
        all[id] = [name, model]
        UserDefaults.standard.set(all, forKey: key)
    }

    static func lookup(_ id: String) -> (name: String, model: String)? {
        guard let entry = stored[id], entry.count == 2 else { return nil }
        return (entry[0], entry[1])
    }

    static func all() -> [Known] {
        stored.compactMap { id, entry in entry.count == 2 ? Known(id: id, name: entry[0], model: entry[1]) : nil }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    static func forget(_ id: String) {
        var all = stored
        all[id] = nil
        UserDefaults.standard.set(all, forKey: key)
    }
}
