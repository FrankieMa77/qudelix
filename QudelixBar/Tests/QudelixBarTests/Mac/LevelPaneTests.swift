import AppKit
import SwiftUI
import XCTest
@testable import QudelixBar

final class LevelPaneTests: XCTestCase {
    static let levelPaneCeiling: CGFloat = 596

    @MainActor
    private func levelPane() -> NSHostingView<AnyView> {
        let stage = StageState()
        var settings = StageSettings.music
        settings.enabled = true
        settings.limiter = true
        settings.loudness = true
        settings.bassGuard = true
        stage.previewSet(stage: settings, exposure: [],
                         currentDb: -23, levelTracking: true,
                         verdict: .losslessLike(cutoffKHz: 21.9),
                         limiterGainReductionDb: 2.4,
                         loudnessShelfDb: 1.8,
                         bassGuardBoostDb: 6.4,
                         bassGuardCeilingDb: 6.4,
                         bassGuardGainReductionDb: 1.6,
                         earLevel: .estimated(78), earAnchor: .qudelix(-24))
        stage.engine.previewSetRunning(true, status: "Metering")
        let controller = QudelixController()
        controller.connection = .connected(name: "Qudelix-5K USB DAC")
        controller.compatibility = .ok
        let root = LevelView()
            .environmentObject(stage)
            .environmentObject(controller)
            .environmentObject(AppAssignments())
            .environmentObject(EqAutomation(
                controller: controller,
                url: FileManager.default.temporaryDirectory
                    .appendingPathComponent("pane-layout-\(UUID().uuidString).json")))
            .frame(width: 372)
        let host = NSHostingView(rootView: AnyView(root))
        host.layoutSubtreeIfNeeded()
        return host
    }

    @MainActor
    func testTheLevelPaneIsNoTallerThanItWasBeforeTheMetersBecameAGrid() {
        let wanted = levelPane().fittingSize.height
        print(String(format: "level: content %.1f pt vs %.0f pt ceiling",
                     wanted, Self.levelPaneCeiling))
        XCTAssertLessThanOrEqual(wanted, Self.levelPaneCeiling,
                                 "the Level pane grew to \(wanted) pt")
    }

    func testTheBassGuardReadingCarriesItsOwnCeiling() {
        XCTAssertEqual(LevelView.bassGuardReading(reduction: 1.6, boost: 6.4),
                       "\u{2212}1.6 of 6.4 dB")
        XCTAssertEqual(LevelView.bassGuardReading(reduction: 0, boost: 6.4),
                       "idle of 6.4 dB")
    }
}
