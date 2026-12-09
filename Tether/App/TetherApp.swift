import AppKit
import SwiftUI

@main
struct TetherApp: App {
    @State private var model: AppModel

    init() {
        #if DEBUG
        if CommandLine.arguments.contains("-showcase") {
            _model = State(initialValue: AppModel(live: false))
            DispatchQueue.main.async { Showcase.open() }
            return
        }
        if CommandLine.arguments.contains("-live") {
            let live = AppModel()
            _model = State(initialValue: live)
            DispatchQueue.main.async { Showcase.openLive(live) }
            return
        }
        #endif
        _model = State(initialValue: AppModel())
    }

    var body: some Scene {
        MenuBarExtra {
            MenuView()
                .environment(model)
        } label: {
            MenuBarLabel(model: model)
        }
        .menuBarExtraStyle(.window)

        Window("Conectar dispositivo nuevo", id: PairingView.windowID) {
            PairingView()
                .environment(model)
        }
        .windowResizability(.contentSize)
        .windowStyle(.hiddenTitleBar)
        .defaultPosition(.center)

        Settings {
            SettingsView()
                .environment(model)
        }
    }
}

/// Cierra la ventana del menú de la barra (es la ventana clave mientras está abierta).
enum MenuWindowCloser {
    @MainActor static func close() {
        NSApp.keyWindow?.close()
    }
}
