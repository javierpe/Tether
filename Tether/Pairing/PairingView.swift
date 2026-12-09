import AppKit
import CoreImage.CIFilterBuiltins
import Synchronization
import SwiftUI

/// Ventana "Conectar dispositivo nuevo": vincular por QR o por IP y código.
///
/// El QR usa el formato de Android Studio (`WIFI:T:ADB;S:<nombre>;P:<contraseña>;;`): el teléfono lo
/// escanea, anuncia por Bonjour un servicio de vinculación con ese nombre y la Mac hace `adb pair`.
/// Mientras la ventana está abierta, un ciclo de fondo busca ese servicio y, de paso, llena la
/// IP:PUERTO de la pestaña de código cuando el teléfono muestra "Vincular con código".
struct PairingView: View {
    static let windowID = "pairing"

    enum Tab: Hashable { case qr, code }

    @Environment(AppModel.self) private var model
    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pairing = PairingModel()
    @State private var tab: Tab = .qr
    @FocusState private var codeFocused: Bool

    var body: some View {
        GlassGroup {
            VStack(spacing: DesignTokens.Spacing.l) {
                Text("Conectar dispositivo nuevo")
                    .font(DesignTokens.TextStyle.headline.font)
                    .accessibilityAddTraits(.isHeader)

                Picker("Método", selection: $tab) {
                    Text("Código QR").tag(Tab.qr)
                    Text("IP y código").tag(Tab.code)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 260)

                Group {
                    switch tab {
                    case .qr: qrTab
                    case .code: codeTab
                    }
                }
                .frame(height: 220)
                .transition(.opacity)

                footer
            }
        }
        .padding(DesignTokens.Spacing.xxl)
        .padding(.top, DesignTokens.Spacing.s)
        .frame(width: 540)
        .foregroundStyle(DesignTokens.color(.text))
        .windowTint()
        .motion(.cardMorph, value: tab)
        .onAppear {
            guard model.isLive else { return }
            pairing.start { name in
                model.paired(name)
                dismissWindow(id: Self.windowID)
            }
        }
        .onDisappear { pairing.stop() }
        .onChange(of: tab) { _, new in if new == .code { codeFocused = true } }
        .alert(pairing.error?.title ?? "", isPresented: Binding(get: { pairing.error != nil }, set: { if !$0 { pairing.error = nil } })) {
            Button("Entendido") { pairing.error = nil }
        } message: {
            Text(pairing.error?.message ?? "")
        }
    }

    private var qrTab: some View {
        HStack(spacing: DesignTokens.Spacing.xxl) {
            Image(nsImage: pairing.qrImage)
                .interpolation(.none)
                .resizable()
                .frame(width: 180, height: 180)
                .padding(DesignTokens.Spacing.m)
                .background(.white, in: .rect(cornerRadius: DesignTokens.Radius.card))
                .accessibilityLabel("Código QR de vinculación")
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.m) {
                Step(number: 1, text: "En el teléfono abre Opciones de desarrollador › Depuración inalámbrica.")
                Step(number: 2, text: "Toca Vincular dispositivo con código QR.")
                Step(number: 3, text: "Escanea este código. Tether vincula y conecta solo.")
            }
        }
    }

    private var codeTab: some View {
        @Bindable var pairing = pairing
        return VStack(alignment: .leading, spacing: DesignTokens.Spacing.m) {
            Text("En el teléfono toca Vincular dispositivo con código y deja esa pantalla abierta. La IP:PUERTO se llena sola en cuanto la Mac lo encuentra.")
                .font(DesignTokens.TextStyle.body.font)
                .fixedSize(horizontal: false, vertical: true)
            Field(label: "IP y puerto de vinculación") {
                TextField("192.168.1.20:37123", text: $pairing.address)
            }
            Field(label: "Código de vinculación") {
                TextField("6 dígitos", text: $pairing.code)
                    .focused($codeFocused)
                    .onSubmit { pairing.pairWithCode() }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var footer: some View {
        HStack(spacing: DesignTokens.Spacing.m) {
            Circle()
                .fill(DesignTokens.color(.primary))
                .frame(width: 8, height: 8)
                .phaseAnimator(reduceMotion ? [1.0] : [0.35, 1.0]) { dot, value in dot.opacity(value) }
                    animation: { _ in .easeInOut(duration: 0.6) }
                .accessibilityHidden(true)
            Text(pairing.status)
                .font(DesignTokens.TextStyle.footnote.font)
                .foregroundStyle(DesignTokens.color(.textSecondary))
                .contentTransition(.opacity)
                .frame(maxWidth: .infinity, alignment: .leading)
            GlassPill(title: "Cancelar") { dismissWindow(id: Self.windowID) }
                .keyboardShortcut(.cancelAction)
            if tab == .code {
                GlassPill(title: "Vincular", kind: .filled) { pairing.pairWithCode() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(pairing.isPairing)
            }
        }
    }
}

private struct Step: View {
    let number: Int
    let text: LocalizedStringKey

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: DesignTokens.Spacing.s) {
            Text("\(number)")
                .font(DesignTokens.TextStyle.footnote.font.weight(.semibold))
                .foregroundStyle(DesignTokens.color(.onPrimary))
                .frame(width: 22, height: 22)
                .background(DesignTokens.color(.primary), in: .circle)
            Text(text)
                .font(DesignTokens.TextStyle.body.font)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct Field<Content: View>: View {
    let label: LocalizedStringKey
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.xs) {
            Text(label)
                .font(DesignTokens.TextStyle.footnote.font)
                .foregroundStyle(DesignTokens.color(.textSecondary))
            content
                .textFieldStyle(.plain)
                .font(DesignTokens.TextStyle.body.font)
                .padding(.horizontal, DesignTokens.Spacing.m)
                .frame(height: 34)
                .background(DesignTokens.color(.surface), in: .rect(cornerRadius: DesignTokens.Radius.tile))
                .overlay(RoundedRectangle(cornerRadius: DesignTokens.Radius.tile).stroke(DesignTokens.color(.hairline)))
        }
    }
}

/// El ciclo de búsqueda y vinculación de la ventana.
@MainActor
@Observable
final class PairingModel {
    var address = ""
    var code = ""
    private(set) var status = "Buscando el teléfono en la red…"
    private(set) var isPairing = false
    var error: ADBError?

    let qrName = "tether-" + PairingModel.random(6)
    let qrPassword = PairingModel.random(10)
    private(set) var qrImage = NSImage()

    /// Banderas compartidas con el hilo de fondo.
    private let flags = Mutex((cancelled: false, pairing: false))
    private var onPaired: ((String) -> Void)?

    init() {
        qrImage = Self.qr("WIFI:T:ADB;S:\(qrName);P:\(qrPassword);;")
    }

    func start(onPaired: @escaping (String) -> Void) {
        self.onPaired = onPaired
        flags.withLock { $0.cancelled = false }
        let qrName = qrName, qrPassword = qrPassword
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            ADB.startServer()
            while let self, !self.isCancelled {
                if self.flags.withLock({ $0.pairing }) { Thread.sleep(forTimeInterval: 0.5); continue }
                let services = Bonjour.resolve(type: ADB.pairingService, timeout: 1.5)
                if let qr = services.first(where: { $0.name == qrName }) {
                    self.pair(address: qr.address, code: qrPassword)
                } else if let other = services.first {
                    let address = other.address
                    Task { @MainActor in
                        if self.address.isEmpty { self.address = address }
                        self.status = "Teléfono encontrado. Escribe el código."
                    }
                }
            }
        }
    }

    func stop() {
        flags.withLock { $0.cancelled = true }
    }

    nonisolated private var isCancelled: Bool { flags.withLock { $0.cancelled } }

    func pairWithCode() {
        let address = address.trimmingCharacters(in: .whitespaces)
        let code = code.trimmingCharacters(in: .whitespaces)
        guard !address.isEmpty, !code.isEmpty else {
            status = "Escribe la IP:PUERTO y el código."
            return
        }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            self?.pair(address: address, code: code)
        }
    }

    /// Vincula y conecta. Se llama desde un hilo de fondo.
    nonisolated private func pair(address: String, code: String) {
        let claimed = flags.withLock { state -> Bool in
            if state.pairing || state.cancelled { return false }
            state.pairing = true
            return true
        }
        guard claimed else { return }
        Task { @MainActor in
            self.isPairing = true
            self.status = "Vinculando…"
        }

        let result = ADB.pair(address: address, code: code).flatMap { ADB.connectPaired(id: $0) }

        flags.withLock { $0.pairing = false }
        Task { @MainActor in
            self.isPairing = false
            switch result {
            case .success(let name):
                self.flags.withLock { $0.cancelled = true }
                self.onPaired?(name)
            case .failure(let failure):
                self.status = "No se pudo vincular. Revisa los datos e inténtalo de nuevo."
                self.error = failure
            }
        }
    }

    private static func random(_ length: Int) -> String {
        let chars = Array("abcdefghijkmnpqrstuvwxyz23456789")
        return String((0..<length).compactMap { _ in chars.randomElement() })
    }

    private static func qr(_ text: String) -> NSImage {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return NSImage() }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 8, y: 8))
        let rep = NSCIImageRep(ciImage: scaled)
        let image = NSImage(size: rep.size)
        image.addRepresentation(rep)
        return image
    }
}
