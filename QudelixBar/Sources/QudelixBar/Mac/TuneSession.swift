import SwiftUI

@MainActor
enum TunePairs {
    static func compare(isCheck: Bool, macro: String, detail: String, done: Int) -> (title: String, detail: String) {
        guard isCheck else { return (macro, detail) }
        let stand = ABTuner.macros[max(done, 0) % ABTuner.macros.count]
        return (stand.name, stand.detail)
    }

    static func shape(isCheck: Bool, title: String, detail: String, done: Int) -> (title: String, detail: String) {
        if isCheck {
            let axis = ShapeRun.axisOrder[min(max(done, 0) / (ShapeRun.rounds + 1), ShapeRun.axisOrder.count - 1)]
            return (axis.label, axis.detail)
        }
        guard let axis = ShapeRun.axisOrder.first(where: { $0.label == title }) else { return (title, detail) }
        return (axis.label, axis.detail)
    }

    static func region(for name: String) -> Region? {
        switch name {
        case "Bass": .bass
        case "Warmth": .lowMid
        case "Presence": .presence
        case "Treble": .air
        default: nil
        }
    }
}

extension TuneView {
    var compareSession: some View {
        let pair = TunePairs.compare(isCheck: tuner.isConsistencyCheck, macro: tuner.currentMacro,
                                     detail: tuner.currentDetail, done: tuner.trialsDone)
        return TuneComparison(title: pair.title, detail: pair.detail,
                              region: TunePairs.region(for: pair.title),
                              step: min(tuner.trialsDone + 1, tuner.trialsTotal), total: tuner.trialsTotal,
                              showingA: tuner.showingA,
                              toggle: { tuner.toggleSide(controller) },
                              preferA: { tuner.choose(preferA: true, controller) },
                              same: { tuner.noDifference(controller) },
                              preferB: { tuner.choose(preferA: false, controller) },
                              stop: { tuner.cancel(controller) })
    }

    var blindSession: some View {
        let pair = blind.mode == .shape
            ? TunePairs.shape(isCheck: blind.isConsistencyCheck, title: blind.currentTitle,
                              detail: blind.currentDetail, done: blind.trialsDone)
            : (title: blind.currentTitle, detail: blind.currentDetail)
        return TuneComparison(title: pair.title, detail: pair.detail,
                              region: TunePairs.region(for: pair.title),
                              step: min(blind.trialsDone + 1, blind.trialsTotal), total: blind.trialsTotal,
                              showingA: blind.showingA,
                              toggle: { blind.toggleSide(controller) },
                              preferA: { blind.choose(preferA: true, controller) },
                              same: { blind.noDifference(controller) },
                              preferB: { blind.choose(preferA: false, controller) },
                              stop: { blind.cancel(controller) })
    }

    var toneSession: some View {
        TuneTone(hz: tones.currentHz, done: tones.bandsDone,
                 heard: { tones.reportHeard() }, stop: { tones.stop(controller) })
    }
}

struct TuneComparison: View {
    let title: String
    let detail: String
    let region: Region?
    let step: Int
    let total: Int
    let showingA: Bool
    let toggle: () -> Void
    let preferA: () -> Void
    let same: () -> Void
    let preferB: () -> Void
    let stop: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(verbatim: title.uppercased())
                    .font(Face.device)
                    .lineLimit(1)
                    .fixedSize()
                    .accessibilityLabel(Text(verbatim: title))
                    .accessibilityAddTraits(.isHeader)
                Text(verbatim: detail).font(Face.body).foregroundStyle(Tone.secondary).lineLimit(1)
                Spacer(minLength: 4)
                BlockButton("Stop", height: 24, action: stop).keyboardShortcut(.cancelAction)
            }
            progress
            HStack(spacing: 8) {
                TuneSide(letter: "A", playing: showingA, region: region, toggle: toggle)
                TuneSide(letter: "B", playing: !showingA, region: region, toggle: toggle)
            }
            HStack(spacing: 8) {
                BlockButton("Prefer A", .solid, height: 48, fills: true, action: preferA)
                    .keyboardShortcut("a", modifiers: [])
                BlockButton("Same", height: 48, fills: true, spoken: "Sound the same", action: same)
                    .keyboardShortcut("s", modifiers: [])
                    .frame(width: 96)
                BlockButton("Prefer B", .solid, height: 48, fills: true, action: preferB)
                    .keyboardShortcut("b", modifiers: [])
            }
            Text(verbatim: "Space switches. A, B or S answers. Esc stops.")
                .font(Face.caption)
                .foregroundStyle(Tone.muted)
            Spacer(minLength: 0)
        }
        .padding(Metric.margin)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private var progress: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Rectangle().fill(Tone.raised)
                Rectangle().fill(Tone.text).frame(width: geo.size.width * CGFloat(step) / CGFloat(max(total, 1)))
            }
        }
        .frame(height: 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Progress"))
        .accessibilityValue(Text(verbatim: "\(step) of \(total)"))
    }
}

struct TuneSide: View {
    let letter: String
    let playing: Bool
    let region: Region?
    let toggle: () -> Void
    @State private var hovering = false

    private var foreground: Tone {
        guard playing else { return .secondary }
        return region == nil ? .inverse : .key
    }

    var body: some View {
        Button { if !playing { toggle() } } label: {
            VStack(spacing: 0) {
                Text(verbatim: letter).font(Face.letter).frame(height: 150)
                Text(verbatim: playing ? "PLAYING" : "CLICK TO HEAR").font(Face.label).frame(height: 20)
            }
            .foregroundStyle(foreground)
            .frame(maxWidth: .infinity)
            .frame(height: 210)
            .background {
                if playing {
                    if let region { Rectangle().fill(region.ink) } else { Rectangle().fill(Tone.text) }
                } else if hovering {
                    Rectangle().fill(Tone.raised)
                }
            }
            .overlay { Rectangle().strokeBorder(playing ? Tone.key : Tone.edge, lineWidth: 1) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.bare)
        .keyboardShortcut(playing ? nil : KeyboardShortcut(.space, modifiers: []))
        .onHover { hovering = $0 }
        .help("Switch as often as you like, then choose.")
        .accessibilityLabel(Text(verbatim: "Play \(letter)"))
        .accessibilityValue(Text(playing ? "Playing" : "Not playing"))
    }
}

struct TuneTone: View {
    let hz: Int
    let done: Int
    let heard: () -> Void
    let stop: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            block
            Text(verbatim: "Press the moment you hear anything, however faint. Silence is normal.")
                .font(Face.body)
                .fixedSize(horizontal: false, vertical: true)
            BlockButton("I hear it", .solid, height: 64, fills: true, action: heard)
                .keyboardShortcut(.space, modifiers: [])
            HStack {
                Spacer()
                BlockButton("Stop", height: 24, action: stop).keyboardShortcut(.cancelAction)
            }
            Spacer(minLength: 0)
        }
        .padding(Metric.margin)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private var block: some View {
        let known = hz > 0
        let region = Region.of(Double(hz))
        let reading = Num.hz(Double(hz))
        let count = "Tone \(min(done + 1, ToneTestMath.order.count)) of \(ToneTestMath.order.count)"
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(verbatim: count.uppercased())
                Spacer()
                if known { Text(verbatim: region.spokenName.uppercased()) }
            }
            .font(Face.label)
            Spacer(minLength: 0)
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(verbatim: known ? reading.number : "…").font(Face.tone)
                if known { Text(verbatim: reading.unit.uppercased()).font(Face.device) }
            }
            .frame(height: 160)
        }
        .foregroundStyle(known ? Tone.key : Tone.text)
        .padding(Metric.margin)
        .frame(height: 250)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            if known { Rectangle().fill(region.ink) } else { Rectangle().fill(Tone.panel) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: count))
        .accessibilityValue(Text(verbatim: known ? "\(reading.number) \(reading.unit), \(region.spokenName)" : "Starting"))
    }
}
