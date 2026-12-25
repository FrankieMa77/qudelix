import XCTest
@testable import QudelixBar

final class PaneTests: XCTestCase {

    func testThePresetsPaneIsReachableWithTheDeviceAway() {
        XCTAssertFalse(PopoverView.Pane.presets.needsDevice,
                       "the Mac-side library, per-app assignments and profiles are "
                           + "all organisable without the 5K")
        XCTAssertTrue(PopoverView.Pane.equalizer.needsDevice)
        XCTAssertTrue(PopoverView.Pane.importing.needsDevice)
        XCTAssertTrue(PopoverView.Pane.tune.needsDevice)
        XCTAssertFalse(PopoverView.Pane.stage.needsDevice)
        XCTAssertFalse(PopoverView.Pane.level.needsDevice)
        XCTAssertFalse(PopoverView.Pane.device.needsDevice)
    }


    func testThereAreSixTabsAndImportIsNotOne() {
        XCTAssertEqual(PopoverView.Pane.tabs.map(\.rawValue), ["EQ", "Presets", "Tune", "Stage", "Level", "Device"])
    }

    func testTheMicrophoneModesAreNamedInTheMenu() {
        XCTAssertEqual(A2dpGuard.Mode.allCases.map(\.label), ["Off", "Ask first", "Fix automatically"])
    }

    func testTheMicrophoneModeReadsAsALabelledSetting() {
        XCTAssertEqual(A2dpGuard.Mode.ask.shortLabel.lowercased(), "ask")
        XCTAssertEqual(A2dpGuard.Mode.fix.shortLabel.lowercased(), "fix")
        XCTAssertEqual(A2dpGuard.Mode.off.shortLabel.lowercased(), "off")
    }
}
