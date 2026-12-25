import AppKit
import SwiftUI

struct PresetLibraryView: View {
    @EnvironmentObject var controller: QudelixController
    @EnvironmentObject var library: PresetLibrary
    @EnvironmentObject var profileRules: ProfileRules
    @EnvironmentObject var suggestions: HeadphoneSuggestions
    @EnvironmentObject var form: LibraryForm

    @State private var deleting: LibraryPreset?
    @State private var startsTyping = false
    @FocusState private var nameFocused: Bool

    private var outputUID: String? { profileRules.currentOutputUID }
    private var outputName: String { profileRules.currentOutputName ?? "" }
    private var mine: [LibraryPreset] { library.visible(for: outputUID) }
    private var others: [LibraryPreset] { library.otherOutputs(for: outputUID) }

    static let saveButtonLabel = "Save to library\u{2026}"
    static let applyLinkLabel = "Apply"
    static let deleteMessage = "This preset is only on this Mac. It can\u{2019}t be "
        + "recovered."

    static func deleteTitle(_ name: String) -> String {
        "Delete \u{201C}" + name + "\u{201D}?"
    }

    var body: some View {
        let enabled = controller.eqControlsEnabled
        return VStack(alignment: .leading, spacing: 8) {
            headphoneRow
            suggestionRow(enabled: enabled)

            if let message = library.lastMessage {
                NoteBlock(message, closeName: "Dismiss this message") {
                    library.clearMessage()
                }
                .help("Dismiss this message")
            }

            if controller.activePreset == nil {
                NoteBlock("Your current EQ is a custom setting that isn't saved to a "
                    + "slot \u{2014} applying a preset will replace it.")
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if mine.isEmpty {
                        Text("Nothing saved on this Mac yet.")
                            .font(Face.body)
                            .foregroundStyle(Tone.muted)
                            .frame(height: 44)
                    } else {
                        ForEach(mine) { row($0, enabled: enabled) }
                    }
                    if !others.isEmpty {
                        Fold(title: "Other outputs (\(others.count))", isOpen: $form.showOthers) {
                            VStack(spacing: 0) {
                                ForEach(others) { row($0, enabled: enabled) }
                            }
                        }
                    }
                }
            }
            .scrollIndicators(.never)
            .frame(maxHeight: .infinity)

            VStack(spacing: 0) {
                if form.saving { saveRow }
                footer
            }
        }
        .confirmationDialog(Text(verbatim: Self.deleteTitle(deleting?.name ?? "")),
                            isPresented: Binding(get: { deleting != nil },
                                                 set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible,
                            presenting: deleting) { preset in
            Button("Delete", role: .destructive) {
                library.delete(preset)
                deleting = nil
            }
            Button("Cancel", role: .cancel) { deleting = nil }
        } message: { _ in
            Text(verbatim: Self.deleteMessage)
        }
    }

    private var headphoneRow: some View {
        HStack(spacing: 8) {
            Text(verbatim: "Headphones".uppercased())
                .font(Face.label)
                .foregroundStyle(Tone.secondary)
                .frame(width: 88, alignment: .leading)
                .accessibilityHidden(true)
                .help("Used to find measurements and corrections for the pair you "
                    + "actually wear.")
            BlockField(title: "Headphones",
                       text: Binding(get: { library.headphoneName },
                                     set: { library.setHeadphoneName($0) }),
                       prompt: "Headphones")
                .help("The headphones plugged into the 5K \u{2014} the output device can't "
                      + "say what is on the end of it.")
        }
    }

    @ViewBuilder
    private func suggestionRow(enabled: Bool) -> some View {
        if suggestions.banner == nil, let offered = suggestions.match {
            HStack(spacing: 8) {
                Text(verbatim: HeadphoneSuggestions.measuredBy(offered.entry.source))
                    .font(Face.note)
                    .foregroundStyle(Tone.muted)
                    .lineLimit(1)
                    .help("AutoEq has a measured correction for these headphones \u{2014} it is "
                          + "fitted to this device before anything is written.")
                Spacer(minLength: 0)
                if suggestions.busy {
                    BusyMark()
                } else {
                    BlockButton(Self.applyLinkLabel, height: 22) {
                        suggestions.accept(offered.entry)
                    }
                    .fixedSize()
                    .disabled(!enabled)
                    .help(controller.eqControlsHelp ?? "")
                }
            }
            .frame(height: 22)
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            BlockButton(Self.saveButtonLabel, fills: true, spoken: Self.saveButtonLabel) {
                library.clearMessage()
                form.draftName = controller.currentSourceName ?? ""
                form.draftBound = outputUID != nil
                startsTyping = true
                form.saving = true
            }
            .disabled(!controller.canWriteNow || form.saving || controller.byEarSessionActive)
            .help(controller.byEarSessionActive
                  ? QudelixController.tuningSessionHelp
                  : controller.canWriteNow
                  ? "Keep the curve the 5K is running now as a preset on this Mac"
                  : "Connect the 5K first \u{2014} there is no live curve to keep.")
            BlockButton("Add file\u{2026}", spoken: "Add an EQ file to the library") {
                addFromFile()
            }
            .fixedSize()
            .disabled(library.currentGroup == nil)
            .help(library.currentGroup == nil
                  ? "Connect the 5K first \u{2014} a file is filed under its current EQ mode."
                  : "Add a parametric EQ file to the library without applying it")
        }
        .padding(.vertical, 10)
        .overlay(alignment: .top) { Rectangle().fill(Tone.rule).frame(height: 1) }
    }

    private var saveRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                BlockField(title: "Preset name", text: $form.draftName, prompt: "Preset name",
                           height: Metric.control, onSubmit: commitSave)
                    .focused($nameFocused)
                    .onAppear {
                        guard startsTyping else { return }
                        startsTyping = false
                        Task { @MainActor in nameFocused = true }
                    }
                BlockButton("Save", .solid) { commitSave() }
                    .fixedSize()
                    .disabled(form.draftName.trimmingCharacters(in: .whitespaces).isEmpty)
                BlockButton("Cancel") { form.saving = false }
                    .fixedSize()
            }
            Segment("Applies to",
                    selection: Binding(get: { form.draftBound && outputUID != nil },
                                       set: { form.draftBound = $0 }),
                    items: [(false, "Every output"),
                            (true, outputName.isEmpty ? "This output" : outputName)],
                    height: 24)
                .disabled(outputUID == nil)
            if outputUID == nil {
                Text("No default output is available, so this can only be saved for "
                    + "every output.")
                    .font(Face.note)
                    .foregroundStyle(Tone.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 10)
        .overlay(alignment: .top) { Rectangle().fill(Tone.rule).frame(height: 1) }
    }

    private func row(_ preset: LibraryPreset, enabled: Bool) -> some View {
        HStack(spacing: 10) {
            if form.renaming == preset.id {
                BlockField(title: "Preset name", text: $form.renameDraft, height: Metric.control,
                           onSubmit: { commitRename(preset) })
                    .focused($nameFocused)
                    .onAppear {
                        guard startsTyping else { return }
                        startsTyping = false
                        Task { @MainActor in nameFocused = true }
                    }
                    .onExitCommand { form.renaming = nil }
                BlockButton("Save", .solid, height: 22) { commitRename(preset) }
                    .fixedSize()
                BlockButton("Cancel", height: 22) { form.renaming = nil }
                    .fixedSize()
            } else {
                InkThumbnail(bands: preset.bands)
                    .frame(width: 72, height: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: preset.name)
                        .font(Face.body.weight(.semibold))
                        .foregroundStyle(Tone.text)
                    Text(verbatim: preset.scopeLabel + " \u{00B7} " + preset.groupLabel)
                        .font(Face.note)
                        .foregroundStyle(Tone.muted)
                }
                .lineLimit(1)
                .truncationMode(.tail)
                Spacer(minLength: 0)
                BlockButton("Apply", height: 22, spoken: "Apply " + preset.name) {
                    library.apply(preset)
                }
                .fixedSize()
                .disabled(!enabled)
                .help(enabled
                      ? Text(verbatim: "Write " + preset.name + " to the 5K")
                      : Text(verbatim: controller.eqControlsHelp
                             ?? "The 5K isn\u{2019}t taking EQ writes right now."))
                MoreMenu(name: preset.name) {
                    Button("Rename\u{2026}") {
                        form.renameDraft = preset.name
                        startsTyping = true
                        form.renaming = preset.id
                    }
                    Button("Export\u{2026}") { exportPreset(preset) }
                    Divider()
                    scopeButtons(preset)
                    Divider()
                    Button("Delete", role: .destructive) { deleting = preset }
                }
            }
        }
        .frame(height: 44)
    }

    @ViewBuilder
    private func scopeButtons(_ preset: LibraryPreset) -> some View {
        if preset.scope != .global {
            Button("Use with every output") { library.setScope(preset, to: .global) }
        }
        if let uid = outputUID, preset.scope.outputUID != uid {
            Button {
                library.setScope(preset, to: .output(uid: uid, name: outputName))
            } label: {
                Text(verbatim: "Use only with " + (outputName.isEmpty
                                                   ? "this output" : outputName))
            }
        }
    }

    private func commitSave() {
        guard !form.draftName.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        let scope: LibraryScope = form.draftBound && outputUID != nil
            ? .output(uid: outputUID ?? "", name: outputName)
            : .global
        library.saveCurrent(name: form.draftName, scope: scope)
        form.saving = false
        form.draftName = ""
    }

    private func commitRename(_ preset: LibraryPreset) {
        library.rename(preset, to: form.renameDraft)
        form.renaming = nil
    }

    private func addFromFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.plainText, .text]
        panel.allowsOtherFileTypes = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.message = "Choose a parametric EQ file to keep in the library"
        AppDelegate.runFilePanel(panel) { response in
            guard response == .OK, let url = panel.url else { return }
            let scope: LibraryScope = outputUID.map { .output(uid: $0, name: outputName) }
                ?? .global
            library.importFile(at: url, scope: scope)
        }
    }

    private func exportPreset(_ preset: LibraryPreset) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue =
            preset.name.replacingOccurrences(of: "/", with: "-") + ".txt"
        panel.message = "Save this preset as a parametric EQ file"
        AppDelegate.runFilePanel(panel) { response in
            guard response == .OK, let url = panel.url else { return }
            library.exportFile(preset, to: url)
        }
    }
}
