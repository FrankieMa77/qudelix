import AppKit
import Foundation
import SwiftUI

struct EQCurveView: View {
    let bands: [QxEqBandValue]
    let preGain: Double
    var highlighted: Int?

    var requested: ParametricEQFile?

    var reference: EQLine?

    var trimLine: EQLine?

    var readOnly = false

    var mutedBands: [Int: QxFilter] = [:]

    var enabled: Bool = true

    var selectedBand: Int?

    var following = false

    var morphKey = EQMorphKey()

    var tagBand: Int?

    var onSelectBand: ((Int?) -> Void)?

    var onZeroBand: ((Int) -> Void)?

    var onBandChanged: ((Int, QxEqBandValue) -> Void)?
    var onDragBand: ((Int?) -> Void)?

    @State private var dragging: Int?

    @State private var viewSize: CGSize = .zero

    @State private var hovering: Int?

    @State private var dragOrigin: QxEqBandValue?

    @State private var dragAnchor: CGPoint?
    @State private var dragModifiers: NSEvent.ModifierFlags = []

    @State private var dragRange: Double?

    @State private var handle: Handle?

    @FocusState private var focused: Bool

    private struct Handle {
        let side: CGFloat
        let reach: CGFloat
    }

    private static let fineDragScale: CGFloat = 0.25

    private static let grabRadius: CGFloat = 22

    static let minNeighbourRatio = 1.05

    private struct Plot {
        var applied: [Double]
        var requested: [Double]?
        var divergence: EQDivergence.Reading?
        var reference: [Double]?
        var trim: [Double]?
        var range: Double
    }

    private func plot() -> Plot {
        let applied = EQCurve.response(bands: bands, preGain: 0)
        let asked = requested.map { EQCurve.response(bands: $0.bands, preGain: 0) }
        let comparable = mutedBands.isEmpty
            ? applied
            : EQCurve.response(bands: EQGraph.unmuted(bands, muted: mutedBands), preGain: 0)
        let gap = asked.flatMap { EQDivergence.reading(requested: $0, applied: comparable) }

        var peak = applied.map(abs).max() ?? 0
        if gap != nil, let asked { peak = max(peak, asked.map(abs).max() ?? 0) }
        let ref = reference?.response()
        let trimmed = trimLine?.response()
        for extra in [ref, trimmed] {
            if let extra { peak = max(peak, extra.map(abs).max() ?? 0) }
        }

        return Plot(applied: applied,
                    requested: gap == nil ? nil : asked,
                    divergence: gap,
                    reference: ref,
                    trim: trimmed,
                    range: dragRange ?? EQGraph.range(peak: peak))
    }

    var body: some View {
        let plot = self.plot()
        let summary = Self.accessibilitySummary(bands: bands, preGain: preGain,
                                                enabled: enabled, selected: selectedBand)
        return interactive(plot)
            .onChange(of: readOnly) { _, _ in resetDrag() }
            .onChange(of: onBandChanged == nil) { _, _ in resetDrag() }
            .onDisappear { resetDrag() }
            .focusable(onBandChanged != nil, interactions: .edit)
            .focused($focused)
            .focusEffectDisabled()
            .overlay { if focused { Rectangle().strokeBorder(Tone.text, lineWidth: 2).allowsHitTesting(false) } }
            .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow], phases: [.down, .repeat]) { arrow($0) }
            .onKeyPress(characters: CharacterSet(charactersIn: "[]"), phases: [.down, .repeat]) { press in
                step(press.characters == "]" ? 1 : -1)
            }
            .onDeleteCommand {
                guard let i = keyTarget else { return }
                onSelectBand?(i)
                onZeroBand?(i)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("EQ curve")
            .accessibilityValue(summary)
            .accessibilityHint(readOnly ? AutomationReadout.readOnlyHelp
                               : "Use the Table view to edit each band.")
            .accessibilityChartDescriptor(EQCurveDescriptor(curve: plot.applied, range: plot.range, summary: summary))
    }

    private func interactive(_ plot: Plot) -> some View {
        EQCanvas(bands: bands,
                 muted: Set(mutedBands.keys),
                 selection: highlighted ?? selectedBand,
                 hovered: hovering,
                 handles: onBandChanged != nil,
                 range: plot.range,
                 requested: plot.requested,
                 divergence: plot.divergence,
                 reference: plot.reference,
                 trim: plot.trim)
        .transaction { if dragging != nil || following { $0.animation = nil } }
        .motion(Motion.morph, value: morphKey)
        .id(bands.count)
        .background {
            GeometryReader { geo in
                Color.clear
                    .onAppear { viewSize = geo.size }
                    .onChange(of: geo.size) { _, new in viewSize = new }
            }
        }
        .contentShape(Rectangle())
        .onContinuousHover { phase in
            guard onBandChanged != nil else { return }
            let resolved: Int?
            switch phase {
            case .active(let point): resolved = nearestBand(to: point, range: plot.range)
            case .ended: resolved = nil
            }
            if resolved != hovering { hovering = resolved }
        }
        .gesture(onBandChanged == nil ? nil : dragGesture(range: plot.range))
        .gesture(onSelectBand == nil ? nil : selectGesture(range: plot.range))
        .gesture(onZeroBand == nil ? nil : zeroGesture(range: plot.range))
        .help(readOnly ? AutomationReadout.readOnlyHelp
              : onBandChanged == nil ? "" : "Click a point to select it, double-click to "
              + "zero it, drag to shape the curve: up and down for gain, sideways for "
              + "frequency. Hold Option and drag up or down for Q. Hold Shift for fine "
              + "adjustment.")
        .overlay(alignment: .topTrailing) {
            if let i = readoutBand {
                Text(verbatim: readoutText(i))
                    .font(Face.label)
                    .lineLimit(1)
                    .foregroundStyle(Tone.inverse)
                    .padding(.horizontal, 7)
                    .frame(height: 20)
                    .background { Rectangle().fill(Tone.text) }
                    .padding(8)
                    .allowsHitTesting(false)
            }
        }
    }

    private var keyTarget: Int? {
        EQBands.shown(bands, selected: selectedBand, count: bands.count)
    }

    private func arrow(_ press: KeyPress) -> KeyPress.Result {
        guard let change = onBandChanged, let i = keyTarget else { return .ignored }
        var band = bands[i]
        let times = press.modifiers.contains(.shift) ? 6.0 : 1
        let sign: Double = press.key == .upArrow || press.key == .rightArrow ? 1 : -1
        if press.key == .upArrow || press.key == .downArrow {
            guard band.filter == .bypass || band.filter.hasGain else { return .handled }
            band.gain = EQBands.gain(band.gain + sign * times * 0.1)
        } else {
            let wanted = Double(band.freq) * pow(2, sign * times / 24)
            band.freq = Self.clampedFrequency(wanted, forBand: i, in: bands)
        }
        onSelectBand?(i)
        if band != bands[i] { change(i, band) }
        return .handled
    }

    private func step(_ direction: Int) -> KeyPress.Result {
        guard let select = onSelectBand, !bands.isEmpty else { return .ignored }
        let order = EQBands.order(bands)
        if let current = selectedBand, let place = order.firstIndex(of: current) {
            select(order[(place + direction + order.count) % order.count])
        } else {
            select(keyTarget)
        }
        return .handled
    }

    private func hollowBand(at point: CGPoint, range: Double) -> Int? {
        bands.indices.first { i in
            guard bands[i].filter == .bypass else { return false }
            let dot = EQGraph.dot(bands[i], range: range, in: viewSize)
            return hypot(point.x - dot.x, point.y - dot.y) <= EQGraph.selectedRadius
        }
    }

    private func heldHandle(at point: CGPoint, range: Double) -> (band: Int, handle: Handle)? {
        guard let i = selectedBand, bands.indices.contains(i), bands[i].filter == .peak else { return nil }
        let centre = EQGraph.dot(bands[i], range: range, in: viewSize)
        let reach = EQGraph.handleDistance(q: bands[i].q, width: viewSize.width)
        for side in [CGFloat(-1), 1] {
            let far = hypot(point.x - centre.x - side * reach, point.y - centre.y)
            guard far <= EQGraph.handleReach, far < hypot(point.x - centre.x, point.y - centre.y) else { continue }
            if let near = nearestBand(to: point, range: range), near != i {
                let dot = EQGraph.dot(bands[near], range: range, in: viewSize)
                if hypot(point.x - dot.x, point.y - dot.y) < far { return nil }
            }
            return (i, Handle(side: side,
                              reach: EQGraph.trueHandleDistance(q: bands[i].q, width: viewSize.width)))
        }
        return nil
    }

    private func widen(_ i: Int, _ held: Handle, by travel: CGFloat) {
        guard bands.indices.contains(i) else { return }
        var band = bands[i]
        let scale = NSEvent.modifierFlags.contains(.shift) ? Self.fineDragScale : 1
        band.q = EQGraph.q(handleDistance: held.reach + held.side * travel * scale, width: viewSize.width)
        guard band != bands[i] else { return }
        onBandChanged?(i, band)
    }

    nonisolated static func gridLevels(range: Double) -> [Double] {
        let top = max((range / 6).rounded(.up) * 6 - 6, 0)
        return Array(stride(from: -top, through: top, by: 6))
    }

    nonisolated static func accessibilitySummary(bands: [QxEqBandValue], preGain: Double,
                                                 enabled: Bool, selected: Int?) -> String {
        guard enabled else { return "Equalizer is off" }
        var parts: [String] = []
        let boosts = bands.enumerated().filter {
            $0.element.filter != .bypass && $0.element.filter.hasGain && $0.element.gain > 0
        }
        if let top = boosts.max(by: { $0.element.gain < $1.element.gain }) {
            parts.append("Peak boost " + DisplayFormat.accessibleDecibels(top.element.gain)
                         + " at " + String(top.element.freq) + " hertz")
        } else {
            parts.append("No band boost")
        }
        if abs(preGain) >= 0.05 {
            parts.append("pre-gain " + DisplayFormat.accessibleDecibels(preGain))
        }
        if let selected, bands.indices.contains(selected),
           bands[selected].filter != .bypass {
            let band = bands[selected]
            var line = "band \(selected + 1) selected, " + String(band.freq) + " hertz"
            if band.filter.hasGain { line += ", " + DisplayFormat.accessibleDecibels(band.gain) }
            parts.append(line)
        }
        return parts.joined(separator: ", ")
    }

    private func resetDrag() {
        let wasDragging = dragging != nil
        dragging = nil
        dragOrigin = nil
        dragAnchor = nil
        dragRange = nil
        dragModifiers = []
        handle = nil
        if wasDragging { onDragBand?(nil) }
    }

    private var readoutBand: Int? {
        for candidate in [dragging, hovering, tagBand] {
            if let candidate, bands.indices.contains(candidate),
               bands[candidate].filter != .bypass { return candidate }
        }
        return nil
    }

    private func readoutText(_ i: Int) -> String {
        let band = bands[i]
        let amount = band.filter.hasGain
            ? DisplayFormat.decibels(band.gain)
            : band.filter.shortLabel
        return "\(i + 1)   " + amount + String(format: "   Q %.2f", band.q)
    }

    private func selectGesture(range: Double) -> some Gesture {
        SpatialTapGesture(coordinateSpace: .local).onEnded { tap in
            focused = onBandChanged != nil
            onSelectBand?(nearestBand(to: tap.location, range: range) ?? hollowBand(at: tap.location, range: range))
        }
    }

    private func zeroGesture(range: Double) -> some Gesture {
        SpatialTapGesture(count: 2, coordinateSpace: .local).onEnded { tap in
            guard let hit = nearestBand(to: tap.location, range: range) else { return }
            onSelectBand?(hit)
            onZeroBand?(hit)
        }
    }

    private func dragGesture(range: Double) -> some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .local)
            .onChanged { value in
                if dragging == nil, let held = heldHandle(at: value.startLocation, range: range) {
                    focused = true
                    dragging = held.band
                    handle = held.handle
                    dragRange = range
                    onDragBand?(held.band)
                }
                if let held = handle, let i = dragging {
                    widen(i, held, by: value.translation.width)
                    return
                }
                if dragging == nil {
                    guard let hit = nearestBand(to: value.startLocation, range: range)
                    else { return }
                    focused = true
                    dragging = hit
                    dragOrigin = bands[hit]
                    dragAnchor = value.startLocation
                    dragModifiers = NSEvent.modifierFlags
                        .intersection([.shift, .option])
                    dragRange = range
                    onDragBand?(hit)
                }
                guard let i = dragging, bands.indices.contains(i) else { return }
                var band = bands[i]

                let mods = NSEvent.modifierFlags.intersection([.shift, .option])
                if mods != dragModifiers {
                    dragModifiers = mods
                    dragAnchor = value.location
                    dragOrigin = bands[i]
                }
                let origin = dragOrigin ?? bands[i]
                let anchor = dragAnchor ?? value.startLocation
                let range = dragRange ?? range
                let scale = mods.contains(.shift) ? Self.fineDragScale : 1
                let dx = (value.location.x - anchor.x) * scale
                let dy = (value.location.y - anchor.y) * scale

                if mods.contains(.option) {
                    let decades = log10(10.0) - log10(0.1)
                    let perPoint = decades / Double(max(viewSize.height - 12, 1))
                    let q = pow(10, log10(origin.q) - Double(dy) * perPoint)
                    band.q = (min(max(q, 0.1), 10) * 100).rounded() / 100
                    guard band != bands[i] else { return }
                    return onBandChanged?(i, band) ?? ()
                }

                if band.filter.hasGain {
                    let usable = max(viewSize.height / 2 - 6, 1)
                    let db = origin.gain - Double(dy / usable) * range
                    band.gain = (min(max(db, -12), 12) * 10).rounded() / 10
                }

                let startFx = EQCurve.fraction(of: Double(origin.freq))
                let fx = min(max(startFx + Double(dx / max(viewSize.width, 1)), 0), 1)
                band.freq = Self.clampedFrequency(EQCurve.frequency(atFraction: fx),
                                                  forBand: i, in: bands)

                guard band != bands[i] else { return }
                onBandChanged?(i, band)
            }
            .onEnded { _ in
                dragging = nil
                dragOrigin = nil
                dragAnchor = nil
                dragRange = nil
                dragModifiers = []
                handle = nil
                onDragBand?(nil)
            }
    }

    nonisolated static func markerGain(_ band: QxEqBandValue) -> Double {
        band.filter.hasGain ? band.gain : 0
    }

    nonisolated static func clampedFrequency(_ wanted: Double, forBand i: Int,
                                             in bands: [QxEqBandValue]) -> Int {
        guard bands.indices.contains(i) else { return 1000 }
        let current = Double(bands[i].freq)
        let others = bands.enumerated()
            .filter { $0.offset != i && $0.element.filter != .bypass }
        var lower = 20.0, upper = 20000.0
        let below = others.filter {
            Double($0.element.freq) < current
                || (Double($0.element.freq) == current && $0.offset < i)
        }.map { Double($0.element.freq) }.max()
        let above = others.filter {
            Double($0.element.freq) > current
                || (Double($0.element.freq) == current && $0.offset > i)
        }.map { Double($0.element.freq) }.min()
        if let below { lower = max(lower, below * minNeighbourRatio) }
        if let above { upper = min(upper, above / minNeighbourRatio) }
        guard lower <= upper else { return bands[i].freq }
        guard wanted.isFinite else { return bands[i].freq }
        return Int(min(max(wanted.rounded(), lower), upper))
    }

    private func nearestBand(to point: CGPoint, range: Double) -> Int? {
        Self.nearestBand(to: point, in: bands, size: viewSize, range: range)
    }

    nonisolated static func nearestBand(to point: CGPoint, in bands: [QxEqBandValue],
                                        size: CGSize, range: Double) -> Int? {
        let midY = size.height / 2
        let usable = max(size.height / 2 - 6, 1)
        var best: (index: Int, distance: CGFloat)?
        for (i, band) in bands.enumerated() where band.filter != .bypass {
            let bx = CGFloat(EQCurve.fraction(of: Double(band.freq))) * size.width
            let g = EQCurveView.markerGain(band)
            let by = midY - CGFloat(max(-range, min(range, g)) / range) * usable
            let d = hypot(point.x - bx, point.y - by)
            if d <= grabRadius, best == nil || d < best!.distance {
                best = (i, d)
            }
        }
        return best?.index
    }
}
