import CoreBluetooth
import XCTest
@testable import QudelixBar

final class BLEReconnectTests: XCTestCase {
    func testARepeatedAttemptIsLoggedOnceUntilSomethingChanges() {
        var gate = AttemptLogGate()
        XCTAssertTrue(gate.shouldLog("pinned"))
        for _ in 0..<50 { XCTAssertFalse(gate.shouldLog("pinned")) }
        XCTAssertTrue(gate.shouldLog("scan"), "a different path is news")
        XCTAssertFalse(gate.shouldLog("scan"))
        XCTAssertTrue(gate.shouldLog("pinned"), "going back is news too")
        gate.reset()
        XCTAssertTrue(gate.shouldLog("pinned"), "a state change starts the story over")
    }

    func testOnlyAPinnedConnectThatIsStillWaitingIsLeftAlone() {
        XCTAssertTrue(BLETransport.staysPending(pinned: true, state: .connecting))
        XCTAssertFalse(BLETransport.staysPending(pinned: false, state: .connecting))
        XCTAssertFalse(BLETransport.staysPending(pinned: true, state: .connected))
        XCTAssertFalse(BLETransport.staysPending(pinned: true, state: .disconnecting))
        XCTAssertFalse(BLETransport.staysPending(pinned: true, state: .disconnected))
    }

    private func accepts(pinned: Bool = false, shunned: Bool = false, like: Bool = true,
                         hasPinned: Bool, plays: Bool) -> Bool {
        BLETransport.accepts(.init(isPinned: pinned, isShunned: shunned, looksLikeOne: like),
                             hasPinned: hasPinned, playsHere: plays)
    }

    func testAnotherIdentityIsTakenOnlyWhileA5KPlaysHere() {
        XCTAssertTrue(accepts(hasPinned: true, plays: true))
        XCTAssertFalse(accepts(hasPinned: true, plays: false))
        XCTAssertFalse(accepts(like: false, hasPinned: true, plays: true))
        XCTAssertFalse(accepts(shunned: true, hasPinned: true, plays: true))
    }

    private func close(_ plays: Bool, other: Bool, after: TimeInterval) -> Bool {
        BLETransport.listensClosely(playsHere: plays, otherSound: other, since: after)
    }

    func testTheAppListensCloselyWhileThe5KCanComeBack() {
        XCTAssertTrue(close(false, other: false, after: 80))
        XCTAssertTrue(close(false, other: true, after: 80))
        XCTAssertTrue(close(false, other: false, after: 40_000))
        XCTAssertTrue(close(true, other: false, after: 5))
    }

    func testTheAppDoesNotDisturbSoundForLong() {
        XCTAssertFalse(close(false, other: true, after: 700))
        XCTAssertFalse(close(true, other: false, after: 31))
        XCTAssertFalse(close(true, other: true, after: 31))
    }

    func testTheRequestIsRenewedBeforeTheMacStopsListeningClosely() {
        XCTAssertLessThan(BLETransport.renewEvery + BLETransport.renewGap, 6)
    }

    func testTheKnown5KIsAlwaysTaken() {
        XCTAssertTrue(accepts(pinned: true, like: false, hasPinned: true, plays: false))
        XCTAssertFalse(accepts(pinned: true, shunned: true, hasPinned: true, plays: true))
    }

    func testTheFirst5KNeedsOnlyItsName() {
        XCTAssertTrue(accepts(hasPinned: false, plays: false))
        XCTAssertFalse(accepts(like: false, hasPinned: false, plays: true))
    }
}
