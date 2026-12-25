import AppKit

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
