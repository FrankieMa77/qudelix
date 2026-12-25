import SwiftUI

struct LevelReadings: View {
    @Binding var part: Int
    @EnvironmentObject private var stageState: StageState

    private static let calibrationHelp = "Shifts the estimate for headphones that play louder or quieter than the typical "
        + "sensitivity it assumes. Kept per output device."
    private static let nudge = "Reads loud or quiet? Nudge it"

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Live(readings: stageState.readings) { outputReading($0.currentLevelDb) }
                Spacer(minLength: 8)
                Live(readings: stageState.readings) { earReading($0.earLevel) }
            }
            .frame(height: 44)
            Live(readings: stageState.readings) { values in
                BlockMeter(level: stageState.engine.isRunning ? values.currentLevelDb : nil,
                           mark: StagePolicy.loudThresholdDb, count: 41, block: CGSize(width: 8, height: 12))
            }
            if part == 2 { correction }
        }
    }

    private func outputReading(_ level: Double?) -> some View {
        let number: String, unit: String, spoken: String
        if stageState.engine.isRunning {
            if let level {
                (number, unit, spoken) = (Num.plain(level, 0), "DBFS", Num.plain(level, 0) + " dBFS")
            } else {
                (number, unit, spoken) = ("–", "SILENT", "silent")
            }
        } else if stageState.engineFailure != nil || stageState.callActive {
            (number, unit, spoken) = ("–", "NOT RUNNING", "not running")
        } else {
            (number, unit, spoken) = ("–", "OFF", "off")
        }
        return reading(number, unit)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Output level"))
            .accessibilityValue(Text(verbatim: spoken))
            .frame(width: 180, height: 44, alignment: .leading)
    }

    private func earReading(_ estimate: EarLevelEstimate) -> some View {
        let number: String, unit: String, spoken: String
        switch stageState.engine.isRunning ? estimate : .unavailable {
        case .estimated(let db):
            (number, unit, spoken) = (String(format: "~%.0f", db), "EST. DB AT EAR", String(format: "~%.0f dB (estimate)", db))
        case .tooQuiet:
            (number, unit, spoken) = ("–", "TOO QUIET TO TELL", "too quiet to estimate")
        case .unavailable:
            (number, unit, spoken) = ("–", "NO ESTIMATE", "—")
        }
        let isOpen = part == 2
        return Button { part = isOpen ? 0 : 2 } label: {
            reading(number, unit + (isOpen ? " ▴" : " ▾"))
                .contentShape(Rectangle())
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("Estimated level at ear"))
                .accessibilityValue(Text(verbatim: spoken))
        }
        .buttonStyle(.bare)
        .help(Self.nudge)
        .frame(width: 216, height: 44, alignment: .trailing)
    }

    private func reading(_ number: String, _ unit: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(verbatim: number).font(Face.readout)
            Text(verbatim: unit).font(Face.label).foregroundStyle(Tone.muted)
        }
        .lineLimit(1)
        .fixedSize()
    }

    private func disclaimer(_ anchor: EarVolumeAnchor?) -> String {
        let tap = " — taken before the loudness shelf."
        switch anchor {
        case .qudelix:
            return "An estimate, not a measurement: the 5K's volume setting "
                + "and a typical headphone's sensitivity, not this pair" + tap
        case .system:
            return "An estimate, not a measurement: your Mac's volume for "
                + "this output and a typical headphone's sensitivity, not "
                + "this pair" + tap
        case nil:
            return "An estimate, not a measurement. It needs a volume reading "
                + "to anchor it, and this output offers none this app can read."
        }
    }

    private var correction: some View {
        let uid = stageState.outputUID
        return VStack(alignment: .leading, spacing: 4) {
            Live(readings: stageState.readings) { values in
                Text(verbatim: disclaimer(values.earAnchor))
                    .font(Face.note)
                    .foregroundStyle(Tone.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(verbatim: Self.nudge)
                .font(Face.caption)
                .foregroundStyle(Tone.secondary)
            HStack(spacing: 8) {
                SliderRow(title: "Ear level calibration", value: Binding(
                    get: { stageState.earCalibrationDb },
                    set: { stageState.setEarCalibration($0, editedFor: uid) }),
                    range: EarLevel.calibrationRange, step: 1, origin: EarLevel.defaultCalibrationDb,
                    reset: EarLevel.defaultCalibrationDb, unit: "dB", labelWidth: 0, valueWidth: 64,
                    help: Self.calibrationHelp,
                    format: { Num.signed($0 - EarLevel.defaultCalibrationDb, 0) })
                    .padding(.leading, -10)
                if stageState.earCalibrationDb != EarLevel.defaultCalibrationDb {
                    BlockButton("Reset", height: 20) {
                        stageState.setEarCalibration(EarLevel.defaultCalibrationDb, editedFor: uid)
                    }
                    .help("Back to the typical-headphone assumption for this output.")
                }
            }
        }
        .padding(.top, 4)
    }
}

struct LevelDetection: View {
    @EnvironmentObject private var stageState: StageState
    @EnvironmentObject private var automation: EqAutomation
    @Environment(\.inksDrained) private var drained
    @State private var rates: [Double] = []

    private enum Mode: Hashable { case off, detect, match }

    private static let detectHelp = "Measures the audio itself: lossy codecs cut the high frequencies at telltale points, "
        + "lossless extends to the edge. Works with any player — it doesn't ask, it listens. Evidence, not proof: a lossless "
        + "file made from a lossy source keeps the cutoff, and quiet material can't be judged."
    private static let matchHelp = "Auto-match USB rate: Lossless detected → 44.1 kHz (the bit-perfect path). Lossy → back to "
        + "the rate you last picked yourself. Content proven beyond the 44.1 family → 96 kHz. Switches only after the verdict "
        + "holds for 10 seconds, and never while Soundstage is on (it resamples anyway)."
    private static let balanceHelp = "Long-term tonal balance of what's playing, relative to pink noise (equal energy per "
        + "octave), averaged over about 30 s. Auto-trim steers toward your usual balance, learned over about 30 minutes of "
        + "listening."

    var body: some View {
        let device = stageState.qudelixUsbOutput
        let status = RateStatus.make(facts(current: device?.sampleRate ?? 0))
        return VStack(alignment: .leading, spacing: 3) {
            header
            Segment("Detect stream quality", selection: Binding(get: { mode }, set: { choose($0) }),
                    items: [(Mode.off, "Off"), (Mode.detect, "Detect only"), (Mode.match, "Match rate")], height: 28)
                .help(Self.detectHelp + " " + Self.matchHelp)
            RegionStrip(cutoffHz: status.cutoffHz, height: 12, named: false)
                .environment(\.inksDrained, drained || !hasVerdict)
            Text(verbatim: device == nil ? "" : status.sentence.prefix(1).uppercased() + status.sentence.dropFirst())
                .font(Face.caption)
                .foregroundStyle(Tone.secondary)
                .lineLimit(2)
                .frame(maxWidth: .infinity, minHeight: 30, maxHeight: 30, alignment: .topLeading)
            Live(readings: stageState.readings) { balanceRow($0.balance) }
        }
        .onAppear { readRates() }
        .onChange(of: stageState.qudelixUsbOutput?.id) { readRates() }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text(verbatim: "DETECT STREAM QUALITY").font(Face.label).foregroundStyle(Tone.muted).fixedSize()
                .accessibilityLabel(Text("Detect stream quality"))
            Rectangle().fill(Tone.rule).frame(height: 1)
            if stageState.detectQuality {
                Text(verbatim: verdictText).font(Face.note).foregroundStyle(Tone.muted).lineLimit(1)
                    .layoutPriority(1)
                    .help(verdictText)
            }
        }
        .frame(height: 18)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var mode: Mode {
        if !stageState.detectQuality { return .off }
        return stageState.qualityMasterOn ? .match : .detect
    }

    private func choose(_ mode: Mode) {
        switch mode {
        case .off:
            stageState.setQualityMaster(false)
        case .detect:
            stageState.setAutoRate(false)
            stageState.setDetectQuality(true)
        case .match:
            stageState.setQualityMaster(true)
        }
    }

    private func readRates() {
        rates = stageState.qudelixUsbOutput.map { AudioOutputs.availableNominalRates($0.id) } ?? []
    }

    private func facts(current: Double) -> RateStatus.Facts {
        RateStatus.Facts(
            detectQuality: stageState.detectQuality,
            autoRate: stageState.autoRate,
            callActive: stageState.callActive,
            failureSummary: stageState.engineFailure?.summary,
            running: stageState.engine.isRunning,
            stageEnabled: stageState.stage.enabled,
            verdict: stageState.qualityVerdict,
            availableRates: rates,
            manualRate: stageState.manualRate,
            currentRate: current,
            autoSetRate: stageState.autoSetRate)
    }

    private var hasVerdict: Bool {
        guard stageState.detectQuality, stageState.engine.isRunning else { return false }
        switch stageState.qualityVerdict {
        case nil, .tooQuiet, .noTreble, .natural: return false
        case .lossy, .lossyHigh, .losslessLike, .hiRes: return true
        }
    }

    private var verdictText: String {
        guard stageState.engine.isRunning else {
            return stageState.engineFailure == nil ? "engine off" : "engine didn't start"
        }
        switch stageState.qualityVerdict {
        case nil: return "listening…"
        case .tooQuiet: return "too quiet to judge"
        case .noTreble: return "no treble to judge"
        case .lossy(let khz):
            return String(format: "lossy (cuts at %.1f kHz)", khz)
        case .lossyHigh(let khz):
            return String(format: "lossy, high bitrate (%.1f kHz)", khz)
        case .losslessLike(let khz):
            return String(format: "consistent with lossless (%.1f kHz)", khz)
        case .hiRes(let khz):
            return String(format: "hi-res content (%.1f kHz)", khz)
        case .natural(let khz):
            return String(format: "rolls off naturally (%.1f kHz) — can't judge", khz)
        }
    }

    private func balanceRow(_ balance: BalanceFeatures?) -> some View {
        let running = stageState.detectQuality && stageState.engine.isRunning
        let value = running ? AutomationReadout.balanceText(balance) : "–"
        let baseline = AutomationReadout.baselineText(automation.baseline)
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(verbatim: "TONAL BALANCE").font(Face.label).foregroundStyle(Tone.muted)
                .lineLimit(1).frame(width: 106, alignment: .leading)
            Text(verbatim: value).font(Face.note).lineLimit(1)
                .frame(width: 294, alignment: .leading)
        }
        .frame(height: 18)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Tonal balance"))
        .accessibilityValue(Text(verbatim: "\(value), \(baseline)"))
        .help("\(baseline). \(Self.balanceHelp)")
    }
}

struct LevelProtection: View {
    @EnvironmentObject private var stageState: StageState

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionHeader(title: "Protection").padding(.bottom, 3)
            Live(readings: stageState.readings) { limiterRow($0.limiterGainReductionDb) }
            Live(readings: stageState.readings) { loudnessRow($0.loudnessShelfDb) }
            Live(readings: stageState.readings) { bassRow($0.bassGuardGainReductionDb, boost: $0.bassGuardBoostDb) }
        }
    }

    private var inserted: Bool {
        stageState.stage.enabled && stageState.engine.isRunning && stageState.engine.mode == .insert
    }

    private func idleWord(_ on: Bool) -> String? {
        if !inserted { return "Not running" }
        return on ? nil : "Off"
    }

    private func limiterRow(_ reduction: Double) -> some View {
        let idle = idleWord(stageState.stage.limiterValue)
        return row("True-peak limiter",
                   idle ?? (reduction > 0.1 ? String(format: "\u{2212}%.1f dB", reduction) : "idle"),
                   idle == nil ? "holding \u{2212}1 dBTP" : "",
                   help: "How far the limiter is pulling the Soundstage\u{2019}s output down this second to hold \u{2212}1 dBTP.")
    }

    private func loudnessRow(_ shelf: Double) -> some View {
        let idle = idleWord(stageState.stage.loudnessValue)
        return row("Loudness",
                   idle ?? (shelf > 0.05 ? String(format: "+%.1f dB bass", shelf) : "flat"),
                   idle == nil ? "treble at a third" : "",
                   help: "How much bass the compensation is adding this second, from the estimate below. Treble rides along "
                    + "at a third of it.")
    }

    private func bassRow(_ reduction: Double, boost: Double) -> some View {
        var idle = idleWord(stageState.stage.bassGuardValue)
        if idle == nil, boost <= StagePolicy.bassGuardInertDb { idle = "Nothing to guard" }
        return row("Bass guard",
                   idle ?? LevelView.bassGuardReading(reduction: reduction, boost: boost),
                   idle == nil ? "before the 5K\u{2019}s boost" : "",
                   help: "How much of the bass the 5K is about to add this app is holding back right now, so the loudest "
                    + "passages don\u{2019}t reach the driver with the whole boost on them.")
    }

    private func row(_ name: String, _ value: String, _ note: String, help: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(verbatim: name.uppercased()).font(Face.label).foregroundStyle(Tone.muted)
                .lineLimit(1).frame(width: 122, alignment: .leading)
            Text(verbatim: value).font(Face.data).lineLimit(1).frame(width: 112, alignment: .leading)
            Text(verbatim: note).font(Face.note).foregroundStyle(Tone.muted).lineLimit(1)
                .frame(width: 158, alignment: .trailing)
        }
        .frame(height: 18)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: name))
        .accessibilityValue(Text(verbatim: note.isEmpty ? value : "\(value), \(note)"))
        .help(help)
    }
}
