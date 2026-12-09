import AppKit
import SwiftUI

/// La ventana del menú: encabezado, avisos, tarjetas de dispositivos y acciones generales.
struct MenuView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GlassGroup {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.m) {
                header

                if !model.hasADB {
                    NoteCard(title: "Falta adb",
                             detail: "Tether necesita Android Platform-Tools para conectarse a los teléfonos.",
                             isError: true) {
                        HStack(spacing: DesignTokens.Spacing.s) {
                            GlassPill(title: "Copiar brew install", systemImage: "doc.on.doc", kind: .filled) {
                                model.copy(Tools.installCommand(.adb))
                            }
                            GlassPill(title: "Descargar") { NSWorkspace.shared.open(Tools.downloadURL(.adb)) }
                        }
                    }
                    .transition(.opacity)
                }

                if let error = model.error {
                    NoteCard(title: error.title, detail: error.message, isError: true) {
                        GlassPill(title: "Entendido") { Motion.perform(.listReflow, reduceMotion: reduceMotion) { model.error = nil } }
                    }
                    .transition(reduceMotion ? .identity : .move(edge: .top).combined(with: .opacity))
                }

                if let flash = model.flash {
                    Label(flash, systemImage: "checkmark.circle.fill")
                        .font(DesignTokens.TextStyle.footnote.font.weight(.semibold))
                        .foregroundStyle(DesignTokens.color(.primary))
                        .padding(.horizontal, DesignTokens.Spacing.m)
                        .padding(.vertical, DesignTokens.Spacing.s)
                        .glassEffect(.regular.tint(DesignTokens.color(.primary).opacity(0.12)), in: .capsule)
                        .transition(reduceMotion ? .identity : .scale(scale: 0.9).combined(with: .opacity))
                        .accessibilityAddTraits(.updatesFrequently)
                }

                devicesSection

                GlassPill(title: "Conectar dispositivo nuevo", systemImage: "plus", kind: .filled, fullWidth: true) {
                    MenuWindowCloser.close()
                    openWindow(id: PairingView.windowID)
                    NSApp.activate()
                }
                .disabled(!model.hasADB)

                Rectangle()
                    .fill(DesignTokens.color(.hairline))
                    .frame(height: 1)

                actions
            }
        }
        .padding(DesignTokens.Spacing.l)
        .frame(width: 340, alignment: .leading)
        .foregroundStyle(DesignTokens.color(.text))
        .windowTint()
        .animation(Motion.animation(.listReflow, reduceMotion: reduceMotion), value: model.devices)
        .animation(Motion.animation(.listReflow, reduceMotion: reduceMotion), value: model.error)
        .animation(Motion.animation(.listReflow, reduceMotion: reduceMotion), value: model.flash)
        .onAppear { model.menuOpened() }
        .onExitCommand { MenuWindowCloser.close() }
    }

    private var header: some View {
        HStack(spacing: DesignTokens.Spacing.m) {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.xxs) {
                Text("Tether")
                    .font(DesignTokens.TextStyle.headline.font)
                    .accessibilityAddTraits(.isHeader)
                Text(model.summary)
                    .font(DesignTokens.TextStyle.footnote.font)
                    .foregroundStyle(DesignTokens.color(.textSecondary))
                    .contentTransition(.numericText())
            }
            Spacer()
            Button {
                model.menuOpened()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .symbolEffect(.rotate, options: .repeat(.continuous), isActive: model.isScanning && !reduceMotion)
                    .frame(width: 18, height: 18)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .help("Buscar teléfonos otra vez")
            .accessibilityLabel("Actualizar")
            .disabled(!model.hasADB)
        }
    }

    @ViewBuilder
    private var devicesSection: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.s) {
            Text("Dispositivos")
                .font(DesignTokens.TextStyle.caption.font.weight(.semibold))
                .foregroundStyle(DesignTokens.color(.textSecondary))
            if model.devices.isEmpty {
                EmptyDevices(searching: !model.hasScanned && model.hasADB)
            } else {
                ForEach(Array(model.devices.enumerated()), id: \.element.id) { index, device in
                    DeviceCard(device: device)
                        .modifier(RowEntry(index: index))
                }
            }
        }
    }

    private var actions: some View {
        VStack(spacing: 0) {
            Toggle(isOn: Binding(get: { model.launchAtLogin }, set: { model.setLaunchAtLogin($0) })) {
                Text("Abrir al iniciar sesión").frame(maxWidth: .infinity, alignment: .leading)
            }
            .toggleStyle(.switch)
            .controlSize(.small)
            .tint(DesignTokens.color(.primary))
            .padding(.horizontal, DesignTokens.Spacing.xs)
            .frame(height: 32)

            MenuRow(title: "Ajustes…", shortcut: "⌘,", status: model.checksLevel) {
                MenuWindowCloser.close()
                openSettings()
                NSApp.activate()
            }
            .keyboardShortcut(",", modifiers: .command)
            MenuRow(title: "Salir de Tether", shortcut: "⌘Q") { NSApp.terminate(nil) }
                .keyboardShortcut("q", modifiers: .command)
        }
        .font(DesignTokens.TextStyle.body.font)
    }
}

/// Un renglón de acción del menú, con resaltado al pasar el puntero.
struct MenuRow: View {
    let title: LocalizedStringKey
    var shortcut: String?
    var status: Check.Level?
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: DesignTokens.Spacing.s) {
                Text(title)
                if let status, status > .ok {
                    StatusDot(level: status, size: 7)
                        .accessibilityLabel("Hay avisos en Verificación")
                }
                Spacer()
                if let shortcut {
                    Text(shortcut)
                        .font(DesignTokens.TextStyle.footnote.font)
                        .foregroundStyle(DesignTokens.color(.textSecondary))
                }
            }
            .padding(.horizontal, DesignTokens.Spacing.xs)
            .frame(height: 32)
            .contentShape(.rect)
            .background(DesignTokens.color(.primary).opacity(hovering ? 0.12 : 0),
                        in: .rect(cornerRadius: DesignTokens.Radius.tile))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .motion(.hover, value: hovering)
    }
}

/// Lo que se ve cuando no hay ningún teléfono.
private struct EmptyDevices: View {
    let searching: Bool

    var body: some View {
        HStack(alignment: .top, spacing: DesignTokens.Spacing.m) {
            Image(systemName: searching ? "antenna.radiowaves.left.and.right" : "iphone.slash")
                .font(.system(size: 18))
                .foregroundStyle(DesignTokens.color(.primary))
                .symbolEffect(.variableColor.iterative, isActive: searching)
                .frame(width: 36, height: 36)
                .background(DesignTokens.color(.tile), in: .rect(cornerRadius: DesignTokens.Radius.tile))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.xxs) {
                Text(searching ? "Buscando teléfonos…" : "Ningún teléfono a la vista")
                    .font(DesignTokens.TextStyle.body.font.weight(.semibold))
                Text("Activa Depuración inalámbrica en el teléfono, en la misma red Wi‑Fi, o conéctalo por USB.")
                    .font(DesignTokens.TextStyle.footnote.font)
                    .foregroundStyle(DesignTokens.color(.textSecondary))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(DesignTokens.Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular, in: .rect(cornerRadius: DesignTokens.Radius.card))
    }
}

/// Las tarjetas entran desde 4 puntos arriba, 20 ms una tras otra; sin animación con Reducir movimiento.
struct RowEntry: ViewModifier {
    let index: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .opacity(shown || reduceMotion ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : -Motion.rowEntryOffset)
            .onAppear {
                guard !shown else { return }
                if let animation = Motion.rowEntry(index: index, reduceMotion: reduceMotion) {
                    withAnimation(animation) { shown = true }
                } else {
                    shown = true
                }
            }
    }
}
