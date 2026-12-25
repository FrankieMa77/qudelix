import XCTest
@testable import QudelixBar

final class GraphScaleTests: XCTestCase {
    func testTheZeroLineIsAlwaysDrawn() {
        for range in stride(from: 9.0, through: 20.0, by: 1.0) {
            XCTAssertTrue(EQCurveView.gridLevels(range: range).contains(0), "range \(range)")
        }
        XCTAssertEqual(EQCurveView.gridLevels(range: 14), [-12, -6, 0, 6, 12])
        XCTAssertEqual(EQCurveView.gridLevels(range: 20), [-18, -12, -6, 0, 6, 12, 18])
    }

    func testTheScaleIsFourteenUntilACurveGoesBeyondIt() {
        XCTAssertEqual(EQGraph.range(peak: 0), 14)
        XCTAssertEqual(EQGraph.range(peak: 14), 14)
        XCTAssertEqual(EQGraph.range(peak: 14.1), 20)
    }

    func testTheDotsSitWhereAClickLooksForThem() {
        let size = CGSize(width: 440, height: 176)
        let bands = [QxEqBandValue(filter: .peak, freq: 1000, gain: 6, q: 1),
                     QxEqBandValue(filter: .bypass, freq: 5000, gain: 3, q: 1)]
        let dot = EQGraph.dot(bands[0], range: 14, in: size)
        XCTAssertEqual(EQCurveView.nearestBand(to: dot, in: bands, size: size, range: 14), 0)
        XCTAssertEqual(EQGraph.dot(bands[1], range: 14, in: size).y, size.height / 2)
    }

    func testAHandleDistanceGivesBackItsQ() {
        for q in [0.5, 1.0, 2.0, 4.0] {
            let distance = EQGraph.trueHandleDistance(q: q, width: 440)
            XCTAssertEqual(EQGraph.q(handleDistance: distance, width: 440), q, accuracy: 0.01)
        }
    }
}
