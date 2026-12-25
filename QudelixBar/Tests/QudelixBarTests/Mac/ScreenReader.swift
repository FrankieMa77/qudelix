import AppKit
import SwiftUI
@testable import QudelixBar

@MainActor
final class ScreenReader {
    struct Item {
        let node: NSObject
        let role: String
        let name: String
        let value: String
        let help: String
        let enabled: Bool
        let frame: CGRect
    }

    private static let controls: Set<String> = ["AXButton", "AXCheckBox", "AXSlider", "AXPopUpButton", "AXMenuButton", "AXTextField", "AXRadioButton"]
    private static var awake = false
    private let window: NSWindow
    private let host: NSHostingView<AnyView>

    init(_ view: some View) {
        Self.wake()
        host = NSHostingView(rootView: AnyView(view))
        window = NSWindow(contentRect: CGRect(origin: CGPoint(x: -20000, y: -20000), size: host.fittingSize),
                          styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderFrontRegardless()
        settle(0.3)
    }

    private static func wake() {
        guard !awake else { return }
        awake = true
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.finishLaunching()
        DispatchQueue.global().async {
            _ = AXUIElementSetAttributeValue(AXUIElementCreateApplication(getpid()),
                                             "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
        }
        RunLoop.main.run(until: Date().addingTimeInterval(0.8))
    }

    func settle(_ seconds: TimeInterval = 0.05) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    func show(_ view: some View) {
        host.rootView = AnyView(view)
        settle(0.1)
    }

    func close() {
        window.contentView = nil
        window.close()
    }

    private func text(_ node: NSObject, _ key: String) -> String {
        let key = NSSelectorFromString(key)
        guard node.responds(to: key), let value = node.perform(key)?.takeUnretainedValue() else { return "" }
        return (value as? NSAttributedString)?.string ?? "\(value)"
    }

    private func flag(_ node: NSObject, _ key: String) -> Bool {
        let key = NSSelectorFromString(key)
        guard node.responds(to: key) else { return false }
        return unsafeBitCast(node.method(for: key), to: (@convention(c) (NSObject, Selector) -> Bool).self)(node, key)
    }

    private func frame(_ node: NSObject) -> CGRect {
        let key = NSSelectorFromString("accessibilityFrame")
        guard node.responds(to: key) else { return .zero }
        return unsafeBitCast(node.method(for: key), to: (@convention(c) (NSObject, Selector) -> CGRect).self)(node, key)
    }

    var items: [Item] {
        var found: [Item] = []
        func walk(_ node: NSObject, _ depth: Int) {
            guard depth < 60 else { return }
            let name = ["accessibilityLabel", "accessibilityTitle"].map { text(node, $0) }.first { !$0.isEmpty } ?? ""
            let value = ["accessibilityValueDescription", "accessibilityValue"].map { text(node, $0) }.first { !$0.isEmpty } ?? ""
            if !name.isEmpty || !value.isEmpty {
                found.append(Item(node: node, role: text(node, "accessibilityRole"), name: name, value: value,
                                  help: text(node, "accessibilityHelp"), enabled: flag(node, "isAccessibilityEnabled"), frame: frame(node)))
            }
            let next = NSSelectorFromString("accessibilityChildren")
            guard node.responds(to: next) else { return }
            (node.perform(next)?.takeUnretainedValue() as? [NSObject] ?? []).forEach { walk($0, depth + 1) }
        }
        walk(host, 0)
        return found
    }

    var controls: [Item] { items.filter { Self.controls.contains($0.role) } }

    func item(_ name: String) -> Item? {
        let same = items.filter { $0.name == name }
        return same.first { Self.controls.contains($0.role) } ?? same.first
    }

    func press(_ name: String) -> Bool { act(name, "accessibilityPerformPress") }
    func raise(_ name: String) -> Bool { act(name, "accessibilityPerformIncrement") }
    func lower(_ name: String) -> Bool { act(name, "accessibilityPerformDecrement") }

    private func act(_ name: String, _ key: String) -> Bool {
        guard let item = item(name), item.enabled else { return false }
        _ = flag(item.node, key)
        settle()
        return true
    }
}
