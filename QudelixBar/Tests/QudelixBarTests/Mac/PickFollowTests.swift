import XCTest
@testable import QudelixBar

@MainActor
final class PickFollowTests: XCTestCase {
    private var dir: URL!
    private var url: URL { dir.appendingPathComponent("autofit.json") }
    private let note = "Auto-fit is off so you hear what you picked."

    private let start = SimFiveK.curve([1, 1, 1, 1, 1, 1, 1, 1, 1, 1], preGain: -2)
    private let slotA = SimFiveK.curve([-1.5, 0, 2, 0, 0, -2, 0, 1, 0, 0], preGain: -3)
    private let slotB = SimFiveK.curve([3, 2, 0, -1, 0, 0, 2, 0, -2, 1], preGain: -4)
    private let slotC = SimFiveK.curve([0, -3, -2, 0, 1, 2, 0, 0, 3, 0], preGain: -5)

    override func setUp() async throws {
        dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("qa-pick-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: dir)
        DeviceRig.cleanUp()
    }

    private func file(_ curve: SimCurve) -> ParametricEQFile {
        var out = ParametricEQFile()
        out.preamp = curve.preGain
        out.bands = curve.bands
        return out
    }

    private func reference() -> ReferenceCurve {
        var out = ParametricEQFile()
        out.preamp = -6
        out.bands = FollowFixtures.tenBandReference()
        return ReferenceCurve(file: out, source: "test", headphone: "Test Phone")
    }

    private func headphoneFit(_ c: QudelixController, _ curve: SimCurve) {
        c.apply(file(curve), named: "fit")
        c.landReference(ReferenceCurve(file: file(curve), source: "test", headphone: "Fitted"))
    }

    @discardableResult
    private func step(_ c: QudelixController, _ a: EqAutomation, redo: Bool = false) -> Bool {
        c.stepEdit(redo: redo, following: a.following)
    }

    private func context() -> EqAutomation.Context {
        var out = EqAutomation.Context()
        out.reading = BalanceFeatures(bassDb: -8, tiltDbPerOctave: -2, presenceDb: 0)
        return out
    }

    private func run(_ a: EqAutomation, _ sim: SimFiveK, _ count: Int = 6) {
        for _ in 0..<count {
            a.tick(context())
            sim.deliver()
        }
    }

    private func make(fit: Bool = false, trim: Bool = false, current: Int = 255)
        async -> (SimFiveK, QudelixController, EqAutomation) {
        let sim = SimFiveK(live: start, slots: [1: slotA, 2: slotB, 3: slotC], current: current)
        await sim.connect()
        let a = EqAutomation(controller: sim.controller, url: url)
        if fit {
            a.recordReference(reference(), for: .user)
            a.setAutoFit(true)
        }
        if trim { a.setAutoTrim(on: true, mode: .presentation, strength: 1) }
        sim.deliver()
        return (sim, sim.controller, a)
    }

    private func engaged(fit: Bool = true, trim: Bool = false)
        async -> (SimFiveK, QudelixController, EqAutomation) {
        let (sim, c, a) = await make(fit: fit, trim: trim)
        run(a, sim, 8)
        XCTAssertTrue(a.following)
        XCTAssertFalse(sim.live.matches(start))
        return (sim, c, a)
    }

    private func assertDevice(_ sim: SimFiveK, _ expected: SimCurve, _ message: String = "",
                              file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(sim.live.quantized, expected.quantized, message, file: file, line: line)
    }

    private func assertPicked(_ sim: SimFiveK, _ a: EqAutomation, _ expected: SimCurve,
                              file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertFalse(a.autoFit, file: file, line: line)
        run(a, sim)
        assertDevice(sim, expected, file: file, line: line)
    }

    func testPickingASlotInTheAppKeepsTheSlotAndTurnsAutoFitOff() async {
        let (sim, c, a) = await engaged()
        c.loadPreset(1)
        sim.deliver()
        assertPicked(sim, a, slotA)
        XCTAssertEqual(c.lastImportSummary, note)
    }

    func testASlotChangedOnTheDeviceIsAPick() async {
        let (sim, _, a) = await engaged()
        sim.pressSlot(2)
        assertPicked(sim, a, slotB)
    }

    func testALibraryPresetIsAPick() async {
        let (sim, c, a) = await engaged()
        c.apply(file(slotC), named: "library", undoLabel: "apply library")
        sim.deliver()
        assertPicked(sim, a, slotC)
    }

    func testAnImportIsAPick() async {
        let (sim, c, a) = await engaged()
        c.importText(QudelixController.exportText(bands: slotB.bands, preGain: slotB.preGain,
                                                  mutedBands: [:]))
        sim.deliver()
        let picked = sim.live
        XCTAssertFalse(a.autoFit)
        run(a, sim)
        assertDevice(sim, picked)
    }

    func testThePickNoteDoesNotEraseTheDroppedBandsNote() async {
        let (sim, c, a) = await engaged()
        var long = file(slotC)
        long.bands += slotB.bands.prefix(3)
        c.apply(long, named: "long")
        sim.deliver()
        XCTAssertFalse(a.autoFit)
        XCTAssertTrue(c.lastImportSummary?.contains("dropped") ?? false, c.lastImportSummary ?? "nil")
        XCTAssertTrue(c.lastImportSummary?.contains(note) ?? false, c.lastImportSummary ?? "nil")
    }

    func testFlattenIsAPick() async {
        let (sim, c, a) = await engaged()
        c.flatten()
        sim.deliver()
        let picked = sim.live
        XCTAssertEqual(picked.bands.map(\.gain), Array(repeating: 0, count: 10))
        assertPicked(sim, a, picked)
    }

    func testResettingTheLayoutIsAPick() async {
        let (sim, c, a) = await engaged()
        c.resetBandLayout()
        sim.deliver()
        let picked = sim.live
        XCTAssertEqual(picked.bands.map(\.gain), Array(repeating: 0, count: 10))
        assertPicked(sim, a, picked)
    }

    func testUndoIsAPick() async {
        let (sim, c, a) = await make()
        c.apply(file(slotB), named: "b")
        sim.deliver()
        a.recordReference(reference(), for: .user)
        a.setAutoFit(true)
        run(a, sim)
        XCTAssertTrue(step(c, a))
        sim.deliver()
        assertPicked(sim, a, start)
    }

    func testRedoIsAPick() async {
        let (sim, c, a) = await make()
        c.apply(file(slotB), named: "b")
        sim.deliver()
        XCTAssertTrue(step(c, a))
        sim.deliver()
        a.recordReference(reference(), for: .user)
        a.setAutoFit(true)
        run(a, sim)
        XCTAssertTrue(step(c, a, redo: true))
        sim.deliver()
        assertPicked(sim, a, slotB)
    }

    func testAutoTrimStaysOnAndTrimsThePickedCurve() async {
        let (sim, c, a) = await engaged(trim: true)
        c.loadPreset(2)
        sim.deliver()
        XCTAssertFalse(a.autoFit)
        XCTAssertTrue(a.autoTrimOn)
        run(a, sim)
        XCTAssertTrue(a.following)
        XCTAssertEqual(SimCurve(bands: a.baseBands, preGain: a.basePreGain).quantized, slotB.quantized)
        assertTrimmed(sim, a, slotB, goal: slotB)
    }

    func testAutoFitOffPersistsAndTurnsOnAgainByHand() async {
        let (sim, c, a) = await engaged()
        c.loadPreset(1)
        sim.deliver()
        a.persistNow()
        XCTAssertEqual(AutofitFile.load(from: url)?.autoFit, false)
        a.setAutoFit(true)
        run(a, sim)
        XCTAssertTrue(a.following)
        XCTAssertFalse(sim.live.matches(slotA))
    }

    func testAutoFitFromListeningStaysOn() async {
        let (sim, c, a) = await make()
        a.setAutoFit(true)
        run(a, sim)
        c.loadPreset(1)
        sim.deliver()
        run(a, sim)
        XCTAssertTrue(a.autoFit)
        XCTAssertEqual(SimCurve(bands: a.baseBands, preGain: a.basePreGain).quantized, slotA.quantized)
    }

    func testAHeadphoneFitKeepsAutoFitOn() async {
        let (sim, c, a) = await engaged()
        headphoneFit(c, slotC)
        sim.deliver()
        run(a, sim)
        XCTAssertTrue(a.autoFit)
        XCTAssertTrue(a.following)
        XCTAssertFalse(c.lastImportSummary?.contains(note) ?? false)
    }

    func testARestoreAfterConnectKeepsAutoFitOn() async {
        let seed = DeviceRig.snapshot("usb:Qudelix-5K USB DAC 96KHz", bands: slotA.bands,
                                      preGain: slotA.preGain)
        let rig = DeviceRig(seed: seed)
        let a = EqAutomation(controller: rig.controller, url: url)
        a.recordReference(reference(), for: .user)
        a.setAutoFit(true)
        await rig.connect(bands: start.bands, preGain: start.preGain)
        XCTAssertEqual(rig.controller.lastImportSummary, "Restored your last EQ")
        a.tick(.init())
        XCTAssertTrue(a.autoFit)
        XCTAssertTrue(a.following)
    }

    func testAReconnectReadbackKeepsAutoFitOn() async {
        let (sim, _, a) = await engaged()
        await sim.rig.detachUSB()
        await sim.rig.connect(bands: slotB.bands, preGain: slotB.preGain, slot: 2)
        sim.deliver()
        run(a, sim)
        XCTAssertTrue(a.autoFit)
        XCTAssertTrue(a.following)
    }

    func testAGroupChangeKeepsAutoFitOn() async {
        let (sim, c, a) = await engaged()
        c.debugIngest(Wire.deviceConfig(eqMode: 1, group: 2, slot: 255))
        XCTAssertEqual(c.eqGroup, .b20)
        sim.rig.ingest(Wire.presetPackets(group: .b20, bands: DeviceRig.curve(.b20), preGain: 0))
        a.tick(.init())
        XCTAssertTrue(a.autoFit)
    }

    func testEchoesOfOurOwnWritesKeepAutoFitOn() async {
        let (sim, c, a) = await engaged()
        c.refresh()
        sim.deliver()
        sim.rig.ingest([Wire.presetChanged(group: 0, slot: 255)])
        run(a, sim)
        XCTAssertTrue(a.autoFit)
        XCTAssertTrue(a.following)
    }

    func testATuningSessionKeepsAutoFitOn() async {
        let (sim, c, a) = await engaged()
        c.setByEarSessionActive(true)
        sim.deliver()
        var band = c.bands[0]
        band.gain = -6
        c.updateBand(0, band, persistToFlash: false, recordUndo: false)
        sim.deliver()
        c.setByEarSessionActive(false)
        run(a, sim)
        XCTAssertTrue(a.autoFit)
        XCTAssertTrue(a.following)
    }

    func testLoadingAnEmptySlotLeavesTheUsersOwnCurveAsTheBase() async {
        let (sim, c, a) = await engaged(fit: false, trim: true)
        c.loadPreset(5)
        sim.deliver()
        run(a, sim)
        XCTAssertEqual(SimCurve(bands: a.baseBands, preGain: a.basePreGain).quantized, start.quantized)
        assertTrimmed(sim, a, start, goal: start)
        a.setAutoTrim(on: false)
        sim.deliver()
        assertDevice(sim, start)
    }

    func testAnEmptySlotWhileFollowingTheReferenceLeavesTheUsersCurve() async {
        let (sim, c, a) = await engaged()
        c.loadPreset(5)
        sim.deliver()
        assertPicked(sim, a, start)
    }

    func testAnOldReadbackOnItsWayIsNotAdoptedAsTheBase() async {
        let (sim, c, a) = await engaged(fit: false, trim: true)
        sim.holdReadbacks = true
        c.refresh()
        sim.holdReadbacks = false
        c.loadPreset(5)
        sim.releaseHeld()
        XCTAssertFalse(a.baseBands.isEmpty && a.following)
        sim.deliver()
        run(a, sim)
        XCTAssertEqual(SimCurve(bands: a.baseBands, preGain: a.basePreGain).quantized, start.quantized)
        assertTrimmed(sim, a, start, goal: start)
    }

    func testAnOldReadbackBeforeASlotIsNotAdopted() async {
        let (sim, c, a) = await engaged(fit: false, trim: true)
        sim.holdReadbacks = true
        c.refresh()
        c.loadPreset(2)
        sim.releaseHeld()
        sim.holdReadbacks = false
        sim.deliver()
        run(a, sim)
        XCTAssertEqual(SimCurve(bands: a.baseBands, preGain: a.basePreGain).quantized, slotB.quantized)
    }

    func testAPendingSaveIsCommittedBeforeFollowingWritesOverTheBase() async {
        let (sim, c, a) = await make(trim: true)
        run(a, sim)
        c.apply(file(slotB), named: "b")
        sim.deliver()
        XCTAssertTrue(c.debugFlashSavePending)
        run(a, sim, 1)
        XCTAssertFalse(c.debugFlashSavePending)
        XCTAssertEqual(sim.saves.map(\.quantized), [slotB.quantized])
        XCTAssertFalse(sim.live.matches(slotB))
    }

    func testAParkedSaveStaysParked() async {
        let (sim, c, a) = await make()
        c.setBandMuted(3, true)
        sim.deliver()
        a.setAutoTrim(on: true, mode: .presentation, strength: 1)
        run(a, sim)
        XCTAssertTrue(sim.saves.isEmpty)
    }

    func testOurOwnWritesKeepTheLoadedSlotMarked() async {
        let (sim, c, a) = await make(trim: true)
        c.loadPreset(1)
        sim.deliver()
        run(a, sim)
        XCTAssertFalse(sim.live.matches(slotA))
        XCTAssertEqual(c.activePreset, 1)
        a.setAutoTrim(on: false)
        sim.deliver()
        XCTAssertEqual(c.activePreset, 1)
    }

    func testAUserEditClearsTheMarkAfterOurWritesKeptIt() async {
        let (sim, c, a) = await make(trim: true)
        sim.reportsOnlyTransition = true
        c.loadPreset(1)
        sim.deliver()
        run(a, sim)
        a.setAutoTrim(on: false)
        sim.deliver()
        XCTAssertEqual(c.activePreset, 1)
        var band = c.bands[4]
        band.gain = 5
        c.updateBand(4, band)
        sim.deliver()
        XCTAssertNil(c.activePreset)
    }

    func testAUserEditClearsTheMarkWhenTheDeviceReports() async {
        let (sim, c, _) = await make()
        c.loadPreset(1)
        sim.deliver()
        var band = c.bands[4]
        band.gain = 5
        c.updateBand(4, band)
        sim.deliver()
        XCTAssertNil(c.activePreset)
    }

    func testAnAppliedPresetClearsTheMarkEvenWhenTheReportComesLate() async {
        let (sim, c, a) = await make(trim: true)
        c.loadPreset(1)
        sim.deliver()
        run(a, sim)
        c.apply(file(slotC), named: "c")
        a.tick(context())
        sim.deliver()
        run(a, sim)
        XCTAssertNil(c.activePreset)
    }

    func testAnAppliedPresetClearsAMarkTheDeviceAlreadyGaveUp() async {
        let (sim, c, a) = await make(trim: true)
        sim.reportsOnlyTransition = true
        c.loadPreset(1)
        sim.deliver()
        run(a, sim)
        c.apply(file(slotC), named: "c")
        sim.deliver()
        run(a, sim)
        XCTAssertNil(c.activePreset)
    }

    func testReloadingTheKeptSlotOnTheDeviceReadsItAgain() async {
        let (sim, c, a) = await make(trim: true)
        c.loadPreset(1)
        sim.deliver()
        run(a, sim)
        try? await Task.sleep(for: .milliseconds(1100))
        sim.pressSlot(1)
        run(a, sim)
        XCTAssertEqual(c.activePreset, 1)
        XCTAssertEqual(SimCurve(bands: a.baseBands, preGain: a.basePreGain).quantized, slotA.quantized)
        assertTrimmed(sim, a, slotA, goal: slotA)
    }

    func testTheReportIsReadFromItsLastByte() async {
        let (sim, c, _) = await make()
        sim.rig.ingest([Wire.notification([129, 0, 0, 0, 0, 2])])
        XCTAssertEqual(c.activePreset, 2)
        sim.rig.ingest([Wire.notification([129, 0, 0, 0, 0, 255])])
        XCTAssertNotEqual(c.activePreset, 0)
        sim.rig.ingest([Wire.notification([130, 0, 0, 0, 0, 1])])
        XCTAssertTrue(c.eqEnabled)
    }

    func testUndoWhileFollowingGoesBackToTheUsersCurve() async {
        let (sim, c, a) = await make(trim: true)
        c.apply(file(slotB), named: "b")
        sim.deliver()
        run(a, sim)
        XCTAssertTrue(a.following)
        XCTAssertTrue(step(c, a))
        sim.deliver()
        assertDevice(sim, start)
        run(a, sim)
        XCTAssertEqual(SimCurve(bands: a.baseBands, preGain: a.basePreGain).quantized, start.quantized)
        XCTAssertTrue(step(c, a, redo: true))
        sim.deliver()
        assertDevice(sim, slotB)
    }

    func testUndoIsStillRefusedDuringATuningSession() async {
        let (sim, c, a) = await make(trim: true)
        c.apply(file(slotB), named: "b")
        sim.deliver()
        c.setByEarSessionActive(true)
        XCTAssertFalse(step(c, a))
    }

    private func assertTrimmed(_ sim: SimFiveK, _ a: EqAutomation, _ base: SimCurve, goal: SimCurve,
                               file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertFalse(a.trim.isZero, "the trim is live", file: file, line: line)
        let expected = ReferenceFollower.solve(
            base: base.bands, basePreGain: base.preGain, reference: goal.bands,
            referencePreGain: goal.preGain, trim: a.trim,
            iterations: ReferenceFollower.startIterations)
        for (have, want) in zip(sim.live.bands, expected.bands) {
            XCTAssertEqual(have.gain, want.gain, accuracy: 0.35, "\(have.freq) Hz", file: file, line: line)
        }
        XCTAssertEqual(sim.live.preGain, expected.preGain, accuracy: 0.35, file: file, line: line)
    }

    private func assertNoWrongMoves(_ path: [SimCurve], to picked: SimCurve, _ label: String,
                                    file: StaticString = #filePath, line: UInt = #line) {
        guard let landed = path.firstIndex(where: { $0.matches(picked) }) else {
            return XCTFail("\(label): the picked curve never reached the device", file: file, line: line)
        }
        let tail = path[landed...]
        guard let final = tail.last else { return }
        for band in picked.bands.indices {
            let low = min(picked.bands[band].gain, final.bands[band].gain) - 0.25
            let high = max(picked.bands[band].gain, final.bands[band].gain) + 0.25
            for curve in tail where !(low...high).contains(curve.bands[band].gain) {
                return XCTFail("\(label): band \(band) went to \(curve.bands[band].gain), "
                    + "outside \(low)...\(high)", file: file, line: line)
            }
        }
    }

    private func replay(fit: Bool, trim: Bool) async {
        let (sim, c, a) = await make(fit: fit, trim: trim)
        run(a, sim, 8)
        let presetP = SimFiveK.curve([-1, -1, 0, 2, 0, 0, -2, 0, 0, 0], preGain: -3)
        let presetQ = SimFiveK.curve([2, 0, -2, 0, 3, 0, 0, -1, 0, 0], preGain: -4)
        let fitted = SimFiveK.curve([4, 2, 0, 0, -1, 0, 1, 0, 0, -2], preGain: -6)
        var userCurves = [start]

        func check(_ label: String, _ user: SimCurve, mark: Int?, fitOn: Bool,
                   _ action: () -> Void) {
            userCurves.append(user)
            sim.forgetPath()
            action()
            sim.deliver()
            run(a, sim, 8)
            let goal = fitOn ? fitted : user
            XCTAssertEqual(a.autoFit, fitOn, label)
            XCTAssertEqual(c.activePreset, mark, label)
            if trim {
                XCTAssertEqual(SimCurve(bands: a.baseBands, preGain: a.basePreGain).quantized,
                               user.quantized, label)
                assertTrimmed(sim, a, user, goal: goal)
                assertNoWrongMoves(sim.path, to: user, label)
            } else {
                assertDevice(sim, goal, label)
                XCTAssertEqual(SimCurve(bands: c.userBands, preGain: c.userPreGain).quantized,
                               user.quantized, label)
                assertNoWrongMoves(sim.path, to: user, label)
            }
            XCTAssertFalse(c.debugFlashSavePending && a.following, "\(label): a save is pending")
            for saved in sim.saves {
                XCTAssertTrue(userCurves.contains { $0.matches(saved) }, "\(label): flash holds \(saved)")
            }
        }

        check("slot 1", slotA, mark: 1, fitOn: false) { c.loadPreset(1) }
        check("slot 2", slotB, mark: 2, fitOn: false) { c.loadPreset(2) }
        check("empty slot", slotB, mark: 5, fitOn: false) { c.loadPreset(5) }
        check("preset P", presetP, mark: nil, fitOn: false) { c.apply(file(presetP), named: "P") }
        check("preset Q", presetQ, mark: nil, fitOn: false) { c.apply(file(presetQ), named: "Q") }
        if fit {
            a.setAutoFit(true)
            sim.deliver()
            run(a, sim, 8)
        }
        check("fit", fitted, mark: nil, fitOn: fit) { headphoneFit(c, fitted) }
        try? await Task.sleep(for: .milliseconds(20))
        check("slot with ticks", slotA, mark: 1, fitOn: false) {
            a.tick(context())
            c.loadPreset(1)
            a.tick(context())
        }
    }

    func testReplayWithBothOff() async { await replay(fit: false, trim: false) }
    func testReplayWithFit() async { await replay(fit: true, trim: false) }
    func testReplayWithTrim() async { await replay(fit: false, trim: true) }
    func testReplayWithFitAndTrim() async { await replay(fit: true, trim: true) }
}
