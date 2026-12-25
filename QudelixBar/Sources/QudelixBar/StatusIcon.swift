import AppKit
import Combine

enum StatusIcon {
    struct State: Equatable, Hashable {
        var connected = false
        var eqEnabled = true
        var stageOn = false
        var quality: Quality = .unknown
        var batteryLow = false
        var charging = false
        var onCall = false

        enum Quality: Equatable, Hashable { case hi, low, unknown }

        static func from(connected: Bool,
                         eqEnabled: Bool,
                         stageOn: Bool,
                         verdict: QualityAnalyzer.Verdict?,
                         batteryPercent: Int?,
                         charging: Bool,
                         onCall: Bool) -> State {
            var s = State()
            s.connected = connected
            s.eqEnabled = eqEnabled
            s.stageOn = stageOn
            switch verdict?.isLosslessClass {
            case true?: s.quality = .hi
            case false?: s.quality = .low
            default: s.quality = .unknown
            }
            s.onCall = onCall
            guard connected else { return s }
            s.charging = charging
            if let batteryPercent { s.batteryLow = batteryPercent <= BatteryAlerts.lowThreshold }
            return s
        }
    }

    static func describe(_ state: State) -> String {
        guard state.connected else {
            return state.onCall ? "Qudelix — no device connected, on a call"
                                : "Qudelix — no device connected"
        }
        var parts = ["Qudelix connected"]
        parts.append(state.eqEnabled ? "EQ on" : "EQ off")
        if state.stageOn { parts.append("Soundstage on") }
        if state.onCall {
            parts.append("on a call")
        } else {
            switch state.quality {
            case .hi: parts.append("lossless-quality stream")
            case .low: parts.append("lossy stream")
            case .unknown: break
            }
        }
        if state.batteryLow { parts.append("battery low") }
        if state.charging { parts.append("charging") }
        return parts.joined(separator: ", ")
    }

    private static let canvasSize = NSSize(width: 18, height: 18)
    private static var cache: [State: NSImage] = [:]

    @MainActor
    static func image(for state: State) -> NSImage {
        if let hit = cache[state] { return hit }
        let image = NSImage(size: canvasSize, flipped: false) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            NSColor.black.setFill()
            NSColor.black.setStroke()

            let dimmed = !state.connected
            if dimmed {
                ctx.setAlpha(0.45)
                ctx.beginTransparencyLayer(auxiliaryInfo: nil)
            }

            drawHeadphones(filled: state.eqEnabled)
            if state.stageOn { drawStage() }
            drawPower(low: state.batteryLow, charging: state.charging)
            if !state.onCall { drawQuality(state.quality) }

            if dimmed {
                ctx.endTransparencyLayer()
                ctx.setAlpha(1)
            }
            if state.onCall { drawCall() }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = describe(state)
        cache[state] = image
        return image
    }

    private static let badge = NSPoint(x: 14.4, y: 14.4)

    private static func erase(_ path: NSBezierPath) {
        guard let current = NSGraphicsContext.current else { return }
        let before = current.compositingOperation
        current.compositingOperation = .destinationOut
        path.fill()
        current.compositingOperation = before
    }

    private static func disc(_ center: NSPoint, _ radius: CGFloat) -> NSBezierPath {
        NSBezierPath(ovalIn: NSRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
    }

    private static func drawHeadphones(filled: Bool) {
        let band = NSBezierPath()
        band.lineWidth = 1.6
        band.appendArc(withCenter: NSPoint(x: 9, y: 9), radius: 5, startAngle: 0, endAngle: 180)
        for x in [CGFloat(4), 14] {
            band.move(to: NSPoint(x: x, y: 9.05))
            band.line(to: NSPoint(x: x, y: 7.8))
        }
        band.stroke()
        for center in [CGFloat(3.9), 14.1] {
            let box = NSRect(x: center - 1.5, y: 2.9, width: 3, height: 5.6)
            let cup = NSBezierPath(roundedRect: box, xRadius: 1.5, yRadius: 1.5)
            if filled {
                cup.fill()
            } else {
                erase(cup)
                let rim = NSBezierPath(roundedRect: box.insetBy(dx: 0.55, dy: 0.55), xRadius: 0.95, yRadius: 0.95)
                rim.lineWidth = 1.1
                rim.stroke()
            }
        }
    }

    private static func drawStage() {
        let bars = NSBezierPath()
        bars.lineWidth = 1.2
        bars.lineCapStyle = .round
        for x in [CGFloat(1.2), 16.8] {
            bars.move(to: NSPoint(x: x, y: 5))
            bars.line(to: NSPoint(x: x, y: 11))
        }
        bars.stroke()
    }

    private static func drawPower(low: Bool, charging: Bool) {
        if charging {
            let corners: [(CGFloat, CGFloat)] = [(0.58, 1), (0, 0.46), (0.36, 0.46), (0.28, 0), (1, 0.6), (0.6, 0.6), (0.9, 1)]
            let bolt = NSBezierPath()
            for (i, corner) in corners.enumerated() {
                let point = NSPoint(x: 7 + corner.0 * 4, y: 2.8 + corner.1 * 7)
                if i == 0 { bolt.move(to: point) } else { bolt.line(to: point) }
            }
            bolt.close()
            bolt.fill()
        } else if low {
            let body = NSRect(x: 7.25, y: 3.4, width: 3.5, height: 5.4)
            let shell = NSBezierPath(roundedRect: body, xRadius: 0.7, yRadius: 0.7)
            shell.lineWidth = 1
            shell.stroke()
            NSBezierPath(rect: NSRect(x: 8.2, y: body.maxY + 0.5, width: 1.6, height: 0.8)).fill()
            NSBezierPath(rect: NSRect(x: body.minX + 0.9, y: body.minY + 0.9, width: 1.7, height: 1.1)).fill()
        }
    }

    private static func drawQuality(_ quality: State.Quality) {
        switch quality {
        case .unknown:
            return
        case .hi:
            erase(disc(badge, 3.9))
            let tip: CGFloat = 3, pinch: CGFloat = 0.9
            let star = NSBezierPath()
            star.move(to: NSPoint(x: badge.x, y: badge.y + tip))
            for (end, bend) in [((tip, 0), (pinch, pinch)), ((0, -tip), (pinch, -pinch)),
                                ((-tip, 0), (-pinch, -pinch)), ((0, tip), (-pinch, pinch))] as [((CGFloat, CGFloat), (CGFloat, CGFloat))] {
                bow(star, to: NSPoint(x: badge.x + end.0, y: badge.y + end.1), by: NSPoint(x: badge.x + bend.0, y: badge.y + bend.1))
            }
            star.fill()
        case .low:
            erase(disc(badge, 2.5))
            let ring = disc(badge, 1.6)
            ring.lineWidth = 1.1
            ring.stroke()
        }
    }

    private static func drawCall() {
        erase(disc(badge, 4))
        let ends = [NSPoint(x: badge.x - 1.8, y: badge.y - 1.2), NSPoint(x: badge.x + 1.8, y: badge.y - 1.2)]
        for end in ends { disc(end, 1.05).fill() }
        let handle = NSBezierPath()
        handle.lineWidth = 1.5
        handle.lineCapStyle = .round
        handle.move(to: ends[0])
        bow(handle, to: ends[1], by: NSPoint(x: badge.x, y: badge.y + 2.2))
        handle.stroke()
    }

    private static func bow(_ path: NSBezierPath, to end: NSPoint, by control: NSPoint) {
        let start = path.currentPoint
        path.curve(to: end,
                   controlPoint1: NSPoint(x: start.x + (control.x - start.x) * 2 / 3, y: start.y + (control.y - start.y) * 2 / 3),
                   controlPoint2: NSPoint(x: end.x + (control.x - end.x) * 2 / 3, y: end.y + (control.y - end.y) * 2 / 3))
    }
}

@MainActor
final class StatusIconModel: ObservableObject {
    struct Presentation: Equatable {
        var icon = StatusIcon.State()
        var title: String?
        var tooltip = ""
        var accessibility = ""
    }

    @Published private(set) var presentation = Presentation()

    private weak var controller: QudelixController?
    private weak var stage: StageState?
    private var sources: Set<AnyCancellable> = []
    private var pending = false

    func follow(controller: QudelixController, stage: StageState) {
        self.controller = controller
        self.stage = stage
        controller.objectWillChange
            .sink { [weak self] _ in self?.schedule() }
            .store(in: &sources)
        stage.onStatusChange = { [weak self] in self?.schedule() }
        refresh()
    }

    private func schedule() {
        guard !pending else { return }
        pending = true
        DispatchQueue.main.async { [weak self] in
            self?.pending = false
            self?.refresh()
        }
    }

    func refresh() {
        guard let controller else { return }
        var connected = false
        if case .connected = controller.connection { connected = true }
        let icon = StatusIcon.State.from(
            connected: connected,
            eqEnabled: controller.eqEnabled,
            stageOn: stage?.stage.enabled ?? false,
            verdict: stage?.qualityVerdictLive,
            batteryPercent: controller.batteryPercent,
            charging: controller.charging,
            onCall: stage?.callActiveLive ?? false)
        let next = Presentation(icon: icon,
                                title: Self.title(controller),
                                tooltip: Self.tooltip(controller),
                                accessibility: StatusIcon.describe(icon))
        if presentation != next { presentation = next }
    }

    private static func title(_ controller: QudelixController) -> String? {
        guard case .connected = controller.connection,
              let batt = controller.batteryPercent, !controller.charging,
              batt <= BatteryAlerts.lowThreshold else { return nil }
        return "\(batt)%"
    }

    static func presetLine(label: String?, following: Bool) -> String {
        "Preset: " + (label ?? "custom") + (following ? " \u{00B7} Auto-fit" : "")
    }

    static func tooltip(_ controller: QudelixController) -> String {
        guard case .connected(let rawName) = controller.connection else {
            return "Qudelix — no device connected"
        }
        let cleaned = QudelixController.displayName(A2dpGuard.deviceBaseName(rawName))
        var lines = [cleaned.isEmpty ? "Qudelix" : cleaned]
        if let batt = controller.batteryPercent {
            var line = "Battery \(batt)%"
            if controller.charging {
                line += " — charging"
            } else {
                if batt <= BatteryAlerts.veryLowThreshold {
                    line += " — very low"
                } else if batt <= BatteryAlerts.lowThreshold {
                    line += " — low"
                }
                if controller.chargerConnected {
                    line += batt <= BatteryAlerts.lowThreshold
                        ? " (plugged in, not charging)" : " — plugged in, not charging"
                }
            }
            lines.append(line)
        }
        lines.append(presetLine(label: controller.activePreset.map(controller.presetLabel),
                                following: controller.baseProvider?() != nil))
        switch controller.link {
        case .usb: lines.append("Connected over USB")
        case .bluetooth: lines.append("Connected over Bluetooth")
        case .none: break
        }
        return lines.joined(separator: "\n")
    }
}
