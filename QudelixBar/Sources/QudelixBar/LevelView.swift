import SwiftUI

struct LevelView: View {
    @EnvironmentObject var stageState: StageState
    @Binding var part: Int

    init(part: Binding<Int> = .constant(0)) {
        _part = part
    }

    static let historyDeleteTitle = "Delete all listening history?"
    static let historyDeleteMessage = "Every recorded day is removed from this Mac, "
        + "and it can\u{2019}t be brought back."

    var body: some View {
        VStack(alignment: .leading, spacing: Metric.gap) {
            if let notice = stageState.settingsNotice { NoteBlock(notice) }
            if let failure = stageState.engineFailure { NoteBlock(failure.message) }
            LevelReadings(part: $part)
                .background { if part == 2 { RevealOnOpen() } }
            SignalPathView()
            LevelDetection()
            LevelProtection()
            LevelHistory(part: $part)
        }
        .padding(.horizontal, Metric.margin)
        .padding(.top, 8)
        .padding(.bottom, part == 0 ? 0 : 8)
        .frame(width: Metric.width, alignment: .topLeading)
        .padding(-PaneInset.host)
    }

    static func bassGuardReading(reduction: Double, boost: Double) -> String {
        let ceiling = String(format: "%.1f dB", boost)
        return reduction > 0.1
            ? String(format: "\u{2212}%.1f of ", reduction) + ceiling
            : "idle of " + ceiling
    }

    static func shortDate(_ key: String) -> String {
        let parts = key.split(separator: "-")
        guard parts.count == 3, let m = Int(parts[1]), let d = Int(parts[2]),
              (1...12).contains(m) else { return key }
        let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun",
                      "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        return "\(months[m - 1]) \(d)"
    }

    static func duration(_ seconds: Double) -> String {
        let s = seconds.isFinite ? Int(min(max(seconds, 0), 999_999_999)) : 0
        if s < 60 { return "\(s)s" }
        if s < 3600 { return "\(s / 60)m" }
        return String(format: "%dh %02dm", s / 3600, (s % 3600) / 60)
    }
}
