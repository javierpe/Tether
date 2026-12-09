import AppKit
import SwiftUI

/// Tokens de Tether: el mismo sistema que Calendar Bar, con su propia paleta petróleo
/// para que las dos apps se distingan en la barra de menú.
enum DesignTokens {
    enum ColorRole: String, CaseIterable {
        case background, text, textSecondary, surface, primary, onPrimary, danger, warning
        case hairline, tile, statusOK, statusWarning, statusFailure, statusSkipped
    }

    static let light: [ColorRole: String] = [
        .background: "#E1EEF1", .text: "#13303A", .textSecondary: "#3A5F6B", .surface: "#F3F9FA",
        .primary: "#2F6F7E", .onPrimary: "#FFFFFF", .danger: "#B3261E", .warning: "#8A5A00",
        .hairline: "#BCD6DC", .tile: "#C9E0E5",
        .statusOK: "#2F8F5B", .statusWarning: "#E0A526", .statusFailure: "#D64535", .statusSkipped: "#9FB4BA",
    ]

    static let dark: [ColorRole: String] = [
        .background: "#12262E", .text: "#E1EEF1", .textSecondary: "#8CC3CE", .surface: "#18333D",
        .primary: "#7FBFCB", .onPrimary: "#12262E", .danger: "#FF8F86", .warning: "#F2B95C",
        .hairline: "#24434E", .tile: "#24434E",
        .statusOK: "#5BC48A", .statusWarning: "#F2B95C", .statusFailure: "#FF7B6B", .statusSkipped: "#4E6870",
    ]

    /// El color del rol, según la apariencia del sistema.
    static func nsColor(_ role: ColorRole) -> NSColor {
        NSColor(name: NSColor.Name("Tether.\(role.rawValue)")) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return NSColor(hex: (isDark ? dark : light)[role]!)
        }
    }

    static func color(_ role: ColorRole) -> Color { Color(nsColor: nsColor(role)) }

    enum TextStyle: CaseIterable {
        case caption, footnote, body, headline

        var size: CGFloat {
            switch self {
            case .caption: 11
            case .footnote: 12
            case .body: 14
            case .headline: 15
            }
        }

        var weight: Font.Weight { self == .headline ? .semibold : .regular }
        var font: Font { .system(size: size, weight: weight) }
    }

    enum Spacing {
        static let xxs: CGFloat = 2
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 12
        static let l: CGFloat = 16
        static let xl: CGFloat = 20
        static let xxl: CGFloat = 24
    }

    enum Radius {
        static let tile: CGFloat = 10
        static let card: CGFloat = 16
        static let window: CGFloat = 20
    }
}

extension NSColor {
    /// `#RRGGBB`; cualquier otra cosa es el petróleo primario.
    convenience init(hex: String) {
        let digits = hex.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "#", with: "")
        guard digits.count == 6, let value = UInt32(digits, radix: 16) else {
            self.init(srgbRed: 0x2F / 255, green: 0x6F / 255, blue: 0x7E / 255, alpha: 1)
            return
        }
        self.init(srgbRed: CGFloat((value >> 16) & 0xFF) / 255,
                  green: CGFloat((value >> 8) & 0xFF) / 255,
                  blue: CGFloat(value & 0xFF) / 255,
                  alpha: 1)
    }
}
