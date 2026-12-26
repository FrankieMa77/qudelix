import SwiftUI

struct MoreMenu<Content: View>: View {
    let name: String
    @ViewBuilder let content: () -> Content

    private struct Dots: View {
        @Environment(\.isEnabled) private var enabled

        var body: some View {
            Text(verbatim: "\u{2022}\u{2022}\u{2022}")
                .font(Face.label)
                .foregroundStyle(enabled ? Tone.text : Tone.muted)
                .frame(width: 24, height: 28)
                .contentShape(Rectangle())
        }
    }

    var body: some View {
        Menu(content: content) {
            Dots().accessibilityLabel(Text(verbatim: "More actions for " + name))
        }
        .menuStyle(.button)
        .buttonStyle(.bare)
        .menuIndicator(.hidden)
        .fixedSize()
    }
}

struct PresetsView: View {
    @Binding var part: Int
    @EnvironmentObject private var find: FindForm
    @EnvironmentObject private var slots: SlotForm
    @EnvironmentObject var controller: QudelixController
    @EnvironmentObject var automation: EqAutomation
    @EnvironmentObject var profileRules: ProfileRules
    @State private var confirmingSave: Int?
    @State private var startsTyping = false
    @FocusState private var nameFocused: Bool

    init(part: Binding<Int> = .constant(0)) {
        _part = part
    }

    static let offlineNote = "The 5K isn\u{2019}t connected. You can organise presets "
        + "here; applying one needs the device."
    static func emptyBankNote(_ group: QxEqGroup) -> String {
        let other = group == .b20 ? "10" : "20"
        return "No named presets in \(group.bandCount)-band mode. The 5K keeps separate slots for each mode; "
            + "presets saved in \(other)-band mode come back when you switch to it."
    }

    static let saveHereLabel = "Save here"
    static let overwriteTitle = "Replace the preset in this slot?"

    static let unnamedSlotTitle = "Save to this slot?"

    static func overwriteTitle(name: String?) -> String {
        name == nil ? unnamedSlotTitle : overwriteTitle
    }

    static func overwriteMessage(slot: Int, name: String?) -> String {
        guard let name else {
            return "Slot \(slot + 1) has no name, and the 5K does not say whether it holds a preset. "
                + "Writing replaces anything there, and the device keeps no copy."
        }
        return "Slot \(slot + 1), \u{201C}" + name + "\u{201D}, holds a preset on the "
            + "device. Writing replaces it, and the device keeps no copy."
    }

    static let saveWhileFollowingHelp = "Overwrite this slot with your own EQ \u{2014} "
        + "the gains Auto-fit or Auto-trim is moving aren\u{2019}t saved."

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Segment("Presets", selection: $part,
                    items: [(0, "Slots"), (1, "Library"), (2, "Find"), (3, "AI"), (4, "Apps")])

            section
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .frame(height: 460, alignment: .top)
                .padding(.horizontal, Metric.margin)
                .clipped()
                .padding(.horizontal, -Metric.margin)
        }
        .padding(.horizontal, Metric.margin)
        .padding(.top, 12)
        .frame(height: Metric.pane, alignment: .top)
        .slotOverwriteConfirmation($confirmingSave)
    }

    @ViewBuilder
    private var section: some View {
        switch part {
        case 1:
            VStack(alignment: .leading, spacing: 8) {
                offline
                PresetLibraryView()
            }
        case 2:
            ImportView(autoEq: find.autoEq, optimizer: find.optimizer)
        case 3:
            AIPresetSection()
        case 4:
            AppsSection()
        default:
            slotsPart
        }
    }

    private var connected: Bool {
        if case .connected = controller.connection { return true }
        return false
    }

    @ViewBuilder
    private var offline: some View {
        if !connected { NoteBlock(Self.offlineNote) }
    }

    private var slotsPart: some View {
        let enabled = controller.eqControlsEnabled
        return VStack(alignment: .leading, spacing: 10) {
            offline
            if connected, controller.presetNames.isEmpty, controller.slotReported, !controller.eqSettling {
                NoteBlock(Self.emptyBankNote(controller.eqGroup))
            } else if controller.activePreset == nil {
                NoteBlock("Current EQ is a custom setting, not a saved slot.")
            }
            if let suggestion = profileRules.suggestion {
                offer(suggestion)
            }
            VStack(spacing: 6) {
                slotList(enabled: enabled)
                ProfilesView()
            }
        }
        .padding(.bottom, 6)
    }

    private func slotList(enabled: Bool) -> some View {
        ScrollViewReader { proxy in
            ListScroll(inset: 10) {
                VStack(spacing: 0) {
                    ForEach(0..<QudelixController.presetCount, id: \.self) { i in
                        presetRow(i, enabled: enabled).id(i)
                    }
                }
            }
            .onAppear {
                if let active = controller.activePreset { proxy.scrollTo(active) }
            }
        }
        .frame(maxHeight: .infinity)
    }

    private func offer(_ suggestion: ProfileRules.Suggestion) -> some View {
        var question = "Switch to \u{201C}" + suggestion.presetLabel
            + "\u{201D} for " + suggestion.outputName + "?"
        if controller.activePreset == nil {
            question += "\nYour current EQ is a custom setting that isn't saved "
                + "to a slot \u{2014} switching will replace it."
        }
        return NoteBlock(question) {
            BlockButton("Switch", .solid, height: 22) { profileRules.confirmSuggestion() }
            BlockButton("Not now", height: 22) { profileRules.dismissSuggestion() }
        }
    }

    private func refusal() -> Text {
        if let busy = controller.eqControlsHelp { return Text(verbatim: busy) }
        return Text("The 5K isn\u{2019}t taking EQ writes right now.")
    }

    private func commitRename(_ i: Int) {
        guard controller.eqControlsEnabled else { return }
        controller.setPresetName(i, slots.draft)
        slots.renaming = nil
    }

    private func saveToSlot(_ i: Int) {
        confirmingSave = i
    }

    private func presetRow(_ i: Int, enabled: Bool) -> some View {
        let isActive = controller.activePreset == i
        return HStack(spacing: 8) {
            Text(verbatim: "\(i + 1)")
                .font(Face.data)
                .foregroundStyle(Tone.muted)
                .frame(width: 18, alignment: .trailing)
            if slots.renaming == i {
                renameFields(i, enabled: enabled)
            } else {
                slotActions(i, enabled: enabled, active: isActive)
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 32)
        .background { if isActive { Rectangle().fill(Tone.raised) } }
        .overlay(alignment: .leading) {
            if isActive { Rectangle().fill(Tone.text).frame(width: 4) }
        }
    }

    private func renameFields(_ i: Int, enabled: Bool) -> some View {
        HStack(spacing: 8) {
            BlockField(title: "Slot name", text: $slots.draft,
                       prompt: "Name \u{2014} leave empty to clear", height: 24,
                       onSubmit: { commitRename(i) })
                .focused($nameFocused)
                .onAppear {
                    guard startsTyping else { return }
                    startsTyping = false
                    Task { @MainActor in nameFocused = true }
                }
            BlockButton("Save", .solid, height: 22) { commitRename(i) }
                .fixedSize()
                .disabled(!enabled)
                .help(enabled ? Text("Rename this slot on the device.") : refusal())
            BlockButton("Cancel", height: 22) { slots.renaming = nil }
                .fixedSize()
        }
        .onExitCommand { slots.renaming = nil }
    }

    private func slotActions(_ i: Int, enabled: Bool, active: Bool) -> some View {
        let named = controller.presetNames[i] != nil
        let label = controller.presetLabel(i)
        return HStack(spacing: 8) {
            Text(verbatim: label)
                .font(active ? Face.body.weight(.semibold) : Face.body)
                .foregroundStyle(named ? Tone.text : Tone.muted)
                .lineLimit(1)
                .truncationMode(.tail)
            if active {
                Text(verbatim: "active".uppercased())
                    .font(Face.label)
                    .foregroundStyle(Tone.muted)
                    .fixedSize()
                    .accessibilityLabel(Text(verbatim: "active"))
            }
            Spacer(minLength: 0)
            BlockButton("Load", height: 22, spoken: "Load " + label) { controller.loadPreset(i) }
                .fixedSize()
                .disabled(!enabled)
                .help(enabled ? Text(verbatim: "Load " + label) : refusal())
            BlockButton(Self.saveHereLabel, height: 22,
                        spoken: "Save the current EQ to " + label) { saveToSlot(i) }
                .fixedSize()
                .disabled(!enabled)
                .help(!enabled ? refusal()
                      : automation.following ? Text(verbatim: Self.saveWhileFollowingHelp)
                      : Text("Overwrite this slot with the current EQ"))
            MoreMenu(name: label) {
                Button("Rename\u{2026}") {
                    slots.draft = controller.presetNames[i] ?? ""
                    startsTyping = true
                    slots.renaming = i
                }
            }
            .disabled(!enabled)
            .help(enabled ? Text("Rename this slot on the device.") : refusal())
        }
    }
}
