import Foundation

enum SessionInterruption: Equatable {
    case disconnected
    case unsupported
    case voiceCall
    case eqModeChanged
    case playerStopped
    case outputChanged
    case curveReplaced

    var reason: String {
        switch self {
        case .disconnected: return "the 5K disconnected"
        case .unsupported: return "the device stopped accepting EQ writes"
        case .voiceCall: return "the link dropped to hands-free (voice) mode"
        case .eqModeChanged: return "the device changed EQ mode"
        case .playerStopped: return "the tone player stopped"
        case .outputChanged: return "sound moved to another output device"
        case .curveReplaced: return "another curve arrived from the 5K and was left as it is"
        }
    }
}

@MainActor
final class ABTuner: ObservableObject {
    struct Macro {
        let name: String
        let detail: String
        let shape: [Double]
        let range: Double
    }

    static let macros: [Macro] = [
        Macro(name: "Bass", detail: "31–250 Hz",
              shape: [1.0, 1.0, 0.8, 0.4, 0, 0, 0, 0, 0, 0], range: 6),
        Macro(name: "Warmth", detail: "125–1k Hz",
              shape: [0, 0, 0.3, 1.0, 0.7, 0.2, 0, 0, 0, 0], range: 4),
        Macro(name: "Presence", detail: "500–4k Hz",
              shape: [0, 0, 0, 0, 0.2, 0.6, 1.0, 0.6, 0.1, 0], range: 4),
        Macro(name: "Treble", detail: "2k–16k Hz",
              shape: [0, 0, 0, 0, 0, 0, 0.3, 0.7, 1.0, 1.0], range: 6),
    ]

    static let rounds = 4
    static let tiltCap = 6.0
    static var trialsPerRound: Int { macros.count + 1 }

    enum Phase: Equatable { case idle, running, finished }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var showingA = true
    @Published private(set) var round = 1
    @Published private(set) var currentMacro = ""
    @Published private(set) var currentDetail = ""
    @Published private(set) var isConsistencyCheck = false
    @Published private(set) var trialsDone = 0
    @Published private(set) var trialsTotal = 0
    @Published private(set) var values: [String: Double] = [:]
    @Published private(set) var resultBands: [QxEqBandValue] = []
    @Published private(set) var sameTrials = 0
    @Published private(set) var sameGuesses = 0
    @Published private(set) var inaudible: Set<String> = []
    @Published private(set) var note: String?

    private var baseline: [QxEqBandValue] = []
    private var baselinePreGain: Double = 0
    private var sessionPreGain: Double = 0
    private var sessionGroup: QxEqGroup = .user

    private var steps: [String: Double] = [:]
    private var indifferent: [String: Int] = [:]
    private var queue: [String?] = []
    private var curveA: [QxEqBandValue] = []
    private var curveB: [QxEqBandValue] = []
    private var preGainA: Double = 0
    private var preGainB: Double = 0
    private var devicePreGain: Double = 0
    private var onDevice: [QxEqBandValue] = []
    private var ours = SessionCurves()
    private var watch: SessionWatch?
    private var highIsA = true
    private var chance: Chance = .real

    enum Blocker: Equatable {
        case notConnected
        case unsupported
        case voiceCall
        case noGainBand
        case eqOff

        var message: String {
            switch self {
            case .notConnected: return "Connect the 5K first."
            case .unsupported: return "This device isn't supported, so nothing can be written."
            case .voiceCall:
                return "The link is in hands-free (voice) mode at 16 kHz. "
                    + "Audio quality is too low to judge — close whatever is using the microphone."
            case .eqOff:
                return "The EQ is switched off, so both sides would be the same sound. "
                    + "Switch it on first."
            case .noGainBand:
                return "Every band is switched off or a pass filter, so both options "
                    + "would be the same sound. Add a peak or shelf band first."
            }
        }
    }

    static func blocker(_ c: TuneHost) -> Blocker? {
        guard c.isConnectedNow else { return .notConnected }
        guard c.isCompatible else { return .unsupported }
        if c.isOnVoiceLink { return .voiceCall }
        guard c.eqEnabled else { return .eqOff }
        guard c.bands.prefix(c.bandCount).contains(where: { $0.filter.rendersGain }) else {
            return .noGainBand
        }
        return nil
    }

    nonisolated static func interruption(connected: Bool, compatible: Bool,
                                         voiceCall: Bool,
                                         eqModeChanged: Bool) -> SessionInterruption? {
        if !connected { return .disconnected }
        if !compatible { return .unsupported }
        if voiceCall { return .voiceCall }
        if eqModeChanged { return .eqModeChanged }
        return nil
    }

    private func interruption(_ c: TuneHost) -> SessionInterruption? {
        return Self.interruption(connected: c.isConnectedNow,
                                 compatible: c.isCompatible,
                                 voiceCall: c.isOnVoiceLink,
                                 eqModeChanged: c.eqGroup != sessionGroup)
            ?? (c.byEarSessionActive ? nil : .disconnected)
    }

    private func stillValid(_ c: TuneHost) -> Bool {
        guard let interruption = interruption(c) else { return true }
        if interruption != .eqModeChanged, c.byEarSessionActive { restoreBaseline(c) }
        endSession(c)
        note = "Comparison stopped — \(interruption.reason)."
        return false
    }

    nonisolated static func safePreGain(for bands: [QxEqBandValue],
                                        notAbove userPreGain: Double,
                                        plusBoost: Double = 0) -> Double {
        let peak = EQHeadroom.peakBoost(of: bands) + plusBoost
        return EQHeadroom.clamp(min(userPreGain, -max(0, peak)))
    }

    nonisolated static let busyNote = "The 5K is busy \u{2014} try again in a moment."

    func start(_ c: TuneHost, chance: Chance = .real) {
        guard Self.blocker(c) == nil, phase == .idle else { return }
        guard !c.eqSettling else { note = Self.busyNote; return }

        note = nil
        self.chance = chance
        ours = SessionCurves()
        ours.note(c.bands)
        ours.note(preGain: c.preGain)
        c.beginEqSession()
        c.beginUndoStep("by-ear tuning")
        baseline = c.bands
        baselinePreGain = c.preGain
        sessionGroup = c.eqGroup
        values = Dictionary(uniqueKeysWithValues: Self.macros.map { ($0.name, 0.0) })
        steps = Dictionary(uniqueKeysWithValues: Self.macros.map { ($0.name, $0.range) })
        sameTrials = 0; sameGuesses = 0; trialsDone = 0; round = 1
        inaudible = []
        indifferent = Dictionary(uniqueKeysWithValues: Self.macros.map { ($0.name, 0) })

        sessionPreGain = Self.safePreGain(for: baseline,
                                          notAbove: baselinePreGain,
                                          plusBoost: Self.tiltCap)

        queue = []
        for _ in 1...Self.rounds {
            var block: [String?] = Self.macros.map { $0.name }
            block.insert(nil, at: chance.index(block.count))
            queue.append(contentsOf: block)
        }
        trialsTotal = queue.count

        devicePreGain = baselinePreGain
        onDevice = baseline
        ours.note(baseline)
        ours.note(preGain: baselinePreGain)
        c.setByEarSessionActive(true)
        watch = SessionWatch.attach(c,
                                    readBack: { [weak self, weak c] in
                                        if let c { self?.curveRead(c) }
                                    },
                                    slotChanged: { [weak self, weak c] in
                                        if let c { self?.giveWay(c) }
                                    })
        phase = .running
        nextTrial(c)
    }

    func cancel(_ c: TuneHost) {
        restoreBaseline(c)
        endSession(c)
    }

    private func endSession(_ c: TuneHost) {
        watch?.detach()
        watch = nil
        c.setByEarSessionActive(false)
        phase = .idle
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
        push(onDevice, preGain: wanted, to: c)
    }

    private func giveWay(_ c: TuneHost) {
        guard phase != .idle, c.byEarSessionActive else { return }
        endSession(c)
        note = "Comparison stopped \u{2014} \(SessionInterruption.curveReplaced.reason)."
    }

    func abandon(_ c: TuneHost) {
        guard phase == .running, !c.byEarSessionActive else { return }
        let reason = interruption(c) ?? .disconnected
        endSession(c)
        note = "Comparison stopped \u{2014} \(reason.reason)."
    }

    func toggleSide(_ c: TuneHost) {
        guard phase == .running, stillValid(c) else { return }
        showingA.toggle()
        pushSide(c)
    }

    func noDifference(_ c: TuneHost) {
        guard phase == .running, stillValid(c) else { return }
        if isConsistencyCheck {
            sameTrials += 1
        } else if let name = currentMacroName,
                  let m = Self.macros.first(where: { $0.name == name }) {
            let step = steps[name] ?? m.range
            if step >= m.range / 2 { indifferent[name, default: 0] += 1 }
            steps[name] = step / 2
        }
        trialsDone += 1
        nextTrial(c)
    }

    func choose(preferA: Bool, _ c: TuneHost) {
        guard phase == .running, stillValid(c) else { return }
        let preferredHigh = (preferA == highIsA)

        if isConsistencyCheck {
            sameTrials += 1
            sameGuesses += 1
        } else if let name = currentMacroName, let m = Self.macros.first(where: { $0.name == name }) {
            let step = steps[name] ?? m.range
            let centre = values[name] ?? 0
            let low = max(centre - step / 2, -m.range)
            let high = min(centre + step / 2, m.range)
            values[name] = preferredHigh ? high : low
            steps[name] = step / 2
        }

        trialsDone += 1
        nextTrial(c)
    }

    private var currentMacroName: String?

    private func nextTrial(_ c: TuneHost) {
        guard !queue.isEmpty else { finish(c); return }
        let entry = queue.removeFirst()
        round = min(Self.rounds, trialsDone / max(1, Self.trialsPerRound) + 1)

        if let name = entry, let m = Self.macros.first(where: { $0.name == name }) {
            isConsistencyCheck = false
            currentMacroName = name
            currentMacro = m.name
            currentDetail = m.detail
            let step = steps[name] ?? m.range
            let centre = values[name] ?? 0
            var lowV = values, highV = values
            lowV[name] = max(centre - step / 2, -m.range)
            highV[name] = min(centre + step / 2, m.range)
            let lowCurve = curve(lowV)
            let highCurve = curve(highV)
            highIsA = chance.coin()
            curveA = highIsA ? highCurve : lowCurve
            curveB = highIsA ? lowCurve : highCurve
        } else {
            isConsistencyCheck = true
            currentMacroName = nil
            currentMacro = "Consistency check"
            currentDetail = "these two may be identical"
            let same = curve(values)
            curveA = same; curveB = same
            highIsA = chance.coin()
        }

        let matched = LevelMatch.matchedPreGains(curveA, curveB, base: sessionPreGain)
        preGainA = matched.a
        preGainB = matched.b
        showingA = true
        pushSide(c)
    }

    private func finish(_ c: TuneHost) {
        for m in Self.macros where (indifferent[m.name] ?? 0) >= 2 {
            values[m.name] = 0
            inaudible.insert(m.name)
        }
        resultBands = curve(values)
        curveA = resultBands
        curveB = resultBands
        let matched = LevelMatch.matchedPreGains(resultBands, baseline, base: sessionPreGain)
        preGainA = matched.a
        preGainB = matched.a
        showingA = true
        pushSide(c)
        phase = .finished
    }

    var displayValues: [String: Double] {
        let vs = Self.macros.map { values[$0.name] ?? 0 }
        let mean = vs.reduce(0, +) / Double(max(1, vs.count))
        return Dictionary(uniqueKeysWithValues: Self.macros.map {
            ($0.name, (values[$0.name] ?? 0) - mean)
        })
    }

    var maxMovement: Double { Self.movement(from: baseline, to: resultBands) }

    nonisolated static func movement(from baseline: [QxEqBandValue],
                                     to result: [QxEqBandValue]) -> Double {
        zip(baseline, result).map { abs($1.gain - $0.gain) }.max() ?? 0
    }

    nonisolated static let minChecksToJudge = 3

    var consistencyPoor: Bool {
        Self.consistencyPoor(guesses: sameGuesses, of: sameTrials)
    }

    nonisolated static func consistencyPoor(guesses: Int, of trials: Int) -> Bool {
        trials >= minChecksToJudge && guesses * 2 > trials
    }

    func keepResult(_ c: TuneHost) {
        guard phase == .finished, !resultBands.isEmpty, stillValid(c) else { return }
        c.setPreGain(Self.safePreGain(for: resultBands, notAbove: baselinePreGain),
                     persistToFlash: true, recordUndo: false, force: true)
        endSession(c)
        c.keptSessionResult()
    }

    func discardResult(_ c: TuneHost) {
        guard phase == .finished else { return }
        restoreBaseline(c)
        endSession(c)
    }

    private func restoreBaseline(_ c: TuneHost) {
        guard c.byEarSessionActive, c.eqGroup == sessionGroup else { return }
        push(baseline, preGain: baselinePreGain, to: c)
    }

    nonisolated static func weight(_ shape: [Double], atHz hz: Int) -> Double {
        let table = QxEq.defaultFreqs
        guard let lowest = table.first, let highest = table.last,
              shape.count == table.count else { return 0 }
        if hz <= lowest { return shape[0] }
        if hz >= highest { return shape[shape.count - 1] }
        for i in 1..<table.count where hz <= table[i] {
            let lo = Double(table[i - 1]), hi = Double(table[i])
            let t = (log10(Double(hz)) - log10(lo)) / (log10(hi) - log10(lo))
            return shape[i - 1] + t * (shape[i] - shape[i - 1])
        }
        return shape[shape.count - 1]
    }

    private func curve(_ v: [String: Double]) -> [QxEqBandValue] {
        let count = baseline.count
        guard count > 0 else { return [] }
        let eligible = (0..<count).filter { baseline[$0].filter.rendersGain }
        guard !eligible.isEmpty else { return baseline }
        var tilt = [Double](repeating: 0, count: count)
        for m in Self.macros {
            let amount = v[m.name] ?? 0
            guard amount != 0 else { continue }
            for i in eligible {
                tilt[i] += amount * Self.weight(m.shape, atHz: baseline[i].freq)
            }
        }
        let mean = eligible.map { tilt[$0] }.reduce(0, +) / Double(eligible.count)
        var out = baseline
        for i in eligible {
            let shaped = min(max(tilt[i] - mean, -Self.tiltCap), Self.tiltCap)
            out[i].gain = min(max(baseline[i].gain + shaped, -12), 12)
        }
        return out
    }

    private func apply(_ bands: [QxEqBandValue], to c: TuneHost) {
        onDevice = bands
        ours.note(bands)
        for (i, b) in bands.enumerated() where i < c.bandCount {
            c.updateBand(i, b, persistToFlash: false, recordUndo: false, force: false)
        }
    }

    private func pushSide(_ c: TuneHost) {
        push(showingA ? curveA : curveB,
             preGain: showingA ? preGainA : preGainB, to: c)
    }

    private func push(_ bands: [QxEqBandValue], preGain: Double,
                      to c: TuneHost) {
        if preGain < devicePreGain {
            writePreGain(preGain, to: c)
            apply(bands, to: c)
        } else {
            apply(bands, to: c)
            writePreGain(preGain, to: c)
        }
    }

    private func writePreGain(_ db: Double, to c: TuneHost) {
        guard abs(db - devicePreGain) >= 0.05 else { return }
        c.setPreGain(db, persistToFlash: false, recordUndo: false, force: false)
        devicePreGain = db
        ours.note(preGain: db)
    }
}
