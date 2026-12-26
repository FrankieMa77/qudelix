import XCTest
@testable import QudelixBar

@MainActor
final class OutsideSlotTests: XCTestCase {
    private let dir = FileManager.default.temporaryDirectory.appendingPathComponent("outside-\(UUID().uuidString)")
    private var made = 0
    private var clock = 0

    private struct Bench {
        var sim: TimedFiveK
        var c: QudelixController
        var a: EqAutomation
    }

    override func setUp() async throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: dir)
        DeviceRig.cleanUp()
    }

    private func bench(trim: Bool = true) async -> Bench {
        made += 1
        let url = dir.appendingPathComponent("autofit-\(made).json")
        AutofitFile.save(Session.autofit(fit: false, trim: trim), to: url)
        let sim = TimedFiveK(live: Session.own, slots: [0: Session.own, 1: Session.resolution, 2: Session.neutral])
        await sim.connect()
        let b = Bench(sim: sim, c: sim.controller, a: EqAutomation(controller: sim.controller, url: url))
        for _ in 0..<12 { tick(b); sim.advance(1000) }
        return b
    }

    private func tick(_ b: Bench) {
        var ctx = EqAutomation.Context()
        ctx.verdict = .lossyHigh(cutoffKHz: 19)
        if clock % 3 == 0 {
            ctx.reading = BalanceFeatures(bassDb: 1.5, tiltDbPerOctave: -1, presenceDb: 3.7)
        }
        clock += 1
        b.a.tick(ctx)
    }

    private func live(_ b: Bench, _ ms: Int) async {
        for _ in 0..<(ms / 50) {
            try? await Task.sleep(for: .milliseconds(50))
            b.sim.advance(50)
        }
    }

    private func settle(_ b: Bench) async {
        await live(b, 1300)
        for _ in 0..<4 { tick(b); b.sim.advance(1000) }
    }

    private func assertClean(_ b: Bench, _ want: SimCurve, slot: Int, _ what: String) {
        let base = SimCurve(bands: b.c.userBands, preGain: b.c.userPreGain)
        XCTAssertTrue(base.matches(want), "\(what): the base is not the slot")
        XCTAssertEqual(b.sim.live.bands.map(\.freq), want.bands.map(\.freq), "\(what): a mix is playing")
        XCTAssertEqual(b.c.activePreset, slot, what)
        XCTAssertFalse(b.c.loadPending, what)
        XCTAssertTrue(b.sim.slots[0]?.matches(Session.own) ?? false, what)
        XCTAssertTrue(b.sim.slots[1]?.matches(Session.resolution) ?? false, what)
        XCTAssertTrue(b.sim.slots[2]?.matches(Session.neutral) ?? false, what)
    }

    private func secondSlot(after delay: Int) async {
        let b = await bench()
        b.sim.loadedElsewhere(1)
        await live(b, 600)
        tick(b)
        b.sim.advance(delay)
        b.sim.loadedElsewhere(2)
        await settle(b)
        assertClean(b, Session.neutral, slot: 2, "second slot after \(delay) ms")
    }

    func testASlotArrivingAsTheTrimStartsWriting() async { await secondSlot(after: 0) }
    func testASlotArrivingEarlyInTheWriting() async { await secondSlot(after: 80) }
    func testASlotArrivingInTheMiddleOfTheWriting() async { await secondSlot(after: 240) }
    func testASlotArrivingLateInTheWriting() async { await secondSlot(after: 400) }
    func testASlotArrivingAfterTheWriting() async { await secondSlot(after: 640) }

    func testManyQuickSlotsEndOnACleanLastOne() async {
        for gap in [100, 250, 400] {
            let b = await bench()
            for index in [1, 2, 1, 2, 0, 2, 1] {
                b.sim.loadedElsewhere(index)
                await live(b, gap)
                tick(b)
            }
            await settle(b)
            assertClean(b, Session.resolution, slot: 1, "gap \(gap) ms")
        }
    }

    func testASlotThatOvertakesTheReloadWins() async {
        for early in [250, 300, 350] {
            let b = await bench()
            b.sim.loadedElsewhere(1)
            await live(b, 600)
            tick(b)
            b.sim.loadedElsewhere(2)
            await live(b, early)
            let expected = b.sim.now
            b.sim.loadedElsewhere(1)
            await settle(b)
            XCTAssertGreaterThan(b.sim.now, expected)
            let playing = b.sim.live.bands.map(\.freq)
            let slot = playing == Session.neutral.bands.map(\.freq) ? 2 : 1
            assertClean(b, slot == 2 ? Session.neutral : Session.resolution, slot: slot, "overtaken after \(early) ms")
        }
    }

    func testAQuietSlotChangeIsNotLoadedAgain() async {
        let b = await bench(trim: false)
        b.sim.forgetPath()
        b.sim.loadedElsewhere(2)
        await settle(b)
        XCTAssertEqual(b.sim.path.filter { $0.what.hasPrefix("slot") }.count, 1)
        assertClean(b, Session.neutral, slot: 2, "quiet")
    }

    func testTheReloadAddsNoUndoStep() async {
        let b = await bench()
        let before = b.c.canUndo
        b.sim.loadedElsewhere(1)
        await live(b, 600)
        tick(b)
        b.sim.loadedElsewhere(2)
        await settle(b)
        XCTAssertEqual(b.c.canUndo, before)
    }

    func testOnlyEqWritesOfAnEarlierRoundAreDropped() {
        XCTAssertTrue(HIDTransport.outdated(.setEqBandParam, round: 0, current: 1))
        XCTAssertTrue(HIDTransport.outdated(.setEqPreGain, round: 0, current: 1))
        XCTAssertFalse(HIDTransport.outdated(.setEqBandParam, round: 1, current: 1))
        XCTAssertFalse(HIDTransport.outdated(.setVolume, round: 0, current: 1))
    }
}
