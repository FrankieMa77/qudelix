#if DEBUG
import Foundation

extension ShotRig {
    static func flat(_ group: QxEqGroup) -> [QxEqBandValue] {
        group.defaultFreqs.map { QxEqBandValue(filter: .peak, freq: $0, gain: 0, q: 1.0) }
    }

    static func shaped(_ gains: [Double]) -> [QxEqBandValue] {
        zip(flat(.user), gains).map { band, gain in
            var out = band
            out.gain = gain
            return out
        }
    }

    func savedPresets() -> [LibraryPreset] {
        let ten = ShotRig.bands
        let night = ShotRig.shaped([4.5, 3.0, 1.0, -1.0, -2.0, -1.0, 0.5, 1.5, -2.5, -4.0])
        let desk = ShotRig.shaped([-5.0, -3.0, -1.0, 1.0, 2.0, 2.5, 1.5, 0.0, 1.0, 2.0])
        return [
            LibraryPreset(name: "Alder AR-5 \u{00B7} Harman", group: .user, bands: ten, preGain: -6.1,
                          sourceName: ShotRig.headphone),
            LibraryPreset(name: "Late night", scope: .output(uid: ShotRig.dac.uid, name: ShotRig.dac.name),
                          group: .user, bands: night, preGain: -2.0),
            LibraryPreset(name: "Studio reference", group: .b20, bands: ShotRig.flat(.b20), preGain: -5.5),
            LibraryPreset(name: "Desk speakers",
                          scope: .output(uid: ShotRig.speakers.uid, name: ShotRig.speakers.name),
                          group: .user, bands: desk, preGain: 0),
        ]
    }

    func live() {
        let held = controller
        library.currentCurve = { [weak held] in
            guard let held, held.canWriteNow, !held.bands.isEmpty else { return nil }
            return PresetLibrary.LiveCurve(bands: held.bands, preGain: held.preGain, group: held.eqGroup,
                                           sourceName: nil)
        }
    }

    func saved(message: String? = nil) {
        live()
        library.previewSet(presets: savedPresets(), headphoneName: ShotRig.headphone, message: message)
    }

    func assigned(enabled: Bool = true) {
        saved()
        let harman = library.presets.first { $0.name.contains("Harman") }?.id
        let reference = library.presets.first { $0.name.contains("Studio") }?.id
        apps.previewSet(
            assignments: [
                AppAssignment(bundleID: "com.spotify.client", displayName: "Spotify", presetID: harman),
                AppAssignment(bundleID: "com.apple.Music", displayName: "Music", presetID: reference),
                AppAssignment(bundleID: "com.example.oldplayer", displayName: "Old Player", presetID: UUID()),
            ],
            enabled: enabled,
            running: [
                RunningAudioProcess(bundleID: "com.spotify.client", pid: 501, object: 11, playing: true),
                RunningAudioProcess(bundleID: "com.apple.Safari", pid: 502, object: 12, playing: true),
                RunningAudioProcess(bundleID: "com.apple.Music", pid: 503, object: 13, playing: false),
            ])
    }
}

extension Shot {
    @MainActor private static func slotShot(_ name: String, _ seed: @escaping @MainActor (ShotRig) -> Void = { _ in }) -> Shot {
        Shot(name: name, pane: .presets, seed: seed)
    }

    @MainActor private static func libraryShot(_ name: String, _ seed: @escaping @MainActor (ShotRig) -> Void = { $0.saved() }) -> Shot {
        Shot(name: name, pane: .presets, part: 1, seed: seed)
    }

    @MainActor private static func appsShot(_ name: String, _ seed: @escaping @MainActor (ShotRig) -> Void) -> Shot {
        Shot(name: name, pane: .presets, part: 4, seed: seed)
    }

    @MainActor static let presets: [Shot] = [
        slotShot("presets"),
        slotShot("presets-rename") { rig in
            rig.forms.slots.renaming = 2
            rig.forms.slots.draft = ShotRig.headphone
        },
        slotShot("presets-custom") { $0.controller.activePreset = nil },
        slotShot("presets-following") { $0.follow() },
        slotShot("presets-session") { $0.compare(5) },
        slotShot("presets-away") { $0.away() },
        slotShot("presets-profiles") { rig in
            rig.profiles.currentEqGroupRaw = QxEqGroup.user.rawValue
            rig.profiles.previewSet(rules: [
                rig.linkedRule(),
                ProfileRule(outputUID: ShotRig.speakers.uid, outputName: ShotRig.speakers.name,
                            presetIndex: 0, eqGroupRaw: 0),
                ProfileRule(outputUID: "mock-monitor", outputName: "Desk Monitor", presetIndex: 5,
                            eqGroupRaw: 2, confirmed: true),
            ], currentOutputUID: ShotRig.dac.uid, currentOutputName: ShotRig.dac.name)
        },
        slotShot("presets-profile-ask") { rig in
            rig.controller.activePreset = nil
            rig.profiles.previewSet(rules: [rig.linkedRule()], currentOutputUID: ShotRig.dac.uid,
                                    currentOutputName: ShotRig.dac.name,
                                    suggestion: ProfileRules.Suggestion(outputUID: ShotRig.dac.uid,
                                                                        outputName: ShotRig.dac.name,
                                                                        presetIndex: 2,
                                                                        presetLabel: ShotRig.headphone))
        },
        slotShot("presets-profile-none") { rig in
            rig.profiles.previewSet(rules: [], currentOutputUID: ShotRig.dac.uid,
                                    currentOutputName: ShotRig.dac.name)
        },
        libraryShot("library"),
        libraryShot("library-others") { rig in
            rig.saved()
            rig.forms.library.showOthers = true
        },
        libraryShot("library-empty") { rig in
            rig.live()
            rig.library.previewSet(presets: [])
        },
        libraryShot("library-rename") { rig in
            rig.saved()
            rig.forms.library.renaming = rig.library.presets.first { $0.name == "Late night" }?.id
            rig.forms.library.renameDraft = "Late night"
        },
        libraryShot("library-save") { rig in
            rig.saved()
            rig.forms.library.saving = true
            rig.forms.library.draftName = ShotRig.headphone
        },
        libraryShot("library-message") { rig in
            rig.saved(message: "\u{201C}Studio reference\u{201D} was made for the 20-band EQ and the "
                      + "device is in 10-band mode. Those are two separate banks with different "
                      + "numbers of bands, so this curve is not stretched to fit \u{2014} switch the "
                      + "device to 20-band mode to use it.")
        },
        libraryShot("library-away") { rig in
            rig.away()
            rig.saved()
        },
        libraryShot("library-match") { rig in
            rig.saved()
            rig.suggest(1)
            rig.suggestions.dismiss()
        },
        appsShot("apps") { $0.assigned() },
        appsShot("apps-off") { $0.assigned(enabled: false) },
        appsShot("apps-empty") { rig in
            rig.saved()
        },
        appsShot("apps-full") { rig in
            rig.saved()
            let harman = rig.library.presets.first?.id
            rig.apps.previewSet(
                assignments: (1...AppAssignments.maxAssignments).map {
                    AppAssignment(bundleID: "com.example.player\($0)", displayName: "Player \($0)", presetID: harman)
                },
                running: [RunningAudioProcess(bundleID: "com.apple.Safari", pid: 502, object: 12, playing: true)])
        },
        appsShot("apps-failed") { rig in
            rig.assigned()
            rig.engineFails()
        },
    ]
}
#endif
