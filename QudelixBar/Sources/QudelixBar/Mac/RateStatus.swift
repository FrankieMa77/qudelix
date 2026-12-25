import Foundation

enum RateStatus {
    struct Facts {
        var detectQuality: Bool
        var autoRate: Bool
        var callActive: Bool
        var failureSummary: String?
        var running: Bool
        var stageEnabled: Bool
        var verdict: QualityAnalyzer.Verdict?
        var availableRates: [Double]
        var manualRate: Double?
        var currentRate: Double
        var autoSetRate: Double?
    }

    static func make(_ facts: Facts) -> (word: String, sentence: String, cutoffHz: Double?) {
        let heard = facts.detectQuality && facts.running ? facts.verdict : nil
        return (word(heard), sentence(facts), cutoff(heard))
    }

    static func kHz(_ rate: Double) -> String {
        String(format: "%g", rate / 1000)
    }

    private static func word(_ verdict: QualityAnalyzer.Verdict?) -> String {
        switch verdict {
        case .losslessLike: return "Lossless"
        case .hiRes: return "Hi-res"
        case .lossy: return "Lossy"
        case .lossyHigh: return "Borderline"
        case .tooQuiet, .noTreble, .natural, nil: return ""
        }
    }

    private static func cutoff(_ verdict: QualityAnalyzer.Verdict?) -> Double? {
        switch verdict {
        case .lossy(let k), .lossyHigh(let k): return k * 1000
        default: return nil
        }
    }

    private static func sentence(_ facts: Facts) -> String {
        if !facts.detectQuality { return "off — the rate stays as you set it" }
        if !facts.autoRate { return "detecting only — switching is off (Level pane)" }
        if facts.callActive {
            return "paused for your call — detection resumes after it ends"
        }
        if let failure = facts.failureSummary { return failure }
        guard facts.running else { return "waiting for audio" }
        if facts.stageEnabled {
            return "Soundstage is on — holding the rate while the Mac processes"
        }
        guard let verdict = facts.verdict else {
            return "listening to what's playing…"
        }
        switch verdict {
        case .tooQuiet, .noTreble: return "can't judge this material — holding"
        case .natural: return "master rolls off naturally — holding"
        case .lossy(let k):
            return String(format: "lossy (%.1f kHz) — keeping your rate", k)
        case .lossyHigh(let k):
            return String(format: "borderline cliff (%.1f kHz) — holding", k)
        case .losslessLike, .hiRes:
            guard let target = StagePolicy.rateForVerdict(
                    verdict, availableRates: facts.availableRates,
                    manualRateHz: facts.manualRate, deviceRate: facts.currentRate) else {
                return "hi-res — holding, the 5K isn't offering a "
                     + "high-resolution rate over USB"
            }
            if facts.currentRate == target {
                return facts.autoSetRate == facts.currentRate
                    ? "lossless — set \(kHz(target)) kHz automatically"
                    : "lossless — \(kHz(target)) kHz already matched"
            }
            if !facts.availableRates.contains(target) {
                return "lossless — holding, \(kHz(target)) kHz "
                     + "isn't offered over USB"
            }
            return "lossless — switching to \(kHz(target)) kHz shortly…"
        }
    }
}
