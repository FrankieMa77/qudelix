#if DEBUG
import Foundation

extension Shot {
    @MainActor static let eq: [Shot] = [
        Shot(name: "eq"),
        Shot(name: "eq-20") { $0.twentyBands() },
        Shot(name: "eq-table", part: 1),
        Shot(name: "eq-table-20", part: 1) { $0.twentyBands() },
        Shot(name: "eq-reference", part: 2) { $0.reference() },
        Shot(name: "eq-reference-none", part: 2),
        Shot(name: "eq-follow") { $0.follow() },
        Shot(name: "eq-follow-table", part: 1) { $0.follow() },
        Shot(name: "eq-follow-reference", part: 2) { $0.follow() },
        Shot(name: "eq-paused") { $0.follow(paused: true) },
        Shot(name: "eq-trim") { $0.autoTrim(ShotRig.learning, source: .auto) },
        Shot(name: "eq-trim-listening", part: 2) { $0.autoTrim(ShotRig.learned) },
        Shot(name: "eq-requested") { rig in
            var file = ParametricEQFile()
            file.preamp = -6.1
            file.bands = ShotRig.bands
            _ = rig.controller.apply(file, named: ShotRig.headphone)
            for index in [1, 4] {
                var band = rig.controller.bands[index]
                band.gain -= 2
                rig.controller.updateBand(index, band)
            }
            rig.controller.lastImportSummary = nil
        },
        Shot(name: "eq-muted") { rig in
            rig.controller.setBandMuted(1, true)
            rig.controller.setBandMuted(5, true)
        },
        Shot(name: "eq-pass", band: 8) { rig in
            rig.controller.bands[8] = QxEqBandValue(filter: .lpf, freq: 12000, gain: 0, q: 0.71)
        },
        Shot(name: "eq-off") { $0.controller.eqEnabled = false },
        Shot(name: "eq-session") { $0.compare(5) },
        Shot(name: "eq-session-table", part: 1) { $0.compare(5) },
        Shot(name: "eq-flat") { rig in
            rig.controller.bands = rig.controller.bands.map {
                var band = $0
                band.gain = 0
                return band
            }
            rig.controller.preGain = 0
        },
        Shot(name: "eq-headroom") { rig in
            rig.controller.bands[0].gain = 6
            rig.controller.preGain = 0
        },
        Shot(name: "eq-over") { rig in
            for index in [1, 2, 3] {
                rig.controller.bands[index] = QxEqBandValue(filter: .peak, freq: 1000, gain: 6, q: 1)
            }
            rig.controller.preGain = -12
        },
        Shot(name: "eq-fitting", part: 2) { rig in
            rig.suggestions.quickFit(name: ShotRig.headphone, controller: rig.controller) { _, _ in }
        },
        Shot(name: "eq-fitnote", part: 2) { rig in
            rig.suggestions.limits = nil
            rig.suggestions.quickFit(name: ShotRig.headphone, controller: rig.controller) { _, _ in }
        },
    ]
}
#endif
