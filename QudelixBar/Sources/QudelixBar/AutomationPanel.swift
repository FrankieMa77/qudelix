import SwiftUI

struct AutomationPanel: View {
    var reference = false
    @EnvironmentObject var controller: QudelixController
    @EnvironmentObject var automation: EqAutomation
    @EnvironmentObject var stageState: StageState
    @EnvironmentObject var presetLibrary: PresetLibrary
    @EnvironmentObject var suggestions: HeadphoneSuggestions
    @State private var hiddenFitNote: String?

    var body: some View {
        Group {
            if reference {
                EQReference(fitNote: visibleFitNote, fit: fit,
                            source: Binding(get: { automation.referenceSource },
                                            set: { automation.setReferenceSource($0) }),
                            showLine: Binding(get: { automation.showReference },
                                              set: { automation.setShowReference($0) }))
            } else {
                HStack(spacing: Metric.gap) {
                    fitBlock
                    trimBlock
                }
                .frame(width: Metric.width, height: 84)
            }
        }
        .onChange(of: automation.currentReference) { _, _ in hiddenFitNote = suggestions.fitNote }
        .onChange(of: automation.referenceSource) { _, _ in hiddenFitNote = suggestions.fitNote }
        .onChange(of: suggestions.fitNote) { _, note in
            if note == nil { hiddenFitNote = nil }
        }
    }

    private var visibleFitNote: String? {
        guard let note = suggestions.fitNote, note != hiddenFitNote else { return nil }
        return note
    }

    static func fitWord(autoFit: Bool, following: Bool, paused: Bool, deviationDb: Double?) -> String {
        guard autoFit else { return "OFF" }
        if paused { return "PAUSED" }
        guard following else { return "WAITING" }
        guard let deviationDb else { return "FOLLOWING" }
        return Num.plain(deviationDb) + " DB AWAY"
    }

    static func trimWord(on: Bool, detecting: Bool, mode: TrimMode, learned: Bool) -> String {
        guard on else { return "OFF" }
        if !detecting { return "WAITING" }
        if mode == .audiophile { return "MEASURES" }
        return learned ? "ON" : "LEARNING"
    }

    static func away(_ note: String?) -> String? {
        note?.replacingOccurrences(of: " dB off", with: " dB away")
    }

    static let pressFit = "Press FIT to correct your headphones."

    static func referenceLines(_ lines: [String], autoFit: Bool, source: ReferenceSource, hasReference: Bool,
                               autoTrimOn: Bool) -> [String] {
        guard !autoFit, !autoTrimOn, !hasReference, source == .listening else { return lines.map(sentenceCase) }
        return [pressFit]
    }

    static func sentenceCase(_ text: String) -> String {
        text.prefix(1).uppercased() + text.dropFirst()
    }

    static let fitHelp = "The 5K's gains follow the reference line: only gains move, your band "
        + "layout and saved presets stay as they are. With the listening "
        + "reference this turns Auto-trim on. Untick to edit again; Keep "
        + "writes what it found into your EQ."

    static let trimHelp = "Slowly trims what's playing toward the balance you usually listen to, "
        + "at most a few dB, level-matched. It moves the 5K's bands a little at "
        + "a time and your saved presets stay untouched until you Keep. Turning "
        + "it on enables quality detection (Level pane)."

    static let keepHelp = "Write the followed gains and pre-gain into your EQ and stop "
        + "following. It also turns Auto-trim off if it is on, since the bands now "
        + "carry the trim."

    static func title(_ source: ReferenceSource) -> String {
        switch source {
        case .auto: return "Auto \u{2014} the AutoEq fit when there is one, else listening"
        case .catalog: return "AutoEq \u{2014} the measurement-based correction"
        case .listening: return "Listening \u{2014} your EQ plus what Auto-trim measures"
        }
    }

    private func fit() {
        suggestions.quickFit(name: presetLibrary.headphoneName, controller: controller) { query, note in
            AutoEqIndex.shared.query = query
            controller.lastImportSummary = note
            controller.requestPane(.importing)
        }
    }

    private var followNote: String? {
        Self.away(AutomationReadout.followNote(
            following: automation.following, paused: automation.paused,
            waitingReason: automation.wantsFollow ? automation.waitingReason : nil,
            deviationDb: automation.deviationDb,
            referenceActive: automation.referenceActive))
    }

    private var referenceTexts: [String] {
        AutomationReadout.referenceTexts(
            source: automation.effectiveSource, reference: automation.currentReference,
            trim: automation.trim, autoTrimOn: automation.autoTrimOn,
            mode: automation.autoTrimMode, headphoneName: presetLibrary.headphoneName)
    }

    private var fitBlock: some View {
        let on = automation.autoFit
        let note = followNote
        let shown = visibleFitNote
            ?? (automation.paused ? "This band layout can't follow the line." : nil)
            ?? (automation.wantsFollow ? automation.waitingReason : nil)
            ?? Self.referenceLines(referenceTexts, autoFit: automation.autoFit, source: automation.effectiveSource,
                                   hasReference: automation.currentReference != nil,
                                   autoTrimOn: automation.autoTrimOn).first
            ?? ""
        return EQBlock(title: "Auto-fit",
                       isOn: Binding(get: { automation.autoFit }, set: {
                           controller.followSwitched()
                           automation.setAutoFit($0)
                       }),
                       word: Self.fitWord(autoFit: on, following: automation.following,
                                          paused: automation.paused, deviationDb: automation.deviationDb),
                       help: Self.fitHelp, text: shown, detail: note ?? shown) {
            if automation.following {
                BlockButton("Keep", kind(on), height: 20) { automation.keep() }
                    .fixedSize()
                    .help(Self.keepHelp)
            } else if automation.paused {
                BlockButton("Resume", kind(on), height: 20) { automation.reenable() }
                    .fixedSize()
                    .help("Try following again from your own EQ.")
            }
            if suggestions.fitting {
                BusyMark().frame(width: 16, height: 20)
                Text("Fitting\u{2026}").font(Face.label)
            } else {
                BlockButton(automation.currentReference == nil ? "Fit" : "Re-fit", kind(on), height: 20) { fit() }
                    .fixedSize()
                    .disabled(!controller.canWriteNow)
                    .help(automation.currentReference == nil
                          ? "Fit a correction for these headphones from their measurement "
                            + "\u{2014} one click, with the recommended target. Opens Find "
                            + "if the headphones need choosing."
                          : "Fit this headphone's correction again with the recommended "
                            + "target, for the current band layout.")
            }
        }
    }

    private var trimBlock: some View {
        let on = automation.autoTrimOn
        let lines = AutomationReadout.trimLines(
            on: on, detecting: stageState.detectQuality,
            mode: automation.autoTrimMode, trim: automation.trim,
            baseline: automation.baseline, advisory: automation.advisory)
        let full = Self.sentenceCase(lines.first ?? "")
        let shown = Self.sentenceCase(lines.count > 1 ? lines[1] : lines.first ?? "")
        return EQBlock(title: "Auto-trim",
                       isOn: Binding(get: { automation.autoTrimOn }, set: {
                           controller.followSwitched()
                           automation.setAutoTrim(on: $0)
                       }),
                       word: Self.trimWord(on: on, detecting: stageState.detectQuality,
                                           mode: automation.autoTrimMode,
                                           learned: automation.baseline.isLearned),
                       help: Self.trimHelp, text: shown, detail: full) {
            BlockMenu(title: "Auto-trim mode", value: automation.autoTrimMode.label, kind: kind(on), height: 20) {
                ForEach(TrimMode.allCases) { mode in
                    Toggle(mode.label, isOn: Binding(get: { automation.autoTrimMode == mode },
                                                     set: { _ in automation.setAutoTrim(mode: mode) }))
                }
            }
            .fixedSize()
            .disabled(!on)
            InkSlider(title: "Auto-trim strength",
                      value: Binding(get: { automation.autoTrimStrength },
                                     set: { automation.setAutoTrim(strength: ($0 * 100).rounded() / 100) }),
                      range: 0...1, step: 0.01, keyStep: 0.05, small: true, onSolid: on,
                      format: { "\(Int(($0 * 100).rounded())) percent" })
                .frame(height: 20)
                .disabled(!on || automation.autoTrimMode == .audiophile)
        }
    }

    private func kind(_ on: Bool) -> BlockButtonStyle.Kind { on ? .inverse : .outline }
}

private struct EQBlockSwitchStyle: ToggleStyle {
    let word: String

    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: 7) {
                StateSquare(isOn: configuration.isOn, tone: configuration.isOn ? .inverse : .text)
                configuration.label.textCase(.uppercase).fixedSize()
                Spacer(minLength: 4)
                Text(verbatim: word).fixedSize()
            }
            .font(Face.label)
            .padding(.horizontal, 9)
            .padding(.top, 6)
            .frame(height: 26, alignment: .top)
            .contentShape(Rectangle())
        }
        .buttonStyle(.bare)
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
    }
}

private struct EQBlock<Actions: View>: View {
    let title: String
    @Binding var isOn: Bool
    let word: String
    let help: String
    let text: String
    let detail: String
    @ViewBuilder let actions: () -> Actions

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Toggle(isOn: $isOn) { Text(verbatim: title) }
                .toggleStyle(EQBlockSwitchStyle(word: word))
                .help(help)
            Text(verbatim: text)
                .font(Face.note)
                .foregroundStyle(isOn ? Tone.inverseMuted : Tone.secondary)
                .lineLimit(2)
                .frame(width: 182, height: 28, alignment: .topLeading)
                .padding(.leading, 9)
                .padding(.top, 1)
                .help(detail)
                .accessibilityLabel(Text(verbatim: text))
                .accessibilityValue(Text(verbatim: detail))
            HStack(spacing: 6) { actions() }
                .frame(height: 20)
                .padding(.horizontal, 9)
                .padding(.top, 3)
        }
        .foregroundStyle(isOn ? Tone.inverse : Tone.text)
        .frame(width: 200, height: 84, alignment: .topLeading)
        .background { if isOn { Rectangle().fill(Tone.text) } }
        .overlay { Rectangle().strokeBorder(isOn ? Tone.text : Tone.edge, lineWidth: 1).allowsHitTesting(false) }
    }
}
