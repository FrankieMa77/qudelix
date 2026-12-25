import SwiftUI

struct ShellStrip: View {
    @EnvironmentObject private var controller: QudelixController

    var body: some View {
        let name = controller.activePreset.map { controller.presetLabel($0) } ?? "Your curve"
        Text(verbatim: name.uppercased())
            .font(Face.headline)
            .lineLimit(1)
            .accessibilityLabel(Text(verbatim: name))
            .padding(.horizontal, Metric.margin)
            .frame(width: Metric.width, height: Metric.strip, alignment: .leading)
            .overlay(alignment: .bottom) { Rectangle().fill(Tone.rule).frame(height: 1) }
    }
}
