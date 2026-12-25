import AppKit
import SwiftUI
import XCTest
@testable import QudelixBar

private final class Box {
    var value: Int? = 0
}

private final class FieldWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var isKeyWindow: Bool { true }
}

@MainActor
final class EQEditTests: XCTestCase {
    override func tearDownWithError() throws {
        DeviceRig.cleanUp()
    }

    private func rig() async -> DeviceRig {
        let rig = DeviceRig()
        await rig.connect(bands: DeviceRig.curve(gain: 1), slot: 1)
        return rig
    }

    private func typed(_ rig: DeviceRig, after change: (DeviceRig) async -> Void) async -> [QxEqBandValue] {
        let commit = rig.controller.typedCommit(2) { $0.gain = $1 }
        await change(rig)
        commit(4)
        return rig.controller.bands
    }

    func testATypedNumberIsWrittenIntoTheCurveItWasTypedFor() async {
        let rig = await rig()
        let bands = await typed(rig) { _ in }
        XCTAssertEqual(bands[2].gain, 4)
    }

    func testATypedNumberIsDroppedWhenASlotWasLoaded() async {
        let rig = await rig()
        let bands = await typed(rig) { XCTAssertTrue($0.controller.loadPreset(2)) }
        XCTAssertEqual(bands[2].gain, 1)
    }

    func testATypedNumberIsDroppedWhenAnotherCurveWasApplied() async {
        let rig = await rig()
        let bands = await typed(rig) { rig in
            var file = ParametricEQFile()
            file.bands = DeviceRig.curve(gain: -2)
            XCTAssertTrue(rig.controller.apply(file))
        }
        XCTAssertEqual(bands[2].gain, -2)
    }

    func testATypedNumberIsDroppedAfterTheDisconnect() async {
        let rig = await rig()
        let bands = await typed(rig) { await $0.detachUSB() }
        XCTAssertNotEqual(bands[2].gain, 4)
    }

    private func drag(_ box: Box, rig: DeviceRig, removeMidway: Bool) {
        ScreenReader(Color.clear.frame(width: 1, height: 1)).close()
        let editing = Binding(get: { box.value }, set: { box.value = $0 })
        let hand = Hand(EQInspector(index: 0, band: rig.controller.bands[0], editing: editing, following: false, locked: false)
            .environmentObject(rig.controller)
            .frame(width: Metric.width))
        defer { hand.close() }
        XCTAssertTrue(hand.hold("Band 1 gain"))
        hand.move(0, 20)
        XCTAssertEqual(box.value, 0)
        if removeMidway {
            hand.close()
            hand.wait(0.1)
        } else {
            hand.release()
        }
    }

    func testTheEndOfADragClearsTheBandBeingEdited() async {
        let rig = await rig()
        let box = Box()
        drag(box, rig: rig, removeMidway: false)
        XCTAssertNil(box.value)
    }

    func testAnInspectorThatGoesAwayDuringADragClearsTheBandBeingEdited() async {
        let rig = await rig()
        let box = Box()
        drag(box, rig: rig, removeMidway: true)
        XCTAssertNil(box.value)
    }

    private func fields(_ view: NSView) -> [NSTextField] {
        view.subviews.flatMap { ($0 as? NSTextField).map { [$0] } ?? fields($0) }
    }

    func testEscapeInATableFieldKeepsTheOldValue() async throws {
        let rig = await rig()
        let before = rig.controller.bands
        let table = EQTable(selected: .constant(nil), editing: .constant(nil), shown: 0, locked: false)
            .environmentObject(rig.controller)
        let host = NSHostingView(rootView: AnyView(table))
        _ = NSApplication.shared
        let window = FieldWindow(contentRect: CGRect(x: -20000, y: -20000, width: Metric.width, height: 258),
                                 styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderFrontRegardless()
        defer { window.close() }
        func wait() { RunLoop.main.run(until: Date().addingTimeInterval(0.2)) }
        wait()
        let field = try XCTUnwrap(fields(host).first { $0.stringValue == NumberEntry.formatFrequency(before[0].freq) })
        XCTAssertTrue(window.makeFirstResponder(field))
        wait()
        let editor = try XCTUnwrap(window.firstResponder as? NSTextView)
        editor.selectAll(nil)
        editor.insertText("777", replacementRange: editor.selectedRange())
        wait()
        editor.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        wait()
        window.makeFirstResponder(nil)
        wait()
        host.rootView = AnyView(EmptyView())
        wait()
        XCTAssertEqual(rig.controller.bands, before)
    }
}
