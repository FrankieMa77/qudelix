import XCTest
@testable import QudelixBar

@MainActor
final class DeviceControllerFixTests: XCTestCase {
    private var dir: URL!
    private var url: URL { dir.appendingPathComponent("autofit.json") }

    private let mine = SimFiveK.curve([1, 1, 1, 1, 1, 1, 1, 1, 1, 1], preGain: -2)
    private let slotA = SimFiveK.curve([-1.5, 0, 2, 0, 0, -2, 0, 1, 0, 0], preGain: -3)
    private let slotB = SimFiveK.curve([3, 2, 0, -1, 0, 0, 2, 0, -2, 1], preGain: -4)

    override func setUp() async throws {
        dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("qa-device-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        ProfileRulesFile.urlOverride = dir.appendingPathComponent("profiles.json")
    }

    override func tearDown() async throws {
        ProfileRulesFile.urlOverride = nil
        try? FileManager.default.removeItem(at: dir)
        DeviceRig.cleanUp()
    }

    private func drain() async {
        try? await Task.sleep(for: .milliseconds(60))
    }

    private func settle(_ sim: SimFiveK) async {
        for _ in 0..<4 {
            await drain()
            sim.deliver()
        }
    }

    private func rules(slot: Int, controller: QudelixController) -> (ProfileRules, ProfileRulesLink) {
        let rules = ProfileRules()
        rules.previewSet(rules: [ProfileRule(outputUID: "uid-1", outputName: "Cans", presetIndex: slot,
                                             eqGroupRaw: QxEqGroup.user.rawValue,
                                             confirmed: true, automatic: true)])
        return (rules, ProfileRulesLink(controller: controller, rules: rules))
    }

    private func edit(_ c: QudelixController, _ index: Int, gain: Double) {
        var band = c.bands[index]
        band.gain = gain
        c.updateBand(index, band)
    }

    private func file(_ curve: SimCurve) -> ParametricEQFile {
        var out = ParametricEQFile()
        out.preamp = curve.preGain
        out.bands = curve.bands
        return out
    }

    private func offered() async -> (SimFiveK, ProfileRules, ProfileRulesLink) {
        let sim = SimFiveK(live: mine, slots: [1: slotA, 2: slotB])
        await sim.connect()
        let (rules, link) = rules(slot: 1, controller: sim.controller)
        await settle(sim)
        rules.outputChanged(uid: "uid-1", name: "Cans")
        XCTAssertNotNil(rules.suggestion)
        return (sim, rules, link)
    }

    func testASlotPickedByHandIsNotReplacedByAWaitingProfile() async {
        let (sim, rules, link) = await offered()
        sim.controller.loadPreset(2)
        await settle(sim)
        XCTAssertEqual(sim.controller.activePreset, 2)
        XCTAssertEqual(sim.live.quantized, slotB.quantized)
        XCTAssertNil(rules.suggestion)
        withExtendedLifetime(link) {}
    }

    func testASlotPickedOnTheDeviceIsNotReplacedByAWaitingProfile() async {
        let (sim, rules, link) = await offered()
        sim.pressSlot(2)
        await settle(sim)
        XCTAssertEqual(sim.live.quantized, slotB.quantized)
        XCTAssertNil(rules.suggestion)
        withExtendedLifetime(link) {}
    }

    func testAnImportedCurveClearsTheOffer() async {
        let (sim, rules, link) = await offered()
        sim.controller.apply(file(slotB), named: "library")
        await settle(sim)
        XCTAssertEqual(sim.live.quantized, slotB.quantized)
        XCTAssertNil(rules.suggestion)
        withExtendedLifetime(link) {}
    }

    func testAProfileIsStillAppliedOnceTheSlotIsSaved() async {
        let (sim, rules, link) = await offered()
        sim.controller.savePreset(5)
        await settle(sim)
        XCTAssertEqual(sim.controller.activePreset, 5, "saving is no reason to switch after all")
        XCTAssertNotNil(rules.suggestion)
        withExtendedLifetime(link) {}
    }

    func testAProfileThatWaitedForTheDeviceStillSwitches() async {
        let sim = SimFiveK(live: slotB, slots: [1: slotA, 2: slotB], current: 2)
        let (rules, link) = rules(slot: 1, controller: sim.controller)
        rules.outputChanged(uid: "uid-1", name: "Cans")
        await sim.connect()
        await settle(sim)
        XCTAssertEqual(sim.controller.activePreset, 1)
        XCTAssertEqual(sim.live.quantized, slotA.quantized)
        withExtendedLifetime(link) {}
    }

    private func connectWithAProfile(autoFit: Bool) async
        -> (SimFiveK, EqAutomation, ProfileRulesLink) {
        var saved = EqSnapshotStore()
        saved.set(EqSnapshot(groupRaw: QxEqGroup.user.rawValue, bands: mine.bands, preGain: mine.preGain,
                             enabled: true, deviceIdentity: "usb:Qudelix-5K", activePreset: nil))
        let sim = SimFiveK(live: slotB, slots: [1: slotA, 2: slotB], current: 2, seed: saved)
        let automation = EqAutomation(controller: sim.controller, url: url)
        if autoFit {
            var reference = ParametricEQFile()
            reference.preamp = -6
            reference.bands = FollowFixtures.tenBandReference()
            automation.recordReference(ReferenceCurve(file: reference, source: "test", headphone: "Test"),
                                       for: .user)
            automation.setAutoFit(true)
        }
        let (rules, link) = rules(slot: 1, controller: sim.controller)
        rules.outputChanged(uid: "uid-1", name: "Cans")
        await sim.plugIn()
        await drain()
        XCTAssertEqual(sim.controller.activePreset, 1, "the automatic rule loaded its slot")
        sim.answerFirstCurveRequest()
        await settle(sim)
        return (sim, automation, link)
    }

    func testTheRestoreDoesNotOverwriteAProfileSlotAtConnect() async {
        let (sim, _, link) = await connectWithAProfile(autoFit: false)
        XCTAssertEqual(sim.live.quantized, slotA.quantized)
        XCTAssertEqual(sim.controller.bands, slotA.bands)
        XCTAssertEqual(sim.controller.activePreset, 1)
        withExtendedLifetime(link) {}
    }

    func testAProfileSlotDoesNotTurnAutoFitOff() async {
        let (sim, automation, link) = await connectWithAProfile(autoFit: true)
        XCTAssertTrue(automation.autoFit)
        for _ in 0..<8 {
            automation.tick(EqAutomation.Context())
            sim.deliver()
        }
        XCTAssertTrue(automation.following)
        XCTAssertFalse(sim.live.matches(slotA), "Auto-fit follows over the profile's slot")
        XCTAssertEqual(automation.baseBands, slotA.bands)
        XCTAssertNotEqual(sim.controller.lastImportSummary, EqAutomation.pickedNote)
        withExtendedLifetime(link) {}
    }

    func testARefusedProfileSlotLeavesTheRestoreOpen() async {
        var saved = EqSnapshotStore()
        saved.set(EqSnapshot(groupRaw: QxEqGroup.user.rawValue, bands: mine.bands, preGain: mine.preGain,
                             enabled: true, deviceIdentity: "usb:Qudelix-5K", activePreset: nil))
        let sim = SimFiveK(live: slotB, slots: [2: slotB], current: 2, seed: saved)
        let (rules, link) = rules(slot: 7, controller: sim.controller)
        rules.outputChanged(uid: "uid-1", name: "Cans")
        await sim.plugIn()
        await drain()
        sim.answerFirstCurveRequest()
        await settle(sim)
        XCTAssertEqual(sim.live.quantized, mine.quantized)
        withExtendedLifetime(link) {}
    }

    func testAnOlderReadbackDoesNotReplaceANewerEdit() async {
        let sim = SimFiveK(live: mine, slots: [:])
        await sim.connect()
        await drain()
        sim.controller.refresh()
        await settle(sim)
        sim.holdReadbacks = true
        sim.controller.refresh()
        edit(sim.controller, 3, gain: 5)
        sim.holdReadbacks = false
        sim.releaseHeld()
        XCTAssertEqual(sim.controller.bands[3].gain, 5)
        sim.deliver()
        XCTAssertEqual(sim.controller.bands[3].gain, 5)
        XCTAssertEqual(sim.live.bands[3].gain, 5)
    }

    func testAReadbackAskedForAfterTheEditIsUsed() async {
        let sim = SimFiveK(live: mine, slots: [:])
        await sim.connect()
        await drain()
        edit(sim.controller, 3, gain: 5)
        sim.deliver()
        sim.controller.refresh()
        sim.deliver()
        XCTAssertEqual(sim.controller.bands, sim.live.bands)
    }

    private func saved(_ slot: Int, _ c: QudelixController) -> String? { c.presetNames[slot] }

    func testASlotCopiedToAnotherSlotCountsAsUsed() async {
        let sim = SimFiveK(live: mine, slots: [1: slotA])
        await sim.connect()
        sim.controller.presetNames = [1: "KZ"]
        sim.controller.loadPreset(1)
        await settle(sim)
        sim.controller.savePreset(6)
        XCTAssertEqual(saved(6, sim.controller), "KZ")
    }

    func testAnEditedCurveSavedToANewSlotCountsAsUsed() async {
        let sim = SimFiveK(live: mine, slots: [:])
        await sim.connect()
        edit(sim.controller, 3, gain: 4)
        sim.controller.savePreset(7)
        XCTAssertEqual(saved(7, sim.controller), "Preset 8")
    }

    func testACopyOfAnUnnamedSlotIsNamedAfterItsOwnSlot() async {
        let sim = SimFiveK(live: mine, slots: [1: slotA])
        await sim.connect()
        sim.controller.loadPreset(1)
        await settle(sim)
        sim.controller.savePreset(6)
        XCTAssertEqual(saved(6, sim.controller), "Preset 7")
    }

    func testSavingOverANamedSlotKeepsItsName() async {
        let sim = SimFiveK(live: mine, slots: [:])
        await sim.connect()
        sim.controller.presetNames = [7: "Night"]
        edit(sim.controller, 3, gain: 4)
        sim.controller.savePreset(7)
        XCTAssertEqual(saved(7, sim.controller), "Night")
    }

    private func nameReply(_ bytes: [UInt8]) async -> String? {
        let rig = DeviceRig()
        await rig.connect()
        rig.controller.debugIngest(Wire.packet(.rspEqPresetName,
            [QxEqGroup.user.rawValue, 4, UInt8(3 + bytes.count)] + bytes + [0, 0, 0]))
        return rig.controller.presetNames[4]
    }

    func testANameCutInsideALetterKeepsItsWholeLetters() async {
        let base = String(repeating: "a", count: 26)
        let two = await nameReply(Array(base.utf8) + [0xD0])
        XCTAssertEqual(two, base)
        let three = await nameReply(Array(base.utf8) + [0xE2, 0x82])
        XCTAssertEqual(three, base)
        let four = await nameReply(Array(base.utf8) + [0xF0, 0x9F, 0x8E])
        XCTAssertEqual(four, base)
        let whole = await nameReply(Array((base + "\u{20AC}").utf8))
        XCTAssertEqual(whole, base + "\u{20AC}")
    }

    private func pause() {
        RunLoop.main.run(until: Date().addingTimeInterval(0.8))
    }

    private func twoEdits(_ c: QudelixController) {
        edit(c, 3, gain: 2)
        pause()
        edit(c, 3, gain: 3)
    }

    func testADragWithAPauseIsOneUndoStep() async {
        let rig = DeviceRig()
        await rig.connect()
        let c = rig.controller
        let start = c.bands
        c.holdUndoStep(true)
        twoEdits(c)
        c.holdUndoStep(false)
        c.undoEqEdit()
        XCTAssertEqual(c.bands, start)
        XCTAssertFalse(c.canUndo)
    }

    func testADragNoticedAfterItsFirstMoveIsStillOneStep() async {
        let rig = DeviceRig()
        await rig.connect()
        let c = rig.controller
        let start = c.bands
        edit(c, 3, gain: 2)
        c.holdUndoStep(true)
        pause()
        edit(c, 3, gain: 3)
        c.holdUndoStep(false)
        c.undoEqEdit()
        XCTAssertEqual(c.bands, start)
    }

    func testTwoDragsStayTwoSteps() async {
        let rig = DeviceRig()
        await rig.connect()
        let c = rig.controller
        let start = c.bands
        c.holdUndoStep(true)
        edit(c, 3, gain: 2)
        c.holdUndoStep(false)
        c.holdUndoStep(true)
        edit(c, 3, gain: 3)
        c.holdUndoStep(false)
        c.undoEqEdit()
        XCTAssertEqual(c.bands[3].gain, 2)
        c.undoEqEdit()
        XCTAssertEqual(c.bands, start)
    }

    func testADragAfterAnOlderChangeOfTheSameBandIsItsOwnStep() async {
        let rig = DeviceRig()
        await rig.connect()
        let c = rig.controller
        edit(c, 3, gain: 2)
        pause()
        c.holdUndoStep(true)
        edit(c, 3, gain: 3)
        c.holdUndoStep(false)
        c.undoEqEdit()
        XCTAssertEqual(c.bands[3].gain, 2)
    }

    private let start = Date(timeIntervalSince1970: 1_790_000_000)
    private func at(_ minute: Double) -> Date { start.addingTimeInterval(minute * 60) }

    func testTimeOnTheChargerIsNotTimeOnBattery() {
        var h = BatteryHistory()
        for minute in stride(from: 0.0, through: 600, by: 10) {
            h.record(percent: 76, charging: false, pluggedIn: true, at: at(minute))
        }
        XCTAssertNil(h.onBatterySince)
        XCTAssertNil(h.drain(now: at(600)))
        h.record(percent: 76, charging: false, pluggedIn: false, at: at(601))
        XCTAssertEqual(h.onBatterySince, at(601))
    }

    func testTimeOnTheChargerBeforeADisconnectIsNotTimeOnBattery() {
        var h = BatteryHistory()
        for minute in stride(from: 0.0, through: 600, by: 10) {
            h.record(percent: 76, charging: false, pluggedIn: true, at: at(minute))
        }
        h.recordGap(at: at(601))
        h.record(percent: 76, charging: false, pluggedIn: false, at: at(601.3))
        XCTAssertEqual(h.onBatterySince, at(601.3))
    }

    func testTheDrainRateSkipsTheFirstFiveMinutesAfterUnplugging() {
        var h = BatteryHistory()
        h.record(percent: 80, charging: false, pluggedIn: true, at: at(0))
        h.record(percent: 87, charging: false, at: at(1))
        for minute in stride(from: 6.0, through: 96, by: 10) {
            h.record(percent: 76, charging: false, at: at(minute))
        }
        XCTAssertNil(h.drain(now: at(96)), "flat once the reading has settled")
        h.record(percent: 74, charging: false, at: at(126))
        let rate = h.drain(now: at(126))?.percentPerHour ?? 0
        XCTAssertGreaterThan(rate, 0)
        XCTAssertLessThan(rate, 1.5)
    }

    func testAnOldHistoryFileStillLoads() throws {
        let file = dir.appendingPathComponent("battery-history.json")
        try Data(#"{"samples":[{"charging":false,"percent":70,"time":1790000000}]}"#.utf8).write(to: file)
        let loaded = BatteryHistoryFile.load(from: file, now: at(1))
        XCTAssertEqual(loaded.samples.count, 1)
        XCTAssertEqual(loaded.onBatterySince, start)
    }

    func testThePlugIsStoredWithEachReading() throws {
        let file = dir.appendingPathComponent("battery-history.json")
        var h = BatteryHistory()
        h.record(percent: 70, charging: false, pluggedIn: true, at: at(0))
        BatteryHistoryFile.save(h, to: file)
        XCTAssertNil(BatteryHistoryFile.load(from: file, now: at(1)).onBatterySince)
    }

    func testTheControllerRecordsThePlug() async {
        let rig = DeviceRig()
        await rig.connect()
        rig.controller.debugIngest(Wire.notification([0, QxNotifyMask.status, QxStatusMask.power]
            + Wire.powerBlock(percent: 81, chargerConnected: true)))
        XCTAssertEqual(rig.controller.batteryLog.history.samples.last?.percent, 81)
        XCTAssertNil(rig.controller.batteryLog.history.onBatterySince)
    }
}
