#if DEBUG
import Foundation

extension Shot {
    @MainActor private static func stageShot(_ name: String, _ part: Int = 0,
                                             _ seed: @escaping @MainActor (ShotRig) -> Void = { $0.movie() }) -> Shot {
        Shot(name: name, pane: .stage, part: part,
             scrolls: part > 0 || ["stage-notice", "stage-refused"].contains(name), seed: seed)
    }

    @MainActor private static func levelShot(_ name: String, _ part: Int = 0,
                                             _ seed: @escaping @MainActor (ShotRig) -> Void = { $0.meter() }) -> Shot {
        Shot(name: name, pane: .level, part: part,
             scrolls: part > 0 || ["level-notice", "level-failed"].contains(name), seed: seed)
    }

    @MainActor static let stage: [Shot] = [
        stageShot("stage"),
        stageShot("stage-off") { $0.movie({ $0.enabled = false }, running: false) },
        stageShot("stage-custom") { $0.movie { $0.width = 123; $0.crossfeed = 0 } },
        stageShot("stage-bands", 1) {
            $0.movie { $0.crossLowTrim = 1; $0.crossMidTrim = 0.6; $0.crossHighTrim = 0.3 }
        },
        stageShot("stage-geometry", 2),
        stageShot("stage-balance", 3) { $0.movie { $0.balanceDb = 0.8; $0.alignMs = -0.12 } },
        stageShot("stage-impulse", 4) { $0.impulse() },
        stageShot("stage-impulse-none", 4),
        stageShot("stage-impulse-problem", 4) { rig in
            rig.movie()
            rig.stage.previewSetImpulse(nil, status: .refused("That file is not a WAV impulse response."))
        },
        stageShot("stage-mono") { $0.movie(correlation: 1.0) },
        stageShot("stage-refused") { rig in
            rig.movie(running: false)
            rig.engineFails()
        },
        stageShot("stage-idle-bass") { $0.movie(inert: true) },
        stageShot("stage-notice") { rig in
            rig.damagedStage()
            rig.movie()
        },
        levelShot("level"),
        levelShot("level-off") { rig in
            rig.stage.previewSet(stage: StageSettings(), exposure: [], currentDb: nil)
            rig.quietly { rig.stage.setDetectQuality(false) }
            rig.stage.engine.previewSetRunning(false, status: "Stage off")
        },
        levelShot("level-days", 1),
        levelShot("level-lossy") { rig in
            rig.stage.previewSet(stage: StageSettings(), exposure: ShotRig.exposure(), currentDb: -20,
                                 verdict: .lossy(cutoffKHz: 16))
            rig.stage.setAutoRate(false)
            rig.stage.engine.previewSetRunning(true, status: "Metering \u{2192} Qudelix-5K USB DAC @ 96 kHz")
        },
        levelShot("level-learning") { rig in
            rig.meter()
            rig.stage.previewSetBalance(BalanceFeatures(bassDb: 1.4, tiltDbPerOctave: -2.6, presenceDb: -0.7))
            rig.autoTrim(ShotRig.learning, on: false)
        },
        levelShot("level-silent") { $0.meter(verdict: nil, currentDb: nil) },
        levelShot("level-call") { rig in
            rig.meter(verdict: nil, currentDb: nil)
            rig.call()
            rig.stage.engine.previewSetRunning(false, status: "Paused for a call")
        },
        levelShot("level-failed") { rig in
            rig.meter(verdict: nil, currentDb: nil)
            rig.engineFails()
        },
        levelShot("level-calibrated", 2) { $0.meter(calibration: 3) },
        levelShot("level-notice") { rig in
            rig.damagedStage()
            rig.meter()
        },
    ]
}
#endif
