#if DEBUG
import Foundation

private let shortNote = "Loaded slot 3. The pre-gain stayed at -6.1 dB."
private let longNote = "Applied 10 bands from the chosen correction. The pre-gain is -6.1 dB. "
    + "Two filters were beyond what the 5K accepts and were limited. "
    + "One narrow filter above 15 kHz was widened. Nothing else was changed."

private extension ShotRig {
    func judged(_ verdict: QualityAnalyzer.Verdict) {
        stage.previewSet(stage: StageSettings(), exposure: ShotRig.exposure(), currentDb: -18, verdict: verdict)
    }
}

extension Shot {
    @MainActor static let shell: [Shot] = [
        Shot(name: "shell"),
        Shot(name: "shell-bluetooth") { $0.bluetooth() },
        Shot(name: "shell-plugged") { rig in
            rig.controller.batteryPercent = 80
            rig.controller.charging = false
        },
        Shot(name: "shell-lowbatt") { rig in
            rig.controller.batteryPercent = 8
            rig.controller.charging = false
            rig.controller.chargerConnected = false
            rig.controller.batteryLow = true
        },
        Shot(name: "shell-off") { $0.controller.eqEnabled = false },
        Shot(name: "shell-muted") { $0.controller.muted = true },
        Shot(name: "shell-lossy") { $0.judged(.lossy(cutoffKHz: 16)) },
        Shot(name: "shell-nojudge") { rig in
            rig.quietly { rig.stage.setDetectQuality(false) }
        },
        Shot(name: "shell-call") { $0.call() },
        Shot(name: "shell-mic") { $0.microphone("Qudelix-5K") },
        Shot(name: "shell-mic-other") { $0.microphone("Desk Headset") },
        Shot(name: "shell-suggest") { $0.suggest(1) },
        Shot(name: "shell-suggest-many") { rig in
            rig.suggest(3)
            rig.controller.activePreset = nil
            rig.forms.shell.messageOpen = true
        },
        Shot(name: "shell-suggest-busy") { rig in
            rig.suggest(1)
            rig.suggestions.accept(ShotRig.entry(ShotRig.headphone, "oratory1990"))
        },
        Shot(name: "shell-message") { $0.controller.lastImportSummary = shortNote },
        Shot(name: "shell-message-open") { rig in
            rig.controller.lastImportSummary = longNote
            rig.forms.shell.messageOpen = true
        },
        Shot(name: "shell-custom") { $0.controller.activePreset = nil },
        Shot(name: "shell-applied") { rig in
            var file = ParametricEQFile()
            file.preamp = -6.1
            file.bands = ShotRig.bands
            _ = rig.controller.apply(file, named: "\(ShotRig.headphone) \u{00B7} Harman")
            rig.controller.lastImportSummary = nil
        },
        Shot(name: "shell-follow") { $0.follow() },
        Shot(name: "shell-paused") { $0.follow(paused: true) },
        Shot(name: "shell-session") { $0.compare(5) },
        Shot(name: "shell-flat-slot") { $0.controller.lastImportSummary = QudelixController.flatText(19) },
        Shot(name: "shell-flat-slot-open") { rig in
            rig.controller.lastImportSummary = QudelixController.flatText(19)
            rig.forms.shell.messageOpen = true
        },
        Shot(name: "shell-silent") { $0.controller.previewSilent() },
        Shot(name: "shell-silent-open") { rig in
            rig.controller.previewSilent()
            rig.forms.shell.messageOpen = true
        },
        Shot(name: "shell-empty-bank", pane: .presets) { rig in
            rig.twentyBands()
            rig.controller.previewEmptyBank()
        },
        Shot(name: "shell-away") { $0.away() },
        Shot(name: "shell-sound-only") { $0.away(); $0.controller.previewControlAsleep() },
        Shot(name: "shell-away-presets", pane: .presets) { $0.away() },
        Shot(name: "shell-unsupported") { rig in
            rig.controller.firmwareVersion = "2.4.1"
            rig.controller.compatibility = .unsupported(
                title: "Firmware 2.4.1 uses a different protocol",
                detail: "Qudelix changed the EQ command format in firmware 3. "
                    + "Update with the official app, then reconnect.")
        },
        Shot(name: "shell-b20") { $0.twentyBands() },
        Shot(name: "shell-long-names") { rig in
            rig.bluetooth()
            rig.controller.connection = .connected(name: "Qudelix-5K of the second listening room by the north window")
            rig.controller.presetNames[2] = "Alder AR-5 late evening with soft treble"
            rig.controller.batteryPercent = 100
            rig.controller.charging = true
            rig.controller.chargerConnected = true
            rig.judged(.lossy(cutoffKHz: 16))
        },
        Shot(name: "shell-small", screen: 700),
    ]
}
#endif
