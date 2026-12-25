#if DEBUG
import Foundation

extension ShotRig {
    static let foundEntries: [AutoEqEntry] = [
        entry("Alder AR-5", "oratory1990"),
        entry("Alder AR-5 Pro", "oratory1990"),
        entry("Alder AR-3", "crinacle", "harman_over-ear_2018"),
        entry("Alder AR-5X", "oratory1990"),
        entry("Alder AR-2", "oratory1990"),
        entry("Alder AR-9 Reference", "oratory1990"),
        entry("Alder AR-1 Studio", "crinacle", "harman_over-ear_2018"),
    ]

    static let target = "Harman over-ear 2018"

    func found(_ query: String = "AR") {
        forms.find.autoEq.seedForPreview(ShotRig.foundEntries, query: query)
        forms.find.optimizer.seedForPreview(
            ShotRig.foundEntries.map {
                AutoEqModel(name: $0.title,
                            measurements: [AutoEqMeasurement(source: $0.source, form: "over-ear", rig: nil)])
            },
            targets: [AutoEqTarget(label: ShotRig.target, recommended: [],
                                   compatible: [AutoEqMeasurement(source: "oratory1990", form: "over-ear", rig: nil)])])
    }

    static let candidate = CorrectionCandidate(title: "Alder AR-5", source: "oratory1990", form: "over-ear",
                                               rig: nil, token: "")

    func chosen() {
        found()
        forms.find.chosen = ShotRig.candidate
    }
}

extension Shot {
    @MainActor private static func findShot(_ name: String, _ seed: @escaping @MainActor (ShotRig) -> Void) -> Shot {
        Shot(name: name, pane: .presets, part: 2, seed: seed)
    }

    @MainActor private static func aiShot(_ name: String, scrolls: Bool = false,
                                          _ seed: @escaping @MainActor (ShotRig) -> Void = { $0.researched() }) -> Shot {
        Shot(name: name, pane: .presets, part: 3, scrolls: scrolls, seed: seed)
    }

    @MainActor static let find: [Shot] = [
        findShot("find") { $0.found() },
        findShot("find-empty") { $0.found("") },
        findShot("find-loading") { $0.forms.find.autoEq.query = "AR" },
        findShot("find-failed") { rig in
            rig.stubCatalogue(dead: true)
            rig.forms.find.autoEq.query = "AR"
        },
        findShot("find-nomatch") { $0.found("zzz") },
        findShot("find-chosen") { $0.chosen() },
        findShot("find-adjusted") { rig in
            rig.chosen()
            rig.forms.find.adjustOpen = true
            rig.forms.find.bassBoost = 2
            rig.forms.find.tilt = -0.5
            rig.forms.find.selectedTarget = ShotRig.target
            rig.forms.find.targetPickedByUser = true
        },
        findShot("find-cutoff") { rig in
            rig.chosen()
            rig.stage.previewSet(stage: StageSettings(), exposure: ShotRig.exposure(), currentDb: -18,
                                 verdict: .lossy(cutoffKHz: 16))
            rig.forms.find.adjustOpen = true
            rig.forms.find.limitToSourceCutoff = true
        },
        findShot("find-published") { rig in
            rig.chosen()
            rig.forms.find.mode = .published
        },
        findShot("find-applying") { rig in
            rig.chosen()
            _ = rig.forms.find.applyGate.begin(ShotRig.candidate.id)
        },
        findShot("find-applied") { rig in
            rig.chosen()
            var file = ParametricEQFile()
            file.preamp = -6.1
            file.bands = ShotRig.bands
            rig.controller.apply(file, named: ShotRig.candidate.title)
            rig.forms.find.lastPreference = PreferenceScore.Reading(score: 87, standardDeviation: 1.4,
                                                                    absoluteSlope: 0.2)
            rig.controller.lastImportSummary = "Alder AR-5 \u{00B7} oratory1990 \u{2192} fitted by the optimizer "
                + "\u{00B7} Applied 10 band(s), pre-gain \u{2212}6.1 dB"
            rig.forms.find.appliedID = ShotRig.candidate.id
            rig.forms.find.appliedSummary = rig.controller.lastImportSummary
        },
        findShot("find-session") { rig in
            rig.chosen()
            rig.compare(5)
        },
        findShot("find-away") { rig in
            rig.away()
            rig.chosen()
        },
        aiShot("ai"),
        aiShot("ai-nokey") { rig in
            rig.keyless()
            rig.forms.ai.kind = .clarity
        },
        aiShot("ai-keyentry") { rig in
            rig.researched()
            rig.forms.ai.providerOpen = true
            rig.forms.ai.enteringKey = true
        },
        aiShot("ai-correction") { rig in
            rig.keyless()
            rig.forms.ai.kind = .correction
        },
        aiShot("ai-noheadphones") { rig in
            rig.library.previewSet(presets: [])
        },
        aiShot("ai-busy") { $0.generate() },
        aiShot("ai-error") { $0.generate(refusing: true) },
        aiShot("ai-draft", scrolls: true) { $0.draft(grounded: true) },
        aiShot("ai-draft-ungrounded", scrolls: true) { rig in
            rig.draft(grounded: false)
            rig.controller.activePreset = nil
        },
        aiShot("ai-draft-overwrite", scrolls: true) { rig in
            rig.draft(grounded: true)
            rig.forms.ai.slotChoice = 2
        },
    ]
}

extension ShotRig {
    func researched() {
        studio.previewExpanded = true
        studio.previewSetDossier(confidence: "medium", researchedAt: Date().addingTimeInterval(-86_400))
    }

    func keyless() {
        studio = ShotRig.studio(in: folder, defaults: defaults, key: nil)
        studio.previewExpanded = true
    }

    func generate(refusing: Bool = false) {
        let store = AIResearchStore(directory: folder.appendingPathComponent("measured"))
        let measurement = HeadphoneDossier.Measurement(title: ShotRig.headphone, preGain: -5.2,
                                                       bands: ShotRig.bands)
        store.store(HeadphoneDossier(signature: "Warm and relaxed", bass: "Lifted", mids: "Even",
                                     treble: "Soft", soundstage: "Moderate", knownIssues: [],
                                     confidence: "medium", measurement: measurement,
                                     researchedAt: Date().addingTimeInterval(-86_400), provider: "",
                                     model: "", lastUsedAt: Date()),
                    for: AIResearchStore.key(for: ShotRig.headphone))
        studio = ShotRig.studio(in: folder, defaults: defaults, refusing: refusing, research: store)
        studio.previewExpanded = true
        forms.ai.kind = .clarity
        studio.generate(kind: .clarity, bandCount: 10, headphoneName: ShotRig.headphone, note: "")
    }

    func draft(grounded: Bool) {
        researched()
        let freqs = [42, 96, 187, 340, 610, 1180, 2350, 4300, 7200, 12400]
        let gains: [Double] = [4.8, 2.6, -1.4, -2.2, 0.6, 1.4, 3.1, -2.8, 1.9, -1.2]
        let bands = zip(freqs, gains).map { QxEqBandValue(filter: .peak, freq: $0, gain: $1, q: 1.1) }
        studio.previewSet(
            draft: AIDraft(name: "Alder AR-5 \u{00B7} Clarity", bands: bands, preGain: -4.8,
                           rationale: "Lifts the 2\u{2013}5 kHz presence band and trims the low-mid "
                               + "thickness this model is known for, keeping sibilance in check above 7 kHz."),
            grounded: grounded,
            context: AIPresetStudio.DraftContext(headphone: ShotRig.headphone, kind: "Clarity", bands: 10))
    }
}
#endif
