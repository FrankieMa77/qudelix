import XCTest
@testable import QudelixBar

final class ToneContrastTests: XCTestCase {
    private struct Look: CustomStringConvertible {
        let isDark: Bool
        let highContrast: Bool
        var description: String { (isDark ? "dark" : "light") + (highContrast ? " with contrast" : "") }
    }

    private let looks = [Look(isDark: true, highContrast: false), Look(isDark: false, highContrast: false),
                         Look(isDark: true, highContrast: true), Look(isDark: false, highContrast: true)]
    private let grounds: [(String, Tone)] = [("stage", .stage), ("panel", .panel), ("raised", .raised)]

    private func luminance(_ hex: UInt32) -> Double {
        let parts = [16, 8, 0].map { shift -> Double in
            let c = Double((hex >> UInt32(shift)) & 0xFF) / 255
            return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * parts[0] + 0.7152 * parts[1] + 0.0722 * parts[2]
    }

    private func ratio(_ a: UInt32, _ b: UInt32) -> Double {
        let x = luminance(a), y = luminance(b)
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    private func check(_ front: (String, Tone), on back: (String, Tone), atLeast limit: Double, _ look: Look,
                       file: StaticString = #filePath, line: UInt = #line) {
        let value = ratio(front.1.hex(isDark: look.isDark, highContrast: look.highContrast),
                          back.1.hex(isDark: look.isDark, highContrast: look.highContrast))
        XCTAssertGreaterThanOrEqual(value, limit, "\(front.0) on \(back.0), \(look)", file: file, line: line)
    }

    func testTextIsReadableOnEveryGround() {
        for look in looks {
            for front in [("text", Tone.text), ("secondary", .secondary), ("muted", .muted), ("sealText", .sealText)] {
                for back in grounds { check(front, on: back, atLeast: 4.5, look) }
            }
        }
    }

    func testTypeOnSolidBlocksIsReadable() {
        for look in looks {
            check(("onSeal", .onSeal), on: ("seal", .seal), atLeast: 4.5, look)
            check(("inverse", .inverse), on: ("text", .text), atLeast: 4.5, look)
            check(("inverseMuted", .inverseMuted), on: ("text", .text), atLeast: 4.5, look)
            check(("key", .key), on: ("drained", .drained), atLeast: 4.5, look)
            let key = Tone.key.hex(isDark: look.isDark, highContrast: look.highContrast)
            for region in Region.allCases {
                XCTAssertGreaterThanOrEqual(ratio(key, region.inkHex), 4.5, "key on \(region.name), \(look)")
            }
        }
    }

    func testEdgesAndTheSealStandOut() {
        for look in looks {
            for back in grounds { check(("edge", .edge), on: back, atLeast: 3, look) }
            check(("seal", .seal), on: ("stage", .stage), atLeast: 3, look)
        }
    }

    func testIncreasedContrastRaisesTheQuietTones() {
        for look in looks where look.highContrast {
            for front in [("secondary", Tone.secondary), ("muted", .muted), ("edge", .edge), ("sealText", .sealText)] {
                for back in grounds { check(front, on: back, atLeast: 7, look) }
            }
        }
    }
}
