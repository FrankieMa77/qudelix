import XCTest
@testable import QudelixBar

@MainActor
final class SlotFollowTimingTests: XCTestCase {
    private var dir: URL!
    private var made = 0

    override func setUp() async throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("qa-timed-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: dir)
        DeviceRig.cleanUp()
    }

    private struct Bench {
        var sim: TimedFiveK
        var c: QudelixController
        var a: EqAutomation
        var url: URL
    }

    private static let slots: [Int: SimCurve] = [0: Session.own, 1: Session.slot2, 2: Session.slot3]

    private func bench(fit: Bool = false, trim: Bool = false, source: ReferenceSource = .auto, live: SimCurve = Session.own,
                       slots: [Int: SimCurve] = slots, current: Int = 255) async -> Bench {
        made += 1
        let url = dir.appendingPathComponent("autofit-\(made).json")
        AutofitFile.save(Session.autofit(fit: fit, trim: trim, source: source), to: url)
        let sim = TimedFiveK(live: live, slots: slots, current: current)
        await sim.connect()
        let b = Bench(sim: sim, c: sim.controller, a: EqAutomation(controller: sim.controller, url: url), url: url)
        run(b, 30)
        return b
    }

    private var clock = 0

    private func tick(_ b: Bench, music: Bool = true) {
        var ctx = EqAutomation.Context()
        ctx.verdict = .lossyHigh(cutoffKHz: 19)
        if music, clock % 3 == 0 { ctx.reading = BalanceFeatures(bassDb: 1.5, tiltDbPerOctave: -1, presenceDb: 3.7) }
        clock += 1
        b.a.tick(ctx)
    }

    private func run(_ b: Bench, _ seconds: Int) {
        for _ in 0..<seconds {
            tick(b)
            b.sim.advance(1000)
        }
    }

    private func wait(_ b: Bench) async {
        b.sim.advance(150)
        try? await Task.sleep(for: .milliseconds(450))
        b.sim.advance(350)
    }

    private func bar(_ b: Bench) -> String {
        BarMessage.choose(ShellFacts(controller: b.c))?.text ?? "-"
    }

    private func base(_ b: Bench) -> SimCurve { SimCurve(bands: b.c.userBands, preGain: b.c.userPreGain) }

    func testAPickedSlotSurvivesAutoFit() async {
        let b = await bench(fit: true, trim: false)
        b.c.loadPreset(2)
        run(b, 6)
        XCTAssertTrue(b.sim.live.matches(Session.slot3))
        XCTAssertEqual(b.c.activePreset, 2)
    }

    func testAnOldRefusalIsGoneAfterAGoodLoad() async {
        let b = await bench()
        b.c.loadPreset(5)
        await wait(b)
        XCTAssertTrue(bar(b).contains("did not load slot 6"), bar(b))
        b.c.loadPreset(2)
        run(b, 1)
        XCTAssertEqual(b.c.activePreset, 2)
        XCTAssertFalse(bar(b).contains("did not load slot 6"), bar(b))
        XCTAssertFalse(b.c.lastImportSummary?.contains("Nothing was loaded") ?? false, b.c.lastImportSummary ?? "")
    }

    func testTheAutoFitOffNoteIsTheOneOnScreen() async {
        let b = await bench()
        b.c.apply(Session.file(Session.neutral), named: "Neutral")
        run(b, 1)
        b.a.setAutoFit(true)
        run(b, 8)
        b.c.loadPreset(2)
        run(b, 2)
        XCTAssertFalse(b.a.autoFit)
        XCTAssertTrue(bar(b).contains("Auto-fit is off"), "on screen: \(bar(b))")
    }

    func testAnAppliedPresetShowsTheAutoFitOffNote() async {
        let b = await bench(fit: true)
        b.c.apply(Session.file(Session.neutral), named: "Neutral")
        run(b, 2)
        XCTAssertTrue(bar(b).contains("Auto-fit is off"), "on screen: \(bar(b))")
    }

    func testAnAppliedPresetIsNamedWhileTrimmed() async {
        let b = await bench(trim: true)
        b.c.apply(Session.file(Session.neutral), named: "Neutral")
        run(b, 3)
        var facts = ShellFacts(controller: b.c)
        facts.read(automation: b.a, tuner: ABTuner(), tones: ToneTester(), blind: BlindTuner())
        XCTAssertEqual(StripContent.make(facts).headline, "Neutral")
    }

    private static let bassy = TimedFiveK.curve(Array(zip(Session.freqs, [
        6, 6, 5, 4, 3, 2, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0])), preGain: -9)
    private static let flat = TimedFiveK.curve(Session.freqs.map { ($0, 0) }, preGain: 0)

    func testNoLoudJumpOnAPick() async {
        var worst: [String] = []
        for fit in [false, true] {
            for trim in [false, true] {
                let actions: [(String, (Bench) -> Void)] = [
                    ("preset", { $0.c.apply(Session.file(Self.flat), named: "Flat") }),
                    ("flatten", { $0.c.flatten() }),
                    ("reset", { $0.c.resetBandLayout() }),
                    ("undo", { $0.c.stepEdit(redo: false) }),
                    ("load slot", { $0.c.loadPreset(3) }),
                    ("both off", { $0.a.setAutoFit(false); $0.a.setAutoTrim(on: false) }),
                ]
                for (name, action) in actions {
                    let b = await bench(live: Self.flat, slots: [3: Self.flat])
                    b.c.apply(Session.file(Self.bassy), named: "Bassy")
                    b.sim.advance(1000)
                    if fit { b.a.setAutoFit(true) }
                    if trim { b.a.setAutoTrim(on: true) }
                    run(b, 20)
                    b.sim.forgetPath()
                    action(b)
                    b.sim.advance(900)
                    run(b, 5)
                    let j = Loud.jump(b.sim.path)
                    if j.db > 2 { worst.append("fit=\(fit) trim=\(trim) \(name) +\(j.db.rounded(1)) dB") }
                }
            }
        }
        XCTAssertTrue(worst.isEmpty, worst.joined(separator: "; "))
    }

    func testEqOffAndOnDoesNotSwapTheCurveLater() async {
        let b = await bench(trim: true)
        b.c.loadPreset(2)
        run(b, 10)
        XCTAssertTrue(b.a.following)
        b.sim.forgetPath()
        let followed = b.sim.live
        b.c.setEqEnabled(false)
        run(b, 1)
        XCTAssertFalse(b.sim.flash.matches(followed), "flash pre \(b.sim.flash.preGain)")
        XCTAssertFalse(followed.matches(Session.slot3))
        b.c.setEqEnabled(true)
        run(b, 2)
        XCTAssertFalse(b.c.debugFlashSavePending, "a save will swap the base in later")
        XCTAssertLessThan(Loud.jump(b.sim.path).db, 1)
        let off = zip(b.sim.live.bands, followed.bands).map { abs($0.gain - $1.gain) }.max() ?? 0
        XCTAssertLessThan(off, 0.5)
        XCTAssertTrue(base(b).matches(Session.slot3))
    }

    private final class Power {
        var on = true
        var stored: Bool?
        var log: [String] = []
    }

    private func watchPower(_ b: Bench) -> Power {
        let power = Power()
        let next = b.c.debugWire
        b.c.debugWire = { cmd, data in
            if cmd == .setEqEnable { power.on = data[1] != 0; power.log.append(power.on ? "on" : "off") }
            if cmd == .saveAll { power.stored = power.on; power.log.append("save " + (power.on ? "on" : "off")) }
            next?(cmd, data)
        }
        return power
    }

    func testEqOnIsStoredAfterOffAndOn() async {
        for (fit, trim) in [(false, false), (false, true), (true, true)] {
            let b = await bench(fit: fit, trim: trim)
            run(b, 5)
            let power = watchPower(b)
            b.c.setEqEnabled(false)
            run(b, 2)
            b.c.setEqEnabled(true)
            run(b, 3)
            try? await Task.sleep(for: .milliseconds(5300))
            run(b, 60)
            XCTAssertNotEqual(power.stored, false, "fit \(fit) trim \(trim): \(power.log)")
        }
    }

    func testThe5KWasOffAfterEqOffAndOn() async {
        let b = await bench(trim: true)
        run(b, 5)
        let power = watchPower(b)
        b.c.setEqEnabled(false)
        run(b, 2)
        b.c.setEqEnabled(true)
        run(b, 5)
        try? await Task.sleep(for: .milliseconds(400))
        XCTAssertTrue(b.c.eqEnabled)
        b.sim.powerCycle()
        await b.sim.replug()
        b.c.debugIngest(Wire.deviceConfig(eqMode: 1, group: 2, slot: 255, enabled: power.stored ?? true))
        run(b, 5)
        XCTAssertTrue(b.c.eqEnabled, "\(power.log)")
    }

    func testHowLongEqOnTakesAfterEqOff() async {
        for (fit, trim) in [(false, false), (false, true), (true, true)] {
            let b = await bench(fit: fit, trim: trim)
            run(b, 5)
            for wait in [100, 300, 600] {
                b.c.setEqEnabled(false)
                b.sim.advance(wait)
                let t = b.sim.now
                b.c.setEqEnabled(true)
                b.sim.advance(3000)
                let on = b.sim.path.last { $0.what == "eq on" }.map { $0.at - t } ?? -1
                XCTAssertLessThan(on, 200, "fit \(fit) trim \(trim) after \(wait)")
                run(b, 2)
            }
        }
    }

    func testAnEditWhileTheEmptyAnswerIsCheckedDoesNotMarkTheSlot() async {
        for ms in [20, 60, 100, 200, 300] {
            let b = await bench()
            b.c.loadPreset(5)
            b.sim.advance(ms)
            var band = b.c.bands[4]
            band.gain = 3
            b.c.updateBand(4, band)
            b.sim.advance(150)
            try? await Task.sleep(for: .milliseconds(450))
            b.sim.advance(500)
            try? await Task.sleep(for: .milliseconds(1700))
            run(b, 2)
            XCTAssertNotEqual(b.c.sourceSlot, 5, "edit \(ms) ms after the click, \(b.c.lastImportSummary ?? "-")")
            XCTAssertEqual(b.sim.live.bands[4].gain, 3)
            XCTAssertEqual(b.c.bands[4].gain, 3, "edit \(ms) ms after the click")
        }
    }

    func testTurningAutoFitOnClearsAnOldEmptySlotMessage() async {
        let b = await bench()
        b.c.loadPreset(5)
        b.sim.advance(200)
        try? await Task.sleep(for: .milliseconds(450))
        b.sim.advance(500)
        XCTAssertNotNil(b.c.lastImportSummary)
        b.c.followSwitched()
        XCTAssertNil(b.c.lastImportSummary)
    }

    func testASilentAnswerToAnEmptySlot() async {
        let b = await bench(fit: true, trim: true)
        b.sim.configSilent = true
        b.c.loadPreset(5)
        b.sim.advance(1500)
        XCTAssertTrue(b.c.loadPending)
        try? await Task.sleep(for: .milliseconds(2200))
        run(b, 6)
        XCTAssertNil(b.c.activePreset, "slot 6 is shown as active")
        XCTAssertTrue(b.a.autoFit)
        XCTAssertTrue(base(b).matches(Session.own))
    }

    func testASilentAnswerToAGoodSlot() async {
        let b = await bench(fit: false, trim: true)
        b.sim.configSilent = true
        b.c.loadPreset(2)
        b.sim.advance(1000)
        XCTAssertFalse(b.c.loadPending)
        XCTAssertEqual(b.c.activePreset, 2)
        try? await Task.sleep(for: .milliseconds(2200))
        run(b, 6)
        XCTAssertEqual(b.c.activePreset, 2)
        XCTAssertTrue(base(b).matches(Session.slot3))
        XCTAssertTrue(b.a.following)
    }

    func testAnAnswerFromBeforeTheLoadDoesNotSayEmpty() async {
        for (fit, trim) in [(false, false), (true, false), (false, true), (true, true)] {
            let b = await bench(fit: fit, trim: trim)
            b.sim.configBeforeLoad = true
            let undos = b.c.undoStack.count
            b.c.loadPreset(2)
            await wait(b)
            try? await Task.sleep(for: .milliseconds(2000))
            run(b, 6)
            XCTAssertEqual(b.c.activePreset, 2)
            XCTAssertTrue(base(b).matches(Session.slot3), "fit \(fit) trim \(trim)")
            XCTAssertFalse(b.a.autoFit)
            XCTAssertFalse(b.c.lastImportSummary?.contains("did not load slot 6") ?? false, b.c.lastImportSummary ?? "")
            XCTAssertEqual(b.c.undoStack.count, undos + 1)
        }
    }

    func testAForeignConfigReportDuringALoadDoesNotSayEmpty() async {
        let b = await bench()
        b.c.loadPreset(2)
        b.c.debugIngest(Wire.notification([0x11, 2, 0x80, 2, 0, 0x1B, 1, 0, 0x3F, 0, 0, 0]))
        run(b, 3)
        XCTAssertEqual(b.c.activePreset, 2)
        XCTAssertFalse(b.c.lastImportSummary?.contains("did not load slot 6") ?? false, b.c.lastImportSummary ?? "")
    }

    func testALostReadbackDoesNotStopTheTrimForever() async {
        let b = await bench(trim: true)
        b.sim.losesReadbacks = true
        b.c.loadPreset(2)
        run(b, 3)
        b.sim.losesReadbacks = false
        b.sim.forgetPath()
        run(b, 30)
        XCTAssertGreaterThan(b.sim.path.count, 1, "following \(b.a.following), nothing written for 30 s, waiting \(b.a.waitingReason ?? "nil")")
        XCTAssertTrue(base(b).matches(Session.slot3))
    }

    func testAReadbackLostTwiceIsSaid() async {
        let b = await bench(trim: true)
        b.sim.losesReadbacks = true
        b.c.loadPreset(2)
        run(b, 5)
        XCTAssertNil(b.a.waitingReason)
        run(b, 8)
        XCTAssertEqual(b.a.waitingReason, EqAutomation.noCurveReason)
    }

    func testTheSlotMarkSurvivesARelaunchWithAutoTrimOn() async {
        let b = await bench(trim: true)
        b.c.loadPreset(2)
        run(b, 6)
        XCTAssertEqual(b.c.activePreset, 2)
        b.a.restoreBaseForQuit()
        b.c.flushSaveForQuit()
        b.c.flushEqSnapshot()
        b.a.persistNow()
        b.sim.advance(1000)
        XCTAssertTrue(b.sim.live.matches(Session.slot3))
        let sim = TimedFiveK(live: b.sim.live, slots: Self.slots, current: b.sim.current, rig: b.sim.rig.restarted())
        await sim.connect()
        let next = Bench(sim: sim, c: sim.controller, a: EqAutomation(controller: sim.controller, url: b.url), url: b.url)
        run(next, 6)
        XCTAssertTrue(base(next).matches(Session.slot3))
        XCTAssertEqual(next.c.sourceSlot, 2)
        XCTAssertEqual(next.c.activePreset, 2)
    }

    func testUnplugWhileTrimmedComesBackToTheUsersCurve() async {
        for (fit, trim) in [(true, false), (false, true), (true, true)] {
            let b = await bench(fit: fit, trim: trim)
            run(b, 3)
            await b.sim.replug()
            run(b, 6)
            XCTAssertTrue(base(b).matches(Session.own), "fit \(fit) trim \(trim)")
            XCTAssertEqual(b.a.autoFit, fit)
        }
    }

    func testUnplugHalfwayThroughALoad() async {
        for ms in stride(from: 0, through: 1400, by: 100) {
            let b = await bench(trim: true)
            b.c.flushEqSnapshot()
            b.c.loadPreset(2)
            b.sim.advance(ms)
            await b.sim.replug()
            run(b, 6)
            let own = base(b).matches(Session.own), slot = base(b).matches(Session.slot3)
            XCTAssertTrue(own || slot, "after \(ms) ms the base is neither curve: \(b.c.userPreGain) \(b.c.userBands.prefix(6).map(\.gain))")
        }
    }

    func testAnAutomaticProfileDoesNotTurnAutoFitOff() async {
        let b = await bench(fit: true)
        b.c.loadPreset(1)
        run(b, 1)
        b.a.setAutoFit(true)
        run(b, 6)
        ProfileRulesFile.urlOverride = dir.appendingPathComponent("profiles.json")
        defer { ProfileRulesFile.urlOverride = nil }
        let rules = ProfileRules()
        rules.previewSet(rules: [ProfileRule(outputUID: "out", outputName: "Out", presetIndex: 2,
                                             eqGroupRaw: 2, confirmed: true, automatic: true)])
        let link = ProfileRulesLink(controller: b.c, rules: rules)
        rules.outputChanged(uid: "out", name: "Out")
        run(b, 6)
        XCTAssertEqual(b.c.activePreset, 2)
        XCTAssertTrue(b.a.autoFit, "nobody picked a curve: \(b.c.lastImportSummary ?? "-")")
        _ = link
    }

    func testListeningWithoutTrimDoesNotLockTheEq() async {
        let b = await bench(fit: true, trim: true, source: .listening)
        b.a.setAutoTrim(on: false)
        run(b, 6)
        XCTAssertFalse(b.a.following, "the EQ is read-only while nothing moves")
    }

    func testTrimOffRightAfterALoad() async {
        for ms in stride(from: 0, through: 1000, by: 50) {
            let b = await bench(trim: true)
            b.c.loadPreset(2)
            b.sim.advance(ms)
            b.a.setAutoTrim(on: false)
            tick(b)
            b.sim.advance(1000)
            run(b, 3)
            XCTAssertTrue(b.sim.live.matches(Session.slot3), "trim off \(ms) ms after the click")
        }
    }

    func testTicksAtAnyMomentAfterALoad() async {
        for (fit, trim) in [(true, false), (false, true), (true, true)] {
            for ms in stride(from: 0, through: 1000, by: 40) {
                let b = await bench(fit: fit, trim: trim)
                b.c.loadPreset(2)
                b.sim.advance(ms)
                run(b, 5)
                XCTAssertTrue(base(b).matches(Session.slot3), "tick \(ms) ms after the click, fit \(fit) trim \(trim)")
                XCTAssertEqual(b.c.activePreset, 2)
                XCTAssertFalse(b.a.autoFit)
            }
        }
    }

    func testTwoQuickClicks() async {
        for second in [1, 5] {
            for ms in stride(from: 0, through: 900, by: 60) {
                let b = await bench(trim: true)
                b.c.loadPreset(2)
                b.sim.advance(ms)
                b.c.loadPreset(second)
                if second == 5 { await wait(b) }
                run(b, 6)
                let expected = second == 5 ? Session.slot3 : Session.slot2
                XCTAssertTrue(base(b).matches(expected), "second \(second + 1), \(ms) ms apart, mark \(String(describing: b.c.activePreset)), base pre \(b.c.userPreGain)")
                XCTAssertEqual(b.c.activePreset, second == 5 ? 2 : 1, "second \(second + 1), \(ms) ms apart")
            }
        }
    }

    func testQuitAtAnyMomentAfterALoad() async {
        for ms in stride(from: 0, through: 1400, by: 100) {
            let b = await bench(fit: true, trim: true)
            b.c.loadPreset(2)
            b.sim.advance(ms)
            if ms > 700 { tick(b); b.sim.advance(200) }
            b.a.restoreBaseForQuit()
            b.c.flushSaveForQuit()
            b.c.flushEqSnapshot()
            b.a.persistNow()
            b.sim.advance(3000)
            XCTAssertTrue(b.sim.live.matches(Session.slot3) || b.sim.live.matches(Session.own), "quit \(ms) ms after the click")
            let sim = TimedFiveK(live: b.sim.live, slots: Self.slots, current: b.sim.current, rig: b.sim.rig.restarted())
            await sim.connect()
            let next = Bench(sim: sim, c: sim.controller, a: EqAutomation(controller: sim.controller, url: b.url), url: b.url)
            run(next, 5)
            XCTAssertTrue(base(next).matches(Session.slot3), "relaunch after quit at \(ms) ms: pre \(next.c.userPreGain), \(next.c.lastImportSummary ?? "-")")
        }
    }

    func testTheOffNoteIsNotHiddenByAnOldRefusal() async {
        let b = await bench(fit: true)
        b.c.loadPreset(5)
        await wait(b)
        run(b, 2)
        b.c.loadPreset(2)
        run(b, 2)
        XCTAssertFalse(b.a.autoFit)
        XCTAssertTrue(bar(b).contains("Auto-fit is off"), "on screen: \(bar(b))")
    }

    func testTheOffNoteIsNotHiddenByAnOldFit() async {
        let b = await bench()
        b.c.apply(Session.file(Session.fitted), named: "Test Phone", headphoneFit: true)
        b.c.landReference(Session.reference())
        b.c.lastImportSummary = "Test Phone \u{00B7} a measurement \u{2192} fitted by the optimizer for 20 bands \u{00B7} " + (b.c.lastImportSummary ?? "")
        b.a.setAutoFit(true)
        run(b, 5)
        b.c.loadPreset(2)
        run(b, 2)
        XCTAssertFalse(b.a.autoFit)
        XCTAssertTrue(bar(b).contains("Auto-fit is off"), "on screen: \(bar(b))")
    }

    func testAGoodLoadThatIsNeverAnsweredIsMarkedWhenTheReportComesLate() async {
        let b = await bench(trim: true)
        b.sim.loadReportSilent = true
        b.sim.configSilent = true
        b.sim.pushesCurveAfterLoad = false
        let undos = b.c.undoStack.count
        b.c.loadPreset(2)
        b.sim.advance(1500)
        try? await Task.sleep(for: .milliseconds(2200))
        run(b, 4)
        XCTAssertNil(b.c.activePreset)
        XCTAssertEqual(bar(b), "The 5K did not answer.")
        XCTAssertTrue(base(b).matches(Session.slot3))
        b.c.debugIngest(Wire.deviceConfig(eqMode: 1, group: 2, slot: 2))
        run(b, 4)
        XCTAssertEqual(b.c.activePreset, 2)
        XCTAssertNotEqual(bar(b), "The 5K did not answer.")
        XCTAssertEqual(b.c.undoStack.count, undos + 1)
    }

    func testARefusedLoadThatIsNeverAnsweredKeepsTheUsersCurve() async {
        let b = await bench(trim: true)
        b.sim.configSilent = true
        let followed = b.sim.live
        b.c.loadPreset(5)
        b.sim.advance(1500)
        try? await Task.sleep(for: .milliseconds(2200))
        run(b, 6)
        XCTAssertTrue(base(b).matches(Session.own), "the followed curve became the base: \(base(b).preGain)")
        XCTAssertFalse(followed.matches(Session.own))
        XCTAssertNil(b.c.activePreset)
        XCTAssertEqual(bar(b), "The 5K did not answer.")
    }

    func testHowLongAClickTakesToReachTheSlot() async {
        for (fit, trim) in [(false, false), (true, false), (false, true), (true, true)] {
            let b = await bench(fit: fit, trim: trim)
            b.sim.forgetPath()
            let t = b.sim.now
            b.c.loadPreset(2)
            b.sim.advance(1500)
            let slot = b.sim.path.first { $0.what == "slot 3" }.map { $0.at - t } ?? -1
            XCTAssertLessThan(slot, 200, "fit \(fit) trim \(trim)")
        }
    }

    func testARefusedLoadIsSilent() async {
        for (fit, trim) in [(false, false), (true, false), (false, true), (true, true)] {
            let b = await bench(fit: fit, trim: trim)
            b.sim.forgetPath()
            b.c.loadPreset(5)
            await wait(b)
            run(b, 3)
            XCTAssertTrue(b.c.lastImportSummary?.contains("did not load slot 6") ?? false, "fit \(fit) trim \(trim): \(b.c.lastImportSummary ?? "-")")
            let ms = b.sim.path.last!.at - b.sim.path.first!.at
            XCTAssertEqual(b.sim.path.count, 1, "fit \(fit) trim \(trim): \(b.sim.path.count - 1) writes over \(ms) ms for a slot that is empty")
        }
    }

    func testKeepThenUndo() async {
        for (fit, trim) in [(true, false), (false, true), (true, true)] {
            let b = await bench(fit: fit, trim: trim)
            let followed = b.sim.live
            b.a.keep()
            b.sim.advance(1000)
            run(b, 4)
            XCTAssertTrue(b.sim.live.matches(followed))
            XCTAssertFalse(b.a.autoFit || b.a.autoTrimOn)
            XCTAssertTrue(b.c.debugFlashSavePending)
            b.c.debugFireFlashSave()
            b.sim.advance(1000)
            XCTAssertTrue(b.sim.flash.matches(followed))
            b.c.stepEdit(redo: false)
            b.sim.advance(1000)
            XCTAssertTrue(b.sim.live.matches(Session.own))
        }
    }

    func testAMutedBandUnderTrimComesBack() async {
        let b = await bench()
        b.c.loadPreset(2)
        run(b, 1)
        b.c.setBandMuted(0, true)
        b.sim.advance(500)
        b.a.setAutoTrim(on: true)
        run(b, 25)
        XCTAssertTrue(b.a.following)
        XCTAssertTrue(b.sim.saves.isEmpty)
        b.a.setAutoTrim(on: false)
        b.sim.advance(1000)
        b.c.setBandMuted(0, false)
        b.sim.advance(1000)
        XCTAssertTrue(b.sim.live.matches(Session.slot3))
    }

    func testTheBaseGoesBackBeforeABandModeSwitch() async {
        for (fit, trim) in [(true, false), (false, true), (true, true)] {
            let b = await bench(fit: fit, trim: trim)
            b.c.setEqMode(twentyBand: false)
            tick(b)
            b.sim.advance(1000)
            XCTAssertTrue(b.sim.live.matches(Session.own))
            b.c.debugIngest(Wire.deviceConfig(eqMode: 0, group: 0, slot: 255))
            XCTAssertEqual(b.a.autoFit, fit)
            XCTAssertEqual(b.a.autoTrimOn, trim)
        }
    }

    func testAPickDuringASaveStallStoresThePick() async {
        for stall in [100, 118, 136] {
            let b = await bench(trim: true)
            b.sim.saveStallMs = stall
            b.c.apply(Session.file(Session.neutral), named: "Neutral")
            b.sim.advance(100)
            run(b, 4)
            XCTAssertEqual(b.sim.saves.count, 1, "stall \(stall) ms")
            XCTAssertTrue(b.sim.flash.matches(Session.neutral), "stall \(stall) ms: flash pre \(b.sim.flash.preGain)")
            b.c.loadPreset(2)
            b.sim.advance(1000)
            XCTAssertEqual(b.c.activePreset, 2, "stall \(stall) ms")
        }
    }

    func testRestoreOnConnectWithAutoTrimOnMakesNoLoudJump() async {
        for stall in [100, 136] {
            let b = await bench(trim: true)
            b.sim.saveStallMs = stall
            b.c.apply(Session.file(Self.bassy), named: "Bassy")
            run(b, 8)
            b.a.restoreBaseForQuit()
            b.c.flushSaveForQuit()
            b.c.flushEqSnapshot()
            b.a.persistNow()
            b.sim.advance(1000)
            let sim = TimedFiveK(live: Self.flat, slots: Self.slots, rig: b.sim.rig.restarted())
            sim.saveStallMs = stall
            await sim.connect()
            let next = Bench(sim: sim, c: sim.controller, a: EqAutomation(controller: sim.controller, url: b.url), url: b.url)
            run(next, 6)
            XCTAssertTrue(base(next).matches(Self.bassy), "restored pre \(next.c.userPreGain)")
            XCTAssertLessThan(Loud.jump(sim.path).db, 2)
        }
    }
}
