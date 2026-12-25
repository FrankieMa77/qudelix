import SwiftUI

struct ShellStrip: View {
    @EnvironmentObject private var controller: QudelixController
    @EnvironmentObject private var automation: EqAutomation
    @EnvironmentObject private var tuner: ABTuner
    @EnvironmentObject private var tones: ToneTester
    @EnvironmentObject private var blind: BlindTuner
    @Environment(\.paneLink) private var link
    @State private var confirmingSave: Int?

    var body: some View {
        var facts = ShellFacts(controller: controller)
        facts.read(automation: automation, tuner: tuner, tones: tones, blind: blind)
        let content = StripContent.make(facts)
        let writable = controller.eqControlsEnabled
        let following = automation.following
        return HStack(spacing: Metric.gap) {
            VStack(alignment: .leading, spacing: 0) {
                headline(content, writable: writable).frame(height: 25)
                line(content, writable: writable, following: following).frame(height: 18)
            }
            Spacer(minLength: 0)
            step(redo: false, enabled: controller.canUndo && writable && !following)
            step(redo: true, enabled: controller.canRedo && writable && !following)
        }
        .padding(.horizontal, Metric.margin)
        .frame(width: Metric.width, height: Metric.strip)
        .overlay(alignment: .bottom) { Rectangle().fill(Tone.rule).frame(height: 1).allowsHitTesting(false) }
        .slotOverwriteConfirmation($confirmingSave)
    }

    @ViewBuilder
    private func headline(_ content: StripContent, writable: Bool) -> some View {
        if content.opensMenu {
            Menu {
                ForEach(0..<QudelixController.presetCount, id: \.self) { slot in
                    Toggle(isOn: Binding(get: { controller.activePreset == slot },
                                         set: { _ in controller.loadPreset(slot) })) {
                        Text(verbatim: controller.presetLabel(slot))
                    }
                    .disabled(!writable)
                }
                Divider()
                Button("Library\u{2026}") { link.open(.presets, 1) }
            } label: {
                HStack(spacing: 7) {
                    title(content.headline)
                    Text(verbatim: "▾").font(Face.label).foregroundStyle(Tone.muted)
                }
                .contentShape(Rectangle())
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: "Preset"))
                .accessibilityValue(Text(verbatim: content.headline))
            }
            .menuStyle(.button)
            .buttonStyle(.bare)
            .menuIndicator(.hidden)
        } else {
            title(content.headline)
                .accessibilityLabel(Text(verbatim: content.headline))
                .accessibilityAddTraits(.isHeader)
        }
    }

    private func title(_ headline: String) -> some View {
        Text(verbatim: headline.uppercased())
            .font(Face.headline)
            .foregroundStyle(Tone.text)
            .lineLimit(1)
            .truncationMode(.tail)
    }

    private func line(_ content: StripContent, writable: Bool, following: Bool) -> some View {
        HStack(spacing: 10) {
            Text(verbatim: content.line.uppercased())
                .font(Face.label)
                .foregroundStyle(Tone.muted)
                .lineLimit(1)
                .accessibilityLabel(Text(verbatim: content.line))
            ForEach(content.actions, id: \.self) { action in
                control(action, writable: writable, following: following)
            }
        }
    }

    @ViewBuilder
    private func control(_ action: StripContent.Action, writable: Bool, following: Bool) -> some View {
        switch action {
        case .update:
            BlockButton("Update", .plain, height: 18) {
                guard let active = controller.activePreset else { return }
                controller.savePreset(active)
            }
            .fixedSize()
            .disabled(controller.activePreset == nil || !writable || following)
            .help(updateHelp)
        case .save:
            SlotMenu(title: "Save to slot\u{2026}", kind: .plain, height: 18) { slot in
                if controller.presetNames[slot] == nil {
                    controller.savePreset(slot)
                } else {
                    confirmingSave = slot
                }
            }
            .disabled(!writable || following)
            .help(controller.eqControlsHelp ?? "")
        case .keep:
            BlockButton("Keep", .plain, height: 18) { automation.keep() }
                .fixedSize()
                .help(AutomationPanel.keepHelp)
        case .resume:
            BlockButton("Resume", .plain, height: 18) { automation.reenable() }
                .fixedSize()
                .help("Try following again from your own EQ.")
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

    private func step(redo: Bool, enabled: Bool) -> some View {
        let word = redo ? "Redo" : "Undo"
        let label = redo ? controller.redoLabel : controller.undoLabel
        let name = label.map { "\(word) \($0)" } ?? word
        return BlockButton(word, spoken: name) {
            controller.stepEdit(redo: redo, following: automation.following)
        }
        .fixedSize()
        .disabled(!enabled)
        .help(label.map { "\(word) \($0)" } ?? (redo ? "Nothing to redo" : "Nothing to undo"))
    }
}
