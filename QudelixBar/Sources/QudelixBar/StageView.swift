import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct StageView: View {
    @Binding var part: Int
    @EnvironmentObject var stageState: StageState
    @Environment(\.inksDrained) private var drained

    init(part: Binding<Int> = .constant(0)) {
        _part = part
    }

    private static let monoShort = "What is playing is mono. Width and Crossfeed have nothing to work with."
    private static let monoLong = "What's playing right now is mono — identical left and right. Width and Crossfeed have "
        + "nothing to work with; only Dialogue, Room and Balance can act. Try a stereo source (music, a film trailer) "
        + "to hear the stage."
    private static let switchHelp = "Applied on the Mac to whatever is playing, before it reaches the output — the 5K's own "
        + "EQ stays untouched on the device. Works on the stereo mix: surround content stays downmixed, and sound doesn't "
        + "track your head. Settings follow the current output device."
    private static let turnsOn = " Moving it turns Soundstage on."

    var body: some View {
        let uid = stageState.outputUID
        VStack(spacing: 0) {
            notices
            header(uid).startsBlock()
            StageArt(geometry: StageGeometry(stageState.stage))
                .frame(height: 102)
                .environment(\.inksDrained, drained || !stageState.stage.enabled)
                .allowsHitTesting(false)
                .startsBlock()
            rooms(uid).startsBlock()
            sliders(uid)
            blocks(uid).startsBlock()
            folds(uid)
        }
        .padding(.bottom, part == 0 ? 0 : 72)
        .frame(width: Metric.width)
    }

    @ViewBuilder private var notices: some View {
        let status = stageState.stage.enabled && !stageState.engine.isRunning ? stageState.engine.status : nil
        if stageState.settingsNotice != nil || status != nil {
            VStack(spacing: Metric.gap) {
                if let notice = stageState.settingsNotice { NoteBlock(notice) }
                if let status { NoteBlock(status) }
            }
            .padding(.horizontal, Metric.margin)
            .padding(.top, 8)
        }
    }

    private func header(_ uid: String?) -> some View {
        HStack(spacing: 12) {
            BlockToggle(stageState.stage.enabled ? "Soundstage on" : "Soundstage off", isOn: Binding(
                get: { stageState.stage.enabled },
                set: { on in
                    var next = stageState.stage
                    next.enabled = on
                    if on, !next.doesAnything { next = .music }
                    stageState.setStage(next, editedFor: uid)
                }), height: 28, spoken: "Soundstage")
                .fixedSize()
                .help(Self.switchHelp)
            Spacer(minLength: 0)
            Live(readings: stageState.readings) { note($0.sourceCorrelation) }
        }
        .padding(.horizontal, Metric.margin)
        .padding(.top, 8)
        .frame(height: 38, alignment: .top)
    }

    @ViewBuilder private func note(_ correlation: Double?) -> some View {
        if stageState.stage.enabled, let correlation, correlation > 0.985 {
            noteText(Self.monoShort, tone: .text).help(Self.monoLong)
        } else if let name = stageState.outputName {
            noteText("For " + name, tone: .muted).help(name)
        }
    }

    private func noteText(_ text: String, tone: Tone) -> some View {
        Text(verbatim: text)
            .font(Face.note)
            .foregroundStyle(tone)
            .multilineTextAlignment(.trailing)
            .lineLimit(2)
            .frame(maxWidth: 236, alignment: .trailing)
            .frame(height: 28)
    }

    private func rooms(_ uid: String?) -> some View {
        let presets: [StageSettings] = [.music, .movie, .theater]
        let matched = presets.firstIndex { stageState.stage.isRoom($0) }
        let custom = stageState.stage.enabled && matched == nil
        var items = [(value: 0, label: "Music"), (value: 1, label: "Movie"), (value: 2, label: "Theater")]
        if custom { items.append((value: 3, label: "Custom")) }
        return Segment("Room preset", selection: Binding(
            get: { matched ?? (custom ? 3 : -1) },
            set: { chosen in
                if presets.indices.contains(chosen) {
                    stageState.setStage(stageState.stage.taking(room: presets[chosen]), editedFor: uid)
                }
            }), items: items, height: 32)
            .padding(.horizontal, Metric.margin)
            .padding(.top, 8)
    }

    private func sliders(_ uid: String?) -> some View {
        VStack(spacing: 2) {
            row("Width", percent(\.width, scale: 1, uid: uid) { $0.width = $1 }, 0...200, origin: 100,
                help: "Side-channel level. Dialogue and bass stay centred; ambience and score grow around them.")
            row("Crossfeed", percent(\.crossfeed, uid: uid) { $0.crossfeed = $1 }, 0...100,
                help: "Each ear hears a delayed, darkened copy of the other channel — sound moves out of the middle of your head.")
            row("Dialogue", Binding(get: { stageState.stage.dialogue },
                                    set: { v in mutate(uid) { $0.dialogue = (v * 2).rounded() / 2 } }),
                0...6, step: 0.5, unit: "dB",
                help: "Presence lift on the centre channel only, so speech cuts through without sharpening the whole mix.",
                format: { Num.signed($0) })
            row("Room", percent(\.room, uid: uid) { $0.room = $1 }, 0...100,
                help: "Sparse early reflections that suggest a room. Subtle on purpose — more is not better.")
            row("Night", percent(\.nightValue, uid: uid) { $0.night = $1 }, 0...100,
                help: "Evens out movie dynamics: quiet dialogue comes up, explosions come down. Dialogue stays put.")
        }
        .padding(.horizontal, Metric.margin)
        .padding(.top, 6)
    }

    private func toggle(_ read: KeyPath<StageSettings, Bool>, uid: String?,
                        write: @escaping (inout StageSettings, Bool) -> Void) -> Binding<Bool> {
        Binding(get: { stageState.stage[keyPath: read] },
                set: { on in
                    var next = stageState.stage
                    write(&next, on)
                    stageState.setStage(next, editedFor: uid)
                })
    }

    private func blocks(_ uid: String?) -> some View {
        HStack(spacing: Metric.gap) {
            limiterBlock(uid)
            loudnessBlock(uid)
            bassGuardBlock(uid)
        }
        .padding(.horizontal, Metric.margin)
        .padding(.top, 8)
    }

    private func limiterBlock(_ uid: String?) -> some View {
        StageBlock(title: "LIMITER", spoken: "True-peak limiter",
                   isOn: toggle(\.limiterValue, uid: uid) { $0.limiter = $1 }, available: stageState.stage.enabled) {
            Text(verbatim: "\u{2212}1 dBTP").font(Face.data).foregroundStyle(Tone.muted)
        }
        .help(limiterNote)
    }

    private func loudnessBlock(_ uid: String?) -> some View {
        StageBlock(title: "LOUDNESS", spoken: "Loudness",
                   isOn: toggle(\.loudnessValue, uid: uid) { $0.loudness = $1 }, available: stageState.stage.enabled) {
            if stageState.stage.loudnessValue {
                strength("Loudness strength", percent(\.loudnessStrengthValue, uid: uid) { $0.loudnessStrength = $1 },
                         help: "Scales the whole contour. 100 % is the full correction the estimated level asks for.")
                if stageState.stage.enabled {
                    Live(readings: stageState.readings) { values in
                        let db = values.loudnessShelfDb
                        StageAmount(title: "Loudness amount",
                                    shown: db > 0.05 ? String(format: "+%.1f dB", db) : "flat",
                                    spoken: db > 0.05 ? String(format: "+%.1f dB bass", db) : "flat")
                    }
                }
            }
        }
        .modifier(LiveHelp(readings: stageState.readings) { loudnessNote($0) })
    }

    private func bassGuardBlock(_ uid: String?) -> some View {
        StageBlock(title: "DYNAMIC BASS", spoken: "Dynamic bass",
                   isOn: toggle(\.bassGuardValue, uid: uid) { $0.bassGuard = $1 }, available: stageState.stage.enabled) {
            if stageState.stage.bassGuardValue {
                strength("Dynamic bass strength", percent(\.bassGuardStrengthValue, uid: uid) { $0.bassGuardStrength = $1 },
                         help: "Scales the ceiling: at 100 % the loudest passages can lose the whole boost the 5K is adding, "
                            + "at 50 % half of it.")
                if stageState.stage.enabled {
                    Live(readings: stageState.readings) { bassGuardAmount($0) }
                }
            }
        }
        .modifier(LiveHelp(readings: stageState.readings) { bassGuardNote($0) })
    }

    private func strength(_ title: String, _ value: Binding<Double>, help: String) -> some View {
        InkSlider(title: title, value: value, range: 0...100, step: 1, small: true, dim: !stageState.stage.enabled,
                  format: { Num.plain($0, 0) + " %" })
            .frame(height: 16)
            .help(stageState.stage.enabled ? help : help + Self.turnsOn)
    }

    private func bassGuardAmount(_ values: StageReadings.Values) -> StageAmount {
        if values.bassGuardBoostDb <= StagePolicy.bassGuardInertDb {
            return StageAmount(title: "Dynamic bass cut", shown: "–", spoken: "Nothing to guard")
        }
        let reduction = values.bassGuardGainReductionDb
        let ceiling = String(format: "up to \u{2212}%.1f dB", values.bassGuardCeilingDb)
        let help = String(format: "The deepest cut the guard may make, measured off the 5K's own curve: it peaks at "
                          + "+%.1f dB below 200 Hz, and the Strength slider scales what that buys.", values.bassGuardBoostDb)
        return StageAmount(title: "Dynamic bass cut",
                           shown: reduction > 0.1 ? String(format: "\u{2212}%.1f dB", reduction) : "idle",
                           spoken: reduction > 0.1 ? String(format: "\u{2212}%.1f dB, %@", reduction, ceiling) : "idle, " + ceiling,
                           help: ceiling + ". " + help)
    }

    private func folds(_ uid: String?) -> some View {
        VStack(spacing: 0) {
            Fold(title: "Crossfeed by band", summary: bandsSummary, isOpen: open(1)) { bands(uid) }
                .background { if part == 1 { RevealOnOpen() } }
                .startsBlock()
                .help("Scales Crossfeed separately below 800 Hz, between 800 Hz and 4 kHz, and above 4 kHz.")
            Fold(title: "Geometry", summary: geometrySummary, isOpen: open(2)) { geometry(uid) }
                .background { if part == 2 { RevealOnOpen() } }
                .startsBlock()
                .help("Stage geometry")
            Fold(title: "Balance", summary: balanceSummary, isOpen: open(3)) { balance(uid) }
                .background { if part == 3 { RevealOnOpen() } }
                .startsBlock()
            Fold(title: "Impulse response", summary: impulseSummary, isOpen: open(4)) { impulse(uid) }
                .background { if part == 4 { RevealOnOpen() } }
                .startsBlock()
                .help("Convolves the Mac's output with a WAV, AIFF or CAF response of your own. No added latency.")
        }
        .padding(.horizontal, Metric.margin)
        .padding(.top, 8)
    }

    private var bandsSummary: String {
        let trims = [stageState.stage.crossLowTrimValue, stageState.stage.crossMidTrimValue, stageState.stage.crossHighTrimValue]
        if Set(trims).count == 1 { return "Even" }
        return trims.map { Num.plain($0 * 100, 0) }.joined(separator: " / ") + " %"
    }

    private var geometrySummary: String {
        "Distance \(Num.percent(stageState.stage.distanceValue)), span \(Num.percent(stageState.stage.spanValue))"
    }

    private var balanceSummary: String {
        let level = stageState.stage.balanceDbValue, time = stageState.stage.alignMsValue
        var parts: [String] = []
        if level != 0 { parts.append(Self.levelText(level)) }
        if time != 0 { parts.append(Self.timeText(time)) }
        return parts.isEmpty ? "Centred" : parts.joined(separator: ", ")
    }

    private var impulseSummary: String {
        if let problem = stageState.impulseProblem { return problem }
        guard stageState.stage.hasImpulse, let info = stageState.impulseInfo else { return "None" }
        return info.displayName
    }

    private func bands(_ uid: String?) -> some View {
        let idle = stageState.stage.crossfeed <= 0
        return VStack(alignment: .leading, spacing: 2) {
            row("Low crossfeed", percent(\.crossLowTrimValue, uid: uid) { $0.crossLowTrim = $1 }, 0...100,
                help: "Below 800 Hz.", muted: idle)
            row("Mid crossfeed", percent(\.crossMidTrimValue, uid: uid) { $0.crossMidTrim = $1 }, 0...100,
                help: "800 Hz to 4 kHz.", muted: idle)
            row("High crossfeed", percent(\.crossHighTrimValue, uid: uid) { $0.crossHighTrim = $1 }, 0...100,
                help: "Above 4 kHz.", muted: idle)
            caption("Each of these scales the Crossfeed amount inside one range. 100 % everywhere is the plain Crossfeed above.")
        }
        .padding(.bottom, 8)
    }

    private func geometry(_ uid: String?) -> some View {
        VStack(spacing: 2) {
            row("Distance", percent(\.distanceValue, uid: uid) { $0.distance = $1 }, 0...100,
                help: "Pushes the sources away from your head: the room's first reflection arrives later, the direct sound "
                    + "eases slightly.")
            row("Span", percent(\.spanValue, uid: uid) { $0.span = $1 }, 0...100,
                help: "The virtual speaker angle the crossfeed simulates — wider span, sources spread further apart.")
            row("Centre", Binding(get: { stageState.stage.centerValue },
                                  set: { v in mutate(uid) { $0.center = (v * 2).rounded() / 2 } }),
                -6...3, step: 0.5, unit: "dB",
                help: "Level of the centre image. Cramped stages are usually centre-heavy — pull it back a little and the "
                    + "sides get room to breathe.",
                format: { Num.signed($0) })
            row("Size", percent(\.sizeValue, uid: uid) { $0.size = $1 }, 0...100,
                help: "Scales the whole room — reflection distances and the tail's decay paths.")
        }
        .padding(.bottom, 8)
    }

    private static func levelText(_ value: Double) -> String {
        if value == 0 { return "centred" }
        return String(format: "%@ +%.1f dB", value > 0 ? "R" : "L", abs(value))
    }

    private static func timeText(_ value: Double) -> String {
        if value == 0 { return "aligned" }
        return String(format: "%@ +%.2f ms", value > 0 ? "R" : "L", abs(value))
    }

    private func balance(_ uid: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            balanceRow("Level", Binding(get: { stageState.stage.balanceDbValue },
                                        set: { v in mutate(uid) { $0.balanceDb = (v * 10).rounded() / 10 } }),
                       -3...3, step: 0.1,
                       help: "Level difference between the two sides. Half of it goes to each side, so the balance changes "
                            + "and the volume does not.",
                       format: Self.levelText) { mutate(uid) { $0.balanceDb = 0 } }
            balanceRow("Time", Binding(get: { stageState.stage.alignMsValue },
                                       set: { v in mutate(uid) { $0.alignMs = (v * 100).rounded() / 100 } }),
                       -0.5...0.5, step: 0.01,
                       help: "Arrival-time difference between the two sides — the side shown is the one held back.",
                       format: Self.timeText) { mutate(uid) { $0.alignMs = 0 } }
            caption("For a real mismatch between the two sides: a pair that has drifted apart, or one ear that hears less "
                    + "than the other. It acts on mono content too.")
        }
        .padding(.bottom, 8)
    }

    private func balanceRow(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>, step: Double,
                            help: String, format: @escaping (Double) -> String,
                            clear: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            row(title, value, range, step: step, reset: 0, unit: "", labelWidth: 48, valueWidth: 88, help: help, format: format)
            BlockButton("Reset", height: 20, spoken: "Reset \(title)", action: clear)
                .help("Reset \(title)")
        }
    }

    private func impulse(_ uid: String?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                BlockButton(stageState.stage.hasImpulse ? "Replace…" : "Choose…") { chooseImpulse(uid) }
                    .disabled(!stageState.stage.enabled || stageState.impulseBusy)
                if stageState.stage.hasImpulse {
                    BlockButton("Remove") { stageState.removeImpulse(editedFor: uid) }
                        .disabled(!stageState.stage.enabled)
                }
                if stageState.impulseBusy { BusyMark() }
                Spacer(minLength: 0)
            }
            if stageState.stage.hasImpulse, let info = stageState.impulseInfo {
                Text(verbatim: impulseDetail(info))
                    .font(Face.data)
                    .foregroundStyle(Tone.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if stageState.stage.hasImpulse {
                StageRow(title: "Mix", value: Binding(
                    get: { stageState.stage.impulseMixValue * 100 },
                    set: { v in stageState.setImpulseMix(v.rounded() / 100, editedFor: uid) }),
                    range: 0...100, muted: !stageState.stage.enabled,
                    help: "How much of the convolved signal is blended with the dry one. 100 % is the response alone.")
            }
            if let problem = stageState.impulseProblem {
                Text(verbatim: problem)
                    .font(Face.caption)
                    .foregroundStyle(Tone.sealText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            caption(impulseNote)
        }
        .padding(.top, 4)
        .padding(.bottom, 8)
    }

    private func caption(_ text: String) -> some View {
        Text(verbatim: text)
            .font(Face.note)
            .foregroundStyle(Tone.muted)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func open(_ number: Int) -> Binding<Bool> {
        Binding(get: { part == number }, set: { part = $0 ? number : 0 })
    }

    private func percent(_ read: KeyPath<StageSettings, Double>, scale: Double = 100, uid: String?,
                         write: @escaping (inout StageSettings, Double) -> Void) -> Binding<Double> {
        Binding(get: { stageState.stage[keyPath: read] * scale },
                set: { v in mutate(uid) { write(&$0, v.rounded() / scale) } })
    }

    private func row(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>, step: Double = 1,
                     origin: Double = 0, reset: Double? = nil, unit: String = "%", labelWidth: CGFloat = 96,
                     valueWidth: CGFloat = 72, help: String, muted: Bool = false,
                     format: @escaping (Double) -> String = { Num.plain($0, 0) }) -> StageRow {
        let off = !stageState.stage.enabled
        return StageRow(title: title, value: value, range: range, step: step, origin: origin, reset: reset, unit: unit,
                        muted: off || muted, help: off ? help + Self.turnsOn : help,
                        labelWidth: labelWidth, valueWidth: valueWidth, format: format)
    }

    private func mutate(_ uid: String?, _ change: (inout StageSettings) -> Void) {
        var next = stageState.stage
        change(&next)
        next.enabled = true
        stageState.setStage(next, editedFor: uid)
    }

    private func chooseImpulse(_ uid: String?) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.resolvesAliases = false
        var types: [UTType] = [.wav, .aiff]
        for ext in ["caf", "aifc"] {
            if let type = UTType(filenameExtension: ext) { types.append(type) }
        }
        panel.allowedContentTypes = types
        panel.message = "Choose a WAV, AIFF or CAF impulse response."
        panel.prompt = "Use"
        AppDelegate.runFilePanel(panel) { response in
            guard response == .OK, let url = panel.url else { return }
            stageState.installImpulse(url, editedFor: uid)
        }
    }

    private func impulseDetail(_ info: ImpulseInfo) -> String {
        var parts = [String(format: "%.2f s", info.seconds),
                     info.channels == 1 ? "mono — both ears" : "stereo — one per side",
                     String(format: "%g kHz file", info.sourceRate / 1000)]
        if case .ready(_, let partitions, _, let hop, let rate) = stageState.impulseStatus {
            parts.append(String(format: "%d × %d at %g kHz", partitions, hop, rate / 1000))
        }
        return parts.joined(separator: " · ")
    }

    private var impulseNote: String {
        guard stageState.stage.enabled else {
            return "Soundstage is off — moving a control turns it on. With the stage off "
                + "this app is not in the audio path at all, so it has nothing "
                + "to convolve."
        }
        return "Convolves what the Mac is playing with a response of your own — "
            + "a headphone correction, a room measurement, a reverb. A stereo "
            + "file applies one response per side; a mono one applies the same "
            + "response to both. The response is partitioned uniformly at the "
            + "size the output hands this app, so however long it is it adds "
            + "no latency at all. WAV, AIFF or CAF, up to "
            + String(format: "%.0f seconds.", ImpulseLimits.maxSeconds)
    }

    private func bassGuardNote(_ values: StageReadings.Values) -> String {
        guard stageState.stage.enabled else {
            return "Soundstage is off — moving a control turns it on. With the stage off "
                + "this app is not in the audio path at all, so it has "
                + "nothing to ease."
        }
        let what = "Eases the low band on loud passages only, here on the Mac "
            + "and ahead of the bass the 5K's EQ adds after us — so quiet "
            + "passages keep the whole boost and the loudest ones stop asking "
            + "the driver for all of it at once."
        guard stageState.stage.bassGuardValue else { return what }
        if values.bassGuardBoostDb <= StagePolicy.bassGuardInertDb {
            return "Nothing to guard — the 5K's curve boosts no bass, so this "
                + "stands down rather than shaving a band nobody lifted."
        }
        return what
    }

    private func loudnessNote(_ values: StageReadings.Values) -> String {
        guard stageState.stage.enabled else {
            return "Soundstage is off — moving a control turns it on. With the stage off "
                + "this app is not in the audio path at all, so it has "
                + "nothing to shape."
        }
        let what = String(format: "Quiet listening loses bass first, and a "
                          + "little treble with it. This raises both back "
                          + "while the estimated level at your ear sits "
                          + "below the %.0f dB reference, and eases off as "
                          + "you turn up.", EarLevel.referenceDb)
        guard stageState.engine.isRunning else { return what }
        if values.earAnchor == nil {
            return what + " Holding flat for now: it rests on the estimate "
                + "in the Level pane, and this output offers no volume "
                + "reading to anchor one."
        }
        if values.earLevelAverageDb == nil {
            return what + " Holding flat until the estimate in the Level "
                + "pane settles — it averages about half a minute of "
                + "playback, so the shelf follows the listening level "
                + "rather than the chorus."
        }
        return what + " It rests on the estimate in the Level pane, which is "
            + "measured before this shelf so the two can never chase each "
            + "other."
    }

    private var limiterNote: String {
        guard stageState.stage.enabled else {
            return "Soundstage is off — moving a control turns it on. With the stage off "
                + "this app is not in the audio path at all, so it has no "
                + "output of its own to protect."
        }
        return String(format: "Protects the Soundstage's own output at −1 dBTP, "
                      + "counting the peaks that land between samples — the "
                      + "ones a lossy encoder clips on. Adds %d samples of "
                      + "latency: %.1f ms at %g kHz. It does nothing while "
                      + "Soundstage is off.",
                      StageProcessor.limLookahead, limiterLatencyMs,
                      limiterRateHz / 1000)
    }

    private var limiterRateHz: Double {
        let rate = stageState.engine.runningSampleRate
            ?? stageState.watcher.defaultOutput?.sampleRate ?? 48000
        return AudioOutputs.plausibleRate(rate)
    }

    private var limiterLatencyMs: Double {
        Double(StageProcessor.limLookahead) / limiterRateHz * 1000
    }
}
