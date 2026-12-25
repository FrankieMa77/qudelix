import AppKit
import SwiftUI
import XCTest
@testable import QudelixBar

private final class Box {
    var value: Int? = 0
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
}
