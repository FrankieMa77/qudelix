import SwiftUI
import XCTest
@testable import QudelixBar

@MainActor
final class DevicePaneTests: XCTestCase {
    func testAFullReportHasFourRows() {
        let facts = DeviceSettingsView.facts(power: "On battery", care: true, low: true, crossfeed: 0)
        XCTAssertEqual(facts.map(\.label), ["Power", "Battery care", "Battery", "Crossfeed"])
        XCTAssertEqual(facts.map(\.value), ["On battery", "On", "the 5K reports it as low", "Off"])
        XCTAssertFalse(facts[1].help.isEmpty)
    }

    func testAnEmptyReportHasNoRows() {
        XCTAssertTrue(DeviceSettingsView.facts(power: nil, care: nil, low: false, crossfeed: nil).isEmpty)
    }

    func testAPinnedModeSaysThatItIsPinned() {
        XCTAssertTrue(DeviceSettingsView.rateNote(0).hasPrefix("The 5K is pinned to 96 kHz only over USB"))
        XCTAssertTrue(DeviceSettingsView.rateNote(0).contains("USB connection restarts"))
        XCTAssertEqual(DeviceSettingsView.rateNote(4),
                       "Rates the 5K offers over USB — changing restarts its USB connection")
    }

    func testAnUnknownModeHasNoName() {
        XCTAssertEqual(DeviceSettingsView.rateName(99), "–")
    }

    func testTheRunningRateNamesTheDepthOnlyWhenKnown() {
        XCTAssertEqual(DeviceSettingsView.running(rate: 96000, bits: 32), "The 5K runs at 96 kHz, 32-bit")
        XCTAssertEqual(DeviceSettingsView.running(rate: 44100, bits: nil), "The 5K runs at 44.1 kHz")
    }

    func testCentreIsThereOnlyWhenTrimmed() {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let controller = QudelixController(eqSnapshotURL: folder.appendingPathComponent("eq.json"))
        let stage = StageState(settingsURL: folder.appendingPathComponent("stage.json"))
        stage.previewDisablePersistence()
        let view = DeviceSettingsView()
            .environmentObject(controller)
            .environmentObject(stage)
            .frame(width: Metric.content)

        let level = ScreenReader(view)
        XCTAssertNil(level.item("Centre"))
        level.close()

        controller.trimRightDb = -1.5
        let trimmed = ScreenReader(view)
        XCTAssertNotNil(trimmed.item("Centre"))
        XCTAssertNotNil(trimmed.item("Right channel trim"))
        trimmed.close()
    }
}
