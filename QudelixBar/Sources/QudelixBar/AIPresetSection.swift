import SwiftUI

struct AIPresetSection: View {
    @EnvironmentObject var controller: QudelixController
    @EnvironmentObject var library: PresetLibrary
    @EnvironmentObject var studio: AIPresetStudio
    @EnvironmentObject var profileRules: ProfileRules

    @EnvironmentObject private var form: AIForm
    @Environment(\.paneLink) private var link

    @State private var keyEntry = ""
    @State private var confirmingForget = false
    @State private var keyPresent: Bool?

    static let maxNote = AIPresetService.maxNoteLength
    static let applyLabel = "Apply"
    static let researchAgainLabel = "Research again"
    static let forgetKeyLabel = "Forget key"
    static let forgetKeyMessage = "It is deleted from the macOS Keychain. You will "
        + "need to paste it again, and many providers show a key only once."

    static func forgetKeyTitle(_ provider: AIProvider) -> String {
        "Forget the " + provider.label + " key?"
    }

    static let billingCaption = "Uses your own account at the provider "
        + "\u{2014} generations are billed to you."
    static let unsavedCurveWarning =
        "Your current EQ is a custom setting that isn\u{2019}t saved to a "
        + "slot \u{2014} applying this will replace it."

    private var hasKey: Bool { keyPresent == true }

    private var providerOpen: Binding<Bool> {
        Binding(get: { form.providerOpen ?? (keyPresent == false) }, set: { form.providerOpen = $0 })
    }

    private var headphoneName: String {
        library.headphoneName.trimmingCharacters(in: .whitespaces)
    }

    private var bandCount: Int { controller.eqGroup.bandCount }

    private var named: Bool { headphoneName.count >= 2 }

    private var canGenerate: Bool {
        named && !studio.busy && (hasKey || !studio.needsKey(for: form.kind))
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    Fold(title: "Provider and key", summary: hasKey ? "Key saved" : "No key saved",
                         isOpen: providerOpen) {
                        providerAndKey
                    }
                    headphoneRow
                    researchRow
                    kindRow
                    noteRow
                    generateRows
                    if let draft = studio.draft { draftCard(draft, proxy: proxy) }
                }
                .frame(width: Metric.content)
                .padding(.bottom, Metric.gap)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.never)
        }
        .onAppear {
            refreshKeyPresence()
            studio.refreshDossierInfo(for: headphoneName)
        }
        .onDisappear { keyEntry = "" }
        .onChange(of: studio.provider) {
            keyEntry = ""
            form.enteringKey = false
            refreshKeyPresence()
        }
        .onChange(of: headphoneName) {
            form.refreshResearch = false
            form.slotChoice = nil
            studio.clearDraft()
            studio.refreshDossierInfo(for: headphoneName)
        }
        .onChange(of: controller.eqGroup) {
            form.slotChoice = nil
            studio.clearDraft()
        }
    }

    private var providerAndKey: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: Metric.gap) {
                BlockMenu(title: "AI provider", value: studio.provider.label, height: Metric.row, fills: true,
                          caps: false) {
                    ForEach(AIProvider.allCases) { provider in
                        Toggle(isOn: Binding(get: { studio.provider == provider },
                                             set: { _ in studio.provider = provider })) {
                            Text(verbatim: provider.label)
                        }
                    }
                }
                .frame(width: 130)
                BlockField(title: "Model name", text: Binding(
                    get: { studio.modelEntry(for: studio.provider) },
                    set: { studio.setModel($0, for: studio.provider) }),
                    prompt: studio.provider.defaultModel)
                    .help("The model name at your provider — leave it empty to use the "
                          + "default shown")
            }
            keyControls
            Text(verbatim: Self.billingCaption)
                .font(Face.note)
                .foregroundStyle(Tone.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 2)
        .padding(.bottom, 4)
    }

    private var keyControls: some View {
        HStack(spacing: Metric.gap) {
            if form.enteringKey {
                BlockField(title: "API key", text: $keyEntry, prompt: "API key", secure: true, onSubmit: saveKey)
                BlockButton("Save", height: Metric.row, action: saveKey)
                    .disabled(keyEntry.trimmingCharacters(in: .whitespaces).isEmpty)
                BlockButton("Cancel", height: Metric.row, spoken: "Cancel") {
                    keyEntry = ""
                    form.enteringKey = false
                }
            } else {
                Text(verbatim: hasKey ? "Key saved" : "No key saved")
                    .font(Face.caption)
                    .foregroundStyle(Tone.secondary)
                Spacer(minLength: 4)
                BlockButton(hasKey ? "Replace key…" : "Set key…", height: Metric.row) {
                    keyEntry = ""
                    form.enteringKey = true
                }
                if hasKey {
                    BlockButton(Self.forgetKeyLabel, height: Metric.row) { confirmingForget = true }
                }
            }
        }
        .help("Your own key, kept in the macOS Keychain. It never reaches this app's "
              + "state files, its log, or anyone but the provider you picked.")
        .confirmationDialog(Text(verbatim: Self.forgetKeyTitle(studio.provider)),
                            isPresented: $confirmingForget,
                            titleVisibility: .visible) {
            Button(Self.forgetKeyLabel, role: .destructive) {
                studio.forgetKey(for: studio.provider)
                keyEntry = ""
                refreshKeyPresence()
                confirmingForget = false
            }
            Button("Cancel", role: .cancel) { confirmingForget = false }
        } message: {
            Text(verbatim: Self.forgetKeyMessage)
        }
    }

    private func label(_ title: String) -> some View {
        Text(verbatim: title)
            .font(Face.label)
            .foregroundStyle(Tone.secondary)
            .frame(width: 96, alignment: .leading)
            .accessibilityHidden(true)
    }

    private var headphoneRow: some View {
        HStack(spacing: 10) {
            label("HEADPHONES")
            if named {
                Text(verbatim: headphoneName)
                    .font(Face.body.weight(.semibold))
                    .foregroundStyle(Tone.text)
                    .lineLimit(1)
                    .truncationMode(.tail)
            } else {
                Text("Name your headphones in the Library — the design is made for a specific model.")
                    .font(Face.caption)
                    .foregroundStyle(Tone.text)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            BlockButton("Change", .plain, height: 20, spoken: "Change headphones") { link.open(.presets, 1) }
        }
        .frame(minHeight: Metric.row)
    }

    private var researchLine: (words: String, again: Bool) {
        if studio.researchFallback {
            return ("Research didn't come back — designed from general knowledge instead.", false)
        }
        if form.refreshResearch { return ("Will research this model again on the next generate.", false) }
        if let info = studio.dossierInfo {
            return ("Researched \(Self.shortDate(info.researchedAt)) · \(info.confidence) confidence", true)
        }
        return ("Will research this model on first generate.", false)
    }

    private var researchRow: some View {
        let line = researchLine
        return HStack(spacing: Metric.gap) {
            Text(verbatim: line.words)
                .font(Face.caption)
                .foregroundStyle(Tone.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if line.again {
                BlockButton(Self.researchAgainLabel, .plain, height: 20) { form.refreshResearch = true }
                    .help("Research this headphone again on the next generate")
            }
        }
    }

    private static let dateFormat: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .short
        f.timeStyle = .none
        return f
    }()

    private static func shortDate(_ date: Date) -> String {
        dateFormat.string(from: date)
    }

    private var kindRow: some View {
        HStack(spacing: 10) {
            label("SOUND")
            BlockMenu(title: "Kind of preset to design", value: form.kind.label, height: Metric.row, fills: true) {
                Section("Character") { choices(AIPresetKind.character) }
                Section("Targets") { choices(AIPresetKind.targets) }
            }
            Text(verbatim: "\(bandCount) bands")
                .font(Face.data)
                .foregroundStyle(Tone.muted)
                .fixedSize()
                .help("The bank the device is in now. Switch it on the EQ pane.")
        }
    }

    private func choices(_ kinds: [AIPresetKind]) -> some View {
        ForEach(kinds) { kind in
            Toggle(isOn: Binding(get: { form.kind == kind }, set: { _ in form.kind = kind })) {
                Text(verbatim: kind.label)
            }
        }
    }

    private var noteRow: some View {
        BlockField(title: "Note for the designer", text: Binding(
            get: { form.note },
            set: { form.note = String($0.prefix(Self.maxNote)) }),
            prompt: "Anything specific? e.g. less sibilance")
    }

    private var phaseWords: String {
        switch studio.phase {
        case .researching: return "Researching \(SafeText.scrubbed(headphoneName, limit: 24))…"
        case .designing: return "Designing preset…"
        case .idle: return "Generating…"
        }
    }

    private var blocker: String? {
        if !named { return "Name your headphones" }
        if !hasKey, studio.needsKey(for: form.kind) { return "Save a key to start" }
        return nil
    }

    private var generateRows: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let error = studio.errorText {
                Text(verbatim: error)
                    .font(Face.caption)
                    .foregroundStyle(Tone.sealText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !hasKey, !studio.needsKey(for: form.kind) {
                Text("Correction needs no key: it is taken from the published measurement when this model has one.")
                    .font(Face.caption)
                    .foregroundStyle(Tone.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if studio.busy {
                HStack(spacing: Metric.gap) {
                    BusyMark()
                    Text(verbatim: phaseWords)
                        .font(Face.caption)
                        .foregroundStyle(Tone.secondary)
                        .lineLimit(1)
                }
                BlockButton("Cancel", height: 40, fills: true) { studio.cancel() }
            } else {
                if let blocker {
                    Text(verbatim: blocker)
                        .font(Face.caption)
                        .foregroundStyle(Tone.secondary)
                }
                BlockButton("Generate", .solid, height: 40, fills: true, action: generate)
                    .disabled(!canGenerate)
            }
        }
    }

    private func generate() {
        let launched = studio.generate(kind: form.kind, bandCount: bandCount,
                                       headphoneName: headphoneName,
                                       note: form.note,
                                       refreshResearch: form.refreshResearch)
        if launched { form.refreshResearch = false }
    }

    private static let cardEnd = "draft-end"

    private func draftCard(_ draft: AIDraft, proxy: ScrollViewProxy) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 12) {
                InkThumbnail(bands: draft.bands).frame(width: 120, height: 46)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: draft.name)
                        .font(Face.value)
                        .foregroundStyle(Tone.text)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if let context = studio.draftContext {
                        Text(verbatim: context.caption)
                            .font(Face.note)
                            .foregroundStyle(Tone.secondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
                Spacer(minLength: 0)
            }
            if let rationale = draft.rationale {
                line(rationale, Face.caption, Tone.secondary)
            }
            line("Pre-gain " + DisplayFormat.decibels(draft.preGain) + ", worked out here from the bands above.",
                 Face.note, Tone.secondary)
            if let note = draft.quantisationNote {
                line(note, Face.note, Tone.secondary)
            }
            if controller.activePreset == nil {
                NoteBlock(Self.unsavedCurveWarning)
            }
            line(studio.grounded
                 ? "Grounded in a published measurement of this model."
                 : "No measurement found for this model — designed from general knowledge.",
                 Face.note, Tone.secondary)
            cardButtons(draft)
            if let slot = form.slotChoice {
                overwriteRow(draft, slot: slot)
                    .onAppear { proxy.scrollTo(Self.cardEnd, anchor: .bottom) }
            }
            if let message = studio.applyError {
                line(message, Face.caption, Tone.sealText)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background { Rectangle().fill(Tone.panel) }
        .id(Self.cardEnd)
    }

    private func line(_ text: String, _ font: Font, _ tone: Tone) -> some View {
        Text(verbatim: text)
            .font(font)
            .foregroundStyle(tone)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func cardButtons(_ draft: AIDraft) -> some View {
        let locked = !controller.eqControlsEnabled || studio.applying
        return HStack(spacing: Metric.gap) {
            BlockButton(Self.applyLabel, .solid) {
                studio.apply(draft, using: controller, group: controller.eqGroup)
            }
            .disabled(locked)
            if studio.applying { BusyMark() }
            BlockButton("Save to library") { saveToLibrary(draft) }
            SlotMenu(title: "Write to slot…") { form.slotChoice = $0 }
                .disabled(locked)
            Spacer(minLength: 0)
            BlockButton("Discard", .plain, spoken: "Discard this draft") {
                form.slotChoice = nil
                studio.clearDraft()
            }
            .help("Discard this draft")
        }
    }

    static func overwriteCopy(slot: Int, name: String?) -> String {
        guard let name else {
            return "Slot \(slot + 1) is empty. Writing puts this preset there."
        }
        return PresetsView.overwriteMessage(slot: slot, name: name)
    }

    private func overwriteRow(_ draft: AIDraft, slot: Int) -> some View {
        NoteBlock(Self.overwriteCopy(slot: slot, name: controller.presetNames[slot])) {
            BlockButton("Overwrite slot \(slot + 1)", height: 22) { writeToSlot(draft, slot: slot) }
                .disabled(!controller.eqControlsEnabled)
            BlockButton("Cancel", height: 22) { form.slotChoice = nil }
        }
    }

    private func saveToLibrary(_ draft: AIDraft) {
        let scope: LibraryScope = profileRules.currentOutputUID.map {
            .output(uid: $0, name: profileRules.currentOutputName ?? "")
        } ?? .global
        library.clearMessage()
        library.saveCurve(name: draft.name, group: controller.eqGroup,
                          bands: draft.bands, preGain: draft.preGain,
                          sourceName: draft.name, scope: scope)
    }

    private func writeToSlot(_ draft: AIDraft, slot: Int) {
        form.slotChoice = nil
        guard studio.apply(draft, using: controller, group: controller.eqGroup) else {
            return
        }
        controller.savePreset(slot)
    }

    private func saveKey() {
        let key = keyEntry.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        studio.saveKey(key, for: studio.provider)
        keyEntry = ""
        form.enteringKey = false
        refreshKeyPresence()
    }

    private func refreshKeyPresence() {
        keyPresent = studio.hasKey(for: studio.provider)
    }
}
