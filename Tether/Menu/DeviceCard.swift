import SwiftUI

/// La tarjeta de un teléfono: punto de estado, nombre, y sus acciones al abrirla.
struct DeviceCard: View {
    let device: Device
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(SettingsKeys.resetClearsCertificates) private var clearCertificatesDefault = true
    @State private var clearCertificates = true
    @State private var hovering = false

    private var expanded: Bool { model.expandedID == device.id }
    private var isBusy: Bool { model.busy?.deviceID == device.id }
    private var confirmingReset: Bool { model.confirmingResetID == device.id }
    private var actionsDisabled: Bool { model.busy != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: toggle) { header }
                .buttonStyle(.plain)
                .accessibilityHint(expanded ? "Ocultar acciones" : "Mostrar acciones")
            if expanded {
                actions
                    .padding([.horizontal, .bottom], DesignTokens.Spacing.m)
                    .transition(reduceMotion ? .identity : .opacity.combined(with: .move(edge: .top)))
            }
        }
        .glassEffect(expanded || hovering ? .regular.interactive() : .regular.tint(DesignTokens.color(.surface).opacity(0.25)),
                     in: .rect(cornerRadius: DesignTokens.Radius.card))
        .onHover { hovering = $0 }
        .motion(.cardMorph, value: expanded)
        .motion(.cardMorph, value: confirmingReset)
        .motion(.hover, value: hovering)
    }

    private var header: some View {
        HStack(spacing: DesignTokens.Spacing.m) {
            DeviceTile(state: device.state, isUSB: device.isUSB && device.state == .connected, isBusy: isBusy)
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.xxs) {
                Text(device.name)
                    .font(DesignTokens.TextStyle.body.font.weight(.semibold))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text(isBusy ? (model.busy?.text ?? "") : device.subtitle)
                    .font(DesignTokens.TextStyle.footnote.font)
                    .foregroundStyle(device.state == .unauthorized || device.state == .offline
                                     ? DesignTokens.color(.warning) : DesignTokens.color(.textSecondary))
                    .contentTransition(.opacity)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(DesignTokens.color(.textSecondary))
                .rotationEffect(.degrees(expanded ? 90 : 0))
                .accessibilityHidden(true)
        }
        .padding(DesignTokens.Spacing.m)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(device.name), \(device.statusText)")
    }

    @ViewBuilder
    private var actions: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.s) {
            switch device.state {
            case .connected:
                if confirmingReset {
                    resetConfirmation
                } else {
                    if model.hasScrcpy {
                        GlassPill(title: "Ver pantalla", systemImage: "display", kind: .filled, fullWidth: true) { model.mirror(device) }
                    } else {
                        HStack(spacing: DesignTokens.Spacing.s) {
                            Text("Ver pantalla necesita scrcpy.")
                                .font(DesignTokens.TextStyle.footnote.font)
                                .foregroundStyle(DesignTokens.color(.textSecondary))
                            Spacer(minLength: 0)
                            GlassPill(title: "Copiar brew install") { model.copy(Tools.installCommand(.scrcpy)) }
                        }
                    }
                    HStack(spacing: DesignTokens.Spacing.s) {
                        GlassPill(title: "Restablecer red…", fullWidth: true) {
                            clearCertificates = clearCertificatesDefault
                            model.confirmingResetID = device.id
                        }
                        if device.hasWirelessTransport {
                            GlassPill(title: "Desconectar", fullWidth: true) { model.disconnect(device) }
                        } else if device.address != nil {
                            // Solo por USB pero anunciado en la red: pasar a Wi‑Fi para poder quitar el cable.
                            GlassPill(title: "Pasar a Wi‑Fi", systemImage: "wifi", fullWidth: true) { model.connect(device) }
                        }
                    }
                }
            case .available:
                GlassPill(title: "Conectar", systemImage: "link", kind: .filled, fullWidth: true) { model.connect(device) }
            case .unauthorized, .offline:
                Text(device.state == .unauthorized
                     ? "Desbloquea el teléfono y toca Permitir en el aviso de depuración."
                     : "El teléfono no responde. Desconéctalo y vuelve a conectar.")
                    .font(DesignTokens.TextStyle.footnote.font)
                    .foregroundStyle(DesignTokens.color(.textSecondary))
                    .fixedSize(horizontal: false, vertical: true)
                if device.hasWirelessTransport {
                    GlassPill(title: "Desconectar", fullWidth: true) { model.disconnect(device) }
                }
            }
        }
        .disabled(actionsDisabled)
    }

    /// Restablecer red pide confirmación dentro de la tarjeta, sin una alerta aparte.
    private var resetConfirmation: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.s) {
            Text("Quita el proxy global y las redirecciones de adb. Úsalo cuando el teléfono se queda sin internet después de un proxy de depuración.")
                .font(DesignTokens.TextStyle.footnote.font)
                .foregroundStyle(DesignTokens.color(.textSecondary))
                .fixedSize(horizontal: false, vertical: true)
            Toggle("También borrar certificados de usuario", isOn: $clearCertificates)
                .toggleStyle(.checkbox)
                .font(DesignTokens.TextStyle.footnote.font)
                .help("Android no deja borrarlos por adb: se abre la confirmación en el teléfono. Borra todos los certificados de usuario.")
            HStack(spacing: DesignTokens.Spacing.s) {
                GlassPill(title: "Cancelar", fullWidth: true) { model.confirmingResetID = nil }
                GlassPill(title: "Restablecer", kind: .filled, fullWidth: true) {
                    model.resetNetwork(device, clearCertificates: clearCertificates)
                }
            }
        }
    }

    private func toggle() {
        Motion.perform(.cardMorph, reduceMotion: reduceMotion) {
            model.confirmingResetID = nil
            model.expandedID = expanded ? nil : device.id
        }
    }
}

/// El ícono del teléfono con su punto de estado. Al conectarse sale un pulso del punto; mientras
/// se conecta el punto late. Con Reducir movimiento solo cambia el color.
struct DeviceTile: View {
    let state: Device.State
    let isUSB: Bool
    let isBusy: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Image(systemName: isUSB ? "cable.connector" : "smartphone")
            .font(.system(size: 17, weight: .regular))
            .foregroundStyle(DesignTokens.color(.primary))
            .contentTransition(.symbolEffect(.replace))
            .frame(width: 36, height: 36)
            .background(DesignTokens.color(.tile), in: .rect(cornerRadius: DesignTokens.Radius.tile))
            .overlay(alignment: .bottomTrailing) { dot.offset(x: 3, y: 3) }
            .accessibilityHidden(true)
    }

    private var dot: some View {
        ZStack {
            if !reduceMotion && state == .connected {
                Circle()
                    .stroke(DesignTokens.color(.statusOK), lineWidth: 2)
                    .phaseAnimator([false, true], trigger: state) { ring, grown in
                        ring.scaleEffect(grown ? 2.4 : 1).opacity(grown ? 0 : 0.8)
                    } animation: { grown in grown ? .easeOut(duration: 0.6) : nil }
            }
            Circle()
                .fill(fill)
                .overlay(Circle().stroke(ring, lineWidth: state == .available ? 1.5 : 0))
                .opacity(isBusy && !reduceMotion ? 0.35 : 1)
                .animation(isBusy ? Motion.animation(.livePulse, reduceMotion: reduceMotion) : .default, value: isBusy)
        }
        .frame(width: 10, height: 10)
        .padding(2)
        .background(DesignTokens.color(.background), in: .circle)
        .motion(.toggle, value: state)
    }

    private var fill: Color {
        switch state {
        case .connected: DesignTokens.color(.statusOK)
        case .unauthorized: DesignTokens.color(.statusWarning)
        case .offline: DesignTokens.color(.statusFailure)
        case .available: .clear
        }
    }

    private var ring: Color { DesignTokens.color(.textSecondary) }
}

/// Un punto de semáforo.
struct StatusDot: View {
    let level: Check.Level
    var size: CGFloat = 12

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: size, height: size)
            .shadow(color: level == .skipped ? .clear : color.opacity(0.5), radius: size / 3)
    }

    private var color: Color {
        switch level {
        case .ok: DesignTokens.color(.statusOK)
        case .warning: DesignTokens.color(.statusWarning)
        case .failure: DesignTokens.color(.statusFailure)
        case .skipped: DesignTokens.color(.statusSkipped)
        }
    }
}

enum SettingsKeys {
    static let resetClearsCertificates = "resetClearsCertificates"
}
