import SwiftUI

struct StageGeometry: Equatable {
    var angle: Double
    var reach: Double
    var cross: Double

    init(_ stage: StageSettings) {
        angle = min(max(0.30 + 0.55 * stage.spanValue + 0.2 * (stage.width - 100) / 100, 0.16), 1.15)
        reach = 0.72 * (78 + 24 * stage.distanceValue + 16 * stage.sizeValue)
        cross = min(max(stage.crossfeed, 0), 1)
    }
}

struct StageArt: View {
    let geometry: StageGeometry

    private static let speaker = CGSize(width: 26, height: 18)

    var body: some View {
        Canvas { context, size in
            let head = CGPoint(x: size.width / 2, y: size.height - 22)
            let reach = min(geometry.reach, (head.y - Self.speaker.height / 2 - 2) / cos(geometry.angle))
            for (index, share) in [0.56, 0.83, 1.1].enumerated() {
                var ring = Path()
                ring.addArc(center: head, radius: reach * share, startAngle: .degrees(202 - Double(index) * 6),
                            endAngle: .degrees(338 + Double(index) * 6), clockwise: false)
                context.stroke(ring, with: .style(Tone.rule), lineWidth: 1)
            }
            let sides: [(Double, Region)] = [(-1, .mid), (1, .presence)]
            func place(_ side: Double) -> CGPoint {
                CGPoint(x: head.x + side * reach * sin(geometry.angle), y: head.y - reach * cos(geometry.angle))
            }
            func beam(from at: CGPoint, to ear: Double, half: Double, region: Region, strength: Double) {
                var path = Path()
                path.move(to: CGPoint(x: head.x + ear * 13, y: head.y))
                path.addLine(to: CGPoint(x: at.x - half, y: at.y))
                path.addLine(to: CGPoint(x: at.x + half, y: at.y))
                path.closeSubpath()
                var layer = context
                layer.opacity = strength
                layer.blendMode = context.environment.colorScheme == .dark ? .screen : .multiply
                layer.fill(path, with: .style(region.ink))
            }
            for (side, region) in sides {
                if geometry.cross > 0 {
                    beam(from: place(side), to: -side, half: 9, region: region, strength: 0.6 * geometry.cross)
                }
                beam(from: place(side), to: side, half: Self.speaker.width / 2, region: region, strength: 0.55)
            }
            for (side, region) in sides {
                let at = place(side)
                let box = Path(CGRect(x: at.x - Self.speaker.width / 2, y: at.y - Self.speaker.height / 2,
                                      width: Self.speaker.width, height: Self.speaker.height))
                context.fill(box, with: .style(region.ink))
                context.stroke(box, with: .style(Tone.key), lineWidth: 1.4)
                context.draw(context.resolve(Text(verbatim: side < 0 ? "L" : "R").font(Face.label).foregroundStyle(Tone.key)), at: at)
            }
            context.fill(Path(ellipseIn: CGRect(x: head.x - 15, y: head.y - 18, width: 30, height: 36)), with: .style(Tone.text))
            context.fill(Path(CGRect(x: head.x - 3, y: head.y - 22, width: 6, height: 6)), with: .style(Tone.text))
            for side in [-1.0, 1] {
                context.fill(Path(CGRect(x: head.x + side * 17 - 2.5, y: head.y - 7, width: 5, height: 14)), with: .style(Tone.text))
            }
        }
        .accessibilityHidden(true)
    }
}
