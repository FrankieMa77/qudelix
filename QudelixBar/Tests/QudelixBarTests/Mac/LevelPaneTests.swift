import AppKit
import Combine
import SwiftUI
import XCTest
@testable import QudelixBar

@MainActor
final class LevelPaneTests: XCTestCase {
    static let levelPaneCeiling: CGFloat = Metric.pane

    private var scratch: URL!

    override func setUpWithError() throws {
        scratch = FileManager.default.temporaryDirectory.appendingPathComponent("level-pane-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: scratch)
    }

    private func meteringState() -> StageState {
        let stage = StageState(settingsURL: scratch.appendingPathComponent("stage.json"))
        stage.previewDisablePersistence()
        var settings = StageSettings.music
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
        stage.setUIVisible(true)
        return stage
    }

    private func level(_ stage: StageState) -> some View {
        let controller = QudelixController()
        controller.connection = .connected(name: "Qudelix-5K USB DAC")
        controller.compatibility = .ok
        return LevelView()
            .environmentObject(stage)
            .environmentObject(controller)
            .environmentObject(AppAssignments())
            .environmentObject(EqAutomation(controller: controller,
                                            url: scratch.appendingPathComponent("automation.json")))
            .frame(width: Metric.width)
    }

    private func stagePane(_ stage: StageState) -> some View {
        StageView()
            .environmentObject(stage)
            .environmentObject(QudelixController())
            .frame(width: Metric.width)
    }

    private func height(_ view: some View) -> CGFloat {
        let host = NSHostingView(rootView: view)
        host.layoutSubtreeIfNeeded()
        return host.fittingSize.height
    }

    func testTheLevelPaneFitsWithoutScrolling() {
        let wanted = height(level(meteringState()))
        XCTAssertLessThanOrEqual(wanted, Self.levelPaneCeiling, "the Level pane grew to \(wanted) pt")
    }

    func testTheStagePaneFitsWithoutScrolling() {
        let wanted = height(stagePane(meteringState()))
        XCTAssertLessThanOrEqual(wanted, Metric.pane, "the Stage pane grew to \(wanted) pt")
    }

    func testAFoldIsRevealedFromTheTopOfAWholeBlock() {
        let blocks: [CGFloat] = [0, 52, 154, 200, 348, 395, 423, 600]
        XCTAssertEqual(RevealOnOpen.top(from: 423, to: 610, visible: 508, blocks: blocks), 154)
        XCTAssertEqual(RevealOnOpen.top(from: 395, to: 420, visible: 508, blocks: blocks), 0)
        XCTAssertEqual(RevealOnOpen.top(from: 423, to: 1000, visible: 508, blocks: blocks), 423)
    }

    func testTheMixerAndAppRowsFitTwoLines() {
        var stage = StageSettings()
        stage.enabled = true
        stage.width = 140
        stage.crossfeed = 25
        stage.crossLowTrim = 0.5
        stage.dialogue = 2
        stage.room = 30
        stage.balanceDb = 0.5
        stage.loudness = true
        stage.limiter = true
        stage.bassGuard = true
        let rows = SignalPath.rows(.init(engineRunning: true, mixerRateHz: 192_000,
                                         mixerDeviceName: "Alder Desktop Speakers and Headphones",
                                         engineMode: .insert, stage: stage, impulseActive: true, perAppCount: 12,
                                         bassGuardActive: true))
        for row in rows where row.id == "app" || row.id == "mixer" {
            let font = NSFont.systemFont(ofSize: 11)
            let height = (SignalPath.shown(row.state) as NSString).boundingRect(
                with: CGSize(width: 305, height: CGFloat.greatestFiniteMagnitude), options: .usesLineFragmentOrigin,
                attributes: [.font: font]).height
            let line = ("A" as NSString).size(withAttributes: [.font: font]).height
            XCTAssertLessThanOrEqual(height, line.rounded(.up) * 2, row.state)
        }
    }

    func testTheBassGuardReadingCarriesItsOwnCeiling() {
        XCTAssertEqual(LevelView.bassGuardReading(reduction: 1.6, boost: 6.4),
                       "\u{2212}1.6 of 6.4 dB")
        XCTAssertEqual(LevelView.bassGuardReading(reduction: 0, boost: 6.4),
                       "idle of 6.4 dB")
    }

    func testTheThreeSegmentsSetDetectionAndAutoRate() {
        let stage = meteringState()
        let screen = ScreenReader(level(stage))
        defer { screen.close() }

        XCTAssertTrue(screen.press("Off"))
        XCTAssertFalse(stage.detectQuality)
        XCTAssertFalse(stage.autoRate)

        XCTAssertTrue(screen.press("Detect only"))
        XCTAssertTrue(stage.detectQuality)
        XCTAssertFalse(stage.autoRate)

        XCTAssertTrue(screen.press("Match rate"))
        XCTAssertTrue(stage.detectQuality)
        XCTAssertTrue(stage.autoRate)

        XCTAssertTrue(screen.press("Detect only"))
        XCTAssertTrue(stage.detectQuality)
        XCTAssertFalse(stage.autoRate)
    }

    func testAPublishedLevelMovesOnScreenWithoutTheSharedObjectChanging() {
        let stage = meteringState()
        let screen = ScreenReader(level(stage))
        defer { screen.close() }
        XCTAssertEqual(screen.item("Output level")?.value, "\u{2212}23 dBFS")

        var changes = 0
        let watcher = stage.objectWillChange.sink { _ in changes += 1 }
        stage.previewPublishLevel(-7)
        screen.settle(0.2)
        watcher.cancel()

        XCTAssertEqual(screen.item("Output level")?.value, "\u{2212}7 dBFS")
        XCTAssertTrue(screen.item("Output")?.value.contains("-7 dBFS") == true)
        XCTAssertEqual(changes, 0)
    }

    func testTheEarReadingKeepsTheRightMargin() {
        let screen = ScreenReader(level(meteringState()))
        defer { screen.close() }
        let output = screen.item("Output level")?.frame ?? .zero
        let ear = screen.item("Estimated level at ear")?.frame ?? .zero
        XCTAssertGreaterThan(ear.width, 0)
        XCTAssertLessThanOrEqual(ear.maxX - output.minX, Metric.width - 2 * Metric.margin + 0.5)
    }

    func testEveryReadingOfTheSecondMovesOnTheLevelPane() {
        let stage = meteringState()
        let screen = ScreenReader(level(stage))
        defer { screen.close() }
        let names = ["Estimated level at ear", "True-peak limiter", "Loudness", "Bass guard", "Tonal balance", "Listened"]
        let before = names.map { screen.item($0)?.value ?? "" }

        var changes = 0
        let watcher = stage.objectWillChange.sink { _ in changes += 1 }
        stage.readings.values.earLevel = .estimated(61)
        stage.readings.values.limiterGainReductionDb = 5.5
        stage.readings.values.loudnessShelfDb = 3.3
        stage.readings.values.bassGuardGainReductionDb = 4.4
        stage.readings.values.balance = BalanceFeatures(bassDb: 2.2, tiltDbPerOctave: -1.5, presenceDb: 0.4)
        stage.readings.values.exposureDays = [DayExposure(day: StageState.dayKey(), audibleSeconds: 7260,
                                                          loudSeconds: 60, energySum: 7)]
        screen.settle(0.3)
        watcher.cancel()

        let after = names.map { screen.item($0)?.value ?? "" }
        for (index, name) in names.enumerated() {
            XCTAssertNotEqual(before[index], after[index], "\(name) stands still")
        }
        XCTAssertEqual(changes, 0)
    }

    func testEveryReadingOfTheSecondMovesOnTheStagePane() {
        let stage = meteringState()
        let screen = ScreenReader(stagePane(stage))
        defer { screen.close() }
        let names = ["Loudness amount", "Dynamic bass cut"]
        let before = names.map { screen.item($0)?.value ?? "" }
        XCTAssertFalse(screen.items.contains { $0.value.contains("is mono") })

        var changes = 0
        let watcher = stage.objectWillChange.sink { _ in changes += 1 }
        stage.readings.values.loudnessShelfDb = 3.3
        stage.readings.values.bassGuardGainReductionDb = 4.4
        stage.readings.values.sourceCorrelation = 1
        screen.settle(0.3)
        watcher.cancel()

        let after = names.map { screen.item($0)?.value ?? "" }
        for (index, name) in names.enumerated() {
            XCTAssertNotEqual(before[index], after[index], "\(name) stands still")
        }
        XCTAssertTrue(screen.items.contains { $0.value.contains("is mono") || $0.name.contains("is mono") })
        XCTAssertEqual(changes, 0)
    }
}
