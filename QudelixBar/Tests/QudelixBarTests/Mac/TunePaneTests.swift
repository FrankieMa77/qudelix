import SwiftUI
import XCTest
@testable import QudelixBar

private struct TuneFrame: View {
    @ObservedObject var controller: QudelixController
    let stage: StageState
    let tuner: ABTuner
    let tones: ToneTester
    let blind: BlindTuner
    let automation: EqAutomation
    let defaults: UserDefaults
    var elsewhere = false

    var body: some View {
        Group {
            if elsewhere {
                Text(verbatim: "Another view")
            } else {
                PaneHost(pane: .tune, part: .constant(0), selected: .constant(nil), editing: .constant(nil))
            }
        }
        .frame(width: Metric.width, height: Metric.pane)
        .defaultAppStorage(defaults)
        .environmentObject(controller)
        .environmentObject(stage)
        .environmentObject(tuner)
        .environmentObject(tones)
        .environmentObject(blind)
        .environmentObject(automation)
    }
}

@MainActor
final class TunePaneTests: XCTestCase {
    private var folder: URL!
    private var suite = ""

    override func setUpWithError() throws {
        suite = "qudelixbar.tune.\(UUID().uuidString)"
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() {
        UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: folder)
    }

    private func frame(_ rig: DeviceRig) -> TuneFrame {
        let controller = rig.controller
        controller.previewSetLink(.usb)
        controller.connection = .connected(name: "Qudelix-5K USB DAC 96KHz")
        controller.compatibility = .ok
        controller.eqEnabled = true
        controller.bands = ShotRig.bands
        let stage = StageState(settingsURL: folder.appendingPathComponent("stage.json"))
        stage.previewDisablePersistence()
        return TuneFrame(controller: controller, stage: stage, tuner: ABTuner(), tones: ToneTester(),
                         blind: BlindTuner(),
                         automation: EqAutomation(controller: controller,
                                                  url: folder.appendingPathComponent("automation.json")),
                         defaults: UserDefaults(suiteName: suite)!)
    }

    func testAComparisonCutOffByAPulledCableEndsWithItsReasonAndSendsNothing() {
        let rig = DeviceRig()
        let view = frame(rig)
        let screen = ScreenReader(view)
        defer { screen.close() }
        XCTAssertTrue(screen.press("Start"))
        XCTAssertEqual(view.tuner.phase, .running)
        screen.settle(0.3)
        rig.controller.clearSendTrace()
        rig.controller.debugFireUSBDetached()
        screen.settle(0.6)
        XCTAssertFalse(rig.controller.isReady)
        XCTAssertFalse(rig.controller.byEarSessionActive)
        XCTAssertEqual(view.tuner.phase, .idle)
        XCTAssertEqual(view.tuner.note, "Comparison stopped — the 5K disconnected.")
        XCTAssertEqual(rig.controller.sendTrace, [])
    }

    func testReturningToThePaneEndsAComparisonWhoseSessionWentAwayUnseen() {
        let rig = DeviceRig()
        var view = frame(rig)
        view.elsewhere = true
        let screen = ScreenReader(view)
        defer { screen.close() }
        view.tuner.start(rig.controller, chance: .seeded(7))
        rig.controller.endEqSession(observe: false)
        rig.controller.clearSendTrace()
        view.elsewhere = false
        screen.show(view)
        XCTAssertEqual(view.tuner.phase, .idle)
        XCTAssertEqual(view.tuner.note, "Comparison stopped — the 5K disconnected.")
        XCTAssertEqual(rig.controller.sendTrace, [])
    }

    func testAComparisonKeepsRunningWhileAnotherViewIsShown() {
        let rig = DeviceRig()
        var view = frame(rig)
        let screen = ScreenReader(view)
        defer { screen.close() }
        XCTAssertTrue(screen.press("Start"))
        view.elsewhere = true
        screen.show(view)
        XCTAssertEqual(view.tuner.phase, .running)
        XCTAssertTrue(rig.controller.byEarSessionActive)
        view.elsewhere = false
        screen.show(view)
        XCTAssertNotNil(screen.item("Play A"))
        view.tuner.cancel(rig.controller)
    }

    func testNoPairOfAComparisonNamesWhatItChanges() {
        let rig = DeviceRig()
        let view = frame(rig)
        let screen = ScreenReader(view)
        defer { screen.close() }
        XCTAssertTrue(screen.press("Start"))
        let names = ABTuner.macros.map(\.name) + ABTuner.macros.map(\.detail) + ["Consistency check"]
        var pairs = 0
        while view.tuner.phase == .running, pairs < 40 {
            screen.settle(0.05)
            for item in screen.items {
                XCTAssertFalse(names.contains(item.name) || names.contains(item.value), "pair \(pairs) shows \(item.name)")
            }
            view.tuner.noDifference(rig.controller)
            pairs += 1
        }
        XCTAssertEqual(pairs, ABTuner.rounds * ABTuner.trialsPerRound)
        view.tuner.cancel(rig.controller)
    }

    func testAShapePairOfTheSameSettingCarriesTheNameOfItsBlock() {
        for done in 0..<(ShapeRun.axisOrder.count * (ShapeRun.rounds + 1)) {
            let pair = TunePairs.shape(isCheck: true, title: "Consistency check",
                                       detail: "these two may be identical", done: done)
            let axis = ShapeRun.axisOrder[done / (ShapeRun.rounds + 1)]
            XCTAssertEqual(pair.title, axis.label)
            XCTAssertEqual(pair.detail, axis.detail)
        }
    }

    func testAShapePairDoesNotCountItsRounds() {
        let shape = TunePairs.shape(isCheck: false, title: "Presence", detail: "2.8 kHz · round 2 of 3", done: 5)
        XCTAssertEqual(shape.title, "Presence")
        XCTAssertEqual(shape.detail, "2.8 kHz")
    }

    func testEveryPairOfARunIsNamedAfterWhatItAsksAbout() {
        let host = FakeEqHost(bands: FollowFixtures.tenBandReference())
        for seed in [UInt64(1), 7, 23] {
            let tuner = BlindTuner()
            tuner.start(host, mode: .shape, chance: .seeded(seed))
            while tuner.phase == .running {
                let pair = TunePairs.shape(isCheck: tuner.isConsistencyCheck, title: tuner.currentTitle,
                                           detail: tuner.currentDetail, done: tuner.trialsDone)
                let block = tuner.trialsDone / (ShapeRun.rounds + 1)
                XCTAssertEqual(pair.title, ShapeRun.axisOrder[block].label)
                XCTAssertFalse(pair.detail.contains("round"))
                tuner.noDifference(host)
            }
            tuner.discardResult(host)
        }
    }
}
