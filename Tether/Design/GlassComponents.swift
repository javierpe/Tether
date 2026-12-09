import SwiftUI

/// The one container every glass shape of a window lives in, so glass never samples glass.
struct GlassGroup<Content: View>: View {
    var spacing: CGFloat = DesignTokens.Spacing.s
    @ViewBuilder var content: Content

    var body: some View {
        GlassEffectContainer(spacing: spacing) { content }
    }
}

/// A card of system Liquid Glass with the card radius, such as the next call card.
struct GlassCard<Content: View>: View {
    var padding: CGFloat = DesignTokens.Spacing.l
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassEffect(.regular, in: .rect(cornerRadius: DesignTokens.Radius.card))
    }
}

/// A capsule button: glass, or glass prominent tinted primary for the one filled action.
struct GlassPill: View {
    enum Kind { case filled, plain }

    let title: LocalizedStringKey
    var systemImage: String?
    var kind: Kind = .plain
    /// Fills the width it is given, as the join pill does across the card's text column.
    var fullWidth = false
    var action: () -> Void

    var body: some View {
        Group {
            if kind == .filled {
                button.buttonStyle(.glassProminent).tint(DesignTokens.color(.primary))
            } else {
                button.buttonStyle(.glass)
            }
        }
        .buttonBorderShape(.capsule)
    }

    private var button: some View {
        Button(action: action) {
            if let systemImage {
                Label(title, systemImage: systemImage)
                    .font(DesignTokens.TextStyle.body.font.weight(kind == .filled ? .semibold : .regular))
                    .frame(maxWidth: fullWidth ? .infinity : nil)
            } else {
                Text(title).font(DesignTokens.TextStyle.body.font.weight(kind == .filled ? .semibold : .regular))
                    .frame(maxWidth: fullWidth ? .infinity : nil)
            }
        }
        .controlSize(.large)
    }
}

/// The window's glass, with the window radius, over the content the system refracts.
struct WindowGlassBackground: ViewModifier {
    func body(content: Content) -> some View {
        content
            .glassEffect(.regular, in: .rect(cornerRadius: DesignTokens.Radius.window))
    }
}

extension View {
    func windowGlass() -> some View { modifier(WindowGlassBackground()) }
}

/// A note card: surface-tinted glass with the card radius (design `.note`). An error note leads with the
/// danger triangle and puts its first line in the danger color (design `.err`).
struct NoteCard<Actions: View>: View {
    let title: String
    var detail: String?
    var isError = false
    @ViewBuilder var actions: Actions

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.s) {
            HStack(alignment: .firstTextBaseline, spacing: DesignTokens.Spacing.s) {
                if isError {
                    Image(systemName: "exclamationmark.triangle")
                        .foregroundStyle(DesignTokens.color(.danger))
                        .accessibilityLabel("Error")
                }
                Text(title)
                    .font(DesignTokens.TextStyle.body.font)
                    .foregroundStyle(DesignTokens.color(isError ? .danger : .text))
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let detail {
                Text(detail)
                    .font(DesignTokens.TextStyle.footnote.font)
                    .foregroundStyle(DesignTokens.color(.textSecondary))
                    .fixedSize(horizontal: false, vertical: true)
            }
            actions.padding(.top, DesignTokens.Spacing.xs)
        }
        .padding(DesignTokens.Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular.tint(DesignTokens.color(.surface).opacity(0.55)), in: .rect(cornerRadius: DesignTokens.Radius.card))
    }
}

/// The window's green: the background color at 62 % over the system material (design `.win`, `.set`).
struct WindowTint: ViewModifier {
    func body(content: Content) -> some View {
        content.background(DesignTokens.color(.background).opacity(0.62))
    }
}

extension View {
    func windowTint() -> some View { modifier(WindowTint()) }
}
