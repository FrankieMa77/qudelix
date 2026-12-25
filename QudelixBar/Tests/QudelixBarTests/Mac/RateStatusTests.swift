import XCTest
@testable import QudelixBar

final class RateStatusTests: XCTestCase {
    private func facts(_ change: (inout RateStatus.Facts) -> Void = { _ in }) -> RateStatus.Facts {
        var facts = RateStatus.Facts(detectQuality: true, autoRate: true, callActive: false, failureSummary: nil,
                                     running: true, stageEnabled: false, verdict: .losslessLike(cutoffKHz: 21.9),
                                     availableRates: [44100, 48000, 96000], manualRate: 48000, currentRate: 48000,
                                     autoSetRate: nil)
        change(&facts)
        return facts
    }

    private func expect(_ sentence: String, word: String = "", cutoff: Double? = nil,
                        file: StaticString = #filePath, line: UInt = #line,
                        _ change: (inout RateStatus.Facts) -> Void) {
        let result = RateStatus.make(facts(change))
        XCTAssertEqual(result.sentence, sentence, file: file, line: line)
        XCTAssertEqual(result.word, word, file: file, line: line)
        XCTAssertEqual(result.cutoffHz, cutoff, file: file, line: line)
    }

    func testEverySentenceInTheOrderItIsChecked() {
        expect("off — the rate stays as you set it") { $0.detectQuality = false; $0.callActive = true }
        expect("detecting only — switching is off (Level pane)", word: "Lossless") { $0.autoRate = false; $0.callActive = true }
        expect("paused for your call — detection resumes after it ends", word: "Lossless") {
            $0.callActive = true
            $0.failureSummary = "engine failed"
        }
        expect("engine failed") { $0.failureSummary = "engine failed"; $0.running = false }
        expect("waiting for audio") { $0.running = false }
        expect("Soundstage is on — holding the rate while the Mac processes", word: "Lossless") { $0.stageEnabled = true }
        expect("listening to what's playing…") { $0.verdict = nil }
        expect("can't judge this material — holding") { $0.verdict = .tooQuiet }
        expect("can't judge this material — holding") { $0.verdict = .noTreble }
        expect("master rolls off naturally — holding") { $0.verdict = .natural(cutoffKHz: 18) }
        expect("lossy (16.0 kHz) — keeping your rate", word: "Lossy", cutoff: 16000) { $0.verdict = .lossy(cutoffKHz: 16) }
        expect("borderline cliff (19.5 kHz) — holding", word: "Borderline", cutoff: 19500) {
            $0.verdict = .lossyHigh(cutoffKHz: 19.5)
        }
        expect("hi-res — holding, the 5K isn't offering a high-resolution rate over USB", word: "Hi-res") {
            $0.verdict = .hiRes(cutoffKHz: 40)
            $0.availableRates = [44100, 48000]
        }
        expect("lossless — set 44.1 kHz automatically", word: "Lossless") { $0.currentRate = 44100; $0.autoSetRate = 44100 }
        expect("lossless — 44.1 kHz already matched", word: "Lossless") { $0.currentRate = 44100 }
        expect("lossless — holding, 44.1 kHz isn't offered over USB", word: "Lossless") { $0.availableRates = [48000, 96000] }
        expect("lossless — switching to 44.1 kHz shortly…", word: "Lossless") { _ in }
    }

    func testNoWordAndNoCutoffWithoutDetectionOrAnEngine() {
        for change in [{ (f: inout RateStatus.Facts) in f.detectQuality = false }, { $0.running = false }] {
            let result = RateStatus.make(facts { $0.verdict = .lossy(cutoffKHz: 16); change(&$0) })
            XCTAssertEqual(result.word, "")
            XCTAssertNil(result.cutoffHz)
        }
    }
}
