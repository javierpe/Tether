import SwiftUI

/// Ajustes: General y Verificación, bajo el título Ajustes.
struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @AppStorage("settingsTab") private var tab = "check"

    var body: some View {
        TabView(selection: $tab) {
            Tab("General", systemImage: "gearshape", value: "general") {
                GeneralSettingsView().keepsSettingsTitle()
            }
            Tab("Verificación", systemImage: "checklist", value: "check") {
                CheckSettingsView().keepsSettingsTitle()
            }
        }
        .frame(width: 520)
        .windowTint()
        .foregroundStyle(DesignTokens.color(.text))
    }
}

extension View {
    /// Mantiene el título Ajustes sea cual sea la pestaña.
    func keepsSettingsTitle() -> some View {
        background(FixedWindowTitle(title: "Ajustes").frame(width: 0, height: 0))
    }
}

/// Un grupo de renglones sobre vidrio, con separadores finos.
struct SettingsGroup<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            Group(subviews: content) { subviews in
                ForEach(Array(subviews.enumerated()), id: \.offset) { index, subview in
                    if index > 0 {
                        Rectangle()
                            .fill(DesignTokens.color(.hairline))
                            .frame(height: 1)
                            .padding(.horizontal, DesignTokens.Spacing.l)
                    }
                    subview
                        .padding(.horizontal, DesignTokens.Spacing.l)
                        .padding(.vertical, DesignTokens.Spacing.m)
                }
            }
        }
        .glassEffect(.regular, in: .rect(cornerRadius: DesignTokens.Radius.card))
    }
}

struct SettingsRowText: View {
    let title: LocalizedStringKey
    var detail: LocalizedStringKey?

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.xxs) {
            Text(title).font(DesignTokens.TextStyle.body.font)
            if let detail {
                Text(detail)
                    .font(DesignTokens.TextStyle.footnote.font)
                    .foregroundStyle(DesignTokens.color(.textSecondary))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - General

struct GeneralSettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(SettingsKeys.resetClearsCertificates) private var clearCertificates = true

    var body: some View {
        GlassGroup {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.l) {
                SettingsGroup {
                    Toggle(isOn: Binding(get: { model.launchAtLogin }, set: { model.setLaunchAtLogin($0) })) {
                        SettingsRowText(title: "Abrir al iniciar sesión", detail: "Tether vive en la barra de menú.")
                    }
                    Toggle(isOn: $clearCertificates) {
                        SettingsRowText(title: "Al restablecer la red, borrar también certificados",
                                        detail: "Viene marcado en la confirmación. Abre Borrar credenciales en el teléfono para que lo confirmes.")
                    }
                }
                .toggleStyle(.switch)
                .tint(DesignTokens.color(.primary))

                VStack(alignment: .leading, spacing: DesignTokens.Spacing.s) {
                    Text("Dispositivos recordados")
                        .font(DesignTokens.TextStyle.caption.font.weight(.semibold))
                        .foregroundStyle(DesignTokens.color(.textSecondary))
                    if model.knownDevices.isEmpty {
                        Text("Cuando conectes un teléfono, Tether recuerda su nombre para mostrarlo aunque no esté conectado.")
                            .font(DesignTokens.TextStyle.footnote.font)
                            .foregroundStyle(DesignTokens.color(.textSecondary))
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        SettingsGroup {
                            ForEach(model.knownDevices) { known in
                                HStack {
                                    Text(known.name).font(DesignTokens.TextStyle.body.font)
                                    if known.model != known.name {
                                        Text("· \(known.model)")
                                            .font(DesignTokens.TextStyle.footnote.font)
                                            .foregroundStyle(DesignTokens.color(.textSecondary))
                                    }
                                    Spacer()
                                    GlassPill(title: "Olvidar") {
                                        Motion.perform(.listReflow, reduceMotion: reduceMotion) { model.forget(known.id) }
                                    }
                                    .accessibilityLabel("Olvidar \(known.name)")
                                }
                            }
                        }
                    }
                }

                HStack(spacing: DesignTokens.Spacing.m) {
                    Text("Si adb se queda colgado, detén el servidor. Se vuelve a encender solo al conectar.")
                        .font(DesignTokens.TextStyle.footnote.font)
                        .foregroundStyle(DesignTokens.color(.textSecondary))
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    GlassPill(title: "Detener adb") { model.killServer() }
                        .disabled(!model.hasADB || model.busy != nil)
                }
            }
        }
        .padding(DesignTokens.Spacing.xl)
    }
}

// MARK: - Verificación

struct CheckSettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        GlassGroup {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.l) {
                summary
                if model.checks.isEmpty {
                    SettingsGroup {
                        HStack(spacing: DesignTokens.Spacing.m) {
                            ProgressView().controlSize(.small)
                            Text("Revisando adb, la red y los teléfonos…")
                                .font(DesignTokens.TextStyle.body.font)
                        }
                    }
                } else {
                    SettingsGroup {
                        ForEach(Array(model.checks.enumerated()), id: \.element.id) { index, check in
                            CheckRow(check: check)
                                .modifier(RowEntry(index: index))
                        }
                    }
                }
            }
        }
        .padding(DesignTokens.Spacing.xl)
        .onAppear { model.runChecks() }
        // Si un teléfono se conecta o se va con la ventana abierta, los semáforos se ponen al día solos.
        .onChange(of: model.devices.map { "\($0.id)·\($0.state)" }) { model.runChecks() }
    }

    private var summary: some View {
        let level = model.checksLevel
        return HStack(spacing: DesignTokens.Spacing.m) {
            TrafficLight(level: model.isChecking && model.checks.isEmpty ? nil : level)
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.xxs) {
                Text(title(level))
                    .font(DesignTokens.TextStyle.headline.font)
                    .contentTransition(.opacity)
                Text(detail)
                    .font(DesignTokens.TextStyle.footnote.font)
                    .foregroundStyle(DesignTokens.color(.textSecondary))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            GlassPill(title: "Revisar otra vez", systemImage: "arrow.clockwise") { model.runChecks() }
                .disabled(model.isChecking)
        }
        .padding(DesignTokens.Spacing.l)
        .glassEffect(.regular.tint(DesignTokens.color(.surface).opacity(0.4)), in: .rect(cornerRadius: DesignTokens.Radius.card))
        .motion(.toggle, value: level)
    }

    private func title(_ level: Check.Level?) -> String {
        if model.isChecking { return "Revisando…" }
        switch level {
        case .failure: return "Falta algo para conectar"
        case .warning: return "Listo para conectar, con avisos"
        case .ok, .skipped: return "Todo listo"
        case nil: return "Revisando…"
        }
    }

    private var detail: String {
        let counted = model.checks.filter { $0.level != .skipped }
        guard !counted.isEmpty else { return "Revisa que adb, la red y los teléfonos estén bien." }
        let good = counted.filter { $0.level == .ok }.count
        return "\(good) de \(counted.count) revisiones bien."
    }
}

/// Un semáforo de tres luces: se enciende la del nivel (nil: ninguna, revisando).
struct TrafficLight: View {
    let level: Check.Level?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 4) {
            lamp(.statusFailure, on: level == .failure)
            lamp(.statusWarning, on: level == .warning)
            lamp(.statusOK, on: level == .ok || level == .skipped)
        }
        .padding(6)
        .background(Color(nsColor: NSColor(hex: "#13303A")), in: .rect(cornerRadius: 10))
        .accessibilityElement()
        .accessibilityLabel(label)
    }

    private func lamp(_ role: DesignTokens.ColorRole, on: Bool) -> some View {
        Circle()
            .fill(DesignTokens.color(role).opacity(on ? 1 : 0.18))
            .frame(width: 11, height: 11)
            .shadow(color: on ? DesignTokens.color(role) : .clear, radius: on ? 5 : 0)
            .scaleEffect(on && !reduceMotion ? 1.08 : 1)
            .motion(.toggle, value: on)
    }

    private var label: String {
        switch level {
        case .failure: "Semáforo en rojo"
        case .warning: "Semáforo en amarillo"
        case .ok, .skipped: "Semáforo en verde"
        case nil: "Revisando"
        }
    }
}

private struct CheckRow: View {
    let check: Check
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: DesignTokens.Spacing.m) {
            StatusDot(level: check.level, size: 11)
                .accessibilityLabel(levelText)
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.xxs) {
                Text(check.title).font(DesignTokens.TextStyle.body.font.weight(.medium))
                Text(check.detail)
                    .font(DesignTokens.TextStyle.footnote.font)
                    .foregroundStyle(DesignTokens.color(.textSecondary))
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let fix = check.fix, let title = check.fixTitle {
                GlassPill(title: LocalizedStringKey(title), kind: check.level == .failure ? .filled : .plain) { model.apply(fix) }
                    .disabled(model.busy != nil)
            }
        }
        .accessibilityElement(children: .contain)
    }

    private var levelText: String {
        switch check.level {
        case .ok: "Bien"
        case .warning: "Aviso"
        case .failure: "Falla"
        case .skipped: "Sin revisar"
        }
    }
}
