import XCTest
@testable import QudelixBar

@MainActor
final class TuneArrivalTests: XCTestCase {
    private let start = SimFiveK.curve([6, 0, 0, 0, -3, 0, 0, 0, 0, 0], preGain: -6)
    private let other = SimFiveK.curve([4, 4, 4, 4, 4, 4, 4, 4, 4, 4], preGain: -1)

    override func tearDown() async throws { DeviceRig.cleanUp() }

    private enum Run: CaseIterable { case shape, check, trim, compare }

    private struct Session {
        var running: () -> Bool
        var idle: () -> Bool
        var note: () -> String?
        var answer: () -> Void
        var toggle: () -> Void
        var finish: () -> Void
        var close: () -> Void
    }

    private func make() async -> (SimFiveK, QudelixController) {
        let sim = SimFiveK(live: start, slots: [2: start, 5: other], current: 2)
        await sim.connect()
        sim.deliver()
        return (sim, sim.controller)
    }

    private func begin(_ run: Run, _ sim: SimFiveK) -> Session {
        let c = sim.controller
        let session: Session
        if run == .compare {
            let t = ABTuner()
            t.start(c, chance: .seeded(1))
            session = Session(
                running: { t.phase == .running }, idle: { t.phase == .idle }, note: { t.note },
                answer: { t.choose(preferA: true, c) }, toggle: { t.toggleSide(c) },
                finish: { while t.phase == .running { t.choose(preferA: true, c); sim.deliver() } },
                close: { t.keepResult(c); t.discardResult(c); t.cancel(c) })
        } else {
            let t = BlindTuner()
            switch run {
            case .shape: t.start(c, mode: .shape, chance: .seeded(3))
            case .check: t.start(c, mode: .bypass, chance: .seeded(1))
            default: t.startTrim(c, trim: TrimGains(bassDb: 3, tiltDbPerOctave: 0, presenceDb: 0, airDb: 0),
                                 chance: .seeded(1))
            }
            session = Session(
                running: { t.phase == .running }, idle: { t.phase == .idle }, note: { t.note },
                answer: { t.choose(preferA: true, c) }, toggle: { t.toggleSide(c) },
                finish: { while t.phase == .running { t.noDifference(c); sim.deliver() } },
                close: { t.keepResult(c); t.discardResult(c); t.cancel(c) })
        }
        XCTAssertTrue(session.running(), "\(run)")
        sim.deliver()
        return session
    }

    private func writes(_ c: QudelixController, _ body: () -> Void) -> Int {
        var count = 0
        let wire = c.debugWire
        c.debugWire = { cmd, data in
            if cmd == .setEqBandParam || cmd == .setEqPreGain || cmd == .saveEqPreset { count += 1 }
            wire?(cmd, data)
        }
        body()
        c.debugWire = wire
        return count
    }

    private func assertArrived(_ sim: SimFiveK, _ label: String) {
        XCTAssertEqual(sim.live.quantized, other.quantized, label)
        let c = sim.controller
        XCTAssertEqual(SimCurve(bands: c.bands, preGain: c.preGain).quantized, other.quantized, label)
        XCTAssertFalse(c.byEarSessionActive, label)
    }

    func testASlotButtonStopsEveryRunAndTheNewCurveStaysWhole() async {
        for run in Run.allCases {
            let (sim, c) = await make()
            let session = begin(run, sim)
            session.answer()
            sim.deliver()
            let after = writes(c) {
                sim.pressSlot(5)
                XCTAssertTrue(session.idle(), "\(run)")
                session.answer(); session.toggle(); session.close()
                sim.deliver()
            }
            XCTAssertEqual(after, 0, "\(run)")
            XCTAssertNotNil(session.note(), "\(run)")
            XCTAssertTrue(session.note()?.contains("another curve") ?? false, "\(run) \(session.note() ?? "")")
            assertArrived(sim, "\(run)")
        }
    }

    func testTheSlotReportAloneStopsTheRunBeforeAnythingElseIsWritten() async {
        for run in Run.allCases {
            let (sim, c) = await make()
            let session = begin(run, sim)
            sim.holdReadbacks = true
            let after = writes(c) {
                sim.pressSlot(5)
                XCTAssertTrue(session.idle(), "\(run)")
                session.answer(); session.toggle(); session.close()
            }
            XCTAssertEqual(after, 0, "\(run)")
            sim.releaseHeld()
            sim.deliver()
            assertArrived(sim, "\(run)")
        }
    }

    func testACurveReadFromTheDeviceWithNoSlotReportStopsTheRun() async {
        for run in Run.allCases {
            let (sim, c) = await make()
            let session = begin(run, sim)
            let after = writes(c) {
                sim.rig.ingest(Wire.presetPackets(group: .user, bands: other.bands, preGain: other.preGain))
                XCTAssertTrue(session.idle(), "\(run)")
                session.answer(); session.close()
            }
            XCTAssertEqual(after, 0, "\(run)")
            XCTAssertEqual(c.bands, other.bands, "\(run)")
            XCTAssertNotNil(session.note(), "\(run)")
        }
    }

    func testACurveArrivingOnTheResultScreenStopsTheRunToo() async {
        for run in [Run.shape, .check, .compare] {
            let (sim, c) = await make()
            let session = begin(run, sim)
            session.finish()
            let after = writes(c) {
                sim.pressSlot(5)
                XCTAssertTrue(session.idle(), "\(run)")
                session.close()
                sim.deliver()
            }
            XCTAssertEqual(after, 0, "\(run)")
            assertArrived(sim, "\(run)")
        }
    }

    func testReadbacksOfOurOwnWritesDoNotStopARun() async {
        for run in Run.allCases {
            let (sim, c) = await make()
            let session = begin(run, sim)
            let readNow = { sim.rig.ingest(Wire.presetPackets(group: .user, bands: sim.live.bands,
                                                             preGain: sim.live.preGain)) }
            var earlier: [SimCurve] = [start]
            for round in 0..<6 {
                earlier.append(sim.live)
                if round % 2 == 0 { session.toggle() } else { session.answer() }
                sim.deliver()
                readNow()
                XCTAssertTrue(session.running(), "\(run) round \(round)")
            }
            let device = sim.live
            for old in earlier {
                sim.rig.ingest(Wire.presetPackets(group: .user, bands: old.bands, preGain: old.preGain))
                sim.deliver()
                XCTAssertTrue(session.running(), "\(run) stale")
                XCTAssertEqual(SimCurve(bands: c.bands, preGain: c.preGain).quantized, device.quantized,
                               "\(run) stale")
            }
        }
    }

    func testARunAfterAStoppedOneWorks() async {
        let (sim, c) = await make()
        let first = begin(.shape, sim)
        sim.pressSlot(5)
        XCTAssertTrue(first.idle())
        let second = begin(.compare, sim)
        XCTAssertNil(second.note())
        sim.pressSlot(2)
        XCTAssertTrue(second.idle())
        XCTAssertEqual(sim.live.quantized, start.quantized)
        XCTAssertFalse(c.byEarSessionActive)
    }

    func testAutomationKeepsHearingTheDeviceAfterARunHasEnded() async {
        let (sim, c) = await make()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("qa-arrive-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let auto = EqAutomation(controller: c, url: url)
        let readback = c.onReadback != nil
        let session = begin(.compare, sim)
        session.close()
        sim.deliver()
        let other = ABTuner()
        other.start(c, chance: .seeded(1))
        other.cancel(c)
        XCTAssertTrue(readback)
        XCTAssertNotNil(c.onReadback)
        XCTAssertNotNil(c.onBaseEvent)
        _ = auto
    }

    private func suggestion() -> [ToneTester.Point] {
        ToneTestMath.suggest([(31, 75), (63, 50), (125, 28), (250, 12), (500, 4),
                              (1000, 0), (2000, -4), (4000, -8), (8000, 6), (16000, 30)])
    }

    private func apply(_ c: QudelixController) -> [ToneTester.Point] {
        let tones = ToneTester()
        tones.previewSet(phase: .finished, bandsDone: 10, suggestion: suggestion())
        XCTAssertEqual(tones.verdict, .usable)
        tones.applySuggestion(c)
        return tones.suggestion
    }

    func testApplyingTheTonesLowersPreGainFirstAndAsFarAsNeeded() async {
        let rig = DeviceRig()
        await rig.connect(bands: DeviceRig.curve())
        let c = rig.controller
        var order: [QxCmd] = []
        c.debugWire = { cmd, _ in
            if cmd == .setEqBandParam || cmd == .setEqPreGain { order.append(cmd) }
        }
        _ = apply(c)
        XCTAssertEqual(c.preGain, ABTuner.safePreGain(for: c.bands, notAbove: 0), accuracy: 0.001)
        XCTAssertLessThan(c.preGain, -1)
        XCTAssertNil(c.eqHeadroom.suggestion)
        XCTAssertEqual(order.first, .setEqPreGain)
    }

    func testApplyingTheTonesNeverRaisesPreGain() async {
        let rig = DeviceRig()
        await rig.connect(bands: DeviceRig.curve(), preGain: -11.5)
        _ = apply(rig.controller)
        XCTAssertEqual(rig.controller.preGain, -11.5, accuracy: 0.001)
    }

    func testOneUndoBringsBackBandsAndPreGainAfterTheTones() async {
        let rig = DeviceRig()
        let before = DeviceRig.curve(gain: 3, first: 6)
        await rig.connect(bands: before, preGain: -2)
        let c = rig.controller
        let bands = c.bands
        let points = apply(c)
        XCTAssertTrue(c.canUndo)
        XCTAssertEqual(c.undoLabel, "hearing correction")
        for (band, point) in zip(c.bands, points) {
            XCTAssertEqual(band.gain, min(max(point.gain, -12), 12), accuracy: 0.051, "\(band.freq)")
        }
        XCTAssertNotEqual(c.bands, bands)
        c.undoEqEdit()
        XCTAssertEqual(c.bands, bands)
        XCTAssertEqual(c.preGain, -2, accuracy: 0.001)
    }
}
