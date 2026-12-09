#if DEBUG
import AppKit
import SwiftUI

/// Vitrina de diseño sin tocar adb: `Tether -showcase` abre una ventana real por pantalla, en claro y
/// oscuro, con datos de ejemplo, para revisar el vidrio y los estados. Solo en Debug.
@MainActor
enum Showcase {
    private static var windows: [NSWindow] = []

    static func open() {
        NSApp.setActivationPolicy(.regular)
        for (index, scene) in scenes().enumerated() {
            for dark in [false, true] {
                show(scene.view, model: scene.model, title: scene.name + (dark ? "-dark" : ""),
                     width: scene.width, dark: dark, index: index)
            }
        }
    }

    /// `Tether -live`: el menú y la verificación reales (con adb) en ventanas normales, para probarlos
    /// sin abrir el menú de la barra.
    static func openLive(_ model: AppModel) {
        NSApp.setActivationPolicy(.regular)
        show(AnyView(MenuView()), model: model, title: "live-menu", width: 340, dark: false, index: 0, height: 720)
        show(AnyView(CheckSettingsView()), model: model, title: "live-check", width: 520, dark: false, index: 12, height: 640)
    }

    private static func show(_ view: AnyView, model: AppModel, title: String, width: CGFloat, dark: Bool,
                             index: Int, height: CGFloat? = nil) {
        let content: AnyView = if let height {
            AnyView(view.environment(model).environment(\.controlActiveState, .key).environment(\.appearsActive, true).frame(width: width, height: height, alignment: .top))
        } else {
            AnyView(view.environment(model).fixedSize(horizontal: false, vertical: true).frame(width: width))
        }
        let host = NSHostingView(rootView: content)
        let window = NSWindow(contentRect: NSRect(x: 40 + index * 30, y: 80, width: Int(width), height: 400),
                              styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        window.title = title
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.setContentSize(host.fittingSize)
        window.orderFront(nil)
        windows.append(window)
    }

    private struct Scene {
        let name: String
        let model: AppModel
        let view: AnyView
        let width: CGFloat
    }

    private static func scenes() -> [Scene] {
        let paco = Device(id: "A1", name: "Pixel de Paco", model: "Pixel 9 Pro XL", state: .connected,
                          transports: ["192.168.1.42:41235"], isUSB: false, address: nil)
        let p7 = Device(id: "B2", name: "Pixel 7 de pruebas", model: "Pixel 7", state: .available,
                        transports: [], isUSB: false, address: "192.168.1.50:38911")
        let a54 = Device(id: "C3", name: "Galaxy A54", model: "SM-A546E", state: .unauthorized,
                         transports: ["adb-C3-xx._adb-tls-connect._tcp"], isUSB: false, address: nil)
        let checks = [
            Check(id: "adb", title: "adb instalado", detail: "Versión 37.0.3 · /opt/homebrew/bin/adb", level: .ok),
            Check(id: "copies", title: "Una sola versión de adb", detail: "Sin copias que choquen.", level: .ok),
            Check(id: "server", title: "Servidor de adb", detail: "Corriendo en el puerto 5037.", level: .ok),
            Check(id: "devices", title: "Teléfonos conectados", detail: "1 sin autorizar: desbloquea el teléfono y toca Permitir.", level: .warning),
            Check(id: "proxy", title: "Proxy del teléfono", detail: "Tiene puesto 127.0.0.1:8888. Si no hay proxy en la Mac, el teléfono se queda sin internet.",
                  level: .warning, fix: .resetNetwork(serial: "x"), fixTitle: "Quitar proxy"),
            Check(id: "network", title: "Red local", detail: "2 teléfonos anuncian Depuración inalámbrica.", level: .ok),
            Check(id: "scrcpy", title: "scrcpy", detail: "No está instalado. Solo hace falta para Ver pantalla.",
                  level: .warning, fix: .copy("brew install scrcpy"), fixTitle: "Copiar brew install"),
        ]
        func fixture(_ load: (AppModel) -> Void) -> AppModel {
            let model = AppModel(live: false)
            load(model)
            return model
        }
        return [
            Scene(name: "menu", model: fixture { $0.loadFixture(devices: [paco, p7, a54], expandedID: "A1", flash: "Pixel de Paco conectado") },
                  view: AnyView(MenuView()), width: 340),
            Scene(name: "menu-busy", model: fixture { $0.loadFixture(devices: [paco, p7], expandedID: "B2", busy: .init(deviceID: "B2", text: "Conectando…")) },
                  view: AnyView(MenuView()), width: 340),
            Scene(name: "menu-reset", model: fixture { $0.loadFixture(devices: [paco], expandedID: "A1", hasScrcpy: false, confirmingResetID: "A1") },
                  view: AnyView(MenuView()), width: 340),
            Scene(name: "menu-empty", model: fixture { $0.loadFixture(devices: [], expandedID: nil, hasADB: false) },
                  view: AnyView(MenuView()), width: 340),
            Scene(name: "pairing", model: fixture { $0.loadFixture(devices: [], expandedID: nil) },
                  view: AnyView(PairingView()), width: 540),
            Scene(name: "settings-check", model: fixture { $0.loadFixture(devices: [paco], expandedID: nil, checks: checks) },
                  view: AnyView(CheckSettingsView()), width: 520),
            Scene(name: "settings-general", model: fixture { $0.loadFixture(devices: [paco, p7], expandedID: nil) },
                  view: AnyView(GeneralSettingsView()), width: 520),
        ]
    }
}
#endif
