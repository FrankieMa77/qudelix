import SwiftUI

struct EqualizerPane: View {
    @Binding var part: Int
    @Binding var selected: Int?
    @Binding var editing: Int?
    @EnvironmentObject private var controller: QudelixController
    @EnvironmentObject private var automation: EqAutomation

    var body: some View {
        VStack(spacing: 14) {
            curve
            BandInspector(selected: $selected)
            EqEditorView(editingBand: $editing)
        }
        .padding(14)
        .frame(maxHeight: .infinity, alignment: .top)
        .onDisappear { editing = nil }
    }

    private var curve: some View {
        let lines = AutomationReadout.lines(AutomationReadout.inputs(automation, controller))
        let readOnly = automation.following || controller.byEarSessionActive
        let zero: ((Int) -> Void)? = readOnly ? nil : { controller.zeroBand($0) }
        let change: ((Int, QxEqBandValue) -> Void)? = readOnly
            ? nil : { controller.updateBand($0, $1) }
        return EQCurveView(bands: controller.bands,
                           preGain: controller.preGain,
                           highlighted: editing,
                           requested: lines.reference == nil ? controller.requestedCorrection : nil,
                           reference: lines.reference,
                           trimLine: lines.trim,
                           readOnly: readOnly,
                           mutedBands: controller.mutedBands,
                           enabled: controller.eqEnabled,
                           selectedBand: selected,
                           onSelectBand: { selected = $0 },
                           onZeroBand: zero,
                           onBandChanged: change,
                           onDragBand: { editing = $0 })
            .frame(height: 104)
    }
}

struct EqEditorView: View {
    @EnvironmentObject var controller: QudelixController
    @EnvironmentObject var automation: EqAutomation
    @Binding var editingBand: Int?
    @State private var confirmingSave: Int?
    @State private var automationOpen = false

    var automationForced: Bool {
        automation.autoFit || automation.autoTrimOn || automation.following
            || automation.currentReference != nil
    }

    var body: some View {
        VStack(spacing: 9) {
            HStack {
                Toggle(isOn: Binding(get: { controller.eqEnabled },
                                     set: { controller.setEqEnabled($0) })) {
                    Text("Equalizer").font(.system(size: 11, weight: .medium))
                }
                .toggleStyle(.switch)
                .controlSize(.mini)
                .disabled(controller.byEarSessionActive)
                .help(controller.eqControlsHelp ?? "")

                undoButton
                redoButton

                Spacer()

                Text("Pre-gain").font(.system(size: 10)).foregroundStyle(.secondary)
                Slider(value: Binding(get: { controller.preGain },
                                      set: { controller.setPreGain($0) }),
                       in: EQHeadroom.range, step: 0.5)
                    .frame(width: 92)
                    .disabled(automation.following || controller.byEarSessionActive)
                    .accessibilityLabel("Pre-gain in decibels")
                    .accessibilityValue(DisplayFormat.accessibleDecibels(controller.preGain))
                Text(DisplayFormat.signed(controller.preGain))
                    .font(.system(size: 10).monospacedDigit())
                    .frame(width: 30, alignment: .trailing)
            }

            headroomRow

            if automationForced || automationOpen {
                AutomationPanel()
            }

            Divider()

            bandTable
                .frame(maxHeight: .infinity, alignment: .top)
                .opacity(controller.eqEnabled ? 1 : 0.45)
                .disabled(!controller.eqEnabled || controller.byEarSessionActive)

            Divider()

            HStack {
                Button("Flatten") { controller.flatten() }
                    .disabled(automation.following || !controller.eqControlsEnabled)
                    .help(controller.eqControlsHelp
                          ?? "Take every band's gain to zero, keeping the "
                          + "frequencies, filter types and Q they have now.")
                Button("Reset") { controller.resetBandLayout() }
                    .disabled(automation.following || !controller.eqControlsEnabled)
                    .help(controller.eqControlsHelp
                          ?? "Put the bands back to the factory layout for this mode: "
                          + "peak filters on the default frequencies, 0 dB, Q 1.")
                Picker("", selection: Binding(
                    get: { controller.eqGroup == .b20 },
                    set: { controller.setEqMode(twentyBand: $0) })) {
                    Text("10").tag(false)
                    Text("20").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.mini)
                .frame(width: 76)
                .disabled(automation.following || controller.byEarSessionActive)
                .accessibilityLabel("Number of EQ bands")
                .help(controller.eqControlsHelp
                      ?? "EQ bands. The two modes keep separate presets, so "
                      + "switching changes the active curve.")
                Spacer()
                Button("Update") {
                    guard let active = controller.activePreset else { return }
                    controller.savePreset(active)
                }
                .disabled(controller.activePreset == nil || !controller.eqControlsEnabled
                          || automation.following)
                .help(updateHelp)
                Menu("Save to slot…") {
                    ForEach(0..<QudelixController.presetCount, id: \.self) { i in
                        Button {
                            saveToSlot(i)
                        } label: {
                            Text(verbatim: controller.presetLabel(i))
                        }
                    }
                }
                .fixedSize()
                .disabled(automation.following || !controller.eqControlsEnabled)
                .help(controller.eqControlsHelp ?? "")
            }
            .controlSize(.small)
            .font(.system(size: 11))
        }
        .frame(maxHeight: .infinity)
        .slotOverwriteConfirmation($confirmingSave)
    }

    private func saveToSlot(_ i: Int) {
        if controller.presetNames[i] != nil {
            confirmingSave = i
        } else {
            controller.savePreset(i)
        }
    }

    private var updateHelp: Text {
        if let busy = controller.eqControlsHelp { return Text(verbatim: busy) }
        guard let active = controller.activePreset else {
            return Text("No slot is active \u{2014} load or save one first.")
        }
        return Text(verbatim: "Overwrite " + controller.presetLabel(active)
                    + " with the current EQ")
    }

    private var undoButton: some View {
        Button {
            controller.undoEqEdit()
        } label: {
            Image(systemName: "arrow.uturn.backward").font(.system(size: 9))
                .accessibilityLabel(controller.undoLabel.map { "Undo \($0)" } ?? "Undo")
        }
        .controlSize(.mini)
        .disabled(!controller.canUndo || !controller.eqControlsEnabled || automation.following)
        .keyboardShortcut("z", modifiers: .command)
        .help(controller.undoLabel.map { "Undo \($0)" } ?? "Nothing to undo")
    }

    private var redoButton: some View {
        Button {
            controller.redoEqEdit()
        } label: {
            Image(systemName: "arrow.uturn.forward").font(.system(size: 9))
                .accessibilityLabel(controller.redoLabel.map { "Redo \($0)" } ?? "Redo")
        }
        .controlSize(.mini)
        .disabled(!controller.canRedo || !controller.eqControlsEnabled || automation.following)
        .keyboardShortcut("z", modifiers: [.command, .shift])
        .help(controller.redoLabel.map { "Redo \($0)" } ?? "Nothing to redo")
    }
}

extension EqEditorView {
    @ViewBuilder
    var headroomRow: some View {
        let advice = controller.eqHeadroom
        HStack(spacing: 6) {
            if let busy = controller.eqControlsHelp {
                Text(verbatim: busy)
                    .fixedSize(horizontal: false, vertical: true)
            } else if automation.following {
                Text(AutomationReadout.readOnlyHelp)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(headroomText(advice))
            }
            Spacer()
            if !automationForced {
                Button(automationOpen ? "Hide auto" : "Auto\u{2026}") {
                    automationOpen.toggle()
                }
                .buttonStyle(.link)
                .controlSize(.mini)
                .font(.system(size: 10, weight: .regular))
                .foregroundStyle(.secondary)
                .help("Auto-fit makes the 5K follow a measured correction, and Auto-trim "
                      + "nudges the balance toward the one you usually listen to \u{2014} "
                      + "both by moving gains on the 5K, never in your saved presets.")
            }
            if !automation.following, !controller.byEarSessionActive,
               let suggestion = advice.suggestion {
                Button(String(format: "Set %.1f dB", suggestion)) {
                    controller.applySuggestedPreGain()
                }
                .controlSize(.mini)
                .font(.system(size: 10))
                .help("Attenuates ahead of the filters by as much as the bands "
                      + "boost, so the equalizer passes on no more level than it "
                      + "was given. Clipping already in the source is untouched.")
            }
        }
        .font(.system(size: 9))
        .foregroundStyle(.secondary)
    }

    private func headroomText(_ advice: EQHeadroom.Advice) -> String {
        guard advice.peakBoost >= 0.05 else { return "No band boost to offset." }
        let boost = String(format: "Bands boost by up to %.1f dB", advice.peakBoost)
        if advice.shortfall >= 0.05 {
            return boost + String(format: " — %.1f dB more than pre-gain can take back.",
                                  advice.shortfall)
        }
        return advice.suggestion == nil ? boost + "; pre-gain covers it." : boost + "."
    }

    @ViewBuilder
    var bandTable: some View {
        let grid = Grid(alignment: .leading, horizontalSpacing: 6, verticalSpacing: 5) {
            GridRow {
                Text("").frame(width: 12)
                Text("Type").font(.system(size: 9)).foregroundStyle(.secondary).frame(width: 58)
                Text("Hz").font(.system(size: 9)).foregroundStyle(.secondary).frame(width: 50, alignment: .trailing)
                Text("Gain").font(.system(size: 9)).foregroundStyle(.secondary)
                Text("").frame(width: 32)
                Text("Q").font(.system(size: 9)).foregroundStyle(.secondary).frame(width: 42, alignment: .trailing)
                Text("").frame(width: 16)
            }
            ForEach(0..<controller.bandCount, id: \.self) { i in
                BandRow(index: i, editingBand: $editingBand)
            }
        }
        ScrollView { grid.padding(.trailing, 4).disabled(automation.following) }
            .scrollIndicators(.visible)
    }
}

struct BandInspector: View {
    @EnvironmentObject var controller: QudelixController
    @EnvironmentObject var automation: EqAutomation
    @Binding var selected: Int?

    static let height: CGFloat = 48
    static let qFloor = 0.25
    static let qCeiling = 10.0

    var body: some View {
        if let i = selected, controller.bands.indices.contains(i),
           i < controller.bandCount {
            detail(i, controller.bands[i])
                .frame(height: Self.height)
                .frame(maxWidth: .infinity)
                .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
                .opacity(controller.eqEnabled ? 1 : 0.45)
                .disabled(!controller.eqEnabled || automation.following
                           || controller.byEarSessionActive)
        }
    }

    @ViewBuilder
    private func detail(_ i: Int, _ band: QxEqBandValue) -> some View {
        let editsGain = band.filter == .bypass || band.filter.hasGain
        VStack(spacing: 3) {
            HStack(spacing: 7) {
                Text("Band " + String(i + 1))
                    .font(.system(size: 10, weight: .semibold).monospacedDigit())
                Picker("", selection: Binding(get: { band.filter },
                                              set: set(i) { $0.filter = $1 })) {
                    ForEach(QxFilter.allCases) { f in Text(f.shortLabel).tag(f) }
                }
                .labelsHidden()
                .controlSize(.mini)
                .frame(width: 58)
                .accessibilityLabel("Band \(i + 1) filter type")
                Text(String(band.freq) + " Hz")
                    .font(.system(size: 10).monospacedDigit())
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Flat") { controller.zeroBand(i) }
                    .controlSize(.mini)
                    .font(.system(size: 10))
                    .help("Take this band back to nothing")
                Button { selected = nil } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                        .accessibilityLabel("Done with band \(i + 1)")
                }
                .buttonStyle(.plain)
            }
            HStack(spacing: 7) {
                Text("Gain")
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
                Slider(value: Binding(get: { band.gain }, set: set(i) { $0.gain = $1 }),
                       in: -12...12)
                    .controlSize(.mini)
                    .disabled(!editsGain)
                    .accessibilityLabel("Band \(i + 1) gain in decibels")
                    .accessibilityValue(DisplayFormat.accessibleDecibels(band.gain))
                Text(editsGain ? DisplayFormat.signed(band.gain) : "—")
                    .font(.system(size: 10).monospacedDigit())
                    .foregroundStyle(editsGain ? .primary : .secondary)
                    .frame(width: 30, alignment: .trailing)
                Text("Q")
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
                Slider(value: Binding(get: { log10(min(max(band.q, Self.qFloor),
                                                       Self.qCeiling)) },
                                      set: set(i) { $0.q = (pow(10, $1) * 100).rounded() / 100 }),
                       in: log10(Self.qFloor)...log10(Self.qCeiling))
                    .controlSize(.mini)
                    .accessibilityLabel("Band \(i + 1) Q")
                    .accessibilityValue(String(format: "%.2f", band.q))
                Text(String(format: "%.2f", band.q))
                    .font(.system(size: 10).monospacedDigit())
                    .frame(width: 28, alignment: .trailing)
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
    }

    private func set<T>(_ index: Int,
                        _ apply: @escaping (inout QxEqBandValue, T) -> Void) -> (T) -> Void {
        { newValue in
            guard controller.bands.indices.contains(index) else { return }
            var b = controller.bands[index]
            apply(&b, newValue)
            controller.updateBand(index, b)
        }
    }
}

private struct BandNumberField<Value>: View {
    let shown: String
    let width: CGFloat
    let label: String
    let parse: (String) -> Value?
    let format: (Value) -> String
    let commit: (Value) -> String
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField("", text: $text)
            .textFieldStyle(.roundedBorder)
            .controlSize(.mini)
            .font(.system(size: 10).monospacedDigit())
            .multilineTextAlignment(.trailing)
            .frame(width: width)
            .focused($focused)
            .accessibilityLabel(label)
            .onAppear { text = shown }
            .onChange(of: shown) { _, new in
                if !focused { text = new }
            }
            .onChange(of: focused) { _, nowFocused in
                if !nowFocused { settle() }
            }
            .onSubmit { settle() }
    }

    private func settle() {
        let outcome = NumberEntry.resolve(typed: text, shown: shown, parse: parse, format: format)
        text = outcome.display
        if let value = outcome.change { text = commit(value) }
    }
}

struct BandRow: View {
    @EnvironmentObject var controller: QudelixController
    let index: Int
    @Binding var editingBand: Int?

    var body: some View {
        let band = controller.bands.indices.contains(index)
            ? controller.bands[index] : QxEqBandValue()
        let muted = controller.isBandMuted(index)
        let editsGain = band.filter == .bypass || band.filter.hasGain
        GridRow {
            Text("\(index + 1)")
                .font(.system(size: 9).monospacedDigit())
                .foregroundStyle(.tertiary)
                .frame(width: 12)

            Picker("", selection: Binding(get: { band.filter }, set: { set { $0.filter = $1 } ($0) })) {
                ForEach(QxFilter.allCases) { f in Text(f.shortLabel).tag(f) }
            }
            .labelsHidden()
            .controlSize(.mini)
            .frame(width: 58)
            .accessibilityLabel("Band \(index + 1) filter type")

            BandNumberField(shown: NumberEntry.formatFrequency(band.freq), width: 50,
                            label: "Band \(index + 1) frequency in hertz",
                            parse: NumberEntry.parseFrequency,
                            format: NumberEntry.formatFrequency) { hz in
                set { $0.freq = $1 } (hz)
                return NumberEntry.formatFrequency(liveBand?.freq ?? band.freq)
            }

            Slider(value: Binding(get: { band.gain }, set: { set { $0.gain = $1 } ($0) }),
                   in: -12...12,
                   onEditingChanged: { editing in editingBand = editing ? index : nil })
                .controlSize(.mini)
                .disabled(!editsGain)
                .accessibilityLabel("Band \(index + 1) gain in decibels")
                .accessibilityValue(DisplayFormat.accessibleDecibels(band.gain))

            Text(editsGain ? DisplayFormat.signed(band.gain) : "—")
                .font(.system(size: 10).monospacedDigit())
                .foregroundStyle(editsGain && band.gain != 0 ? .primary : .secondary)
                .frame(width: 32, alignment: .trailing)

            BandNumberField(shown: NumberEntry.formatQ(band.q), width: 42,
                            label: "Band \(index + 1) Q",
                            parse: NumberEntry.parseQ,
                            format: NumberEntry.formatQ) { q in
                set { $0.q = $1 } (q)
                return NumberEntry.formatQ(liveBand?.q ?? band.q)
            }

            GlyphButton(action: { controller.setBandMuted(index, !muted) }) {
                Image(systemName: muted ? "speaker.slash.fill" : "speaker.wave.2")
                    .accessibilityLabel(muted ? "Unmute band \(index + 1)"
                                              : "Mute band \(index + 1)")
                    .font(.system(size: 9))
                    .foregroundStyle(muted ? Color.orange : Color.secondary)
            }
            .frame(width: 16)
            .disabled(band.filter == .bypass && !muted)
            .help(muted ? "Bring this band back — its gain hasn't changed"
                        : "Silence this band, keeping its gain")
        }
        .opacity(band.filter == .bypass ? (muted ? 0.62 : 0.45) : 1)
    }

    private var liveBand: QxEqBandValue? {
        controller.bands.indices.contains(index) ? controller.bands[index] : nil
    }

    private func set<T>(_ apply: @escaping (inout QxEqBandValue, T) -> Void) -> (T) -> Void {
        { newValue in
            guard controller.bands.indices.contains(index) else { return }
            var b = controller.bands[index]
            apply(&b, newValue)
            controller.updateBand(index, b)
        }
    }
}
