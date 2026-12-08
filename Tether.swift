import AppKit
import CoreImage.CIFilterBuiltins
import ServiceManagement

// Tether — app de barra de menú para Depuración inalámbrica de Android.
// • Lista de dispositivos (conectados y disponibles en la red) con su estado.
//   Cada uno tiene submenú: Ver pantalla (scrcpy), Restablecer red, Conectar/Desconectar.
// • Conectar dispositivo nuevo…: una ventana para vincular por QR o por IP y código.
// • Avisos en el menú cuando falta adb o scrcpy, con el comando para instalarlos.

// MARK: - Modelo

struct Device {
    enum State { case connected, unauthorized, offline, available }

    let id: String              // número de serie del hardware (ro.serialno)
    var name: String            // nombre del dispositivo (Ajustes → Acerca del teléfono)
    var model: String
    var state: State
    var transports: [String]    // seriales de adb (ip:puerto, mDNS o USB)
    var isUSB: Bool
    var address: String?        // ip:puerto anunciado por Bonjour (para conectar)

    var statusText: String {
        switch state {
        case .connected: return isUSB ? "Conectado por USB" : "Conectado por Wi‑Fi"
        case .unauthorized: return "Sin autorizar: acepta la depuración en el teléfono"
        case .offline: return "Sin respuesta"
        case .available: return "Disponible en la red"
        }
    }

    var dotColor: NSColor {
        switch state {
        case .connected: return .systemGreen
        case .unauthorized: return .systemOrange
        case .offline: return .systemRed
        case .available: return .tertiaryLabelColor
        }
    }

    /// Transporte preferido para comandos: ip:puerto, luego mDNS, luego USB.
    var primaryTransport: String? {
        transports.first { $0.contains(":") && !$0.contains("_adb-tls") } ?? transports.first
    }
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem?
    private let menu = NSMenu()
    private let scanner = DeviceScanner()
    private var devices: [Device] = []
    private var busyMessage: String?
    private var isRefreshing = false
    private var pairingWindow: PairingWindow?
    private var mirrors: [String: Process] = [:]

    func applicationDidFinishLaunching(_ notification: Notification) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.image = StatusIcon.make(connected: false)
        menu.autoenablesItems = false
        menu.delegate = self
        item.menu = menu
        statusItem = item

        enableLaunchAtLoginOnFirstRun()
        rebuildMenu()
        refresh()
        Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in self?.refresh() }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        Tools.relocate()
        rebuildMenu()
        refresh()
    }

    // MARK: Estado

    private func refresh() {
        guard !isRefreshing, busyMessage == nil else { return }
        isRefreshing = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let self else { return }
            let found = self.scanner.scan()
            DispatchQueue.main.async {
                self.isRefreshing = false
                guard self.busyMessage == nil else { return }
                self.devices = found
                self.updateStatusIcon()
                self.rebuildMenu()
            }
        }
    }

    private func updateStatusIcon() {
        let connected = devices.filter { $0.state == .connected }
        statusItem?.button?.image = StatusIcon.make(connected: !connected.isEmpty)
        statusItem?.button?.toolTip = connected.isEmpty
            ? "Sin dispositivos conectados"
            : "Conectados: " + connected.map(\.name).joined(separator: ", ")
    }

    private func flash(_ text: String) {
        statusItem?.button?.title = " \(text)"
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
            self?.statusItem?.button?.title = ""
        }
    }

    /// Corre una operación en segundo plano mostrando un aviso en el menú.
    private func perform(_ message: String, _ work: @escaping () -> Result<String?, ADBError>) {
        guard busyMessage == nil else { return }
        busyMessage = message
        rebuildMenu()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = work()
            DispatchQueue.main.async {
                guard let self else { return }
                self.busyMessage = nil
                switch result {
                case .success(let text): if let text { self.flash(text) }
                case .failure(let error): self.showError(error)
                }
                self.rebuildMenu()
                self.refresh()
            }
        }
    }

    // MARK: Menú

    private func rebuildMenu() {
        menu.removeAllItems()
        let adbReady = Tools.adb != nil

        if !adbReady {
            menu.addItem(Tools.missingItem(.adb))
            menu.addItem(.separator())
        }
        if let busyMessage {
            menu.addItem(disabled("⏳ \(busyMessage)"))
            menu.addItem(.separator())
        }

        menu.addItem(disabled("Dispositivos"))
        if devices.isEmpty {
            menu.addItem(disabled(adbReady ? "   Ningún dispositivo encontrado" : "   Instala adb para ver dispositivos"))
        }
        for device in devices {
            menu.addItem(deviceItem(device))
        }

        menu.addItem(.separator())
        let pair = action("Conectar dispositivo nuevo…", #selector(openPairing))
        pair.isEnabled = adbReady && busyMessage == nil
        menu.addItem(pair)

        menu.addItem(.separator())
        let login = action("Abrir al iniciar sesión", #selector(toggleLaunchAtLogin))
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
        let kill = action("Detener adb (kill-server)", #selector(killADBServer))
        kill.isEnabled = adbReady && busyMessage == nil
        menu.addItem(kill)
        menu.addItem(NSMenuItem(title: "Salir de Tether", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }

    private func deviceItem(_ device: Device) -> NSMenuItem {
        let item = NSMenuItem(title: device.name, action: nil, keyEquivalent: "")
        item.image = StatusIcon.dot(device.dotColor)
        item.toolTip = "\(device.model) — \(device.statusText)"
        let enabled = busyMessage == nil

        let sub = NSMenu()
        sub.autoenablesItems = false
        sub.addItem(disabled(device.model == device.name ? device.statusText : "\(device.model) · \(device.statusText)"))
        sub.addItem(.separator())

        switch device.state {
        case .connected:
            if Tools.scrcpy != nil {
                sub.addItem(action("Ver pantalla", #selector(mirror(_:)), device: device, enabled: enabled))
            } else {
                sub.addItem(Tools.missingItem(.scrcpy))
            }
            sub.addItem(action("Restablecer red…", #selector(resetNetwork(_:)), device: device, enabled: enabled))
            if !device.isUSB {
                sub.addItem(.separator())
                sub.addItem(action("Desconectar", #selector(disconnect(_:)), device: device, enabled: enabled))
            }
        case .available:
            sub.addItem(action("Conectar", #selector(connect(_:)), device: device, enabled: enabled))
        case .unauthorized, .offline:
            if !device.isUSB {
                sub.addItem(action("Desconectar", #selector(disconnect(_:)), device: device, enabled: enabled))
            }
        }
        item.submenu = sub
        return item
    }

    private func disabled(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    private func action(_ title: String, _ selector: Selector, device: Device? = nil, enabled: Bool = true) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: selector, keyEquivalent: "")
        item.target = self
        item.representedObject = device?.id
        item.isEnabled = enabled
        return item
    }

    private func device(for sender: NSMenuItem) -> Device? {
        guard let id = sender.representedObject as? String else { return nil }
        return devices.first { $0.id == id }
    }

    // MARK: Acciones por dispositivo

    @objc private func connect(_ sender: NSMenuItem) {
        guard let device = device(for: sender), let address = device.address else { return }
        perform("Conectando \(device.name)…") {
            ADB.connect(address: address).map { _ in device.name }
        }
    }

    @objc private func disconnect(_ sender: NSMenuItem) {
        guard let device = device(for: sender) else { return }
        perform("Desconectando \(device.name)…") {
            device.transports.forEach { ADB.run(["disconnect", $0]) }
            return .success(nil)
        }
    }

    @objc private func mirror(_ sender: NSMenuItem) {
        guard let device = device(for: sender), let serial = device.primaryTransport else { return }
        if let running = mirrors[device.id], running.isRunning { return } // ya abierto
        switch Tools.launchMirror(serial: serial, title: device.name, onFailure: { [weak self] output in
            self?.showError(ADBError("No se pudo abrir la pantalla de \(device.name).\n\nscrcpy: \(output)"))
        }) {
        case .success(let process): mirrors[device.id] = process
        case .failure(let error): showError(error)
        }
    }

    @objc private func resetNetwork(_ sender: NSMenuItem) {
        guard let device = device(for: sender), let serial = device.primaryTransport else { return }
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Restablecer red de \(device.name)"
        alert.informativeText = """
        Úsalo cuando el teléfono se queda sin internet después de usar un proxy de depuración.

        • Quita el proxy global configurado por adb.
        • Quita las redirecciones de puertos (adb reverse).
        """
        let certs = NSButton(checkboxWithTitle: "También borrar los certificados instalados por el usuario", target: nil, action: nil)
        certs.state = .on
        certs.toolTip = "Android no deja borrarlos por adb: se abre la confirmación en el teléfono."
        alert.accessoryView = certs
        alert.addButton(withTitle: "Restablecer")
        alert.addButton(withTitle: "Cancelar")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let alsoCerts = certs.state == .on

        perform("Restableciendo red de \(device.name)…") {
            ADB.resetNetwork(serial: serial, clearUserCertificates: alsoCerts)
                .map { alsoCerts ? "Confirma en el teléfono" : "Red restablecida" }
        }
    }

    // MARK: Vincular

    @objc private func openPairing() {
        if let pairingWindow { pairingWindow.show(); return }
        let window = PairingWindow()
        window.onClose = { [weak self] in self?.pairingWindow = nil }
        window.onPaired = { [weak self] name in
            self?.pairingWindow = nil
            self?.flash(name)
            self?.refresh()
        }
        pairingWindow = window
        NSApp.activate(ignoringOtherApps: true)
        window.show()
    }

    // MARK: Generales

    private func enableLaunchAtLoginOnFirstRun() {
        let key = "didSetUpLaunchAtLogin"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        try? SMAppService.mainApp.register()
    }

    @objc private func toggleLaunchAtLogin() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled { try service.unregister() } else { try service.register() }
        } catch {
            showError(ADBError("No se pudo cambiar el inicio automático: \(error.localizedDescription)\n\nPuedes hacerlo en Configuración del Sistema → General → Ítems de inicio."))
        }
        rebuildMenu()
    }

    @objc private func killADBServer() {
        perform("Deteniendo adb…") {
            ADB.killServer()
            return .success(nil)
        }
    }

    private func showError(_ error: ADBError) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = error.title
        alert.informativeText = error.message
        alert.runModal()
    }
}

// MARK: - Escaneo de dispositivos

/// Junta lo que dice `adb devices` con lo que anuncia Bonjour y lo agrupa por número de serie.
/// Se usa desde un solo hilo a la vez (AppDelegate evita escaneos simultáneos).
final class DeviceScanner {
    private struct Info { let id: String; let name: String; let model: String }
    private var infoCache: [String: Info] = [:]   // transporte → info

    func scan() -> [Device] {
        guard Tools.adb != nil else { return [] }
        var byID: [String: Device] = [:]
        var order: [String] = []

        func add(_ device: Device) {
            if var existing = byID[device.id] {
                existing.transports += device.transports
                if existing.state != .connected { existing.state = device.state }
                byID[device.id] = existing
            } else {
                byID[device.id] = device
                order.append(device.id)
            }
        }

        if ADB.isServerRunning {
            for (serial, state) in ADB.transports() {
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
        if let cached = infoCache[serial] { return cached }
        let lines = ADB.run(["-s", serial, "shell", "getprop ro.serialno; settings get global device_name; getprop ro.product.model"])
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard lines.count >= 3, !lines[0].isEmpty else { return nil }
        let model = lines[2].isEmpty ? "Android" : lines[2]
        let name = (lines[1].isEmpty || lines[1] == "null") ? model : lines[1]
        let info = Info(id: lines[0], name: name, model: model)
        infoCache[serial] = info
        Names.remember(id: info.id, name: name, model: model)
        return info
    }
}

/// Recuerda nombre y modelo por número de serie para mostrarlos aunque el teléfono no esté conectado.
enum Names {
    private static let key = "knownDevices"

    static func remember(id: String, name: String, model: String) {
        var all = UserDefaults.standard.dictionary(forKey: key) as? [String: [String]] ?? [:]
        all[id] = [name, model]
        UserDefaults.standard.set(all, forKey: key)
    }

    static func lookup(_ id: String) -> (name: String, model: String)? {
        guard let entry = (UserDefaults.standard.dictionary(forKey: key) as? [String: [String]])?[id],
              entry.count == 2 else { return nil }
        return (entry[0], entry[1])
    }
}

// MARK: - Herramientas externas (adb, scrcpy)

enum Tools {
    enum Missing { case adb, scrcpy }

    private(set) static var adb: String? = locate("adb", sdkSubpath: "platform-tools/adb")
    private(set) static var scrcpy: String? = locate("scrcpy", sdkSubpath: nil)

    /// Se vuelve a buscar cada vez que se abre el menú, por si se instaló algo.
    static func relocate() {
        adb = locate("adb", sdkSubpath: "platform-tools/adb")
        scrcpy = locate("scrcpy", sdkSubpath: nil)
    }

    private static func locate(_ name: String, sdkSubpath: String?) -> String? {
        let env = ProcessInfo.processInfo.environment
        var candidates: [String] = []
        if let sdkSubpath {
            candidates += [env["ANDROID_HOME"], env["ANDROID_SDK_ROOT"]].compactMap { $0 }.map { "\($0)/\(sdkSubpath)" }
            candidates.append("\(NSHomeDirectory())/Library/Android/sdk/\(sdkSubpath)")
        }
        candidates += ["/opt/homebrew/bin/\(name)", "/usr/local/bin/\(name)"]
        candidates += (env["PATH"] ?? "").split(separator: ":").map { "\($0)/\(name)" }
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// Ítem del menú que explica qué falta, con submenú para copiar el comando o abrir la descarga.
    static func missingItem(_ missing: Missing) -> NSMenuItem {
        let (title, lines, command, url): (String, [String], String, String)
        switch missing {
        case .adb:
            title = "⚠️ Falta adb"
            lines = ["Tether necesita Android Platform-Tools (adb)",
                     "para conectarse a los teléfonos.",
                     "Instálalo con Homebrew o con Android Studio."]
            command = "brew install android-platform-tools"
            url = "https://developer.android.com/tools/releases/platform-tools"
        case .scrcpy:
            title = "Ver pantalla — falta scrcpy"
            lines = ["Para ver y controlar la pantalla del teléfono",
                     "se necesita scrcpy (gratuito, de código abierto)."]
            command = "brew install scrcpy"
            url = "https://github.com/Genymobile/scrcpy"
        }
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.toolTip = lines.joined(separator: " ") + " Comando: \(command)"
        let sub = NSMenu()
        sub.autoenablesItems = false
        for line in lines {
            let info = NSMenuItem(title: line, action: nil, keyEquivalent: "")
            info.isEnabled = false
            sub.addItem(info)
        }
        sub.addItem(.separator())
        sub.addItem(ClosureMenuItem("Copiar comando: \(command)") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(command, forType: .string)
        })
        sub.addItem(ClosureMenuItem("Abrir página de descarga") {
            if let link = URL(string: url) { NSWorkspace.shared.open(link) }
        })
        item.submenu = sub
        return item
    }

    /// Abre scrcpy con el mismo adb que usa la app. Si falla al arrancar, avisa con su salida.
    static func launchMirror(serial: String, title: String, onFailure: @escaping (String) -> Void) -> Result<Process, ADBError> {
        guard let scrcpy else { return .failure(ADBError("Falta scrcpy. Instálalo con: brew install scrcpy")) }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: scrcpy)
        process.arguments = ["-s", serial, "--window-title", title, "--stay-awake"]
        var env = ProcessInfo.processInfo.environment
        if let adb {
            env["ADB"] = adb
            env["PATH"] = ((adb as NSString).deletingLastPathComponent) + ":" + (env["PATH"] ?? "/usr/bin:/bin")
        }
        process.environment = env
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        let started = Date()
        process.terminationHandler = { finished in
            guard finished.terminationStatus != 0, Date().timeIntervalSince(started) < 10 else { return }
            let output = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            let lastLines = output.split(separator: "\n").suffix(4).joined(separator: "\n")
            DispatchQueue.main.async { onFailure(lastLines.isEmpty ? "terminó con error" : lastLines) }
        }
        do {
            try process.run()
            return .success(process)
        } catch {
            return .failure(ADBError("No se pudo abrir scrcpy: \(error.localizedDescription)"))
        }
    }
}

final class ClosureMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(_ title: String, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
    }

    required init(coder: NSCoder) {
        handler = {}
        super.init(coder: coder)
    }

    @objc private func fire() { handler() }
}

// MARK: - Íconos

enum StatusIcon {
    /// Teléfono con ondas (plantilla). Desconectado: contorno y ondas tenues. Conectado: relleno.
    static func make(connected: Bool) -> NSImage {
        let image = NSImage(size: NSSize(width: 20, height: 18), flipped: false) { _ in
            let phone = NSBezierPath(roundedRect: NSRect(x: 2.7, y: 1.7, width: 8.6, height: 14.6), xRadius: 2.2, yRadius: 2.2)
            phone.lineWidth = 1.4
            NSColor.black.set()
            if connected {
                phone.fill()
                NSGraphicsContext.current?.compositingOperation = .clear
                NSBezierPath(roundedRect: NSRect(x: 5.4, y: 3.4, width: 3.2, height: 1.2), xRadius: 0.6, yRadius: 0.6).fill()
                NSGraphicsContext.current?.compositingOperation = .sourceOver
            } else {
                phone.stroke()
                NSBezierPath(roundedRect: NSRect(x: 5.4, y: 3.6, width: 3.2, height: 1.1), xRadius: 0.55, yRadius: 0.55).fill()
            }
            NSColor.black.withAlphaComponent(connected ? 1 : 0.4).set()
            for radius in [3.2, 6.0] {
                let arc = NSBezierPath()
                arc.lineWidth = 1.4
                arc.lineCapStyle = .round
                arc.appendArc(withCenter: NSPoint(x: 12.4, y: 10.5), radius: radius, startAngle: -50, endAngle: 50)
                arc.stroke()
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = connected ? "Dispositivo conectado" : "Sin dispositivos conectados"
        return image
    }

    /// Punto de color para el estado de cada dispositivo en el menú.
    static func dot(_ color: NSColor) -> NSImage {
        NSImage(size: NSSize(width: 10, height: 10), flipped: false) { rect in
            color.setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1)).fill()
            return true
        }
    }
}

// MARK: - Ventana para conectar un dispositivo nuevo (QR o IP y código)

/// El QR usa el formato de Android Studio: el teléfono lo escanea, anuncia por Bonjour un
/// servicio de vinculación con ese nombre y la Mac hace `adb pair` con la contraseña.
/// Mientras la ventana está abierta, un ciclo en segundo plano busca ese servicio y, de paso,
/// llena la IP:PUERTO de la pestaña de código cuando el teléfono muestra "Vincular con código".
final class PairingWindow: NSObject, NSWindowDelegate {
    var onClose: (() -> Void)?
    var onPaired: ((String) -> Void)?

    private let qrName = "tether-" + PairingWindow.random(6)
    private let qrPassword = PairingWindow.random(10)
    private let window: NSPanel
    private let addressField = NSTextField(string: "")
    private let codeField = NSTextField(string: "")
    private let pairButton = NSButton(title: "Vincular", target: nil, action: nil)
    private let statusLabel = NSTextField(labelWithString: "Esperando al teléfono…")
    private let spinner = NSProgressIndicator()
    private let lock = NSLock()
    private var cancelled = false
    private var pairing = false
    private var finished = false

    override init() {
        window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 380, height: 500),
                         styleMask: [.titled, .closable], backing: .buffered, defer: false)
        super.init()
        window.title = "Conectar dispositivo nuevo"
        window.isReleasedWhenClosed = false
        window.level = .floating
        window.delegate = self
        buildUI()
        startLoop()
    }

    func show() {
        window.center()
        window.makeKeyAndOrderFront(nil)
    }

    // MARK: UI

    private func buildUI() {
        let tabs = NSTabView()
        tabs.addTabViewItem(tab("Código QR", qrTab()))
        tabs.addTabViewItem(tab("IP y código", codeTab()))

        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.startAnimation(nil)
        statusLabel.textColor = .secondaryLabelColor
        let cancel = NSButton(title: "Cancelar", target: self, action: #selector(cancelTapped))
        cancel.keyEquivalent = "\u{1b}"
        let footer = NSStackView(views: [spinner, statusLabel, NSView(), cancel])
        footer.orientation = .horizontal

        let root = NSStackView(views: [tabs, footer])
        root.orientation = .vertical
        root.spacing = 12
        root.edgeInsets = NSEdgeInsets(top: 12, left: 16, bottom: 16, right: 16)
        root.alignment = .leading
        tabs.widthAnchor.constraint(equalTo: root.widthAnchor, constant: -32).isActive = true
        footer.widthAnchor.constraint(equalTo: root.widthAnchor, constant: -32).isActive = true
        window.contentView = root
    }

    private func tab(_ label: String, _ view: NSView) -> NSTabViewItem {
        let item = NSTabViewItem()
        item.label = label
        item.view = view
        return item
    }

    private func qrTab() -> NSView {
        let image = NSImageView(image: PairingWindow.qrImage("WIFI:T:ADB;S:\(qrName);P:\(qrPassword);;", size: 250))
        image.imageScaling = .scaleNone
        let text = wrapping("""
        En el teléfono: Opciones de desarrollador → Depuración inalámbrica → \
        "Vincular dispositivo con código QR" y escanea este código.
        """)
        return column([image, text], alignment: .centerX)
    }

    private func codeTab() -> NSView {
        let text = wrapping("""
        En el teléfono: Opciones de desarrollador → Depuración inalámbrica → \
        "Vincular dispositivo con código". Deja esa pantalla abierta. \
        La IP:PUERTO se llena sola cuando la Mac encuentra el teléfono.
        """)
        addressField.placeholderString = "IP:PUERTO (ej. 192.168.1.20:37123)"
        codeField.placeholderString = "Código de vinculación (6 dígitos)"
        for field in [addressField, codeField] {
            field.widthAnchor.constraint(equalToConstant: 300).isActive = true
        }
        pairButton.target = self
        pairButton.action = #selector(pairWithCode)
        pairButton.keyEquivalent = "\r"
        return column([text, label("IP:PUERTO de vinculación"), addressField, label("Código"), codeField, pairButton], alignment: .leading)
    }

    private func column(_ views: [NSView], alignment: NSLayoutConstraint.Attribute) -> NSView {
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.spacing = 10
        stack.alignment = alignment
        stack.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        return stack
    }

    private func wrapping(_ text: String) -> NSTextField {
        let field = NSTextField(wrappingLabelWithString: text)
        field.preferredMaxLayoutWidth = 300
        return field
    }

    private func label(_ text: String) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .medium)
        return field
    }

    private func setStatus(_ text: String) {
        statusLabel.stringValue = text
    }

    // MARK: Ciclo de búsqueda

    private var isCancelled: Bool { lock.withLock { cancelled } }

    private func startLoop() {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            ADB.run(["start-server"])
            while let self, !self.isCancelled {
                if self.lock.withLock({ self.pairing }) { Thread.sleep(forTimeInterval: 0.5); continue }
                let services = Bonjour.resolve(type: ADB.pairingService, timeout: 1.5)
                if let qr = services.first(where: { $0.name == self.qrName }) {
                    self.pair(address: qr.address, code: self.qrPassword)
                } else if let other = services.first {
                    DispatchQueue.main.async {
                        if self.addressField.stringValue.isEmpty { self.addressField.stringValue = other.address }
                    }
                }
            }
        }
    }

    @objc private func pairWithCode() {
        let address = addressField.stringValue.trimmingCharacters(in: .whitespaces)
        let code = codeField.stringValue.trimmingCharacters(in: .whitespaces)
        guard !address.isEmpty, !code.isEmpty else {
            setStatus("Escribe la IP:PUERTO y el código.")
            return
        }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            self?.pair(address: address, code: code)
        }
    }

    /// Vincula y conecta. Se llama desde un hilo de fondo.
    private func pair(address: String, code: String) {
        guard lock.withLock({ () -> Bool in
            if pairing || cancelled { return false }
            pairing = true
            return true
        }) else { return }
        DispatchQueue.main.async {
            self.pairButton.isEnabled = false
            self.setStatus("Vinculando…")
        }

        let result = ADB.pair(address: address, code: code).flatMap { id in
            ADB.connectPaired(id: id)
        }

        DispatchQueue.main.async {
            self.lock.withLock { self.pairing = false }
            self.pairButton.isEnabled = true
            switch result {
            case .success(let name):
                self.finished = true
                self.lock.withLock { self.cancelled = true }
                self.window.close()
                self.onPaired?(name)
            case .failure(let error):
                self.setStatus("No se pudo vincular. Revisa los datos e inténtalo de nuevo.")
                let alert = NSAlert()
                alert.messageText = error.title
                alert.informativeText = error.message
                alert.beginSheetModal(for: self.window)
            }
        }
    }

    @objc private func cancelTapped() { window.close() }

    func windowWillClose(_ notification: Notification) {
        lock.withLock { cancelled = true }
        if !finished { onClose?() }
    }

    // MARK: Utilidades

    private static func random(_ length: Int) -> String {
        let chars = Array("abcdefghijkmnpqrstuvwxyz23456789")
        return String((0..<length).compactMap { _ in chars.randomElement() })
    }

    private static func qrImage(_ text: String, size: CGFloat) -> NSImage {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return NSImage() }
        let scale = floor(size / output.extent.width)
        let rep = NSCIImageRep(ciImage: output.transformed(by: CGAffineTransform(scaleX: scale, y: scale)))
        let image = NSImage(size: rep.size)
        image.addRepresentation(rep)
        return image
    }
}

// MARK: - Bonjour (el mDNS integrado de adb no siempre ve los teléfonos)

final class Bonjour: NSObject, NetServiceBrowserDelegate, NetServiceDelegate {
    struct Service { let name: String; let address: String }

    private var pending: [NetService] = []
    private var results: [Service] = []
    private var firstResultAt: Date?

    /// Busca y resuelve servicios de un tipo; devuelve nombre e IPv4:puerto. Bloquea: llamar en segundo plano.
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
            return String(cString: buffer)
        }
    }
}

// MARK: - adb

struct ADBError: Error {
    let title: String
    let message: String
    init(_ message: String, title: String = "No se pudo completar") {
        self.title = title
        self.message = message
    }
}

enum ADB {
    static let connectService = "_adb-tls-connect._tcp."
    static let pairingService = "_adb-tls-pairing._tcp."
    static let missing = ADBError("Tether necesita adb (Android Platform-Tools).\n\nInstálalo con:\nbrew install android-platform-tools\n\no con Android Studio.", title: "Falta adb")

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
    static func run(_ args: [String]) -> String {
        guard let path = Tools.adb else { return "" }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = args
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        do { try process.run() } catch { return "" }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(data: data, encoding: .utf8) ?? ""
    }

    /// Pares (serial, estado) de `adb devices`.
    static func transports() -> [(String, String)] {
        run(["devices"]).split(separator: "\n").dropFirst().compactMap { line in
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

    static func connect(address: String) -> Result<Void, ADBError> {
        guard Tools.adb != nil else { return .failure(missing) }
        run(["start-server"])
        let output = run(["connect", address])
        if output.contains("connected to") { return .success(()) } // también "already connected to"
        return .failure(ADBError("""
        No se pudo conectar a \(address). Revisa que el teléfono siga con Depuración inalámbrica \
        activada y en la misma red Wi‑Fi.

        adb: \(output.trimmingCharacters(in: .whitespacesAndNewlines))
        """))
    }

    /// `adb pair`; devuelve el número de serie del teléfono vinculado.
    static func pair(address: String, code: String) -> Result<String, ADBError> {
        guard Tools.adb != nil else { return .failure(missing) }
        run(["start-server"])
        let output = run(["pair", address, code])
        if output.contains("Successfully paired") {
            // "Successfully paired to 1.2.3.4:5 [guid=adb-SERIAL-xxxx]"
            let guid = output.components(separatedBy: "guid=").last?.components(separatedBy: "]").first ?? ""
            return .success(hardwareID(fromServiceName: guid) ?? "")
        }
        let detail = output.trimmingCharacters(in: .whitespacesAndNewlines)
        return .failure(ADBError("""
        Revisa que la pantalla de vinculación siga abierta en el teléfono y que el código y la \
        IP:PUERTO sean los que muestra (el puerto de vinculación es distinto al de conexión). \
        Si la pantalla se cerró, ábrela de nuevo: el código cambia.

        adb: \(detail.isEmpty ? "sin respuesta" : detail)
        """, title: "No se pudo vincular"))
    }

    /// Después de vincular: espera a que el teléfono anuncie su puerto de conexión y conecta.
    static func connectPaired(id: String) -> Result<String, ADBError> {
        for _ in 0..<6 {
            let services = Bonjour.resolve(type: connectService, timeout: 2)
            let match = services.first { hardwareID(fromServiceName: $0.name) == id } ?? (id.isEmpty ? services.first : nil)
            if let match, case .success = connect(address: match.address) {
                return .success(Names.lookup(id)?.name ?? deviceName(serial: match.address))
            }
            // adb a veces conecta solo después de vincular.
            if let serial = transports().first(where: { $0.1 == "device" && hardwareID(fromServiceName: $0.0) == id })?.0 {
                return .success(deviceName(serial: serial))
            }
            Thread.sleep(forTimeInterval: 1)
        }
        return .failure(ADBError("El teléfono quedó vinculado, pero no se pudo conectar. Ábrelo desde la lista de dispositivos en unos segundos."))
    }

    static func deviceName(serial: String) -> String {
        let name = run(["-s", serial, "shell", "settings get global device_name"]).trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty, name != "null" { return name }
        let model = run(["-s", serial, "shell", "getprop ro.product.model"]).trimmingCharacters(in: .whitespacesAndNewlines)
        return model.isEmpty ? serial : model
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

        let proxy = run(["-s", serial, "shell", "settings get global http_proxy"]).trimmingCharacters(in: .whitespacesAndNewlines)
        guard proxy.isEmpty || proxy == ":0" || proxy == "null" else {
            return .failure(ADBError("No se pudo quitar el proxy (quedó \"\(proxy)\")."))
        }
        if clearUserCertificates {
            // Enciende la pantalla: si está apagada, el diálogo de Android no se ve.
            run(["-s", serial, "shell", "input keyevent KEYCODE_WAKEUP; am start -a com.android.credentials.RESET"])
        }
        return .success(())
    }

    static func killServer() {
        if isServerRunning { run(["kill-server"]) }
        for _ in 0..<10 where isServerRunning { Thread.sleep(forTimeInterval: 0.2) }
        guard isServerRunning else { return }
        // No respondió: termina el proceso del servidor a la fuerza.
        let pkill = Process()
        pkill.executableURL = URL(fileURLWithPath: "/usr/bin/pkill")
        pkill.arguments = ["-9", "-f", "adb.*fork-server"]
        try? pkill.run()
        pkill.waitUntilExit()
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
