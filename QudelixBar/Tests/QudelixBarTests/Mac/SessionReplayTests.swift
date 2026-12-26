import XCTest
@testable import QudelixBar

@MainActor
final class SessionReplayTests: XCTestCase {
    private var url: URL!

    override func setUp() async throws {
        url = FileManager.default.temporaryDirectory.appendingPathComponent("qa-replay-\(UUID().uuidString).json")
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: url)
        DeviceRig.cleanUp()
    }

    func testARecordedSessionEndsOnThePickedSlot() async {
        AutofitFile.save(Session.autofit(fit: true, trim: true), to: url)
        let sim = TimedFiveK(live: Session.own, slots: [0: Session.own, 1: Session.slot2, 2: Session.slot3,
                                                      3: Session.neutral, 4: Session.resolution])
        await sim.connect()
        let c = sim.controller
        let a = EqAutomation(controller: c, url: url)
        var second = 0

        func step() {
            var ctx = EqAutomation.Context()
            ctx.verdict = .lossyHigh(cutoffKHz: 19)
            if second % 3 == 0 { ctx.reading = Session.music(at: second) }
            a.tick(ctx)
            sim.advance(1000)
            second += 1
        }

        func act(at when: Int, _ action: () -> Void) {
            while second < when { step() }
            action()
            sim.advance(1000)
            for _ in 0..<3 { step() }
        }

        act(at: 35) { c.loadPreset(2) }
        act(at: 47) { c.loadPreset(5) }
        act(at: 54) { c.loadPreset(2) }
        act(at: 62) { a.setAutoFit(false) }
        act(at: 77) { c.loadPreset(5) }
        act(at: 83) { a.setAutoFit(true) }
        act(at: 98) { c.loadPreset(2) }
        act(at: 113) { c.apply(Session.file(Session.resolution), named: "Resolution") }
        act(at: 146) { c.apply(Session.file(Session.neutral), named: "Neutral") }
        act(at: 164) {
            c.apply(Session.file(Session.fitted), named: "Test Phone", headphoneFit: true)
            c.landReference(Session.reference())
        }
        act(at: 177) { c.loadPreset(2) }
        act(at: 188) { c.apply(Session.file(Session.neutral), named: "Neutral") }
        act(at: 207) { a.setAutoFit(true) }
        act(at: 238) { c.loadPreset(2) }
        act(at: 250) { a.setAutoFit(false) }
        act(at: 270) { a.setAutoTrim(on: false) }
        for _ in 0..<20 { step() }
        XCTAssertTrue(sim.live.matches(Session.slot3))
        XCTAssertEqual(c.activePreset, 2)
    }
}
