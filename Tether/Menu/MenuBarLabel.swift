import AppKit
import SwiftUI

/// El ícono de la barra: un teléfono con ondas, dibujado como plantilla para que siga el color de la barra.
struct MenuBarLabel: View {
    let model: AppModel

    var body: some View {
        Image(nsImage: StatusIcon.make(model.menuBarState, wavePhase: model.wavePhase))
            .help(model.tooltip)
            .accessibilityLabel(model.tooltip)
    }
}

enum StatusIcon {
    /// - idle: contorno, ondas tenues. - connected: relleno, ondas firmes.
    /// - connecting: contorno, las ondas laten por turnos. - problem: contorno con un signo de admiración.
    static func make(_ state: AppModel.MenuBarState, wavePhase: Int = 0) -> NSImage {
        let image = NSImage(size: NSSize(width: 20, height: 18), flipped: false) { _ in
            let phoneX: CGFloat = state == .problem ? 1.7 : 2.7
            let phone = NSBezierPath(roundedRect: NSRect(x: phoneX, y: 1.7, width: 8.6, height: 14.6), xRadius: 2.2, yRadius: 2.2)
            phone.lineWidth = 1.4
            NSColor.black.set()
            if state == .connected {
                phone.fill()
                NSGraphicsContext.current?.compositingOperation = .clear
                NSBezierPath(roundedRect: NSRect(x: phoneX + 2.7, y: 3.4, width: 3.2, height: 1.2), xRadius: 0.6, yRadius: 0.6).fill()
                NSGraphicsContext.current?.compositingOperation = .sourceOver
            } else {
                phone.stroke()
                NSBezierPath(roundedRect: NSRect(x: phoneX + 2.7, y: 3.6, width: 3.2, height: 1.1), xRadius: 0.55, yRadius: 0.55).fill()
            }

            if state == .problem {
                // Signo de admiración a la derecha del teléfono.
                let bar = NSBezierPath()
                bar.lineWidth = 2
                bar.lineCapStyle = .round
                bar.move(to: NSPoint(x: 15.5, y: 15))
                bar.line(to: NSPoint(x: 15.5, y: 7.5))
                bar.stroke()
                NSBezierPath(ovalIn: NSRect(x: 14.4, y: 2.2, width: 2.2, height: 2.2)).fill()
                return true
            }

            for (index, radius) in [3.2, 6.0].enumerated() {
                let alpha: CGFloat = switch state {
                case .connected: 1
                case .connecting: index == wavePhase ? 1 : 0.25
                default: 0.4
                }
                NSColor.black.withAlphaComponent(alpha).set()
                let arc = NSBezierPath()
                arc.lineWidth = 1.4
                arc.lineCapStyle = .round
                arc.appendArc(withCenter: NSPoint(x: 12.4, y: 10.5), radius: radius, startAngle: -50, endAngle: 50)
                arc.stroke()
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}
