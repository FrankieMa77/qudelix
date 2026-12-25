import AppKit
import SwiftUI

struct BatteryHistoryView: View {
    @EnvironmentObject var controller: QudelixController

    var body: some View {
        BatteryHistoryBody(log: controller.batteryLog)
    }
}

struct BatteryTickSchedule: TimelineSchedule {
    var live: Bool

    func entries(from startDate: Date, mode: TimelineScheduleMode) -> AnySequence<Date> {
        guard live else { return AnySequence([startDate]) }
        return AnySequence(PeriodicTimelineSchedule(from: startDate, by: 60)
            .entries(from: startDate, mode: mode))
    }
}

struct BatteryHistoryBody: View {
    @EnvironmentObject var controller: QudelixController
    @ObservedObject var log: BatteryLog
    @AppStorage("batteryHistoryWindow") private var windowRaw = BatteryHistory.Window.day.rawValue
    @State private var popoverShown = true

    private var window: BatteryHistory.Window {
        BatteryHistory.Window(rawValue: windowRaw) ?? .day
    }

    var body: some View {
        TimelineView(BatteryTickSchedule(live: popoverShown)) { context in
            let now = context.date
            let plot = log.history.plot(window: window, now: now)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    SectionHeader(title: "Battery")
                    Segment("Graph window", selection: $windowRaw,
                            items: BatteryHistory.Window.allCases.map { ($0.rawValue, $0.label) },
                            height: 22)
                        .frame(width: 168)
                }

                headline(now: now)

                BatteryChart(plot: plot,
                             ticks: window.ticks(now: now).map {
                                 (x: 1 - now.timeIntervalSince($0) / window.seconds,
                                  label: Self.axisLabel($0, window: window))
                             })
                    .frame(height: 220)
                    .accessibilityElement()
                    .accessibilityLabel(Text(verbatim: Self.chartAccessibility(plot: plot, window: window)))

                Text(verbatim: footnote(now: now))
                    .font(Face.note)
                    .foregroundStyle(Tone.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSPopover.willShowNotification)) { _ in
            popoverShown = true
        }
        .onReceive(NotificationCenter.default.publisher(for: NSPopover.didCloseNotification)) { _ in
            popoverShown = false
        }
    }

    @ViewBuilder
    private func headline(now: Date) -> some View {
        let parts = parts(now: now)
        if let percent = controller.batteryPercent {
            HStack(spacing: 12) {
                Text(verbatim: "\(percent)%")
                    .font(Face.readout)
                    .foregroundStyle(Tone.text)
                    .fixedSize()
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Self.lines(parts), id: \.self) { line in
                        Text(verbatim: line.uppercased())
                            .font(Face.label)
                            .foregroundStyle(Tone.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(height: 48)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Battery level"))
            .accessibilityValue(Text(verbatim: parts.joined(separator: " · ")))
        } else {
            Text(verbatim: parts.joined(separator: " · "))
                .font(Face.caption)
                .foregroundStyle(Tone.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(height: 48, alignment: .leading)
        }
    }

    private static func lines(_ parts: [String]) -> [String] {
        let rest = Array(parts.dropFirst())
        guard rest.count > 1 else { return rest }
        return [rest[0], rest.dropFirst().joined(separator: " · ")]
    }

    private func parts(now: Date) -> [String] {
        guard let percent = controller.batteryPercent else {
            return ["The 5K is not connected — the graph shows what was recorded while it was."]
        }
        var parts = ["\(percent)%"]
        if controller.charging {
            parts.append("charging")
        } else if controller.chargerConnected {
            parts.append("plugged in, not charging")
        } else {
            let history = log.history
            if let since = history.onBatterySince {
                let prefix = history.runStartsAtHistoryStart ? "on battery for at least " : "on battery for "
                parts.append(prefix + Self.duration(now.timeIntervalSince(since)))
            } else {
                parts.append("on battery")
            }
            if let drain = history.drain(now: now) {
                parts.append(String(format: "draining %.1f%%/h", drain.percentPerHour))
                if let left = drain.hoursLeft, left.isFinite, left < 24 * 14 {
                    parts.append("about " + Self.duration(left * 3600) + " left")
                }
            } else if history.currentRun.count >= 1 {
                parts.append("measuring the drain rate")
            }
        }
        return parts
    }

    private func footnote(now: Date) -> String {
        let history = log.history
        guard let first = history.firstReading else {
            return "Nothing recorded yet. A reading is kept every time the level changes and at least every ten minutes while the 5K is connected, for seven days."
        }
        let since = first.formatted(date: .abbreviated, time: .shortened)
        let count = history.readingCount
        return "Recording since \(since) · \(count) reading\(count == 1 ? "" : "s") · kept for seven days. Shaded bands mark charging; breaks mark time away."
    }

    static func axisLabel(_ date: Date, window: BatteryHistory.Window, calendar: Calendar = .current) -> String {
        if window != .week {
            let hour = date.formatted(Date.FormatStyle(locale: calendar.locale ?? .current, calendar: calendar,
                                                       timeZone: calendar.timeZone).hour())
            if hour.contains(where: \.isLetter) { return hour }
        }
        return window.tickLabel(date, calendar: calendar)
    }

    static func chartAccessibility(plot: BatteryHistory.Plot, window: BatteryHistory.Window) -> String {
        if plot.isEmpty { return "Battery graph, nothing recorded in the last \(window.label)" }
        var text = "Battery graph over the last \(window.label)"
        if let latest = plot.latest {
            let percent = latest.y.isNaN ? 0 : min(max(latest.y, 0), 100)
            text += ", now \(Int(percent.rounded())) percent"
        }
        return text
    }

    static let maxDurationSeconds: TimeInterval = 1e9

    static func duration(_ seconds: TimeInterval) -> String {
        let bounded = seconds.isNaN ? 0 : min(max(seconds, 0), maxDurationSeconds)
        let total = Int(bounded.rounded())
        let days = total / 86400
        let hours = (total % 86400) / 3600
        let minutes = (total % 3600) / 60
        if days > 0 { return hours > 0 ? "\(days) d \(hours) h" : "\(days) d" }
        if hours > 0 { return minutes > 0 ? "\(hours) h \(minutes) min" : "\(hours) h" }
        return "\(max(1, minutes)) min"
    }
}

struct BatteryChart: View {
    var plot: BatteryHistory.Plot
    var ticks: [(x: Double, label: String)]

    private let rightInset: CGFloat = 36
    private let bottomInset: CGFloat = 18
    private let topInset: CGFloat = 6

    var body: some View {
        Canvas { ctx, size in
            let plotWidth = size.width - rightInset
            let plotHeight = size.height - bottomInset - topInset
            func px(_ x: Double) -> CGFloat { CGFloat(max(0, min(1, x))) * plotWidth }
            func py(_ y: Double) -> CGFloat {
                topInset + plotHeight - CGFloat(max(0, min(100, y)) / 100) * plotHeight
            }
            func label(_ text: String) -> Text {
                Text(verbatim: text).font(Face.axis).foregroundStyle(Tone.muted)
            }
            func across(_ y: CGFloat) -> Path {
                Path { path in
                    path.move(to: CGPoint(x: 0, y: y))
                    path.addLine(to: CGPoint(x: plotWidth, y: y))
                }
            }

            let bands = plot.chargingSpans.map {
                CGRect(x: px($0.lowerBound), y: topInset,
                       width: px($0.upperBound) - px($0.lowerBound), height: plotHeight)
            }
            var curves: [Path] = []
            for points in plot.lines {
                var curve = Path()
                for (i, p) in points.enumerated() {
                    let point = CGPoint(x: px(p.x), y: py(p.y))
                    i == 0 ? curve.move(to: point) : curve.addLine(to: point)
                }
                var area = curve
                area.addLine(to: CGPoint(x: px(points[points.count - 1].x), y: py(0)))
                area.addLine(to: CGPoint(x: px(points[0].x), y: py(0)))
                area.closeSubpath()
                ctx.fill(area, with: .style(Tone.raised))
                curves.append(curve)
            }

            for band in bands {
                ctx.fill(Path(band), with: .style(Tone.panel))
            }

            for level in stride(from: 0, through: 100, by: 25) {
                ctx.stroke(across(py(Double(level))), with: .style(Tone.rule), lineWidth: 1)
                if level % 50 == 0 {
                    ctx.draw(label("\(level)%"),
                             at: CGPoint(x: size.width, y: py(Double(level))), anchor: .trailing)
                }
            }

            for tick in ticks {
                let tx = px(tick.x)
                var line = Path()
                line.move(to: CGPoint(x: tx, y: topInset))
                line.addLine(to: CGPoint(x: tx, y: topInset + plotHeight))
                ctx.stroke(line, with: .style(Tone.rule), lineWidth: 1)
                if tx > 16, tx < plotWidth - 16 {
                    ctx.draw(label(tick.label), at: CGPoint(x: tx, y: size.height - bottomInset / 2 + 2))
                }
            }

            func plated(_ text: Text, at point: CGPoint, on tone: Tone) {
                let word = ctx.resolve(text)
                let extent = word.measure(in: size)
                ctx.fill(Path(CGRect(x: point.x - extent.width / 2 - 3, y: point.y - extent.height / 2,
                                     width: extent.width + 6, height: extent.height)), with: .style(tone))
                ctx.draw(word, at: point)
            }

            for band in bands {
                ctx.stroke(Path(band), with: .style(Tone.rule), lineWidth: 1)
                let word = label("CHARGING")
                if ctx.resolve(word).measure(in: size).width + 8 <= band.width {
                    plated(word, at: CGPoint(x: band.midX, y: topInset + 12), on: Tone.panel)
                }
            }

            ctx.stroke(across(py(Double(BatteryAlerts.lowThreshold))), with: .style(Tone.sealText),
                       style: StrokeStyle(lineWidth: 1, dash: [4, 3]))

            for curve in curves {
                ctx.stroke(curve, with: .style(Tone.text), style: StrokeStyle(lineWidth: 2, lineJoin: .round))
            }

            if let latest = plot.latest {
                let dot = CGRect(x: px(latest.x) - 4, y: py(latest.y) - 4, width: 8, height: 8)
                ctx.fill(Path(ellipseIn: dot), with: .style(Tone.text))
            }

            if plot.isEmpty {
                plated(Text("No readings in this window yet").font(Face.note).foregroundStyle(Tone.muted),
                       at: CGPoint(x: plotWidth / 2, y: topInset + plotHeight * 0.38), on: Tone.stage)
            }
        }
    }
}
