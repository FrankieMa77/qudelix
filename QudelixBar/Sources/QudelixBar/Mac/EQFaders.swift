import SwiftUI

struct EQFaders: View {
    @Binding var selected: Int?
    @Binding var editing: Int?
    let shown: Int?
    let locked: Bool
    @EnvironmentObject private var controller: QudelixController

    var body: some View {
        let bands = Array(controller.bands.prefix(controller.bandCount))
        let wide = bands.count <= 10
        let pitch: CGFloat = wide ? 40.4 : 20.2
        HStack(spacing: 0) {
            ForEach(EQBands.order(bands), id: \.self) { i in
                fader(i, bands[i], width: wide ? 30 : 16, pitch: pitch, named: wide || i == shown)
            }
        }
        .padding(.top, 6)
        .frame(width: Metric.width, height: 88, alignment: .top)
    }

    private func fader(_ i: Int, _ band: QxEqBandValue, width: CGFloat, pitch: CGFloat, named: Bool) -> some View {
        let muted = controller.mutedBands[i] != nil
        return VStack(spacing: 2) {
            InkSlider(title: "Band \(i + 1) at \(EQBands.spokenHz(band.freq))",
                      value: Binding(get: { band.gain },
                                     set: { wanted in controller.editBand(i) { $0.gain = EQBands.gain(wanted) } }),
                      range: QxPacket.BandLimit.gain, step: 0.1, origin: 0, ink: muted ? nil : Region.of(Double(band.freq)),
                      axis: .vertical, dim: muted, format: { Num.signed($0) + " dB" },
                      onEditing: { dragging in
                          if dragging {
                              selected = i
                              editing = i
                          } else if editing == i {
                              editing = nil
                          }
                      })
                .frame(width: width, height: 60)
                .disabled(locked || !(band.filter == .bypass || band.filter.hasGain))
            Text(verbatim: named ? EQBands.shortHz(band.freq) : "")
                .font(Face.data)
                .foregroundStyle(i == shown ? Tone.text : Tone.secondary)
                .fixedSize()
                .frame(width: pitch, height: 14)
                .accessibilityHidden(true)
        }
        .frame(width: pitch)
    }
}
