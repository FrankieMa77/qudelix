import SwiftUI

enum PresetSectionStorage {
    static let slotsOpen = "presets.section.slots.open"
    static let libraryOpen = "presets.section.library.open"
}

struct PresetsView: View {
    @Binding var part: Int
    @EnvironmentObject private var find: FindForm
    @EnvironmentObject var controller: QudelixController
    @EnvironmentObject var automation: EqAutomation
    @State private var renaming: Int?
    @State private var draftName = ""
    @State private var confirmingSave: Int?
    @FocusState private var nameFocused: Bool
    @AppStorage(PresetSectionStorage.slotsOpen) private var slotsExpanded = false

    init(part: Binding<Int> = .constant(0)) {
        _part = part
    }

    private var slotsSummary: String {
        guard let active = controller.activePreset else { return "custom setting" }
        return "slot " + String(active + 1) + " \u{00B7} " + controller.presetLabel(active)
    }

    static let offlineNote = "The 5K isn\u{2019}t connected. You can organise presets "
        + "here; applying one needs the device."
    static let saveHereLabel = "Save here"
    static let overwriteTitle = "Replace the preset in this slot?"

    static func overwriteMessage(slot: Int, name: String) -> String {
        "Slot \(slot + 1), \u{201C}" + name + "\u{201D}, holds a preset on the "
            + "device. Writing replaces it, and the device keeps no copy."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Segment("Presets section", selection: $part,
                    items: [(0, "Slots"), (1, "Library"), (2, "Find"), (3, "AI"), (4, "Apps")])

            if !connected {
                Text(verbatim: Self.offlineNote)
                    .font(.system(size: 10))
                    .foregroundStyle(Color.cautionText)
                    .fixedSize(horizontal: false, vertical: true)
            }

            switch part {
            case 1:
                PresetLibraryView()
            case 2:
                ImportView(autoEq: find.autoEq, optimizer: find.optimizer)
            case 3:
                AIPresetSection()
            case 4:
                AppsSection()
            default:
                DisclosureGroup(isExpanded: $slotsExpanded) {
                    VStack(alignment: .leading, spacing: 3) {
                        if controller.activePreset == nil {
                            Text("Current EQ is a custom setting, not a saved slot.")
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                        }
                        ForEach(0..<QudelixController.presetCount, id: \.self) { i in
                            presetRow(i)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 6)
                } label: {
                    HStack(spacing: 6) {
                        Text("On the 5K").font(.system(size: 11, weight: .medium))
                        if !slotsExpanded {
                            Text(verbatim: slotsSummary)
                                .font(.system(size: 9))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                    }
                }

                Divider()
                ProfilesView()
            }
        }
        .slotOverwriteConfirmation($confirmingSave)
    }

    private var connected: Bool {
        if case .connected = controller.connection { return true }
        return false
    }

    private var eqWriteRefusal: Text {
        if let busy = controller.eqControlsHelp { return Text(verbatim: busy) }
        return Text("The 5K isn\u{2019}t taking EQ writes right now.")
    }

    static let saveWhileFollowingHelp = "Overwrite this slot with your own EQ \u{2014} "
        + "the gains Auto-fit or Auto-trim is moving aren\u{2019}t saved."

    private func commitRename(_ i: Int) {
        guard controller.eqControlsEnabled else { return }
        controller.setPresetName(i, draftName)
        renaming = nil
    }

    private func saveToSlot(_ i: Int) {
        if controller.presetNames[i] != nil {
            confirmingSave = i
        } else {
            controller.savePreset(i)
        }
    }

    private func presetRow(_ i: Int) -> some View {
        let isActive = controller.activePreset == i
        let named = controller.presetNames[i] != nil
        return HStack(spacing: 8) {
            Text("\(i + 1)")
                .font(.system(size: 9).monospacedDigit())
                .foregroundStyle(.tertiary)
                .frame(width: 16, alignment: .trailing)
            if renaming == i {
                TextField("", text: $draftName,
                          prompt: Text("Name \u{2014} leave empty to clear"))
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11))
                    .controlSize(.small)
                    .focused($nameFocused)
                    .onSubmit { commitRename(i) }
                Button("Save") { commitRename(i) }
                    .controlSize(.mini)
                    .font(.system(size: 10))
                    .disabled(!controller.eqControlsEnabled)
                    .help(controller.eqControlsEnabled
                          ? Text("Rename this slot on the device.")
                          : eqWriteRefusal)
                Button("Cancel") { renaming = nil }
                    .controlSize(.mini)
                    .font(.system(size: 10))
            } else {
                Text(verbatim: controller.presetLabel(i))
                    .font(.system(size: 11, weight: isActive ? .semibold : .regular))
                    .foregroundStyle(named ? .primary : .secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer()
                if isActive {
                    Text("active").font(.system(size: 9)).foregroundStyle(Color.accentColor)
                }
                Button {
                    draftName = controller.presetNames[i] ?? ""
                    renaming = i
                    DispatchQueue.main.async { nameFocused = true }
                } label: {
                    Image(systemName: "pencil").font(.system(size: 9))
                        .accessibilityLabel(Text(verbatim: "Rename "
                                                 + controller.presetLabel(i)))
                }
                .controlSize(.mini)
                .disabled(!controller.eqControlsEnabled)
                .help(controller.eqControlsEnabled
                      ? Text("Rename this slot on the device.")
                      : eqWriteRefusal)
                Button("Load") { controller.loadPreset(i) }
                    .controlSize(.mini)
                    .disabled(!controller.eqControlsEnabled)
                    .font(.system(size: 10))
                    .accessibilityLabel(Text(verbatim: "Load "
                                             + controller.presetLabel(i)))
                    .help(controller.eqControlsEnabled
                          ? Text(verbatim: "Load " + controller.presetLabel(i))
                          : eqWriteRefusal)
                Button(Self.saveHereLabel) { saveToSlot(i) }
                    .controlSize(.mini)
                    .disabled(!controller.eqControlsEnabled)
                    .font(.system(size: 10))
                    .accessibilityLabel(Text(verbatim: "Save the current EQ to "
                                             + controller.presetLabel(i)))
                    .help(!controller.eqControlsEnabled
                          ? eqWriteRefusal
                          : automation.following
                          ? Text(verbatim: Self.saveWhileFollowingHelp)
                          : Text("Overwrite this slot with the current EQ"))
            }
        }
        .padding(.horizontal, 7).padding(.vertical, 4)
        .background(isActive ? AnyShapeStyle(Color.accentColor.opacity(0.12))
                             : AnyShapeStyle(Color.clear),
                    in: RoundedRectangle(cornerRadius: 5))
    }
}
