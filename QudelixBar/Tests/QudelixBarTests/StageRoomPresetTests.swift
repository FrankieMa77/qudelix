import XCTest
@testable import QudelixBar

final class StageRoomPresetTests: XCTestCase {
    private func listener() -> StageSettings {
        var s = StageSettings.music
        s.balanceDb = 1.5
        s.alignMs = 0.2
        s.limiter = true
        s.loudness = true
        s.loudnessStrength = 0.6
        s.bassGuard = true
        s.bassGuardStrength = 0.4
        s.night = 0.5
        s.impulseFile = "a.wav"
        s.impulseMix = 0.7
        s.crossLowTrim = 0.8
        s.crossMidTrim = 0.6
        s.crossHighTrim = 0.4
        return s
    }

    private let rooms: [StageSettings] = [.music, .movie, .theater]

    func testARoomKeepsTheListenersOwnSettings() {
        let before = listener()
        for room in rooms {
            let after = before.taking(room: room)
            XCTAssertEqual(after.balanceDb, 1.5)
            XCTAssertEqual(after.alignMs, 0.2)
            XCTAssertEqual(after.limiter, true)
            XCTAssertEqual(after.loudness, true)
            XCTAssertEqual(after.loudnessStrength, 0.6)
            XCTAssertEqual(after.bassGuard, true)
            XCTAssertEqual(after.bassGuardStrength, 0.4)
            XCTAssertEqual(after.night, 0.5)
            XCTAssertEqual(after.impulseFile, "a.wav")
            XCTAssertEqual(after.impulseMix, 0.7)
            XCTAssertEqual(after.crossLowTrim, 0.8)
            XCTAssertEqual(after.crossMidTrim, 0.6)
            XCTAssertEqual(after.crossHighTrim, 0.4)
        }
    }

    func testARoomSetsEverythingThatMakesTheRoom() {
        var before = listener()
        before.enabled = false
        before.width = 7
        before.crossfeed = 0.9
        before.dialogue = 6
        before.room = 1
        before.distance = 1
        before.span = 1
        before.center = 3
        before.size = 1
        for room in rooms {
            let after = before.taking(room: room)
            XCTAssertTrue(after.enabled)
            XCTAssertEqual(after.width, room.width)
            XCTAssertEqual(after.crossfeed, room.crossfeed)
            XCTAssertEqual(after.dialogue, room.dialogue)
            XCTAssertEqual(after.room, room.room)
            XCTAssertEqual(after.distance, room.distance)
            XCTAssertEqual(after.span, room.span)
            XCTAssertEqual(after.center, room.center)
            XCTAssertEqual(after.size, room.size)
        }
    }

    func testTheMarkedRoomIgnoresTheCarriedSettings() {
        for (index, room) in rooms.enumerated() {
            let after = listener().taking(room: room)
            XCTAssertEqual(rooms.map { after.isRoom($0) }, rooms.indices.map { $0 == index })
            var off = after
            off.enabled = false
            XCTAssertFalse(off.isRoom(room))
            var moved = after
            moved.width += 1
            XCTAssertFalse(moved.isRoom(room))
        }
    }

    func testASavedStateFromAnOlderVersionStillLoadsAndTakesARoom() throws {
        let old = Data(#"{"enabled":true,"width":115,"crossfeed":0.35,"dialogue":0,"room":0.1}"#.utf8)
        let loaded = try JSONDecoder().decode(StageSettings.self, from: old)
        XCTAssertFalse(loaded.isRoom(.music))
        XCTAssertTrue(loaded.taking(room: .music).isRoom(.music))
        XCTAssertNil(loaded.taking(room: .music).impulseFile)
    }
}
