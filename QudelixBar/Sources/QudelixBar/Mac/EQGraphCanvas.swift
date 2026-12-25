import Accessibility
import SwiftUI

struct EQCurveVector: VectorArithmetic {
    var values: [Double]

    static var zero: EQCurveVector { EQCurveVector(values: []) }
    static func + (a: EQCurveVector, b: EQCurveVector) -> EQCurveVector { mix(a, b, +) }
    static func - (a: EQCurveVector, b: EQCurveVector) -> EQCurveVector { mix(a, b, -) }

    private static func mix(_ a: EQCurveVector, _ b: EQCurveVector, _ join: (Double, Double) -> Double) -> EQCurveVector {
        if a.values.isEmpty { return EQCurveVector(values: b.values.map { join(0, $0) }) }
        if b.values.isEmpty { return EQCurveVector(values: a.values.map { join($0, 0) }) }
        return EQCurveVector(values: zip(a.values, b.values).map(join))
    }

    mutating func scale(by rhs: Double) { values = values.map { $0 * rhs } }
    var magnitudeSquared: Double { values.reduce(0) { $0 + $1 * $1 } }
}

struct EQMorphKey: Equatable {
    var preset: Int?
    var group: QxEqGroup = .user
    var source: String?
}

enum EQGraph {
    static let height: CGFloat = 176
    static let dotRadius: CGFloat = 9
    static let selectedRadius: CGFloat = 12
    static let handleReach: CGFloat = 10
    static let handleNearest: CGFloat = 16
    static let nameClearanceDb = 0.5

    static func range(peak: Double) -> Double { peak > 14 ? 20 : 14 }

    static func y(_ db: Double, range: Double, height: CGFloat) -> CGFloat {
        height / 2 - CGFloat(max(-range, min(range, db.isFinite ? db : 0)) / range) * (height / 2 - 6)
    }

    static func x(_ freq: Double, width: CGFloat) -> CGFloat {
        CGFloat(EQCurve.fraction(of: freq)) * width
    }

    static func dot(_ band: QxEqBandValue, range: Double, in size: CGSize) -> CGPoint {
        CGPoint(x: min(max(x(Double(band.freq), width: size.width), dotRadius), max(size.width - dotRadius, dotRadius)),
                y: y(band.filter == .bypass ? 0 : EQCurveView.markerGain(band), range: range, height: size.height))
    }

    private static func octaveWidth(_ width: CGFloat) -> CGFloat {
        width / CGFloat(log2(20000.0 / 20.0))
    }

    static func trueHandleDistance(q: Double, width: CGFloat) -> CGFloat {
        CGFloat(asinh(1 / (2 * min(max(q, 0.1), 10))) / log(2)) * octaveWidth(width)
    }

    static func handleDistance(q: Double, width: CGFloat) -> CGFloat {
        max(handleNearest, trueHandleDistance(q: q, width: width))
    }

    static func q(handleDistance distance: CGFloat, width: CGFloat) -> Double {
        let halfOctaves = Double(distance / max(octaveWidth(width), 1))
        guard halfOctaves > 0 else { return 10 }
        let raw = 1 / (2 * sinh(halfOctaves * log(2)))
        return (min(max(raw, 0.1), 10) * 100).rounded() / 100
    }

    static func unmuted(_ bands: [QxEqBandValue], muted: [Int: QxFilter]) -> [QxEqBandValue] {
        var out = bands
        for (index, shape) in muted where out.indices.contains(index) {
            if out[index].filter == .bypass { out[index].filter = shape }
        }
        return out
    }

    static func namePlate(letters: Int, line: [Double], sum: [Double], range: Double, dots: [CGPoint], taken: [CGRect],
                          near share: Double, clearance: Double, in size: CGSize) -> CGRect? {
        guard line.count > 1, sum.count == line.count else { return nil }
        let width = CGFloat(letters) * 7 + 4, height: CGFloat = 12
        let step = size.width / CGFloat(line.count - 1)
        let zero = y(0, range: range, height: size.height)
        let shares = stride(from: 0.1, through: 0.94, by: 0.02).sorted { abs($0 - share) < abs($1 - share) }
        for offset in [CGFloat(-10), 11, -17, 18] {
            for at in shares {
                let centre = CGFloat(at) * size.width
                let first = max(0, Int(((centre - width / 2) / step).rounded(.down)))
                let last = min(line.count - 1, Int(((centre + width / 2) / step).rounded(.up)))
                let index = min(line.count - 1, max(0, Int((centre / step).rounded())))
                let middle = y(line[index], range: range, height: size.height)
                let plate = CGRect(x: centre - width / 2, y: middle + offset - height / 2, width: width, height: height)
                guard first <= last, plate.minX >= 30, plate.maxX <= size.width - 2,
                      plate.minY >= 1, plate.maxY <= size.height - 14,
                      zero < plate.minY - 2 || zero > plate.maxY + 2,
                      !taken.contains(where: { $0.intersects(plate) }),
                      !dots.contains(where: { plate.insetBy(dx: -selectedRadius - 2, dy: -selectedRadius - 2).contains($0) })
                else { continue }
                let clear = (first...last).allSatisfy { i in
                    let curve = y(sum[i], range: range, height: size.height)
                    let own = y(line[i], range: range, height: size.height)
                    return abs(line[i] - sum[i]) > clearance
                        && (curve < plate.minY - 3 || curve > plate.maxY + 3)
                        && (own < plate.minY - 1 || own > plate.maxY + 1)
                }
                if clear { return plate }
            }
        }
        return nil
    }
}

struct EQCanvas: View, Animatable {
    var bands: [QxEqBandValue]
    let muted: Set<Int>
    let selection: Int?
    let hovered: Int?
    let handles: Bool
    let range: Double
    let requested: [Double]?
    let divergence: EQDivergence.Reading?
    let reference: [Double]?
    let trim: [Double]?

    var animatableData: EQCurveVector {
        get { EQCurveVector(values: bands.flatMap { [log2(Double(max($0.freq, 1))), $0.gain, $0.q] }) }
        set {
            guard newValue.values.count == bands.count * 3 else { return }
            for i in bands.indices {
                bands[i].freq = Int(exp2(newValue.values[i * 3]).rounded())
                bands[i].gain = newValue.values[i * 3 + 1]
                bands[i].q = max(0.1, newValue.values[i * 3 + 2])
            }
        }
    }

    var body: some View {
        Canvas { context, size in
            let sum = EQCurve.response(bands: bands, preGain: 0)
            drawGrid(context, size)
            drawHumps(context, size)
            context.fill(Path(CGRect(x: 0, y: level(0, size) - 0.5, width: size.width, height: 1)), with: .style(Tone.edge))
            drawDifference(context, size, sum: sum)
            drawLines(context, size)
            let path = line(sum, size)
            context.stroke(path, with: .style(Tone.stage), style: StrokeStyle(lineWidth: 5, lineJoin: .round))
            context.stroke(path, with: .style(Tone.text), style: StrokeStyle(lineWidth: 2.4, lineJoin: .round))
            drawAxis(context, size)
            drawDots(context, size)
            drawNames(context, size, sum: sum)
        }
    }

    private func level(_ db: Double, _ size: CGSize) -> CGFloat {
        EQGraph.y(db, range: range, height: size.height)
    }

    private func place(_ index: Int, of count: Int, _ size: CGSize) -> CGFloat {
        CGFloat(index) / CGFloat(max(count - 1, 1)) * size.width
    }

    private func line(_ curve: [Double], _ size: CGSize) -> Path {
        var path = Path()
        for (i, db) in curve.enumerated() {
            let point = CGPoint(x: place(i, of: curve.count, size), y: level(db, size))
            if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        return path
    }

    private func drawGrid(_ context: GraphicsContext, _ size: CGSize) {
        for freq in [100.0, 1000, 10000] {
            let x = EQGraph.x(freq, width: size.width)
            context.fill(Path(CGRect(x: x - 0.5, y: 0, width: 1, height: size.height)), with: .style(Tone.rule))
        }
        for db in EQCurveView.gridLevels(range: range) where db != 0 {
            context.fill(Path(CGRect(x: 0, y: level(db, size) - 0.5, width: size.width, height: 1)), with: .style(Tone.rule))
        }
    }

    private func drawHumps(_ context: GraphicsContext, _ size: CGSize) {
        let dark = context.environment.colorScheme == .dark
        let zero = level(0, size)
        let order = bands.indices.filter { $0 != selection } + bands.indices.filter { $0 == selection }
        for i in order where bands[i].filter != .bypass {
            var hump = line(EQCurve.response(bands: [bands[i]], preGain: 0), size)
            hump.addLine(to: CGPoint(x: size.width, y: zero))
            hump.addLine(to: CGPoint(x: 0, y: zero))
            hump.closeSubpath()
            var layer = context
            layer.blendMode = dark ? .screen : .multiply
            layer.opacity = i == selection ? 0.85 : dark ? 0.5 : 0.62
            layer.fill(hump, with: .style(Region.of(Double(bands[i].freq)).ink))
        }
    }

    private func drawDifference(_ context: GraphicsContext, _ size: CGSize, sum: [Double]) {
        guard let requested, let divergence, requested.count == sum.count else { return }
        for span in divergence.spans {
            var patch = Path()
            patch.move(to: CGPoint(x: place(span.lowerBound, of: sum.count, size), y: level(requested[span.lowerBound], size)))
            for i in span.dropFirst() {
                patch.addLine(to: CGPoint(x: place(i, of: sum.count, size), y: level(requested[i], size)))
            }
            for i in span.reversed() {
                patch.addLine(to: CGPoint(x: place(i, of: sum.count, size), y: level(sum[i], size)))
            }
            patch.closeSubpath()
            var layer = context
            layer.opacity = 0.35
            layer.fill(patch, with: .style(Tone.muted))
        }
        context.stroke(line(requested, size), with: .style(Tone.muted), lineWidth: 1.2)
        guard abs(divergence.peak) >= 1 else { return }
        let x = place(divergence.peakIndex, of: sum.count, size)
        let applied = level(sum[divergence.peakIndex], size), wanted = level(requested[divergence.peakIndex], size)
        context.fill(Path(CGRect(x: x - 0.5, y: min(applied, wanted), width: 1, height: abs(applied - wanted))),
                     with: .style(Tone.secondary))
    }

    private func drawLines(_ context: GraphicsContext, _ size: CGSize) {
        if let reference {
            context.stroke(line(reference, size), with: .style(Tone.secondary), style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
        }
        if let trim {
            context.stroke(line(trim, size), with: .style(Tone.secondary),
                           style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [1, 4]))
        }
    }

    private func drawAxis(_ context: GraphicsContext, _ size: CGSize) {
        func text(_ words: String, at point: CGPoint) {
            context.draw(context.resolve(Text(verbatim: words).font(Face.axis).foregroundStyle(Tone.muted)),
                         at: point, anchor: .leading)
        }
        for (freq, words) in [(100.0, "100"), (1000, "1K"), (10000, "10K")] {
            text(words, at: CGPoint(x: EQGraph.x(freq, width: size.width) + 4, y: size.height - 7))
        }
        let levels = EQCurveView.gridLevels(range: range)
        if let top = levels.last, let bottom = levels.first {
            text("+" + Num.plain(top, 0), at: CGPoint(x: 5, y: level(top, size) - 6))
            text(Num.plain(bottom, 0), at: CGPoint(x: 5, y: size.height - 7))
        }
    }

    private func drawDots(_ context: GraphicsContext, _ size: CGSize) {
        let order = bands.indices.filter { $0 != selection } + bands.indices.filter { $0 == selection }
        for i in order {
            let band = bands[i]
            let on = i == selection
            let hollow = band.filter == .bypass || muted.contains(i)
            let radius = on ? EQGraph.selectedRadius : EQGraph.dotRadius
            let centre = EQGraph.dot(band, range: range, in: size)
            if on, handles, !hollow, band.filter == .peak {
                let reach = EQGraph.handleDistance(q: band.q, width: size.width)
                context.fill(Path(CGRect(x: centre.x - reach, y: centre.y - 0.75, width: reach * 2, height: 1.5)),
                             with: .style(Tone.text))
                for side in [CGFloat(-1), 1] {
                    context.fill(Path(CGRect(x: centre.x + side * reach - 3, y: centre.y - 6, width: 6, height: 12)),
                                 with: .style(Tone.text))
                }
            }
            let circle = Path(ellipseIn: CGRect(x: centre.x - radius, y: centre.y - radius,
                                                width: radius * 2, height: radius * 2))
            context.fill(circle, with: hollow ? .style(Tone.stage) : .style(Region.of(Double(band.freq)).ink))
            let ring = on || i == hovered ? Tone.text : hollow ? Tone.edge : Tone.key
            context.stroke(circle, with: .style(ring), lineWidth: on ? 2.5 : 1.4)
            context.draw(context.resolve(Text(verbatim: "\(i + 1)").font(Face.label)
                .foregroundStyle(hollow ? Tone.muted : Tone.key)), at: centre)
        }
    }

    private func drawNames(_ context: GraphicsContext, _ size: CGSize, sum: [Double]) {
        var dots = bands.map { EQGraph.dot($0, range: range, in: size) }
        if handles, let i = selection, bands.indices.contains(i), bands[i].filter == .peak, !muted.contains(i) {
            let reach = EQGraph.handleDistance(q: bands[i].q, width: size.width)
            dots += [-reach, reach].map { CGPoint(x: dots[i].x + $0, y: dots[i].y) }
        }
        var taken: [CGRect] = []
        func plate(_ words: String, _ rect: CGRect) {
            taken.append(rect)
            context.fill(Path(rect), with: .style(Tone.stage))
            context.draw(context.resolve(Text(verbatim: words).font(Face.axis).foregroundStyle(Tone.secondary)),
                         at: CGPoint(x: rect.midX, y: rect.midY))
        }
        func name(_ words: String, of curve: [Double], near share: Double) {
            for clearance in [EQGraph.nameClearanceDb, -1] {
                if let found = EQGraph.namePlate(letters: words.count, line: curve, sum: sum, range: range, dots: dots,
                                                 taken: taken, near: share, clearance: clearance, in: size) {
                    return plate(words, found)
                }
            }
        }
        if let requested, let divergence, abs(divergence.peak) >= 1, requested.count == sum.count {
            let words = String(format: "%.1f dB", abs(divergence.peak))
            let x = place(divergence.peakIndex, of: sum.count, size)
            let middle = (level(sum[divergence.peakIndex], size) + level(requested[divergence.peakIndex], size)) / 2
            let width = CGFloat(words.count) * 6.2 + 6
            let sides = x > size.width * 0.62 ? [x - width - 4, x + 4] : [x + 4, x - width - 4]
            let spots = [CGFloat(0), -16, 16, -28, 28].flatMap { lift in
                sides.map { CGRect(x: $0, y: middle - 6 + lift, width: width, height: 12) }
            }
            let free = spots.first { rect in
                rect.minX >= 2 && rect.maxX <= size.width - 2 && rect.minY >= 1 && rect.maxY <= size.height - 14
                    && !dots.contains { rect.insetBy(dx: -EQGraph.selectedRadius, dy: -EQGraph.selectedRadius).contains($0) }
            }
            plate(words, free ?? spots[0])
        }
        if let reference { name("REF", of: reference, near: 0.67) }
        if let trim { name("TRIM", of: trim, near: 0.79) }
        if let requested, divergence != nil { name("ASKED", of: requested, near: 0.4) }
    }
}

struct EQCurveDescriptor: AXChartDescriptorRepresentable {
    let curve: [Double]
    let range: Double
    let summary: String

    func makeChartDescriptor() -> AXChartDescriptor {
        let points = curve.enumerated().compactMap { i, db -> AXDataPoint? in
            guard db.isFinite else { return nil }
            return AXDataPoint(x: EQCurve.frequency(atFraction: Double(i) / Double(max(curve.count - 1, 1))), y: db)
        }
        let across = AXNumericDataAxisDescriptor(title: "Frequency", range: 20...20000,
                                                 gridlinePositions: [100, 1000, 10000]) { Num.plain($0, 0) + " hertz" }
        across.scaleType = .log10
        let up = AXNumericDataAxisDescriptor(title: "Gain", range: -range...range,
                                             gridlinePositions: EQCurveView.gridLevels(range: range)) { Num.signed($0) + " dB" }
        let series = AXDataSeriesDescriptor(name: "Response", isContinuous: true, dataPoints: points)
        return AXChartDescriptor(title: "EQ curve", summary: summary, xAxis: across, yAxis: up, series: [series])
    }
}
