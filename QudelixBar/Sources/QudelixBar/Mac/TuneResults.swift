import SwiftUI

extension TuneView {
    var compareResult: some View {
        let shown = tuner.displayValues
        return TuneResultPage(headline: "The balance you preferred") {
            VStack(spacing: 6) {
                ForEach(ABTuner.macros, id: \.name) { macro in
                    compareRow(macro, shown: shown[macro.name] ?? 0)
                }
            }
            if tuner.maxMovement >= 1.0 {
                InkThumbnail(bands: tuner.resultBands).frame(height: 110)
            } else {
                TuneText("Within a decibel of where you started — a real answer, "
                    + "not a failure. Nothing here worth keeping.")
            }
            if tuner.consistencyPoor {
                NoteBlock("Some of these answers are noise rather than preference, so "
                    + "treat the result as weak.")
            }
            TuneText(TuneView.sanityCheck(pairs: tuner.sameTrials, guesses: tuner.sameGuesses), face: Face.note)
        } actions: {
            keepActions(.compare, worthKeeping: tuner.maxMovement >= 1.0, keep: { tuner.keepResult(controller) },
                        discard: { tuner.discardResult(controller) })
        }
    }

    private func compareRow(_ macro: ABTuner.Macro, shown: Double) -> some View {
        let heard = !tuner.inaudible.contains(macro.name)
        let text = heard ? Num.signed(shown) + " dB" : "–"
        let unheard = "You couldn't hear this one, so it's left alone"
        return TuneRow(name: macro.name, spoken: heard ? text : unheard, value: text) {
            if heard {
                InkBar(value: shown, limit: macro.range, ink: TunePairs.region(for: macro.name), height: 20)
            } else {
                Text(verbatim: unheard)
                    .font(Face.note)
                    .foregroundStyle(Tone.muted)
                    .frame(maxWidth: .infinity, minHeight: 20, alignment: .leading)
            }
        }
    }

    private func keepActions(_ source: SlotSaveRequest.Source, worthKeeping: Bool = true, keep: @escaping () -> Void,
                             discard: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            if worthKeeping {
                BlockButton("Keep", .solid, height: 48, fills: true, action: keep)
                saveMenu(source)
                BlockButton("Discard", height: 48, fills: true, action: discard).frame(width: 104)
            } else {
                BlockButton("Discard", .solid, height: 48, fills: true, action: discard)
                BlockButton("Keep", height: 48, fills: true, action: keep).frame(width: 104)
                saveMenu(source)
            }
        }
    }

    private func saveMenu(_ source: SlotSaveRequest.Source) -> some View {
        SlotMenu(title: "Save to slot…", height: 48) { slot in requestSave(slot: slot, source: source) }
    }

    private func closeAction(_ close: @escaping () -> Void) -> some View {
        BlockButton("Close", height: 48, fills: true, action: close)
    }

    private var shapeSanity: String {
        let base = TuneView.sanityCheck(pairs: blind.sameTrials, guesses: blind.sameGuesses)
        guard blind.skippedTrials > 0 else { return base }
        let skipped = blind.skippedTrials == 1
            ? "1 step too small for the device to store"
            : "\(blind.skippedTrials) steps too small for the device to store"
        return base + " · " + skipped
    }

    private func shapeRows(drained: Bool = false) -> some View {
        VStack(spacing: 8) {
            ForEach(ShapeRun.axisOrder) { axis in
                let value = blind.values[axis] ?? 0
                let text = ShapeRun.text(value, axis: axis).replacingOccurrences(of: "-", with: "−")
                let span = (value >= 0 ? axis.high : -axis.low) * max(blind.rangeScale, 0.01)
                TuneRow(name: axis.label, spoken: text, value: text) {
                    InkBar(value: value, limit: span,
                           ink: TunePairs.region(for: axis.label) ?? (drained ? .mid : nil), height: 20)
                }
            }
        }
        .environment(\.inksDrained, drained)
    }

    private var shapeSummary: some View {
        TuneText(blind.summary.replacingOccurrences(of: " -", with: " −"), face: Face.note)
    }

    @ViewBuilder var shapeResult: some View {
        switch blind.verdict {
        case .unreliable:
            TuneResultPage(headline: "Can't trust this run") {
                shapeRows(drained: true)
                TuneText("On most of the pairs that were one setting played twice, you named "
                    + "a winner. That is the check working: it means the choices in "
                    + "between were being made on something other than the sound, so "
                    + "there is nothing here to keep.")
                TuneText("Usually it is a session run too fast, or music that changed "
                    + "underneath the comparison. Switch back and forth a few times "
                    + "before answering, and use a passage you know.")
                TuneText(shapeSanity, face: Face.note)
            } actions: {
                closeAction { blind.discardResult(controller) }
            }
        case .usable:
            TuneResultPage(headline: "The shape you preferred") {
                shapeRows()
                shapeSummary
                InkThumbnail(bands: blind.resultBands).frame(height: 110)
                TuneText("Keeping writes the curve you have been hearing, exactly as you "
                    + "heard it — the three controls are already folded onto your "
                    + "bands.")
                TuneText(shapeSanity, face: Face.note)
            } actions: {
                keepActions(.shape, keep: { blind.keepResult(controller) },
                            discard: { blind.discardResult(controller) })
            }
        case .nothingAudible:
            TuneResultPage(headline: "The shape you preferred") {
                shapeRows()
                shapeSummary
                TuneText("All three landed inside what anyone can reliably hear on music "
                    + "— a real answer, not a failure. Nothing here worth keeping.")
                TuneText(shapeSanity, face: Face.note)
            } actions: {
                closeAction { blind.discardResult(controller) }
            }
        }
    }

    private func blindPage(headline: String, counts: String, reading: String, kept: String) -> some View {
        TuneResultPage(headline: headline) {
            Text(verbatim: counts).font(Face.data).fixedSize(horizontal: false, vertical: true)
            TuneText(reading)
            TuneText(kept, face: Face.note)
        } actions: {
            closeAction { blind.discardResult(controller) }
        }
    }

    var checkResult: some View {
        blindPage(headline: checkHeadline, counts: checkCounts, reading: checkReading,
                  kept: "Your EQ is exactly as you left it — this check never writes "
                      + "anything.")
    }

    var trimResult: some View {
        blindPage(headline: trimHeadline,
                  counts: "\(blind.preferredEQ) for the trim \u{00B7} \(blind.preferredFlat) for your EQ "
                      + "\u{00B7} \(blind.noPreference) sounded the same",
                  reading: trimReading,
                  kept: "Your EQ is exactly as you left it \u{2014} this check never keeps "
                      + "anything. Auto-trim carries on as before.")
    }

    private var trimHeadline: String {
        switch blind.bypassOutcome {
        case .preferredEQ(let k):
            return "You preferred the trim in \(k) of \(BlindTuner.bypassTrials)"
        case .preferredFlat(let k):
            return "You preferred your EQ as it is in \(k) of \(BlindTuner.bypassTrials)"
        case .noneSurvived:
            return "No clear preference in \(BlindTuner.bypassTrials)"
        }
    }

    private var trimReading: String {
        switch blind.bypassOutcome {
        case .preferredEQ:
            return "The trim sounded better blind \u{2014} Auto-trim is doing what you'd "
                + "want. Five trials say which way you leant, not by how much."
        case .preferredFlat:
            return "Your EQ as it is won. Consider the Clarity or Audiophile mode, "
                + "a lower strength, or turning Auto-trim off."
        case .noneSurvived:
            return "The trim didn't survive blinding: on this music, at this volume, "
                + "it is doing less than it seems to when you can see the switch. "
                + "Five trials can only tell a strong preference from none."
        }
    }

    private var checkHeadline: String {
        switch blind.bypassOutcome {
        case .preferredEQ(let k):
            return "You preferred your EQ in \(k) of \(BlindTuner.bypassTrials)"
        case .preferredFlat(let k):
            return "You preferred flat in \(k) of \(BlindTuner.bypassTrials)"
        case .noneSurvived:
            return "No clear preference in \(BlindTuner.bypassTrials)"
        }
    }

    private var checkCounts: String {
        switch blind.bypassOutcome {
        case .preferredEQ, .preferredFlat:
            return "\(blind.preferredEQ) for your EQ · \(blind.preferredFlat) for flat "
                + "· \(blind.noPreference) sounded the same"
        case .noneSurvived(let eq, let flat, let same):
            return "\(eq) for your EQ · \(flat) for flat · \(same) sounded the same"
        }
    }

    private var checkReading: String {
        switch blind.bypassOutcome {
        case .preferredEQ, .preferredFlat:
            return "Five trials can tell a strong preference from none, and nothing "
                + "finer — this says which way you leant, not by how much."
        case .noneSurvived:
            return "The difference didn't survive blinding. That is worth knowing "
                + "rather than a failure: on this music, at this volume, the curve "
                + "is doing less than it seems to when you can see the switch. Five "
                + "trials can only tell a strong preference from none."
        }
    }

    private var catchSummary: String {
        let checks = tones.catchPlayed == 1
            ? "1 silent check" : "\(tones.catchPlayed) silent checks"
        let alarms = tones.catchFalsePositives == 1
            ? "1 press on silence" : "\(tones.catchFalsePositives) presses on silence"
        return "\(checks), \(alarms)"
    }

    var toneResult: some View {
        TuneResultPage(headline: toneHeadline, spacing: 8) {
            toneFindings
            if tones.falseAlarmsElevated {
                NoteBlock("You pressed on the silent checks more often than the task "
                    + "needs, so read this as a rough shape rather than a "
                    + "measurement.")
            }
            TuneText(catchSummary, face: Face.note)
            if tones.verdict == .usable {
                TuneText(ToneTestMath.replacesNote)
            }
        } actions: {
            if tones.verdict == .usable {
                HStack(spacing: 8) {
                    BlockButton("Apply", .solid, height: 48, fills: true) { tones.applySuggestion(controller) }
                    BlockButton("Discard", height: 48, fills: true) { tones.stop(controller) }.frame(width: 120)
                }
            } else {
                closeAction { tones.stop(controller) }
            }
        }
    }

    private var toneHeadline: String {
        switch tones.verdict {
        case .tooFewReadings: "Couldn't measure your hearing"
        case .unreliable: "Can't trust this run"
        case .tooScattered: "Readings too scattered"
        case .withinTestNoise, .usable: "Compared with typical hearing"
        }
    }

    @ViewBuilder private var toneFindings: some View {
        switch tones.verdict {
        case .tooFewReadings:
            TuneText("\(tones.readingCount) of the \(ToneTestMath.order.count) frequencies "
                + "gave a reading — too few to compare against anything. This says "
                + "nothing about your hearing either way; the test simply didn't "
                + "get an answer.")
            TuneText("A quieter room and a slightly higher volume before starting are "
                + "usually what's missing.")
        case .unreliable:
            TuneText("Your presses landed on the silent checks often enough that the "
                + "test can't tell them from real ones. The readings below were "
                + "collected, but none of them can be believed, so there is "
                + "nothing here to apply.", face: Face.note)
            TuneText("That is almost always guessing — background noise, or tiredness "
                + "near the end of a long test. Press only when you're sure, and "
                + "let the silences pass.", face: Face.note)
            toneRows(changes: false).environment(\.inksDrained, true)
        case .tooScattered(let spread):
            TuneText("The frequencies came out \(Num.plain(spread, 0)) dB apart end to end "
                + "— further than hearing itself stretches. That is a "
                + "measurement problem rather than a curve, so there is "
                + "nothing here to apply.", face: Face.note)
            TuneText("Usually the fit changed partway through, or the room was quiet "
                + "for some frequencies and not others. Reseat the headphones, "
                + "keep the volume steady, and run it again.", face: Face.note)
            toneRows(changes: false).environment(\.inksDrained, true)
        case .usable:
            toneRows(changes: true)
        case .withinTestNoise:
            toneRows(changes: false)
            TuneText("Your hearing is within test noise of typical "
                + (tones.readingCount < ToneTestMath.order.count
                    ? "wherever it could be measured" : "across the range")
                + " — there is no personal correction to make. A headphone "
                + "correction will do far more.")
        }
    }

    private func toneRows(changes: Bool) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Color.clear.frame(width: 40, height: 1)
                Text(verbatim: "Your hearing".uppercased()).accessibilityLabel(Text(verbatim: "Your hearing"))
                    .frame(maxWidth: .infinity, alignment: .trailing)
                if changes {
                    Text(verbatim: ToneTestMath.newGainHeading.uppercased())
                        .accessibilityLabel(Text(verbatim: ToneTestMath.newGainHeading))
                        .frame(width: 62, alignment: .trailing)
                }
            }
            .font(Face.data)
            .foregroundStyle(Tone.muted)
            .frame(height: 16)
            ForEach(tones.suggestion, id: \.hz) { row in
                TuneToneRow(hz: row.hz, deviation: row.deviation, gain: row.gain,
                            measured: row.measured, changes: changes)
            }
        }
    }
}

struct TuneText: View {
    let text: String
    let face: Font

    init(_ text: String, face: Font = Face.caption) {
        self.text = text
        self.face = face
    }

    var body: some View {
        Text(verbatim: text).font(face).foregroundStyle(Tone.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct TuneResultPage<Content: View, Actions: View>: View {
    let headline: String
    let spacing: CGFloat
    let content: Content
    let actions: Actions

    init(headline: String, spacing: CGFloat = 12, @ViewBuilder content: () -> Content,
         @ViewBuilder actions: () -> Actions) {
        self.headline = headline
        self.spacing = spacing
        self.content = content()
        self.actions = actions()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            TuneHeadline(text: headline, fitsOneLine: true)
            content
            Spacer(minLength: 0)
            actions
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Metric.margin)
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

struct TuneRow<Bar: View>: View {
    let name: String
    let spoken: String
    let value: String
    @ViewBuilder let bar: () -> Bar

    var body: some View {
        HStack(spacing: 10) {
            Text(verbatim: name.uppercased()).font(Face.label).foregroundStyle(Tone.secondary)
                .frame(width: 70, alignment: .leading)
            bar()
            Text(verbatim: value.uppercased()).font(Face.data).frame(width: 84, alignment: .trailing)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: name))
        .accessibilityValue(Text(verbatim: spoken))
    }
}

struct TuneToneRow: View {
    let hz: Int
    let deviation: Double
    let gain: Double
    let measured: Bool
    let changes: Bool

    var body: some View {
        let reading = Num.hz(Double(hz))
        let short = reading.number + (reading.unit == "kHz" ? "K" : "")
        let difference = measured ? Num.signed(deviation, 0) + " dB" : "–"
        let equalizer = measured ? "new gain " + Num.signed(gain) : ""
        return HStack(spacing: 10) {
            Text(verbatim: short).font(Face.data).foregroundStyle(Tone.secondary).frame(width: 40, alignment: .leading)
            if measured {
                InkBar(value: deviation, limit: 15, ink: Region.of(Double(hz)), height: 12)
            } else {
                Text(verbatim: "no reading").font(Face.note).foregroundStyle(Tone.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Text(verbatim: difference.uppercased()).font(Face.data).frame(width: 52, alignment: .trailing)
            if changes {
                Text(verbatim: measured ? Num.signed(gain) : "").font(Face.data).foregroundStyle(Tone.muted)
                    .frame(width: 62, alignment: .trailing)
            }
        }
        .frame(height: 20)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(reading.number) \(reading.unit)"))
        .accessibilityValue(Text(verbatim: measured ? (changes ? "\(difference), \(equalizer)" : difference) : "no reading"))
    }
}
