import Foundation

struct Chance {
    var coin: () -> Bool
    var index: (Int) -> Int

    static var real: Chance {
        Chance(coin: { Bool.random() }, index: { Int.random(in: 0...$0) })
    }

    static func seeded(_ seed: UInt64) -> Chance {
        var state = seed
        func next() -> UInt64 {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return state >> 33
        }
        return Chance(coin: { next() & 1 == 0 },
                      index: { n in Int(next() % UInt64(max(1, n + 1))) })
    }
}

enum ShapeAxis: String, CaseIterable, Identifiable {
    case bass, presence, tilt

    var id: String { rawValue }

    var label: String {
        switch self {
        case .bass: return "Bass"
        case .presence: return "Presence"
        case .tilt: return "Tilt"
        }
    }

    var detail: String {
        switch self {
        case .bass: return "105 Hz shelf"
        case .presence: return "2.8 kHz"
        case .tilt: return "overall slope"
        }
    }

    var unit: String { self == .tilt ? "dB/oct" : "dB" }

    var low: Double {
        switch self {
        case .bass: return -6
        case .presence: return -4
        case .tilt: return -2
        }
    }

    var high: Double {
        switch self {
        case .bass: return 8
        case .presence: return 4
        case .tilt: return 2
        }
    }

    var firstStep: Double {
        switch self {
        case .bass: return 4
        case .presence: return 3
        case .tilt: return 1
        }
    }

    var audibleFloor: Double { self == .tilt ? 0.25 : 1.0 }

    static let referenceGain: Double = 1
    static let tiltPivotHz: Double = 1000
    static let tiltLowHz: Double = 250
    static let tiltHighHz: Double = 4000

    var idealFilter: QxEqBandValue? {
        switch self {
        case .bass:
            return QxEqBandValue(filter: .lowShelf, freq: 105,
                                 gain: Self.referenceGain, q: 0.71)
        case .presence:
            return QxEqBandValue(filter: .peak, freq: 2800,
                                 gain: Self.referenceGain, q: 1.0)
        case .tilt:
            return nil
        }
    }

    nonisolated func weights(atCentres freqs: [Int]) -> [Double] {
        guard let ideal = idealFilter else {
            return freqs.map { hz in
                let f = min(max(Double(hz), Self.tiltLowHz), Self.tiltHighHz)
                return log2(f / Self.tiltPivotHz)
            }
        }
        return EQCurve.response(bands: [ideal], preGain: 0, at: freqs.map(Double.init))
            .map { $0 / Self.referenceGain }
    }
}

struct ShapeRun {
    static let axisOrder: [ShapeAxis] = [.bass, .presence, .tilt]
    static let rounds = 3

    enum Answer: Equatable { case preferA, preferB, same }

    struct Trial {
        let axis: ShapeAxis?
        let round: Int
        let low: [QxEqBandValue]
        let high: [QxEqBandValue]
        let highIsA: Bool

        var a: [QxEqBandValue] { highIsA ? high : low }
        var b: [QxEqBandValue] { highIsA ? low : high }
    }

    let baseline: [QxEqBandValue]
    let weights: [ShapeAxis: [Double]]
    let scale: Double
    let trialsTotal: Int

    private(set) var values: [ShapeAxis: Double]
    private(set) var steps: [ShapeAxis: Double]
    private(set) var trial: Trial?
    private(set) var trialsDone = 0
    private(set) var sameTrials = 0
    private(set) var sameGuesses = 0
    private(set) var skipped = 0
    private(set) var converged: Set<ShapeAxis> = []

    private var queue: [ShapeAxis?]
    private var chance: Chance

    init(baseline: [QxEqBandValue], weights: [ShapeAxis: [Double]],
         scale: Double = 1, chance: Chance = .real) {
        let fitted = max(0.01, min(1, scale))
        self.baseline = baseline
        self.weights = weights
        self.scale = fitted
        self.chance = chance
        values = Dictionary(uniqueKeysWithValues: ShapeAxis.allCases.map { ($0, 0.0) })
        steps = Dictionary(uniqueKeysWithValues:
            ShapeAxis.allCases.map { ($0, $0.firstStep * fitted) })
        var built: [ShapeAxis?] = []
        for axis in Self.axisOrder {
            var block: [ShapeAxis?] = Array(repeating: axis, count: Self.rounds)
            block.insert(nil, at: chance.index(block.count))
            built += block
        }
        queue = built
        trialsTotal = built.count
        advance()
    }

    var finished: Bool { trial == nil }

    func low(_ axis: ShapeAxis) -> Double { axis.low * scale }
    func high(_ axis: ShapeAxis) -> Double { axis.high * scale }

    mutating func answer(_ answer: Answer) {
        guard let trial else { return }
        if let axis = trial.axis {
            let step = steps[axis] ?? axis.firstStep * scale
            let centre = values[axis] ?? 0
            let lowValue = max(centre - step, low(axis))
            let highValue = min(centre + step, high(axis))
            if answer != .same {
                let preferredHigh = ((answer == .preferA) == trial.highIsA)
                values[axis] = preferredHigh ? highValue : lowValue
            }
            steps[axis] = step / 2
        } else {
            sameTrials += 1
            if answer != .same { sameGuesses += 1 }
        }
        trialsDone += 1
        advance()
    }

    private mutating func advance() {
        while !queue.isEmpty {
            let entry = queue.removeFirst()
            guard let axis = entry else {
                let same = Self.curve(baseline: baseline, weights: weights, values: values)
                trial = Trial(axis: nil, round: 0, low: same, high: same,
                              highIsA: chance.coin())
                return
            }
            let round = Self.rounds - queue.filter { $0 == axis }.count
            let step = steps[axis] ?? axis.firstStep * scale
            guard !converged.contains(axis) else {
                steps[axis] = step / 2
                skipped += 1
                trialsDone += 1
                continue
            }
            let centre = values[axis] ?? 0
            var lowValues = values, highValues = values
            lowValues[axis] = max(centre - step, low(axis))
            highValues[axis] = min(centre + step, high(axis))
            let lowCurve = Self.curve(baseline: baseline, weights: weights, values: lowValues)
            let highCurve = Self.curve(baseline: baseline, weights: weights, values: highValues)
            if lowCurve == highCurve {
                converged.insert(axis)
                steps[axis] = step / 2
                skipped += 1
                trialsDone += 1
                continue
            }
            trial = Trial(axis: axis, round: round, low: lowCurve, high: highCurve,
                          highIsA: chance.coin())
            return
        }
        trial = nil
    }

    nonisolated static func quantised(_ gain: Double) -> Double {
        guard gain.isFinite else { return 0 }
        return (gain * QxScale.gain).rounded() / QxScale.gain
    }

    nonisolated static func curve(baseline: [QxEqBandValue],
                                  weights: [ShapeAxis: [Double]],
                                  values: [ShapeAxis: Double]) -> [QxEqBandValue] {
        var out = baseline
        for i in out.indices where out[i].filter.rendersGain {
            var gain = baseline[i].gain
            for axis in ShapeAxis.allCases {
                let value = values[axis] ?? 0
                guard value != 0, let weight = weights[axis], i < weight.count else { continue }
                gain += value * weight[i]
            }
            out[i].gain = quantised(min(max(gain, -12), 12))
        }
        return out
    }

    nonisolated static func flattened(_ bands: [QxEqBandValue]) -> [QxEqBandValue] {
        bands.map { band in
            var out = band
            out.gain = 0
            if out.filter == .lpf || out.filter == .hpf { out.filter = .peak }
            return out
        }
    }

    var nothingAudible: Bool {
        ShapeAxis.allCases.allSatisfy { abs(values[$0] ?? 0) < $0.audibleFloor }
    }

    var consistencyPoor: Bool {
        ABTuner.consistencyPoor(guesses: sameGuesses, of: sameTrials)
    }

    nonisolated static func text(_ value: Double, axis: ShapeAxis) -> String {
        var s = String(format: "%+.2f", value)
        while s.hasSuffix("0") { s.removeLast() }
        if s.hasSuffix(".") { s.removeLast() }
        return s + " " + axis.unit
    }

    var summary: String {
        Self.axisOrder
            .map { "\($0.label) \(Self.text(values[$0] ?? 0, axis: $0))" }
            .joined(separator: " · ")
    }
}

@MainActor
final class BlindTuner: ObservableObject {
    enum Mode: String, Equatable { case shape, bypass, trim }
    enum Phase: Equatable { case idle, running, finished }

    static let bypassTrials = 5
    static let bypassClearMajority = 4
    nonisolated static let smallestRange = 0.25

    @Published private(set) var mode: Mode = .shape
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var showingA = true
    @Published private(set) var trialsDone = 0
    @Published private(set) var trialsTotal = 0
    @Published private(set) var isConsistencyCheck = false
    @Published private(set) var currentTitle = ""
    @Published private(set) var currentDetail = ""
    @Published private(set) var note: String?

    @Published private(set) var values: [ShapeAxis: Double] = [:]
    @Published private(set) var summary = ""
    @Published private(set) var sameTrials = 0
    @Published private(set) var sameGuesses = 0
    @Published private(set) var skippedTrials = 0
    @Published private(set) var rangeScale: Double = 1
    @Published private(set) var resultBands: [QxEqBandValue] = []

    @Published private(set) var preferredEQ = 0
    @Published private(set) var preferredFlat = 0
    @Published private(set) var noPreference = 0

    private var run: ShapeRun?
    private var chance: Chance = .real
    private var weights: [ShapeAxis: [Double]] = [:]

    private var baseline: [QxEqBandValue] = []
    private var baselinePreGain: Double = 0
    private var sessionPreGain: Double = 0
    private var sessionGroup: QxEqGroup = .user

    private var onDevice: [QxEqBandValue] = []
    private var devicePreGain: Double = 0
    private var ours = SessionCurves()
    private var watch: SessionWatch?
    private var curveA: [QxEqBandValue] = []
    private var curveB: [QxEqBandValue] = []
    private var preGainA: Double = 0
    private var preGainB: Double = 0
    private var eqIsA = true
    private var trimSide: [QxEqBandValue] = []
    private var frozenTrim = TrimGains.zero

    enum Blocker: Equatable {
        case notConnected
        case unsupported
        case voiceCall
        case noGainBand
        case eqOff
        case alreadyFlat
        case trimOff
        case trimInaudible

        var message: String {
            switch self {
            case .notConnected: return "Connect the 5K first."
            case .unsupported: return "This device isn't supported, so nothing can be written."
            case .voiceCall:
                return "The link is in hands-free (voice) mode at 16 kHz. "
                    + "Audio quality is too low to judge — close whatever is using the microphone."
            case .noGainBand:
                return "Every band is switched off or a pass filter, so there is nowhere "
                    + "to put a shape. Add a peak or shelf band first."
            case .eqOff:
                return "The EQ is switched off, so both sides would be the same sound. "
                    + "Switch it on first."
            case .alreadyFlat:
                return "Your EQ is flat, so both sides would be the same sound."
            case .trimOff:
                return "Auto-trim is off, so there is no trim to listen to. "
                    + "Switch it on in the EQ pane first."
            case .trimInaudible:
                return "Auto-trim has nothing to apply right now — every axis is "
                    + "under 0.1 — so both sides would be the same sound. Try again "
                    + "after it has moved the gains."
            }
        }
    }

    static func blocker(_ c: TuneHost, mode: Mode) -> Blocker? {
        guard c.isConnectedNow else { return .notConnected }
        guard c.isCompatible else { return .unsupported }
        if c.isOnVoiceLink { return .voiceCall }
        let live = Array(c.bands.prefix(c.bandCount))
        switch mode {
        case .shape:
            guard c.eqEnabled else { return .eqOff }
            guard live.contains(where: { $0.filter.rendersGain }) else { return .noGainBand }
        case .trim:
            guard c.eqEnabled else { return .eqOff }
            guard live.contains(where: { $0.filter.rendersGain }) else { return .noGainBand }
        case .bypass:
            guard c.eqEnabled else { return .eqOff }
            guard live.contains(where: { $0.filter != .bypass
                    && (!$0.filter.rendersGain || $0.gain != 0) }) else { return .alreadyFlat }
        }
        return nil
    }

    nonisolated static let audibleTrimDb = 0.1

    nonisolated static func trimAudible(_ g: TrimGains) -> Bool {
        [g.bassDb, g.tiltDbPerOctave, g.presenceDb, g.airDb]
            .contains { $0.isFinite && abs($0) >= audibleTrimDb }
    }

    static func trimBlocker(_ c: TuneHost, automation: EqAutomation) -> Blocker? {
        guard automation.autoTrimOn else { return .trimOff }
        if let base = blocker(c, mode: .trim) { return base }
        guard trimAudible(automation.trim) else { return .trimInaudible }
        return nil
    }

    nonisolated static func weights(for baseline: [QxEqBandValue]) -> [ShapeAxis: [Double]] {
        let centres = baseline.map(\.freq)
        return Dictionary(uniqueKeysWithValues:
            ShapeAxis.allCases.map { ($0, $0.weights(atCentres: centres)) })
    }

    nonisolated static func cornerCurves(baseline: [QxEqBandValue],
                                         weights: [ShapeAxis: [Double]],
                                         scale: Double) -> [[QxEqBandValue]] {
        var out = [baseline]
        for bass in [ShapeAxis.bass.low, ShapeAxis.bass.high] {
            for presence in [ShapeAxis.presence.low, ShapeAxis.presence.high] {
                for tilt in [ShapeAxis.tilt.low, ShapeAxis.tilt.high] {
                    out.append(ShapeRun.curve(baseline: baseline, weights: weights,
                                              values: [.bass: bass * scale,
                                                       .presence: presence * scale,
                                                       .tilt: tilt * scale]))
                }
            }
        }
        return out
    }

    nonisolated static func pairSpans(_ axis: ShapeAxis,
                                      scale: Double) -> [(Double, Double)] {
        let low = axis.low * scale, high = axis.high * scale
        let step = axis.firstStep * scale
        let span = min(2 * step, high - low)
        return [(low, low + span),
                (high - span, high),
                (max(low, -step), min(high, step))]
    }

    nonisolated static func worstTrim(baseline: [QxEqBandValue],
                                      weights: [ShapeAxis: [Double]],
                                      scale: Double) -> Double {
        let backgrounds: [[ShapeAxis: Double]] = [
            [:],
            Dictionary(uniqueKeysWithValues: ShapeAxis.allCases.map { ($0, $0.low * scale) }),
            Dictionary(uniqueKeysWithValues: ShapeAxis.allCases.map { ($0, $0.high * scale) }),
        ]
        var worst = 0.0
        for axis in ShapeAxis.allCases {
            for (lowValue, highValue) in pairSpans(axis, scale: scale) {
                for background in backgrounds {
                    var low = background, high = background
                    low[axis] = lowValue
                    high[axis] = highValue
                    let levelLow = LevelMatch.meanLevelDb(
                        bands: ShapeRun.curve(baseline: baseline, weights: weights,
                                              values: low))
                    let levelHigh = LevelMatch.meanLevelDb(
                        bands: ShapeRun.curve(baseline: baseline, weights: weights,
                                              values: high))
                    worst = max(worst, abs(levelHigh - levelLow))
                }
            }
        }
        return worst
    }

    nonisolated static func fitted(baseline: [QxEqBandValue],
                                   weights: [ShapeAxis: [Double]],
                                   userPreGain: Double) -> (scale: Double, base: Double) {
        let rungs = 20
        let lowest = Int((smallestRange * Double(rungs)).rounded())

        func rung(_ i: Int) -> (scale: Double, base: Double, fits: Bool) {
            let scale = Double(i) / Double(rungs)
            let base = cornerCurves(baseline: baseline, weights: weights, scale: scale)
                .map { ABTuner.safePreGain(for: $0, notAbove: userPreGain) }
                .min() ?? EQHeadroom.clamp(userPreGain)
            let trim = worstTrim(baseline: baseline, weights: weights, scale: scale)
            return (scale, base, base - trim >= EQHeadroom.range.lowerBound)
        }

        var low = lowest, high = rungs
        var best: (scale: Double, base: Double)?
        while low <= high {
            let middle = (low + high) / 2
            let step = rung(middle)
            if step.fits {
                best = (step.scale, step.base)
                low = middle + 1
            } else {
                high = middle - 1
            }
        }
        if let best { return best }
        let floor = rung(lowest)
        return (floor.scale, floor.base)
    }

    func start(_ c: TuneHost, mode: Mode, chance: Chance = .real) {
        guard phase == .idle, mode != .trim, Self.blocker(c, mode: mode) == nil else { return }
        guard !c.eqSettling else { note = ABTuner.busyNote; return }
        note = nil
        self.mode = mode
        self.chance = chance
        ours = SessionCurves()
        ours.note(c.bands)
        ours.note(preGain: c.preGain)
        c.beginEqSession()
        c.beginUndoStep(mode == .bypass ? "blind check" : "by-ear shaping")
        baseline = c.bands
        baselinePreGain = c.preGain
        sessionGroup = c.eqGroup
        onDevice = baseline
        devicePreGain = baselinePreGain
        ours.note(baseline)
        ours.note(preGain: baselinePreGain)
        values = [:]; summary = ""; resultBands = []
        sameTrials = 0; sameGuesses = 0; skippedTrials = 0; trialsDone = 0
        preferredEQ = 0; preferredFlat = 0; noPreference = 0
        rangeScale = 1

        switch mode {
        case .shape:
            let w = Self.weights(for: baseline)
            weights = w
            let fit = Self.fitted(baseline: baseline, weights: w,
                                  userPreGain: baselinePreGain)
            rangeScale = fit.scale
            sessionPreGain = fit.base
            if fit.scale < 1 {
                note = "The 5K has 12 dB of pre-gain to spend, and matching levels "
                    + "across the full range needs more, so this session explores "
                    + "\(Int((fit.scale * 100).rounded()))% of it."
            }
            let r = ShapeRun(baseline: baseline, weights: w, scale: fit.scale, chance: chance)
            run = r
            trialsTotal = r.trialsTotal
            phase = .running
            c.setByEarSessionActive(true)
            observe(c)
            publish(r)
            presentTrial(c)
        case .trim:
            return
        case .bypass:
            let flat = ShapeRun.flattened(baseline)
            sessionPreGain = min(ABTuner.safePreGain(for: baseline, notAbove: baselinePreGain),
                                 ABTuner.safePreGain(for: flat, notAbove: baselinePreGain))
            run = nil
            weights = [:]
            trialsTotal = Self.bypassTrials
            phase = .running
            c.setByEarSessionActive(true)
            observe(c)
            presentBypassTrial(c)
        }
    }

    func startTrim(_ c: TuneHost, trim: TrimGains, chance: Chance = .real) {
        guard phase == .idle, Self.blocker(c, mode: .trim) == nil,
              Self.trimAudible(trim) else { return }
        guard !c.eqSettling else { note = ABTuner.busyNote; return }
        note = nil
        mode = .trim
        self.chance = chance
        ours = SessionCurves()
        ours.note(c.bands)
        ours.note(preGain: c.preGain)
        c.beginEqSession()
        c.beginUndoStep("trim check")
        baseline = c.userBands
        baselinePreGain = c.userPreGain
        sessionGroup = c.eqGroup
        onDevice = c.bands
        devicePreGain = c.preGain
        ours.note(onDevice)
        ours.note(preGain: devicePreGain)
        ours.note(baseline)
        ours.note(preGain: baselinePreGain)
        frozenTrim = trim.clamped().rounded()
        let solved = ReferenceFollower.solve(
            base: baseline, basePreGain: baselinePreGain,
            reference: baseline, referencePreGain: baselinePreGain,
            trim: frozenTrim, iterations: ReferenceFollower.startIterations)
        trimSide = solved.bands
        values = [:]; summary = ""; resultBands = []
        sameTrials = 0; sameGuesses = 0; skippedTrials = 0; trialsDone = 0
        preferredEQ = 0; preferredFlat = 0; noPreference = 0
        rangeScale = 1
        sessionPreGain = min(ABTuner.safePreGain(for: baseline, notAbove: baselinePreGain),
                             ABTuner.safePreGain(for: trimSide, notAbove: baselinePreGain))
        run = nil
        weights = [:]
        trialsTotal = Self.bypassTrials
        phase = .running
        DebugLog.shared.log("trim blind: start gains=" + Self.gainsText(frozenTrim))
        c.setByEarSessionActive(true)
        observe(c)
        presentTrimTrial(c)
    }

    nonisolated static func gainsText(_ g: TrimGains) -> String {
        String(format: "%+.1f,%+.1f,%+.1f,%+.1f",
               g.bassDb, g.tiltDbPerOctave, g.presenceDb, g.airDb)
    }

    func cancel(_ c: TuneHost) {
        guard phase != .idle else { return }
        if mode == .trim {
            if phase == .running {
                restoreBaseline(c)
                endSession(c)
                DebugLog.shared.log("trim blind: cancelled")
            }
            phase = .idle
            return
        }
        restoreBaseline(c)
        endSession(c)
    }

    private func endSession(_ c: TuneHost) {
        watch?.detach()
        watch = nil
        c.setByEarSessionActive(false)
        phase = .idle
    }

    private func observe(_ c: TuneHost) {
        watch = SessionWatch.attach(c,
                                    readBack: { [weak self, weak c] in
                                        if let c { self?.curveRead(c) }
                                    },
                                    slotChanged: { [weak self, weak c] in
                                        if let c { self?.giveWay(c) }
                                    })
    }

    private func curveRead(_ c: TuneHost) {
        guard phase != .idle, c.byEarSessionActive, c.eqGroup == sessionGroup else { return }
        guard ours.explains(c.bands, preGain: c.preGain) else {
            giveWay(c)
            return
        }
        guard !SessionCurves.same(c.bands, onDevice)
                || !SessionCurves.same(preGain: c.preGain, devicePreGain) else { return }
        let wanted = devicePreGain
        devicePreGain = c.preGain
        if wanted < devicePreGain { writePreGain(wanted, c) }
        for i in 0..<min(c.bandCount, onDevice.count) {
            c.updateBand(i, onDevice[i], persistToFlash: false, recordUndo: false, force: false)
        }
        writePreGain(wanted, c)
    }

    private func giveWay(_ c: TuneHost) {
        guard phase != .idle, c.byEarSessionActive else { return }
        let trimmed = mode == .trim
        endSession(c)
        note = (mode == .shape ? "Shaping" : "Blind check")
            + " stopped \u{2014} \(SessionInterruption.curveReplaced.reason)."
        if trimmed { DebugLog.shared.log("trim blind: cancelled") }
    }

    func abandon(_ c: TuneHost) {
        guard phase == .running, !c.byEarSessionActive else { return }
        let reason = interruption(c) ?? .disconnected
        endSession(c)
        note = (mode == .shape ? "Shaping" : "Blind check")
            + " stopped \u{2014} \(reason.reason)."
        if mode == .trim { DebugLog.shared.log("trim blind: cancelled") }
    }

    private func interruption(_ c: TuneHost) -> SessionInterruption? {
        return ABTuner.interruption(connected: c.isConnectedNow,
                                    compatible: c.isCompatible,
                                    voiceCall: c.isOnVoiceLink,
                                    eqModeChanged: c.eqGroup != sessionGroup)
            ?? (c.byEarSessionActive ? nil : .disconnected)
    }

    private func stillValid(_ c: TuneHost) -> Bool {
        guard let interruption = interruption(c) else { return true }
        if interruption != .eqModeChanged, c.byEarSessionActive { restoreBaseline(c) }
        endSession(c)
        note = (mode == .shape ? "Shaping" : "Blind check")
            + " stopped — \(interruption.reason)."
        if mode == .trim { DebugLog.shared.log("trim blind: cancelled") }
        return false
    }

    func toggleSide(_ c: TuneHost) {
        guard phase == .running, stillValid(c) else { return }
        showingA.toggle()
        pushSide(c)
    }

    func choose(preferA: Bool, _ c: TuneHost) {
        answer(preferA ? .preferA : .preferB, c)
    }

    func noDifference(_ c: TuneHost) { answer(.same, c) }

    private func answer(_ answer: ShapeRun.Answer, _ c: TuneHost) {
        guard phase == .running, stillValid(c) else { return }
        switch mode {
        case .shape:
            guard var r = run else { return }
            r.answer(answer)
            run = r
            publish(r)
            if r.finished { finishShape(c) } else { presentTrial(c) }
        case .trim:
            let trimmedWon = (answer == .preferA) == eqIsA
            switch answer {
            case .same: noPreference += 1
            case .preferA, .preferB:
                if trimmedWon { preferredEQ += 1 } else { preferredFlat += 1 }
            }
            DebugLog.shared.log("trim blind: answer trial \(trialsDone + 1) "
                + (answer == .same ? "same" : (trimmedWon ? "trimmed" : "base")))
            trialsDone += 1
            if trialsDone >= Self.bypassTrials { finishTrim(c) }
            else { presentTrimTrial(c) }
        case .bypass:
            switch answer {
            case .same: noPreference += 1
            case .preferA: if eqIsA { preferredEQ += 1 } else { preferredFlat += 1 }
            case .preferB: if eqIsA { preferredFlat += 1 } else { preferredEQ += 1 }
            }
            trialsDone += 1
            if trialsDone >= Self.bypassTrials { finishBypass(c) }
            else { presentBypassTrial(c) }
        }
    }

    private func publish(_ r: ShapeRun) {
        values = r.values
        summary = r.summary
        trialsDone = r.trialsDone
        sameTrials = r.sameTrials
        sameGuesses = r.sameGuesses
        skippedTrials = r.skipped
    }

    private func presentTrial(_ c: TuneHost) {
        guard let r = run, let trial = r.trial else { return }
        if let axis = trial.axis {
            isConsistencyCheck = false
            currentTitle = axis.label
            currentDetail = "\(axis.detail) · round \(trial.round) of \(ShapeRun.rounds)"
        } else {
            isConsistencyCheck = true
            currentTitle = "Consistency check"
            currentDetail = "these two may be identical"
        }
        present(trial.a, trial.b, c)
    }

    private func presentBypassTrial(_ c: TuneHost) {
        isConsistencyCheck = false
        currentTitle = "Your EQ, or none"
        currentDetail = "trial \(trialsDone + 1) of \(Self.bypassTrials)"
        eqIsA = chance.coin()
        let flat = ShapeRun.flattened(baseline)
        present(eqIsA ? baseline : flat, eqIsA ? flat : baseline, c)
    }

    private func presentTrimTrial(_ c: TuneHost) {
        isConsistencyCheck = false
        currentTitle = "Auto-trim, or not"
        currentDetail = "trial \(trialsDone + 1) of \(Self.bypassTrials)"
        eqIsA = chance.coin()
        DebugLog.shared.log("trim blind: trial \(trialsDone + 1)")
        present(eqIsA ? trimSide : baseline, eqIsA ? baseline : trimSide, c)
    }

    private func present(_ a: [QxEqBandValue], _ b: [QxEqBandValue], _ c: TuneHost) {
        curveA = a
        curveB = b
        let matched = LevelMatch.matchedPreGains(a, b, base: sessionPreGain)
        preGainA = matched.a
        preGainB = matched.b
        showingA = true
        pushSide(c)
    }

    private func pushSide(_ c: TuneHost) {
        push(showingA ? curveA : curveB, preGain: showingA ? preGainA : preGainB, c)
    }

    private func push(_ bands: [QxEqBandValue], preGain: Double, _ c: TuneHost) {
        if preGain < devicePreGain {
            writePreGain(preGain, c)
            write(bands, c)
        } else {
            write(bands, c)
            writePreGain(preGain, c)
        }
    }

    private func writePreGain(_ db: Double, _ c: TuneHost) {
        guard abs(db - devicePreGain) >= 0.05 else { return }
        c.setPreGain(db, persistToFlash: false, recordUndo: false, force: false)
        devicePreGain = db
        ours.note(preGain: db)
    }

    nonisolated static func changedIndices(from before: [QxEqBandValue],
                                           to after: [QxEqBandValue],
                                           limit: Int) -> [Int] {
        (0..<min(limit, after.count)).filter { i in
            i >= before.count || before[i] != after[i]
        }
    }

    private func write(_ bands: [QxEqBandValue], _ c: TuneHost) {
        for i in Self.changedIndices(from: onDevice, to: bands, limit: c.bandCount) {
            c.updateBand(i, bands[i], persistToFlash: false, recordUndo: false, force: false)
        }
        onDevice = bands
        ours.note(bands)
    }

    private func restoreBaseline(_ c: TuneHost) {
        guard c.byEarSessionActive, c.eqGroup == sessionGroup else { return }
        push(baseline, preGain: baselinePreGain, c)
    }

    private func finishShape(_ c: TuneHost) {
        guard let r = run else { return }
        resultBands = ShapeRun.curve(baseline: baseline, weights: weights, values: r.values)
        curveA = resultBands
        curveB = resultBands
        let matched = LevelMatch.matchedPreGains(resultBands, baseline, base: sessionPreGain)
        preGainA = matched.a
        preGainB = matched.a
        showingA = true
        pushSide(c)
        phase = .finished
    }

    private func finishTrim(_ c: TuneHost) {
        restoreBaseline(c)
        endSession(c)
        phase = .finished
        DebugLog.shared.log("trim blind: finished " + Self.outcomeText(bypassOutcome))
    }

    nonisolated static func outcomeText(_ outcome: BypassOutcome) -> String {
        switch outcome {
        case .preferredEQ(let k): return "trimmed \(k)"
        case .preferredFlat(let k): return "base \(k)"
        case .noneSurvived(let eq, let flat, let same):
            return "none trimmed=\(eq) base=\(flat) same=\(same)"
        }
    }

    private func finishBypass(_ c: TuneHost) {
        restoreBaseline(c)
        phase = .finished
    }

    enum Verdict: Equatable {
        case unreliable
        case nothingAudible
        case usable
    }

    var verdict: Verdict {
        guard let r = run else { return .nothingAudible }
        if r.consistencyPoor { return .unreliable }
        if r.nothingAudible { return .nothingAudible }
        return .usable
    }

    enum BypassOutcome: Equatable {
        case preferredEQ(Int)
        case preferredFlat(Int)
        case noneSurvived(eq: Int, flat: Int, same: Int)
    }

    var bypassOutcome: BypassOutcome {
        if preferredEQ >= Self.bypassClearMajority { return .preferredEQ(preferredEQ) }
        if preferredFlat >= Self.bypassClearMajority { return .preferredFlat(preferredFlat) }
        return .noneSurvived(eq: preferredEQ, flat: preferredFlat, same: noPreference)
    }

    var maxMovement: Double { ABTuner.movement(from: baseline, to: resultBands) }

    func keepResult(_ c: TuneHost) {
        guard mode == .shape, phase == .finished, verdict == .usable,
              !resultBands.isEmpty, stillValid(c) else { return }
        write(resultBands, c)
        c.setPreGain(ABTuner.safePreGain(for: resultBands, notAbove: baselinePreGain),
                     persistToFlash: true, recordUndo: false, force: true)
        endSession(c)
        c.keptSessionResult()
    }

    func discardResult(_ c: TuneHost) {
        guard phase == .finished else { return }
        if mode == .trim {
            phase = .idle
            return
        }
        restoreBaseline(c)
        endSession(c)
    }

    #if DEBUG
    static func previewBaseline() -> [QxEqBandValue] {
        let gains: [Double] = [4.5, 2.0, -1.5, -0.5, 1.0, -2.0, 2.5, -1.0, 3.0, -2.5]
        return zip(QxEq.defaultFreqs, gains).map {
            QxEqBandValue(filter: .peak, freq: $0, gain: $1, q: 1.0)
        }
    }

    static func previewShape(_ answering: (ShapeRun.Trial) -> ShapeRun.Answer) -> BlindTuner {
        let tuner = BlindTuner()
        let baseline = previewBaseline()
        let weights = weights(for: baseline)
        var r = ShapeRun(baseline: baseline, weights: weights, chance: .seeded(0x5EED))
        while let trial = r.trial { r.answer(answering(trial)) }
        tuner.mode = .shape
        tuner.baseline = baseline
        tuner.weights = weights
        tuner.run = r
        tuner.trialsTotal = r.trialsTotal
        tuner.publish(r)
        tuner.resultBands = ShapeRun.curve(baseline: baseline, weights: weights,
                                           values: r.values)
        tuner.phase = .finished
        return tuner
    }

    static func previewTrimIdle() -> BlindTuner {
        let tuner = BlindTuner()
        tuner.mode = .trim
        return tuner
    }

    static func previewTrim(trimmed: Int, base: Int, same: Int) -> BlindTuner {
        let tuner = BlindTuner()
        tuner.mode = .trim
        tuner.baseline = previewBaseline()
        tuner.trialsTotal = bypassTrials
        tuner.trialsDone = bypassTrials
        tuner.preferredEQ = trimmed
        tuner.preferredFlat = base
        tuner.noPreference = same
        tuner.phase = .finished
        return tuner
    }

    static func previewBypass(eq: Int, flat: Int, same: Int) -> BlindTuner {
        let tuner = BlindTuner()
        tuner.mode = .bypass
        tuner.baseline = previewBaseline()
        tuner.trialsTotal = bypassTrials
        tuner.trialsDone = bypassTrials
        tuner.preferredEQ = eq
        tuner.preferredFlat = flat
        tuner.noPreference = same
        tuner.phase = .finished
        return tuner
    }
    #endif
}
