import SwiftUI

struct FindChosen: View {
    let candidate: CorrectionCandidate
    let targets: [AutoEqTarget]
    let cutoffHz: Double?
    let editable: Bool
    let apply: () -> Void

    @EnvironmentObject private var controller: QudelixController
    @EnvironmentObject private var find: FindForm

    private static let recommended = "Recommended for this measurement"

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                heading
                if find.mode == .optimized {
                    target
                    adjust
                    Text("Fitted to the \(controller.bandCount)-band mode — asked for a curve this device can hold as-is.")
                        .font(Face.note)
                        .foregroundStyle(Tone.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                action
                outcome
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.never)
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: Metric.gap) {
                Text(verbatim: candidate.title.uppercased())
                    .font(Face.headline)
                    .foregroundStyle(Tone.text)
                    .lineLimit(1)
                    .accessibilityLabel(Text(verbatim: candidate.title))
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                BlockButton("Change", .plain, height: 20, spoken: "Change headphones") { find.chosen = nil }
            }
            Text(verbatim: "Measured by \(candidate.detail)")
                .font(Face.caption)
                .foregroundStyle(Tone.secondary)
                .lineLimit(1)
        }
    }

    private func choice(_ label: String?) -> Binding<Bool> {
        Binding(get: { find.selectedTarget == label }, set: { _ in
            find.selectedTarget = label
            find.targetPickedByUser = label != nil
        })
    }

    private var target: some View {
        HStack(spacing: 10) {
            Text(verbatim: "TARGET")
                .font(Face.label)
                .foregroundStyle(Tone.secondary)
                .frame(width: 96, alignment: .leading)
                .accessibilityHidden(true)
            BlockMenu(title: "Target curve", value: find.selectedTarget ?? Self.recommended, fills: true, caps: false) {
                Toggle(isOn: choice(nil)) { Text(verbatim: Self.recommended) }
                ForEach(AutoEqService.groupedTargets(targets)) { group in
                    Section(group.form?.capitalized ?? "Other targets") {
                        ForEach(group.targets, id: \.label) { target in
                            Toggle(isOn: choice(target.label)) { Text(verbatim: target.label) }
                        }
                    }
                }
            }
        }
        .help("""
            Which published target curve the correction is fitted to, before \
            bass and tilt are layered on top. Over-ear and in-ear curves are \
            fitted for different acoustics and aren't interchangeable, which \
            is why they're grouped apart here.
            """)
    }

    private var summary: String {
        guard find.bassBoost != 0 || find.tilt != 0 else { return "As published" }
        return "Bass \(DisplayFormat.decibels(find.bassBoost)) · tilt \(DisplayFormat.signed(find.tilt, decimals: 2)) dB/oct"
    }

    private var changed: Bool { find.bassBoost != 0 || find.tilt != 0 || find.selectedTarget != nil }

    private var adjust: some View {
        Fold(title: "Adjust", summary: summary, isOpen: $find.adjustOpen) {
            VStack(alignment: .leading, spacing: 0) {
                SliderRow(title: "Bass", value: $find.bassBoost, range: CorrectionOptions.bassRange,
                          step: CorrectionOptions.bassStep, origin: 0, reset: 0, unit: "dB", valueWidth: 92,
                          help: "Low-shelf lift on top of the target. 0 dB is the target as published.",
                          format: { Num.signed($0) })
                SliderRow(title: "Tilt", value: $find.tilt, range: CorrectionOptions.tiltRange,
                          step: CorrectionOptions.tiltStep, origin: 0, reset: 0, unit: "dB/oct", valueWidth: 92,
                          help: "Overall slope. Negative is darker, positive brighter. 0 is the target as published.",
                          format: { Num.signed($0, 2) })
                if let cutoffHz {
                    BlockToggle("Limit correction to \(CorrectionOptions.describeCeiling(cutoffHz)) — what's playing now stops there",
                                isOn: $find.limitToSourceCutoff, framed: false)
                        .help("""
                            Boosting above where the source stops amplifies the codec's own \
                            artefacts, and the pre-gain it costs is taken off the whole band. \
                            This measures what is playing right now, while the correction you \
                            write is permanent — worth ticking only if most of what you listen \
                            to is limited like this.
                            """)
                }
                if changed {
                    HStack {
                        Spacer()
                        BlockButton("Reset", .plain, height: 22) {
                            find.bassBoost = 0
                            find.tilt = 0
                            find.selectedTarget = nil
                            find.targetPickedByUser = false
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var action: some View {
        if find.applyGate.isApplying(candidate.id) {
            HStack(spacing: Metric.gap) {
                BusyMark()
                Text(verbatim: find.mode == .optimized ? "Fitting…" : "Loading…")
                    .font(Face.label)
                    .foregroundStyle(Tone.secondary)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 40)
        } else {
            BlockButton("Apply to the 5K", .solid, height: 40, fills: true, action: apply)
                .disabled(!editable || find.applyGate.isBusy)
                .help(controller.eqControlsHelp ?? "")
        }
    }

    @ViewBuilder
    private var outcome: some View {
        if find.appliedID == candidate.id {
            if let text = find.appliedSummary, text == controller.lastImportSummary {
                Text(verbatim: text)
                    .font(Face.note)
                    .foregroundStyle(Tone.secondary)
                    .lineLimit(4)
                    .fixedSize(horizontal: false, vertical: true)
                    .help(text)
            }
            if let reading = find.lastPreference, controller.curveMatchesSource {
                predicted(reading)
            }
        }
    }

    private func predicted(_ reading: PreferenceScore.Reading) -> some View {
        let deviation = String(format: "Deviation from the target after this device's filters, "
                               + "over 50 Hz to 10 kHz: %.2f dB spread, %.2f dB per octave of tilt.",
                               reading.standardDeviation,
                               reading.absoluteSlope * log(2.0))
        let study = "From a study of 31 over-ear models and 130 listeners. It predicts "
            + "the group average to within about ±7, and roughly a third of "
            + "listeners prefer more or less bass than the target — so it is "
            + "not a measure of how this will sound to you."
        return Text(verbatim: "Predicted \(Int(reading.score.rounded())) — how a listening panel "
                    + "rated headphones this close to the target, on average.")
            .font(Face.caption)
            .foregroundStyle(Tone.text)
            .fixedSize(horizontal: false, vertical: true)
            .help(study + " " + deviation)
    }
}
