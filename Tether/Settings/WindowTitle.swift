import AppKit
import SwiftUI

/// Keeps a window's title fixed. A Settings TabView renames its window after the selected tab;
/// the design keeps "Ajustes" with the tabs below it.
struct FixedWindowTitle: NSViewRepresentable {
    let title: String

    func makeNSView(context: Context) -> NSView {
        let view = TitleKeepingView()
        view.title = title
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        (view as? TitleKeepingView)?.title = title
    }

    final class TitleKeepingView: NSView {
        var title = "" { didSet { apply() } }
        private var observation: NSKeyValueObservation?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            observation = window?.observe(\.title, options: [.new]) { [weak self] window, _ in
                MainActor.assumeIsolated {
                    guard let self, window.title != self.title else { return }
                    DispatchQueue.main.async { self.apply() }
                }
            }
            apply()
        }

        private func apply() {
            if let window, window.title != title { window.title = title }
        }
    }
}
