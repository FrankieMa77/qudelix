import XCTest
@testable import QudelixBar

final class ListScrollTests: XCTestCase {
    func testAListThatFitsHasNoBar() {
        XCTAssertNil(ListSpan(offset: 0, content: 240).bar(in: 240))
        XCTAssertNil(ListSpan(offset: 0, content: 240.6).bar(in: 240))
        XCTAssertNil(ListSpan(offset: 0, content: 100).bar(in: 0))
        XCTAssertNil(ListSpan(offset: 0, content: 240).offset(forBarTop: 10, in: 240))
    }

    func testTheBarShowsWhichPartOfTheListIsSeen() throws {
        let top = try XCTUnwrap(ListSpan(offset: 0, content: 480).bar(in: 240))
        XCTAssertEqual(top.top, 0)
        XCTAssertEqual(top.length, 120)
        let end = try XCTUnwrap(ListSpan(offset: 240, content: 480).bar(in: 240))
        XCTAssertEqual(end.top + end.length, 240)
        let past = try XCTUnwrap(ListSpan(offset: 400, content: 480).bar(in: 240))
        XCTAssertEqual(past.top, 120)
        let before = try XCTUnwrap(ListSpan(offset: -50, content: 480).bar(in: 240))
        XCTAssertEqual(before.top, 0)
    }

    func testALongListKeepsABarThatCanBeGrabbed() throws {
        let bar = try XCTUnwrap(ListSpan(offset: 0, content: 20000).bar(in: 240))
        XCTAssertEqual(bar.length, ListSpan.shortest)
    }

    func testPullingTheBarReachesBothEndsAndNoFurther() {
        let span = ListSpan(offset: 0, content: 480)
        XCTAssertEqual(span.offset(forBarTop: 0, in: 240), 0)
        XCTAssertEqual(span.offset(forBarTop: 60, in: 240), 120)
        XCTAssertEqual(span.offset(forBarTop: 120, in: 240), 240)
        XCTAssertEqual(span.offset(forBarTop: 900, in: 240), 240)
        XCTAssertEqual(span.offset(forBarTop: -30, in: 240), 0)
    }
}
