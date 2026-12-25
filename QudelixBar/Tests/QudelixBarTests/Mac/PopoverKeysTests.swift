import AppKit
import Combine
import XCTest
@testable import QudelixBar

final class PopoverKeysTests: XCTestCase {
    private func action(_ characters: String, code: UInt16 = 6, _ modifiers: NSEvent.ModifierFlags,
                        typing: Bool = false, down: Bool = true) -> PopoverKeys.Action? {
        PopoverKeys.action(isDown: down, key: PopoverKeys.key(characters, code: code), modifiers: modifiers, isTyping: typing)
    }

    func testCommandZUndoes() {
        XCTAssertEqual(action("z", .command), .undo)
    }

    func testShiftCommandZRedoes() {
        XCTAssertEqual(action("Z", [.command, .shift]), .redo)
    }

    func testNothingHappensWhileTextIsTyped() {
        XCTAssertNil(action("z", .command, typing: true))
        XCTAssertNil(action("z", [.command, .shift], typing: true))
    }

    func testOtherChordsAndReleasesDoNothing() {
        XCTAssertNil(action("z", []))
        XCTAssertNil(action("z", [.command, .option]))
        XCTAssertNil(action("z", [.command, .control]))
        XCTAssertNil(action("h", code: 4, .command))
        XCTAssertNil(action("z", .command, down: false))
    }

    func testACyrillicLayoutUsesTheKeyPosition() {
        XCTAssertEqual(PopoverKeys.key("я", code: 6), "z")
        XCTAssertEqual(action("я", .command), .undo)
        XCTAssertEqual(action("Я", [.command, .shift]), .redo)
        XCTAssertEqual(PopoverKeys.key("р", code: 4), "")
    }

    func testThePaneFitsTheScreen() {
        for (visible, height) in [(1000.0, 508.0), (700.0, 471.0), (400.0, 240.0)] {
            let metrics = PopoverMetrics()
            metrics.fit(visibleHeight: visible)
            XCTAssertEqual(metrics.paneHeight, height, "visible height \(visible)")
        }
    }

    func testAnEqualHeightPublishesNothing() {
        let metrics = PopoverMetrics()
        var changes = 0
        let token = metrics.objectWillChange.sink { _ in changes += 1 }
        defer { token.cancel() }

        metrics.fit(visibleHeight: 1000)
        XCTAssertEqual(changes, 0)
        metrics.fit(visibleHeight: 700)
        metrics.fit(visibleHeight: 700)
        XCTAssertEqual(changes, 1)
    }
}
