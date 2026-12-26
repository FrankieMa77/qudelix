import SwiftUI

struct EQReference: View {
    let fitNote: String?
    let fit: () -> Void
    @Binding var source: ReferenceSource
    @Binding var showLine: Bool
    @EnvironmentObject private var controller: QudelixController
    @EnvironmentObject private var automation: EqAutomation
    @EnvironmentObject private var suggestions: HeadphoneSuggestions
    @EnvironmentObject private var presetLibrary: PresetLibrary

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Metric.gap) {
                sources
                BlockToggle("Show", isOn: $showLine, height: 24)
                    .fixedSize()
                    .help("Draw the reference line on the graph.")
            }
            name.padding(.top, 6)
            note
            Group {
                if let gains { bars(gains) } else { legend }
            }
            .frame(width: Metric.content, height: 58, alignment: .topLeading)
            .padding(.top, 4)
            Spacer(minLength: 0)
            buttons
        }
        .padding(.horizontal, Metric.margin)
        .padding(.top, 6)
        .padding(.bottom, 6)
        .frame(width: Metric.width, height: 178, alignment: .top)
    }

    private var sources: some View {
        HStack(spacing: 0) {
            ForEach(ReferenceSource.allCases) { item in
                let on = source == item
                Button { if !on { source = item } } label: {
                    Text(verbatim: item.label.uppercased())
                        .font(Face.label)
                        .foregroundStyle(on ? Tone.inverse : Tone.secondary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 24)
                        .background { if on { Rectangle().fill(Tone.text) } }
                        .contentShape(Rectangle())
                        .accessibilityLabel(Text(verbatim: item.label))
                }
                .buttonStyle(.bare)
                .help(AutomationPanel.title(item))
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .overlay { Rectangle().strokeBorder(Tone.edge, lineWidth: 1).allowsHitTesting(false) }
        .help("Where the reference line comes from")
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: "Reference source"))
    }

    private var lines: [String] {
        AutomationPanel.referenceLines(
            AutomationReadout.referenceTexts(
                source: automation.effectiveSource, reference: automation.currentReference,
                trim: automation.trim, autoTrimOn: automation.autoTrimOn,
                mode: automation.autoTrimMode, headphoneName: presetLibrary.headphoneName),
            autoFit: automation.autoFit, source: automation.effectiveSource,
            hasReference: automation.currentReference != nil, autoTrimOn: automation.autoTrimOn)
    }

    private var name: some View {
        let lines = self.lines
        return ViewThatFits(in: .horizontal) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                Text(verbatim: line).lineLimit(1)
            }
            Text(verbatim: lines.last ?? "").lineLimit(1).truncationMode(.middle)
        }
        .font(Face.caption.weight(.semibold))
        .frame(width: Metric.content, height: 16, alignment: .leading)
        .help(lines.first ?? "")
    }

    private var note: some View {
        let follow = AutomationPanel.away(AutomationReadout.followNote(
            following: automation.following, paused: automation.paused,
            waitingReason: automation.wantsFollow ? automation.waitingReason : nil,
            deviationDb: automation.deviationDb,
            referenceActive: automation.referenceActive))
        let text = fitNote ?? follow ?? AutomationPanel.title(automation.referenceSource)
        return Text(verbatim: text)
            .font(Face.note)
            .foregroundStyle(Tone.secondary)
            .lineLimit(2)
            .frame(width: Metric.content, height: 28, alignment: .topLeading)
            .help(text)
    }

    private var gains: TrimGains? {
        guard automation.autoTrimOn else { return nil }
        let gains = automation.autoTrimMode == .audiophile ? automation.advisory.rounded() : automation.trim
        return gains.isZero ? nil : gains
    }

    private func bars(_ gains: TrimGains) -> some View {
        VStack(spacing: 2) {
            bar("Bass", gains.bassDb, limit: TrimGains.bassLimitDb, ink: .bass, unit: "dB")
            bar("Tilt", gains.tiltDbPerOctave, limit: TrimGains.tiltLimitDbPerOctave, ink: nil, unit: "dB/oct")
            bar("Presence", gains.presenceDb, limit: TrimGains.presenceLimitDb, ink: .presence, unit: "dB")
            bar("Air", gains.airDb, limit: TrimGains.airLimitDb, ink: .air, unit: "dB")
        }
    }

    private func bar(_ name: String, _ value: Double, limit: Double, ink: Region?, unit: String) -> some View {
        let spoken = Num.signed(value) + " " + unit
        return HStack(spacing: 10) {
            Text(verbatim: name.uppercased())
                .font(Face.label)
                .foregroundStyle(Tone.secondary)
                .frame(width: 66, alignment: .leading)
            InkBar(value: value, limit: limit, ink: ink)
            Text(verbatim: spoken.uppercased())
                .font(Face.data)
                .lineLimit(1)
                .frame(width: 92, alignment: .trailing)
        }
        .frame(height: 13)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: name))
        .accessibilityValue(Text(verbatim: spoken))
    }

    private struct Key: Identifiable {
        let id: String
        var dash: [CGFloat] = []
        var tone = Tone.secondary
    }

    private var drawn: [Key] {
        let lines = AutomationReadout.lines(AutomationReadout.inputs(automation, controller))
        var keys: [Key] = []
        if lines.reference != nil { keys.append(Key(id: "Dashed: the reference for your curve.", dash: [6, 4])) }
        if lines.trim != nil { keys.append(Key(id: "Dotted: your curve with Auto-trim.", dash: [1, 4])) }
        if lines.reference == nil, let asked = controller.requestedCorrection,
           EQDivergence.reading(requested: EQCurve.response(bands: asked.bands, preGain: 0),
                                applied: EQCurve.response(bands: EQGraph.unmuted(controller.bands,
                                                                                muted: controller.mutedBands),
                                                          preGain: 0)) != nil {
            keys.append(Key(id: "Thin: what the correction asked for.", tone: .muted))
        }
        return keys
    }

    private var legend: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(drawn) { key in
                HStack(spacing: 10) {
                    Canvas { context, size in
                        var line = Path()
                        line.move(to: CGPoint(x: 1, y: size.height / 2))
                        line.addLine(to: CGPoint(x: size.width, y: size.height / 2))
                        context.stroke(line, with: .style(key.tone),
                                       style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: key.dash))
                    }
                    .frame(width: 34, height: 4)
                    .accessibilityHidden(true)
                    Text(verbatim: key.id).font(Face.caption).foregroundStyle(Tone.secondary)
                }
            }
        }
        .padding(.top, 6)
    }

    private var buttons: some View {
        HStack(spacing: Metric.gap) {
            if suggestions.fitting {
                HStack(spacing: 6) {
                    BusyMark()
                    Text("Fitting\u{2026}").font(Face.label)
                }
                .frame(height: 26)
            } else {
                BlockButton(automation.currentReference == nil ? "Fit" : "Re-fit", .solid) { fit() }
                    .fixedSize()
                    .disabled(!controller.canWriteNow)
                    .help(automation.currentReference == nil
                          ? "Fit a correction for these headphones from their measurement "
                            + "\u{2014} one click, with the recommended target. Opens Find "
                            + "if the headphones need choosing."
                          : "Fit this headphone's correction again with the recommended "
                            + "target, for the current band layout.")
            }
            BlockToggle("Auto-fit", isOn: Binding(get: { automation.autoFit }, set: {
                controller.followSwitched()
                automation.setAutoFit($0)
            }))
                .fixedSize()
                .help(AutomationPanel.fitHelp)
            if automation.following {
                BlockButton("Keep") { automation.keep() }
                    .fixedSize()
                    .help(AutomationPanel.keepHelp)
            } else if automation.paused {
                BlockButton("Resume") { automation.reenable() }
                    .fixedSize()
                    .help("Try following again from your own EQ.")
            }
        }
        .frame(width: Metric.content, height: 26, alignment: .leading)
    }
}
