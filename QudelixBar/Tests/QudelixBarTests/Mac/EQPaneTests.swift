import XCTest
@testable import QudelixBar

@MainActor
final class EQPaneTests: XCTestCase {
    private var base: [QxEqBandValue] {
        [105, 8800, 118, 37, 3169, 10000, 1227, 2055, 587, 5332].map {
            QxEqBandValue(filter: .peak, freq: $0, gain: 0, q: 1)
        }
    }

    func testTheFadersGoByFrequencyAndKeepTheNumberOfTheDevice() {
        XCTAssertEqual(EQBands.order(base).map { $0 + 1 }, [4, 1, 3, 9, 7, 8, 5, 10, 2, 6])
        var same = base
        same[1].freq = 105
        XCTAssertEqual(Array(EQBands.order(same).dropFirst().prefix(2)), [0, 1])
    }

    func testWithoutASelectionTheLargestGainIsShown() {
        var bands = base
        bands[2].gain = -6
        bands[7].gain = 4
        XCTAssertEqual(EQBands.shown(bands, selected: nil, count: 10), 2)
        XCTAssertEqual(EQBands.shown(bands, selected: 7, count: 10), 7)
    }

    func testATieShowsTheLowerNumber() {
        var bands = base
        bands[3].gain = 5
        bands[8].gain = -5
        XCTAssertEqual(EQBands.shown(bands, selected: nil, count: 10), 3)
        XCTAssertEqual(EQBands.shown(base, selected: nil, count: 10), 0)
    }

    func testASelectionThatIsGoneAfterTheChangeToTenBandsIsNotUsed() {
        var bands = base + base
        bands[17].gain = 9
        bands[4].gain = 2
        XCTAssertEqual(EQBands.shown(bands, selected: 15, count: 20), 15)
        XCTAssertEqual(EQBands.shown(bands, selected: 15, count: 10), 4)
        XCTAssertNil(EQBands.shown([], selected: 3, count: 10))
    }

    func testTheWordOfTheFitBlock() {
        func word(_ autoFit: Bool, _ following: Bool, _ paused: Bool, _ deviation: Double?) -> String {
            AutomationPanel.fitWord(autoFit: autoFit, following: following, paused: paused, deviationDb: deviation)
        }
        XCTAssertEqual(word(false, false, false, nil), "OFF")
        XCTAssertEqual(word(false, true, false, 0.8), "OFF")
        XCTAssertEqual(word(true, false, false, nil), "WAITING")
        XCTAssertEqual(word(true, true, false, nil), "FOLLOWING")
        XCTAssertEqual(word(true, true, false, 0.8), "0.8 DB AWAY")
        XCTAssertEqual(word(true, false, true, nil), "PAUSED")
    }

    func testWhatStandsForTheReference() {
        func lines(autoFit: Bool, hasReference: Bool = false, autoTrimOn: Bool = false,
                   source: ReferenceSource = .listening) -> [String] {
            AutomationPanel.referenceLines(["listening \u{2014} Auto-trim is off"], autoFit: autoFit, source: source,
                                           hasReference: hasReference, autoTrimOn: autoTrimOn)
        }
        XCTAssertEqual(lines(autoFit: false), ["Press FIT to correct your headphones."])
        XCTAssertEqual(lines(autoFit: true), ["Listening \u{2014} Auto-trim is off"])
        XCTAssertEqual(lines(autoFit: false, hasReference: true), ["Listening \u{2014} Auto-trim is off"])
        XCTAssertEqual(lines(autoFit: false, source: .catalog), ["Listening \u{2014} Auto-trim is off"])
        XCTAssertEqual(AutomationPanel.away("Auto-fit is following the line \u{2014} 0.8 dB off"),
                       "Auto-fit is following the line \u{2014} 0.8 dB away")
    }

    func testTheWordOfTheTrimBlock() {
        func word(_ on: Bool, _ detecting: Bool, _ mode: TrimMode, _ learned: Bool) -> String {
            AutomationPanel.trimWord(on: on, detecting: detecting, mode: mode, learned: learned)
        }
        XCTAssertEqual(word(false, true, .clarity, true), "OFF")
        XCTAssertEqual(word(true, false, .clarity, true), "WAITING")
        XCTAssertEqual(word(true, true, .audiophile, true), "MEASURES")
        XCTAssertEqual(word(true, true, .clarity, false), "LEARNING")
        XCTAssertEqual(word(true, true, .clarity, true), "ON")
    }

    func testWhatStandsBesideThePreGain() {
        func trailing(_ peak: Double, _ suggestion: Double?, _ shortfall: Double,
                      following: Bool = false, session: Bool = false) -> EQPreGain.Trailing {
            EQPreGain.trailing(EQHeadroom.Advice(peakBoost: peak, suggestion: suggestion, shortfall: shortfall),
                               following: following, session: session)
        }
        XCTAssertEqual(trailing(6, -6, 0), .set(-6))
        XCTAssertEqual(trailing(6, -6, 0, following: true), .nothing)
        XCTAssertEqual(trailing(6, -6, 0, session: true), .nothing)
        XCTAssertEqual(trailing(0, nil, 0), .word("NO BOOST"))
        XCTAssertEqual(trailing(6, nil, 0), .word("COVERED"))
        XCTAssertEqual(trailing(15.2, nil, 3.2), .word("3.2 OVER"))
    }
}
