#if DEBUG
import Combine
import Foundation

extension ShotRig {
    func method(_ method: TuneView.Method) { defaults.set(method.rawValue, forKey: "tune.method") }
}

@MainActor private var heldRuns: [AnyCancellable] = []

extension ShotRig {
    func tonesRunning() {
        let tones = tones
        let preview = { tones.previewSet(phase: .running, currentHz: 1000, bandsDone: 2) }
        preview()
        heldRuns.append(tones.$phase.dropFirst().filter { $0 == .idle }
            .receive(on: DispatchQueue.main)
            .sink { _ in preview() })
    }
}

private let measured: [Double?] = [18, 12, 4, 0, -2, 1, -6, 8, -3, 10]

extension Shot {
    @MainActor private static func tuneShot(_ name: String, _ method: TuneView.Method,
                                            _ seed: @escaping @MainActor (ShotRig) -> Void = { _ in }) -> Shot {
        Shot(name: name, pane: .tune) { rig in
            TuneView.previewToneBlocker = .some(nil)
            rig.method(method)
            seed(rig)
        }
    }

    @MainActor static let tune: [Shot] = [
        tuneShot("compare", .compare),
        tuneShot("compare-blocked", .compare) { $0.controller.eqEnabled = false },
        tuneShot("compare-run", .compare) { $0.compare(4) },
        tuneShot("compare-run-b", .compare) { rig in
            rig.compare(4)
            rig.tuner.toggleSide(rig.controller)
        },
        tuneShot("compare-result", .compare) { $0.finishCompare(.tuned) },
        tuneShot("compare-weak", .compare) { $0.finishCompare(.weak) },
        tuneShot("compare-nothing", .compare) { $0.finishCompare(.nothing) },
        tuneShot("shape", .shape),
        tuneShot("shape-run", .shape) { $0.blindRun(.shape, answered: 3) },
        tuneShot("shape-result", .shape) { rig in
            rig.blind = BlindTuner.previewShape { trial in
                trial.axis == nil ? .same : (trial.highIsA ? .preferA : .preferB)
            }
        },
        tuneShot("shape-quiet", .shape) { $0.blind = BlindTuner.previewShape { _ in .same } },
        tuneShot("shape-refused", .shape) { $0.blind = BlindTuner.previewShape { _ in .preferA } },
        tuneShot("tones", .tones),
        tuneShot("tones-run", .tones) { $0.tonesRunning() },
        tuneShot("tones-usable", .tones) { $0.tonesDone(measured) },
        tuneShot("tones-noise", .tones) { $0.tonesDone([1, 0, 2, 1, 0, 1, 2, 0, 1, 1]) },
        tuneShot("tones-scattered", .tones) { $0.tonesDone([30, -8, 24, -10, 18, 2, -12, 28, 0, 20]) },
        tuneShot("tones-unreliable", .tones) { $0.tonesDone(measured, catchPlayed: 8, falsePositives: 4) },
        tuneShot("tones-few", .tones) { $0.tonesDone([nil, nil, 4, 0, nil, nil, nil, nil, nil, nil]) },
        tuneShot("blind", .check),
        tuneShot("blind-run", .check) { $0.blindRun(.bypass, answered: 1) },
        tuneShot("blind-result", .check) { $0.blind = BlindTuner.previewBypass(eq: 4, flat: 1, same: 0) },
        tuneShot("blind-none", .check) { $0.blind = BlindTuner.previewBypass(eq: 2, flat: 2, same: 1) },
        tuneShot("trim", .trim) { rig in
            rig.autoTrim(ShotRig.learned)
            rig.blind = BlindTuner.previewTrimIdle()
        },
        tuneShot("trim-blocked", .trim) { rig in
            rig.autoTrim(ShotRig.learned, on: false)
            rig.blind = BlindTuner.previewTrimIdle()
        },
        tuneShot("trim-run", .trim) { $0.trimRun(answered: 2) },
        tuneShot("trim-result", .trim) { rig in
            rig.autoTrim(ShotRig.learned)
            rig.blind = BlindTuner.previewTrim(trimmed: 4, base: 1, same: 0)
        },
        tuneShot("trim-result-own", .trim) { rig in
            rig.autoTrim(ShotRig.learned)
            rig.blind = BlindTuner.previewTrim(trimmed: 1, base: 4, same: 0)
        },
    ]
}
#endif
