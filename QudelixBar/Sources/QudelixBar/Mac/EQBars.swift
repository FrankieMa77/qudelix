import SwiftUI

enum EQPreGain {
    enum Trailing: Equatable {
        case set(Double)
        case word(String)
        case nothing
    }

    static func trailing(_ advice: EQHeadroom.Advice, following: Bool, session: Bool) -> Trailing {
        if let suggestion = advice.suggestion {
            return following || session ? .nothing : .set(suggestion)
        }
        if advice.shortfall >= 0.05 { return .word(Num.plain(advice.shortfall) + " OVER") }
        return .word(advice.peakBoost >= 0.05 ? "COVERED" : "NO BOOST")
    }

    static func sentence(_ advice: EQHeadroom.Advice) -> String {
        guard advice.peakBoost >= 0.05 else { return "No band boost to offset." }
        let boost = String(format: "Bands boost by up to %.1f dB", advice.peakBoost)
        if advice.shortfall >= 0.05 {
            return boost + String(format: " — %.1f dB more than pre-gain can take back.",
                                  advice.shortfall)
        }
        return advice.suggestion == nil ? boost + "; pre-gain covers it." : boost + "."
    }
}

struct EQPreGainRow: View {
    @EnvironmentObject private var controller: QudelixController
    @EnvironmentObject private var automation: EqAutomation

    var body: some View {
        let advice = controller.eqHeadroom
        let help = controller.eqControlsHelp
            ?? (automation.following ? AutomationReadout.readOnlyHelp : EQPreGain.sentence(advice))
        HStack(spacing: 10) {
            Text("PRE-GAIN")
                .font(Face.label)
                .foregroundStyle(Tone.secondary)
                .frame(width: 62, alignment: .leading)
                .help(help)
                .accessibilityHidden(true)
            InkSlider(title: "Pre-gain in decibels",
                      value: Binding(get: { controller.preGain },
                                     set: { controller.setPreGain($0) }),
                      range: EQHeadroom.range, step: 0.5, origin: 0,
                      format: { DisplayFormat.accessibleDecibels($0) },
                      onEditing: { controller.holdUndoStep($0) })
                .frame(height: 24)
                .disabled(automation.following || controller.byEarSessionActive)
                .help(help)
            Text(verbatim: Num.signed(controller.preGain))
                .font(Face.value)
                .frame(width: 44, alignment: .trailing)
                .accessibilityHidden(true)
            trailing(advice, help: help)
                .frame(width: 80, alignment: .trailing)
        }
        .padding(.horizontal, Metric.margin)
        .frame(width: Metric.width, height: 28)
    }

    @ViewBuilder
    private func trailing(_ advice: EQHeadroom.Advice, help: String) -> some View {
        switch EQPreGain.trailing(advice, following: automation.following,
                                  session: controller.byEarSessionActive) {
        case .set(let suggestion):
            BlockButton("Set \(Num.plain(suggestion))", height: 22, spoken: "Set \(Num.plain(suggestion)) dB") {
                controller.applySuggestedPreGain()
            }
            .fixedSize()
            .help("Attenuates ahead of the filters by as much as the bands "
                  + "boost, so the equalizer passes on no more level than it "
                  + "was given. Clipping already in the source is untouched.")
        case .word(let word):
            Text(verbatim: word)
                .font(Face.data)
                .foregroundStyle(Tone.secondary)
                .fixedSize()
                .help(help)
                .accessibilityLabel(Text(verbatim: word))
                .accessibilityValue(Text(verbatim: help))
        case .nothing:
            Color.clear.frame(height: 1)
        }
    }
}

struct EQViewBar: View {
    @Binding var part: Int
    let writable: Bool
    let save: (Int) -> Void
    @EnvironmentObject private var controller: QudelixController
    @EnvironmentObject private var automation: EqAutomation

    var body: some View {
        let session = controller.byEarSessionActive
        let shut = automation.following || !writable
        HStack(spacing: Metric.gap) {
            Segment("Editor", selection: $part, items: [(0, "Faders"), (1, "Table"), (2, "Reference")], height: 22)
                .frame(width: 236)
            Spacer(minLength: 0)
            Segment("Number of EQ bands",
                    selection: Binding(get: { controller.eqGroup == .b20 },
                                       set: { controller.setEqMode(twentyBand: $0) }),
                    items: [(false, "10"), (true, "20")], height: 22)
                .frame(width: 68)
                .disabled(session || controller.eqSettling || controller.deviceSilent)
                .help(controller.eqControlsHelp
                      ?? "EQ bands. The two modes keep separate presets, so "
                      + "switching changes the active curve.")
            BlockMenu(title: "More", value: "More", height: 22) {
                Button("Flatten") { controller.flatten() }
                    .disabled(shut)
                    .help(controller.eqControlsHelp
                          ?? "Take every band's gain to zero, keeping the "
                          + "frequencies, filter types and Q they have now.")
                Button("Reset") { controller.resetBandLayout() }
                    .disabled(shut)
                    .help(controller.eqControlsHelp
                          ?? "Put the bands back to the factory layout for this mode: "
                          + "peak filters on the default frequencies, 0 dB, Q 1.")
                Menu("Save to slot…") {
                    SlotEntries(save).environmentObject(controller)
                }
                .disabled(shut)
                .help(controller.eqControlsHelp ?? "")
            }
            .fixedSize()
        }
        .padding(.horizontal, Metric.margin)
        .frame(width: Metric.width, height: 22)
    }
}
