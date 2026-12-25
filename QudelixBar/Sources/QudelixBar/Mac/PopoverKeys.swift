import AppKit
import Combine
import SwiftUI

enum PopoverKeys {
    enum Action: Equatable { case undo, redo }

    private static let latin: [UInt16: String] = [6: "z"]

    static func key(_ characters: String, code: UInt16) -> String {
        characters.allSatisfy(\.isASCII) ? characters.lowercased() : latin[code] ?? ""
    }

    static func action(isDown: Bool, key: String, modifiers: NSEvent.ModifierFlags, isTyping: Bool) -> Action? {
        guard isDown, !isTyping, key == "z",
              modifiers.intersection([.command, .option, .control]) == .command else { return nil }
        return modifiers.contains(.shift) ? .redo : .undo
    }
}

final class PopoverMetrics: ObservableObject {
    static let arrow: CGFloat = 13
    @Published private(set) var paneHeight = Metric.pane

    func fit(visibleHeight: CGFloat) {
        let room = visibleHeight - Self.arrow - (Metric.height - Metric.pane)
        let next = max(240, min(Metric.pane, room.rounded(.down)))
        if next != paneHeight { paneHeight = next }
    }
}

final class HostWindowRef {
    weak var window: NSWindow?
}

struct HostWindowReader: NSViewRepresentable {
    let host: HostWindowRef

    func makeNSView(context: Context) -> NSView {
        Anchor(host: host)
    }

    func updateNSView(_ view: NSView, context: Context) {}

    private final class Anchor: NSView {
        let host: HostWindowRef
        private var shown: AnyCancellable?

        init(host: HostWindowRef) {
            self.host = host
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { nil }

        override func viewDidMoveToWindow() {
            host.window = window
            shown = nil
            guard window != nil else { return }
            shown = NotificationCenter.default.publisher(for: NSPopover.didShowNotification)
                .receive(on: DispatchQueue.main)
                .sink { [weak self] note in
                    guard let self,
                          let popover = note.object as? NSPopover,
                          popover.contentViewController?.view.window === self.window
                    else { return }
                    self.dropTextFocus()
                }
            dropTextFocus()
        }

        private func dropTextFocus() {
            DispatchQueue.main.async { [weak self] in
                guard let window = self?.window, window.firstResponder is NSText else { return }
                window.makeFirstResponder(nil)
            }
        }
    }
}
