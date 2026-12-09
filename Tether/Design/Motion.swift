import SwiftUI

/// The Motion scale of design.md. Every animation in the app goes through `Motion`, which returns
/// no animation while Reduce Motion is on: states then change in place.
enum MotionMoment: CaseIterable {
    case hover, press, toggle, listReflow, cardMorph, rowsEnter, countdown, materialize, shimmer, livePulse

    var duration: Double {
        switch self {
        case .hover, .press: 0.10
        case .toggle, .listReflow: 0.25
        case .cardMorph: 0.35
        case .rowsEnter: 0.22
        case .countdown, .materialize: 0.30
        case .shimmer, .livePulse: 0.60
        }
    }

    var isSpring: Bool { [.toggle, .listReflow, .cardMorph].contains(self) }

    /// Moments that loop while they show.
    var repeats: Bool { self == .shimmer || self == .livePulse }

    fileprivate var animation: Animation {
        switch self {
        case .hover, .press, .rowsEnter, .materialize: .easeOut(duration: duration)
        case .toggle, .listReflow, .cardMorph: .spring(duration: duration)
        case .countdown: .smooth(duration: duration)
        case .shimmer, .livePulse: .easeInOut(duration: duration).repeatForever(autoreverses: true)
        }
    }
}

enum Motion {
    /// Rows enter 20 ms apart, top to bottom.
    static let rowStagger: Double = 0.02
    /// Rows enter from 4 points above.
    static let rowEntryOffset: CGFloat = 4

    /// The moment's animation, or nil while Reduce Motion is on.
    static func animation(_ moment: MotionMoment, reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : moment.animation
    }

    /// The entry animation of the row at `index`, delayed by the stagger; nil while Reduce Motion is on.
    static func rowEntry(index: Int, reduceMotion: Bool) -> Animation? {
        animation(.rowsEnter, reduceMotion: reduceMotion)?.delay(Double(index) * rowStagger)
    }

    /// Runs `body` with the moment's animation, or without one while Reduce Motion is on.
    static func perform(_ moment: MotionMoment, reduceMotion: Bool, _ body: () -> Void) {
        if let animation = animation(moment, reduceMotion: reduceMotion) {
            withAnimation(animation, body)
        } else {
            body()
        }
    }
}

extension View {
    /// `animation(_:value:)` for a Motion moment, silent while Reduce Motion is on.
    func motion<V: Equatable>(_ moment: MotionMoment, value: V) -> some View {
        modifier(MotionModifier(moment: moment, value: value))
    }
}

private struct MotionModifier<V: Equatable>: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let moment: MotionMoment
    let value: V

    func body(content: Content) -> some View {
        content.animation(Motion.animation(moment, reduceMotion: reduceMotion), value: value)
    }
}
