import XCTest
@testable import QudelixBar

@MainActor
final class SlotFollowMatrixTests: XCTestCase {
    private var dir: URL!

    override func setUp() async throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("qa-matrix-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: dir)
        DeviceRig.cleanUp()
    }

    private struct Expect {
        var user: SimCurve
        var mark: Int?
        var update: Int?
        var pick: Bool
        var saved: Bool = true
    }

    func testEveryActionInEverySetting() async {
        var count = 0
        var faults: [String] = []
        let slots: [Int: SimCurve] = [1: Session.slot2, 2: Session.slot3]
        var number = 0
        for source in [ReferenceSource.auto, .listening] {
            for fit in [false, true] {
                for trim in [false, true] {
                    let actions: [(String, (TimedFiveK, QudelixController, EqAutomation, (Int) -> Void) -> Expect)] = [
                        ("load", { _, c, _, _ in c.loadPreset(2); return Expect(user: Session.slot3, mark: 2, update: 2, pick: true) }),
                        ("refused load", { _, c, _, _ in c.loadPreset(5); return Expect(user: Session.slot2, mark: 1, update: 1, pick: false) }),
                        ("save to slot 5", { _, c, _, _ in c.savePreset(4); return Expect(user: Session.slot2, mark: 4, update: 4, pick: false) }),
                        ("update", { _, c, _, _ in c.savePreset(c.sourceSlot ?? 9); return Expect(user: Session.slot2, mark: 1, update: 1, pick: false) }),
                        ("clear name", { _, c, _, _ in c.setPresetName(1, ""); return Expect(user: Session.slot2, mark: 1, update: 1, pick: false) }),
                        ("rename", { _, c, _, _ in c.setPresetName(1, "New"); return Expect(user: Session.slot2, mark: 1, update: 1, pick: false) }),
                        ("library", { _, c, _, _ in
                            c.applyLibraryPreset(LibraryPreset(name: "N", group: .b20, bands: Session.neutral.bands, preGain: Session.neutral.preGain))
                            return Expect(user: Session.neutral, mark: nil, update: nil, pick: true) }),
                        ("import", { _, c, _, _ in
                            c.importText(QudelixController.exportText(bands: Session.resolution.bands, preGain: -2.5, mutedBands: [:]))
                            return Expect(user: Session.resolution, mark: nil, update: nil, pick: true) }),
                        ("headphone fit", { _, c, _, _ in
                            c.apply(Session.file(Session.fitted), named: "f", headphoneFit: true)
                            c.landReference(Session.reference())
                            return Expect(user: Session.fitted, mark: nil, update: nil, pick: false) }),
                        ("undo", { _, c, _, _ in c.stepEdit(redo: false); return Expect(user: Session.own, mark: nil, update: nil, pick: true) }),
                        ("undo redo", { _, c, _, run in
                            c.stepEdit(redo: false); run(2); c.stepEdit(redo: true)
                            return Expect(user: Session.slot2, mark: 1, update: 1, pick: true) }),
                        ("flatten", { _, c, _, _ in
                            c.flatten()
                            var flat = Session.slot2
                            for i in flat.bands.indices { flat.bands[i].gain = 0 }
                            flat.preGain = 0
                            return Expect(user: flat, mark: nil, update: 1, pick: true) }),
                        ("eq off and on", { _, c, _, run in
                            c.setEqEnabled(false); run(3); c.setEqEnabled(true)
                            return Expect(user: Session.slot2, mark: 1, update: 1, pick: false) }),
                        ("two clicks", { _, c, _, _ in c.loadPreset(2); c.loadPreset(1); return Expect(user: Session.slot2, mark: 1, update: 1, pick: true) }),
                        ("two presets", { _, c, _, _ in
                            c.apply(Session.file(Session.neutral), named: "a"); c.apply(Session.file(Session.resolution), named: "b")
                            return Expect(user: Session.resolution, mark: nil, update: nil, pick: true) }),
                        ("session cancel", { _, c, _, run in
                            let t = ABTuner(); t.start(c, chance: .seeded(2)); run(1); t.choose(preferA: true, c); run(1); t.cancel(c)
                            return Expect(user: Session.slot2, mark: 1, update: 1, pick: false) }),
                        ("call", { _, c, a, run in
                            var ctx = EqAutomation.Context(); ctx.onCall = true
                            for _ in 0..<5 { a.tick(ctx); run(0) }
                            return Expect(user: Session.slot2, mark: 1, update: 1, pick: false) }),
                        ("load in a call", { sim, c, a, run in
                            var ctx = EqAutomation.Context(); ctx.onCall = true
                            a.tick(ctx); c.loadPreset(2)
                            for _ in 0..<5 { sim.advance(1000); a.tick(ctx) }
                            return Expect(user: Session.slot3, mark: 2, update: 2, pick: true) }),
                        ("slot on the 5K", { sim, c, _, _ in
                            c.debugIngest(Wire.presetChanged(group: 2, slot: 2))
                            sim.pressed(2)
                            return Expect(user: Session.slot3, mark: 2, update: 2, pick: true) }),
                    ]
                    for (name, action) in actions {
                        number += 1
                        let url = dir.appendingPathComponent("a\(number).json")
                        AutofitFile.save(Session.autofit(fit: false, trim: false, source: source), to: url)
                        let sim = TimedFiveK(live: Session.own, slots: slots)
                        await sim.connect()
                        let c = sim.controller
                        let a = EqAutomation(controller: c, url: url)
                        var second = 0
                        func run(_ n: Int) {
                            for _ in 0..<n {
                                var ctx = EqAutomation.Context()
                                if second % 3 == 0 { ctx.reading = BalanceFeatures(bassDb: 1.5, tiltDbPerOctave: -1, presenceDb: 3.7) }
                                a.tick(ctx)
                                sim.advance(1000)
                                second += 1
                            }
                        }
                        run(2)
                        c.loadPreset(1)
                        run(2)
                        if fit { a.setAutoFit(true) }
                        if trim != a.autoTrimOn { a.setAutoTrim(on: trim) }
                        run(20)
                        sim.forgetPath()
                        let e = action(sim, c, a, run)
                        sim.advance(400)
                        if c.loadPending {
                            try? await Task.sleep(for: .milliseconds(450))
                            sim.advance(400)
                        }
                        run(8)
                        let label = "\(source.rawValue) fit=\(fit ? 1 : 0) trim=\(trim ? 1 : 0) \(name)"
                        let user = SimCurve(bands: c.userBands, preGain: c.userPreGain)
                        let catalogue = source == .auto && fit
                        let fitNow = fit && !(catalogue && e.pick)
                        let goal = catalogue && fitNow ? Session.fitted : e.user
                        let trimmed = a.trim.isZero || !a.autoTrimOn ? nil : a.trim
                        let want = ReferenceFollower.solve(base: e.user.bands, basePreGain: e.user.preGain,
                                                           reference: goal.bands, referencePreGain: goal.preGain,
                                                           trim: trimmed, iterations: 24)
                        let wantBands = trimmed == nil && !(catalogue && fitNow) ? e.user.bands : want.bands
                        let off = zip(sim.live.bands, wantBands).map { abs($0.gain - $1.gain) }.max() ?? 0
                        let same = zip(sim.live.bands, c.bands).allSatisfy { abs($0.gain - $1.gain) < 0.06 && $0.freq == $1.freq }
                        let j = Loud.jump(sim.path)
                        var bad: [String] = []
                        if !user.matches(e.user) { bad.append("user curve") }
                        if off > 0.45 { bad.append("device off by \(off.rounded(1))") }
                        if !same { bad.append("app and device differ") }
                        if c.activePreset != e.mark { bad.append("mark \(String(describing: c.activePreset)) not \(String(describing: e.mark))") }
                        if c.sourceSlot != e.update { bad.append("update \(String(describing: c.sourceSlot)) not \(String(describing: e.update))") }
                        if a.autoFit != fitNow { bad.append("auto-fit \(a.autoFit)") }
                        if a.autoTrimOn != trim { bad.append("auto-trim \(a.autoTrimOn)") }
                        if c.debugFlashSavePending && a.following { bad.append("late save swap") }
                        for s in sim.saves where ![Session.own, Session.slot2, Session.slot3, e.user, Session.neutral].contains(where: { $0.matches(s.curve) }) {
                            bad.append("flash holds a followed curve")
                        }
                        let passesThrough = ["undo redo", "two clicks", "two presets"].contains(name)
                            || (catalogue && ["save to slot 5", "update", "session cancel"].contains(name))
                        if j.db > 2, !passesThrough { bad.append("jump +\(j.db.rounded(1)) dB \(j.ms) ms at \(Int(j.hz))") }
                        count += 1
                        if !bad.isEmpty { faults.append(label + ": " + bad.joined(separator: ", ")) }
                    }
                }
            }
        }
        XCTAssertTrue(faults.isEmpty, "\(faults.count) of \(count):\n" + faults.joined(separator: "\n"))
    }
}
