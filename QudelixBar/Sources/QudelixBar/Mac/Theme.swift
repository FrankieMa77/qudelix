import SwiftUI

struct Tone: ShapeStyle, Hashable {
    let dark: UInt32
    let light: UInt32
    let darkHigh: UInt32
    let lightHigh: UInt32

    init(_ dark: UInt32, _ light: UInt32, high: (dark: UInt32, light: UInt32)? = nil) {
        self.dark = dark
        self.light = light
        darkHigh = high?.dark ?? dark
        lightHigh = high?.light ?? light
    }

    func hex(isDark: Bool, highContrast: Bool) -> UInt32 {
        isDark ? (highContrast ? darkHigh : dark) : (highContrast ? lightHigh : light)
    }

    func resolve(in environment: EnvironmentValues) -> Color {
        Self.color(hex(isDark: environment.colorScheme == .dark,
                       highContrast: environment.colorSchemeContrast == .increased))
    }

    static func color(_ hex: UInt32) -> Color {
        Color(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
              blue: Double(hex & 0xFF) / 255, opacity: 1)
    }

    static let stage = Tone(0x0A0908, 0xF2EEE6)
    static let panel = Tone(0x171411, 0xE9E4D8)
    static let raised = Tone(0x24201B, 0xFBF9F4)
    static let text = Tone(0xEFECE6, 0x1A1713)
    static let secondary = Tone(0xB9B3A8, 0x4F493F, high: (0xEFECE6, 0x1A1713))
    static let muted = Tone(0x979185, 0x645E53, high: (0xB9B3A8, 0x4F493F))
    static let edge = Tone(0x7D766B, 0x7E776A, high: (0xB9B3A8, 0x4F493F))
    static let rule = Tone(0x3A342D, 0xCFC8B9, high: (0x7D766B, 0x7E776A))
    static let key = Tone(0x0A0908, 0x1A1713)
    static let seal = Tone(0xDD4A40, 0xC22D24)
    static let onSeal = Tone(0x0A0908, 0xFBF9F4)
    static let sealText = Tone(0xF0675A, 0xB3271F, high: (0xFF9A8F, 0x8E1C15))
    static let drained = Tone(0x979185, 0xA59F93)
    static let inverse = Tone(0x0A0908, 0xF2EEE6)
    static let inverseMuted = Tone(0x4F4D4B, 0xB1AEA7, high: (0x24201B, 0xE9E4D8))
    static let inverseTrack = Tone(0xC9C5BD, 0x3D3934)
}

enum Region: Int, CaseIterable, Identifiable {
    case sub, bass, lowMid, mid, highMid, presence, air

    static let edges: [Double] = [20, 60, 200, 500, 1200, 2500, 6000, 20000]
    private static let inks: [UInt32] = [0xFF8A3D, 0xF7CB2C, 0x7FBA3E, 0x3FEBBE, 0x0AB2C6, 0xB18FFF, 0xFF7EB3]
    private static let names = ["SUB", "BASS", "LOW MID", "MID", "HI MID", "PRESENCE", "AIR"]
    private static let spoken = ["sub bass", "bass", "low mids", "mids", "high mids", "presence", "air"]

    var id: Int { rawValue }
    var name: String { Self.names[rawValue] }
    var spokenName: String { Self.spoken[rawValue] }
    var lower: Double { Self.edges[rawValue] }
    var upper: Double { Self.edges[rawValue + 1] }
    var inkHex: UInt32 { Self.inks[rawValue] }
    var ink: Ink { Ink(region: self) }

    static func of(_ hz: Double) -> Region {
        guard hz.isFinite else { return .mid }
        return allCases.first { hz < $0.upper } ?? .air
    }
}

struct Ink: ShapeStyle, Hashable {
    let region: Region

    func resolve(in environment: EnvironmentValues) -> Color {
        environment.inksDrained ? Tone.drained.resolve(in: environment) : Tone.color(region.inkHex)
    }
}

private struct InksDrainedKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var inksDrained: Bool {
        get { self[InksDrainedKey.self] }
        set { self[InksDrainedKey.self] = newValue }
    }
}

enum Face {
    static let tone = Font.system(size: 170, weight: .black).width(.compressed)
    static let letter = Font.system(size: 150, weight: .black).width(.compressed)
    static let readout = Font.system(size: 44, weight: .black).width(.compressed).monospacedDigit()
    static let device = Font.system(size: 28, weight: .black).width(.compressed)
    static let headline = Font.system(size: 24, weight: .black).width(.compressed)
    static let value = Font.system(size: 20, weight: .black).width(.compressed).monospacedDigit()
    static let title = Font.system(size: 15, weight: .bold)
    static let body = Font.system(size: 13)
    static let caption = Font.system(size: 12)
    static let note = Font.system(size: 11)
    static let barMeasure = NSFont.systemFont(ofSize: 12, weight: .semibold)
    static let label = Font.system(size: 11, weight: .semibold, design: .monospaced)
    static let data = Font.system(size: 11, weight: .medium, design: .monospaced)
    static let region = Font.system(size: 11, weight: .heavy).width(.condensed)
    static let axis = Font.system(size: 10, weight: .medium, design: .monospaced)
}
