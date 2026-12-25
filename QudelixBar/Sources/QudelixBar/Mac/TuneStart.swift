import SwiftUI

extension TuneView {
    var compareStart: some View {
        let blocker = ABTuner.blocker(controller)?.message
        return TuneStartPage(
            headline: "Find the EQ you prefer",
            text: "Play music you know, then pick which of two settings sounds better. "
                + "Both are loudness-matched and unlabelled, so you can't simply "
                + "prefer the louder one.",
            facts: "Twenty comparisons. Your current EQ comes back if you stop.",
            note: tuner.note, blocker: blocker,
            start: { tuner.start(controller) })
    }

    var shapeStart: some View {
        let blocker = BlindTuner.blocker(controller, mode: .shape)?.message
        return TuneStartPage(
            headline: "Settle three controls by ear",
            text: "Bass, then presence, then overall tilt — one at a time, starting "
                + "from a wide difference and halving it each round. Blind pairs, "
                + "loudness-matched, and much shorter than Compare.",
            facts: "Twelve comparisons, three of them repeats of one setting. Your "
                + "current EQ comes back if you stop.",
            note: blind.note, blocker: blocker,
            start: { blind.start(controller, mode: .shape) },
            picture: { TuneShapeBlocks() })
    }

    var toneStart: some View {
        TuneStartPage(
            headline: "Measure what you can hear",
            text: "Faint tones at ten frequencies. Press the button whenever you hear "
                + "one — some are silent on purpose. Needs a quiet room and about "
                + "five minutes.",
            facts: "Set a comfortable listening volume first — the tones are quiet, "
                + "but they are relative to it. EQ is switched off while "
                + "measuring, then restored.",
            note: tones.note, blocker: toneBlocker?.message,
            start: { tones.start(controller) })
    }

    var checkStart: some View {
        TuneStartPage(
            headline: "Check your EQ blind",
            text: "Five times: your EQ, or a flat one. Which side is which is hidden "
                + "and the two are loudness-matched, so the only thing left to "
                + "prefer is the curve itself.",
            facts: "Nothing is written either way. Your bands and pre-gain come back "
                + "exactly as they are now, whichever way the answers fall.",
            note: blind.note, blocker: BlindTuner.blocker(controller, mode: .bypass)?.message,
            start: { blind.start(controller, mode: .bypass) })
    }

    var trimStart: some View {
        let blocker = BlindTuner.trimBlocker(controller, automation: automation)
        return TuneStartPage(
            headline: "Hear what Auto-trim does",
            text: "Five times: your EQ with Auto-trim's current trim on top, or your EQ "
                + "as it is. Which side is which is hidden and the two are "
                + "loudness-matched, so the only thing left to prefer is the trim itself.",
            facts: "The trim is frozen when you start and Auto-trim waits. Your bands and "
                + "pre-gain come back exactly as they are now, whichever way the "
                + "answers fall.",
            reading: blocker == nil ? "Trim now: " + unbroken(AutomationReadout.trimValues(automation.trim)) : nil,
            note: blind.note, blocker: blocker?.message,
            start: { blind.startTrim(controller, trim: automation.trim) })
    }

    private func unbroken(_ values: String) -> String {
        values.components(separatedBy: " · ")
            .map { $0.replacingOccurrences(of: " ", with: "\u{00A0}") }
            .joined(separator: " · ")
    }
}

struct TuneStartPage<Picture: View>: View {
    let headline: String
    let text: String
    let facts: String
    let reading: String?
    let note: String?
    let blocker: String?
    let start: () -> Void
    let picture: Picture

    init(headline: String, text: String, facts: String, reading: String? = nil, note: String?,
         blocker: String?, start: @escaping () -> Void, @ViewBuilder picture: () -> Picture) {
        self.headline = headline
        self.text = text
        self.facts = facts
        self.reading = reading
        self.note = note
        self.blocker = blocker
        self.start = start
        self.picture = picture()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 14) {
                if let note { NoteBlock(note) }
                TuneHeadline(text: headline)
                Text(verbatim: text).font(Face.body).foregroundStyle(Tone.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                picture
                if let reading {
                    Text(verbatim: reading).font(Face.data).fixedSize(horizontal: false, vertical: true)
                        .accessibilityLabel(Text(verbatim: reading.replacingOccurrences(of: "\u{00A0}", with: " ")))
                }
                if blocker == nil {
                    Text(verbatim: facts).font(Face.caption).foregroundStyle(Tone.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Spacer(minLength: 14)
            VStack(alignment: .leading, spacing: 8) {
                if let blocker {
                    Text(verbatim: blocker).font(Face.caption)
                        .fixedSize(horizontal: false, vertical: true)
                }
                BlockButton("Start", .solid, height: 48, fills: true, action: start)
                    .disabled(blocker != nil)
            }
        }
        .padding(.horizontal, Metric.margin)
        .padding(.top, 6)
        .padding(.bottom, Metric.margin)
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

extension TuneStartPage where Picture == EmptyView {
    init(headline: String, text: String, facts: String, reading: String? = nil, note: String?,
         blocker: String?, start: @escaping () -> Void) {
        self.init(headline: headline, text: text, facts: facts, reading: reading, note: note,
                  blocker: blocker, start: start, picture: { EmptyView() })
    }
}

struct TuneHeadline: View {
    let text: String
    var fitsOneLine = false

    private var shown: String { text.uppercased().replacingOccurrences(of: "-", with: "\u{2011}") }

    var body: some View {
        Group {
            if fitsOneLine {
                ViewThatFits(in: .horizontal) {
                    Text(verbatim: shown).font(Face.readout).fixedSize()
                    Text(verbatim: shown).font(Face.device).fixedSize()
                    Text(verbatim: shown).font(Face.headline).fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Text(verbatim: shown).font(Face.readout).fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: text))
        .accessibilityAddTraits(.isHeader)
    }
}

struct TuneFill: Layout {
    private func height(_ subview: LayoutSubview) -> CGFloat {
        max(subview.sizeThatFits(ProposedViewSize(width: Metric.width, height: nil)).height, Metric.pane)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        CGSize(width: Metric.width, height: subviews.first.map(height) ?? Metric.pane)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let subview = subviews.first else { return }
        subview.place(at: bounds.origin, anchor: .topLeading,
                      proposal: ProposedViewSize(width: Metric.width, height: bounds.height))
    }
}

struct TuneShapeBlocks: View {
    var body: some View {
        HStack(spacing: 0) {
            block(.bass, "BASS")
            block(.presence, "PRESENCE")
            block(nil, "TILT")
        }
        .accessibilityElement(children: .combine)
        .help("The 5K's band centres are fixed, so each control is spread across "
            + "them. What you hear is already that spread-out version — the "
            + "curve a Keep would write, not an ideal shelf.")
    }

    private func block(_ region: Region?, _ name: String) -> some View {
        Text(verbatim: name)
            .font(Face.label)
            .foregroundStyle(region == nil ? Tone.text : Tone.key)
            .frame(maxWidth: .infinity)
            .frame(height: 36)
            .background {
                if let region { Rectangle().fill(region.ink) } else { Rectangle().fill(Tone.panel) }
            }
            .overlay {
                if region == nil { Rectangle().strokeBorder(Tone.edge, lineWidth: 1) }
            }
    }
}
