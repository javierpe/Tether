import AppKit
import Observation
import ServiceManagement
import Synchronization

/// Estado de la app y sus acciones. Todo lo que llama a adb, Bonjour o el escáner corre en segundo
/// plano (bloquea); el estado se toca solo en el hilo principal.
@MainActor
@Observable
final class AppModel {
    struct Busy: Equatable { let deviceID: String?; let text: String }

    enum MenuBarState: Equatable { case idle, connected, connecting, problem }

    private(set) var devices: [Device] = []
    private(set) var busy: Busy?
    private(set) var isScanning = false
    private(set) var hasScanned = false
    var error: ADBError?
    private(set) var flash: String?
    var expandedID: String?
    var confirmingResetID: String?

    private(set) var hasADB = Tools.adb != nil
    private(set) var hasScrcpy = Tools.scrcpy != nil
    private(set) var launchAtLogin = SMAppService.mainApp.status == .enabled
    private(set) var knownDevices: [Names.Known] = Names.all()

    private(set) var checks: [Check] = []
    private(set) var isChecking = false
    var checksLevel: Check.Level? { checks.map(\.level).max() }

    /// Fase de las ondas del ícono mientras se conecta (0 o 1).
    private(set) var wavePhase = 0

    private let scanner = DeviceScanner()
    private var mirrors: [String: MirrorSession] = [:]
    private var flashTask: Task<Void, Never>?
    private var waveTask: Task<Void, Never>?

    /// false en la vitrina de diseño: nunca llama a adb.
    let isLive: Bool

    init(live: Bool = true) {
        isLive = live
        guard live else { return }
        enableLaunchAtLoginOnFirstRun()
        refresh()
        Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                self?.refresh()
            }
        }
    }

    var menuBarState: MenuBarState {
        if !hasADB { return .problem }
        if busy != nil { return .connecting }
        if devices.contains(where: { $0.state == .connected }) { return .connected }
        return .idle
    }

    var summary: String {
        guard hasADB else { return "Falta adb" }
        let connected = devices.filter { $0.state == .connected }.count
        let available = devices.filter { $0.state == .available }.count
        if connected == 0 && available == 0 { return hasScanned ? "Sin teléfonos a la vista" : "Buscando…" }
        var parts: [String] = []
        if connected > 0 { parts.append(connected == 1 ? "1 conectado" : "\(connected) conectados") }
        if available > 0 { parts.append("\(available) en la red") }
        return parts.joined(separator: " · ")
    }

    var tooltip: String {
        let connected = devices.filter { $0.state == .connected }
        return connected.isEmpty ? "Tether: sin dispositivos conectados"
                                 : "Tether: " + connected.map(\.name).joined(separator: ", ")
    }

    #if DEBUG
    /// Estado fijo para las capturas de diseño (`-snapshot`).
    func loadFixture(devices: [Device], expandedID: String?, busy: Busy? = nil, flash: String? = nil,
                     error: ADBError? = nil, hasADB: Bool = true, hasScrcpy: Bool = true, checks: [Check] = [],
                     confirmingResetID: String? = nil) {
        self.devices = devices
        self.expandedID = expandedID
        self.busy = busy
        self.flash = flash
        self.error = error
        self.hasADB = hasADB
        self.hasScrcpy = hasScrcpy
        self.checks = checks
        self.hasScanned = true
        self.launchAtLogin = true
        self.confirmingResetID = confirmingResetID
        self.knownDevices = devices.map { Names.Known(id: $0.id, name: $0.name, model: $0.model) }
    }
    #endif

    // MARK: Escaneo

    /// Se llama al abrir el menú: vuelve a buscar adb y scrcpy por si se instalaron.
    func menuOpened() {
        guard isLive else { return }
        relocateTools()
        refresh()
    }

    func refresh() {
        guard isLive, !isScanning, busy == nil else { return }
        isScanning = true
        let scanner = scanner
        Task {
            let found = await Self.background { scanner.scan() }
            isScanning = false
            hasScanned = true
            guard busy == nil else { return }
            if found != devices { devices = found }
            if let id = expandedID, !found.contains(where: { $0.id == id }) { expandedID = nil }
            knownDevices = Names.all()
        }
    }

    private func relocateTools() {
        Tools.relocate()
        hasADB = Tools.adb != nil
        hasScrcpy = Tools.scrcpy != nil
    }

    // MARK: Acciones por dispositivo

    func connect(_ device: Device) {
        guard let address = device.address else { return }
        let message = device.isUSB ? "\(device.name) ya va por Wi‑Fi: puedes quitar el cable" : "\(device.name) conectado"
        perform("Conectando…", device: device) {
            ADB.connect(address: address).map { message }
        }
    }

    func disconnect(_ device: Device) {
        let transports = device.transports.filter(ADB.isWireless) // USB no se desconecta con adb
        perform("Desconectando…", device: device) {
            transports.forEach { ADB.run(["disconnect", $0], timeout: 5) }
            return .success(nil)
        }
    }

    func resetNetwork(_ device: Device, clearCertificates: Bool) {
        guard let serial = device.primaryTransport else { return }
        confirmingResetID = nil
        perform("Restableciendo red…", device: device) {
            ADB.resetNetwork(serial: serial, clearUserCertificates: clearCertificates)
                .map { clearCertificates ? "Confirma el borrado en el teléfono" : "Red restablecida" }
        }
    }

    func mirror(_ device: Device) {
        guard let serial = device.primaryTransport else { return }
        if let running = mirrors[device.id], running.isRunning { return } // ya abierta
        let id = device.id
        do {
            mirrors[id] = try MirrorSession.start(serial: serial, title: device.name) { [weak self] output in
                self?.error = ADBError("scrcpy: \(output)", title: "No se pudo abrir la pantalla de \(device.name)")
                self?.mirrors[id] = nil
            }
        } catch let failure as ADBError {
            error = failure
        } catch {
            self.error = ADBError(error.localizedDescription)
        }
    }

    // MARK: Generales

    func killServer() {
        perform("Deteniendo adb…", device: nil) {
            ADB.killServer()
            return .success("adb detenido")
        }
    }

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            self.error = ADBError("\(error.localizedDescription) Puedes cambiarlo en Configuración del Sistema › General › Ítems de inicio.",
                                  title: "No se pudo cambiar el inicio automático")
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    func forget(_ id: String) {
        Names.forget(id)
        knownDevices = Names.all()
    }

    func paired(_ name: String) {
        showFlash("\(name) conectado")
        refresh()
    }

    func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        showFlash("Copiado")
    }

    // MARK: Verificación

    func runChecks() {
        guard isLive, !isChecking else { return }
        isChecking = true
        Task {
            let result = await Self.background { Diagnostics.run() }
            checks = result
            isChecking = false
            relocateTools()
        }
    }

    func apply(_ fix: Check.Fix) {
        switch fix {
        case .copy(let text): copy(text)
        case .open(let url): NSWorkspace.shared.open(url)
        case .startServer:
            perform("Encendiendo adb…", device: nil) { ADB.startServer(); return .success(nil) }
            Task { try? await Task.sleep(for: .seconds(2)); runChecks() }
        case .resetNetwork(let serial):
            perform("Quitando el proxy…", device: nil) {
                ADB.resetNetwork(serial: serial, clearUserCertificates: false).map { "Proxy quitado" }
            }
            Task { try? await Task.sleep(for: .seconds(3)); runChecks() }
        }
    }

    // MARK: Utilidades

    /// Corre una operación en segundo plano marcando el dispositivo como ocupado.
    private func perform(_ text: String, device: Device?,
                         _ work: @escaping @Sendable () -> Result<String?, ADBError>) {
        guard busy == nil else { return }
        busy = Busy(deviceID: device?.id, text: text)
        error = nil
        startWaves()
        Task {
            let result = await Self.background(work)
            busy = nil
            stopWaves()
            switch result {
            case .success(let message): if let message { showFlash(message) }
            case .failure(let failure): error = failure
            }
            refresh()
        }
    }

    private func showFlash(_ text: String) {
        flash = text
        flashTask?.cancel()
        flashTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            self?.flash = nil
        }
    }

    /// Las ondas del ícono laten mientras hay una operación, salvo con Reducir movimiento.
    private func startWaves() {
        waveTask?.cancel()
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        waveTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(450))
                guard let self, !Task.isCancelled else { return }
                self.wavePhase = 1 - self.wavePhase
            }
        }
    }

    private func stopWaves() {
        waveTask?.cancel()
        waveTask = nil
        wavePhase = 0
    }

    private func enableLaunchAtLoginOnFirstRun() {
        let key = "didSetUpLaunchAtLogin"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        try? SMAppService.mainApp.register()
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    /// Trabajo que bloquea (procesos, RunLoop de Bonjour) en un hilo de GCD, fuera del pool de Swift.
    nonisolated static func background<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async { continuation.resume(returning: work()) }
        }
    }
}

/// Una ventana de scrcpy. Su salida se va leyendo mientras corre: antes nadie leía el pipe y, en
/// sesiones largas, scrcpy se podía quedar bloqueado al llenarse.
@MainActor
final class MirrorSession {
    private let process: Process
    var isRunning: Bool { process.isRunning }

    private init(process: Process) { self.process = process }

    static func start(serial: String, title: String, onEarlyFailure: @escaping @MainActor (String) -> Void) throws -> MirrorSession {
        guard let scrcpy = Tools.scrcpy else {
            throw ADBError("Instálalo con brew install scrcpy.", title: "Falta scrcpy")
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: scrcpy)
        process.arguments = ["-s", serial, "--window-title", title, "--stay-awake"]
        var env = ProcessInfo.processInfo.environment
        if let adb = Tools.adb {
            // El mismo adb que usa Tether, para no mezclar versiones del servidor.
            env["ADB"] = adb
            env["PATH"] = ((adb as NSString).deletingLastPathComponent) + ":" + (env["PATH"] ?? "/usr/bin:/bin")
        }
        process.environment = env
        process.standardInput = FileHandle.nullDevice

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        let tail = Mutex(Data())
        pipe.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            if chunk.isEmpty { handle.readabilityHandler = nil; return }
            tail.withLock { data in
                data.append(chunk)
                if data.count > 8192 { data = data.suffix(4096) }
            }
        }

        let started = Date()
        process.terminationHandler = { finished in
            let status = finished.terminationStatus
            guard status != 0, Date().timeIntervalSince(started) < 10 else { return }
            let output = String(decoding: tail.withLock { $0 }, as: UTF8.self)
            let lastLines = output.split(separator: "\n").suffix(4).joined(separator: "\n")
            Task { @MainActor in onEarlyFailure(lastLines.isEmpty ? "terminó con error" : lastLines) }
        }
        do {
            try process.run()
        } catch {
            throw ADBError(error.localizedDescription, title: "No se pudo abrir scrcpy")
        }
        return MirrorSession(process: process)
    }
}
