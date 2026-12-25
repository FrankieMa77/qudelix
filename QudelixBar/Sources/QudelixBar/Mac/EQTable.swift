import SwiftUI

struct EQTableField: View {
    let title: String
    let shown: String
    let commit: () -> (Double) -> Void
    let read: (_ typed: String, _ shown: String) -> Double?
    var began: () -> Void = {}
    var ended: () -> Void = {}
    @State private var text: String?
    @State private var started: (shown: String, commit: (Double) -> Void)?
    @FocusState private var focused: Bool

    var body: some View {
        BlockField(title: title, text: Binding(get: { text ?? shown }, set: type), height: 20, onSubmit: finish)
            .focused($focused)
            .onChange(of: focused) { if focused { began() } else { finish() } }
            .onDisappear { finish() }
    }

    private func type(_ written: String) {
        if text == nil {
            guard written != shown else { return }
            started = (shown, commit())
        }
        text = written
    }

    private func finish() {
        defer { ended() }
        guard let written = text, let session = started else { return }
        text = nil
        started = nil
        if let value = read(written, session.shown) { session.commit(value) }
    }
}

struct EQTable: View {
    @Binding var selected: Int?
    @Binding var editing: Int?
    let shown: Int?
    let locked: Bool
    @EnvironmentObject private var controller: QudelixController

    var body: some View {
        let count = min(controller.bandCount, controller.bands.count)
        VStack(spacing: 0) {
            HStack(spacing: Metric.gap) {
                Text("BAND").frame(width: 28, alignment: .leading)
                Text("TYPE").frame(width: 106, alignment: .leading)
                Text("HZ").frame(width: 58, alignment: .leading)
                Text("GAIN DB").frame(maxWidth: .infinity, alignment: .leading)
                Text("Q").frame(width: 46, alignment: .leading)
            }
            .font(Face.data)
            .foregroundStyle(Tone.muted)
            .padding(.horizontal, Metric.margin)
            .frame(height: 18)
            .accessibilityHidden(true)
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(0..<count, id: \.self) { row($0).id($0) }
                    }
                }
                .scrollIndicators(.never)
                .frame(height: count > 10 ? 228 : 240)
                .onChange(of: selected) { if let selected { proxy.scrollTo(selected) } }
            }
        }
        .frame(width: Metric.width, height: 258, alignment: .top)
        .disabled(locked)
    }

    @ViewBuilder
    private func row(_ i: Int) -> some View {
        if controller.bands.indices.contains(i) { row(i, controller.bands[i]) }
    }

    private func row(_ i: Int, _ band: QxEqBandValue) -> some View {
        let editsGain = band.filter == .bypass || band.filter.hasGain
        let muted = controller.isBandMuted(i)
        return HStack(spacing: Metric.gap) {
            chip(i, band, muted: muted)
            type(i, band)
            EQTableField(title: "Band \(i + 1) frequency in hertz", shown: NumberEntry.formatFrequency(band.freq),
                         commit: { commit(i) { $0.freq = Int($1) } },
                         read: { typed, shown in
                             NumberEntry.resolve(typed: typed, shown: shown, parse: NumberEntry.parseFrequency,
                                                 format: NumberEntry.formatFrequency).change.map(Double.init)
                         },
                         began: { begin(i) }, ended: { end(i) })
                .frame(width: 58)
            InkSlider(title: "Band \(i + 1) gain in decibels",
                      value: Binding(get: { band.gain },
                                     set: { wanted in controller.editBand(i) { $0.gain = EQBands.gain(wanted) } }),
                      range: QxPacket.BandLimit.gain, step: 0.1, origin: 0, ink: Region.of(Double(band.freq)), small: true,
                      format: { DisplayFormat.accessibleDecibels($0) },
                      onEditing: { if $0 { begin(i) } else { end(i) } })
                .frame(height: 20)
                .disabled(!editsGain)
            Text(verbatim: editsGain ? Num.signed(band.gain) : "–")
                .font(Face.data)
                .foregroundStyle(band.filter == .bypass || locked ? Tone.muted : Tone.text)
                .frame(width: 36, alignment: .trailing)
                .accessibilityHidden(true)
            EQTableField(title: "Band \(i + 1) Q", shown: NumberEntry.formatQ(band.q),
                         commit: { commit(i) { $0.q = EQBands.q($1) } },
                         read: { typed, shown in
                             NumberEntry.resolve(typed: typed, shown: shown, parse: NumberEntry.parseQ,
                                                 format: NumberEntry.formatQ).change
                         },
                         began: { begin(i) }, ended: { end(i) })
                .frame(width: 46)
        }
        .padding(.horizontal, Metric.margin)
        .frame(height: 24)
        .background { if i == shown { Rectangle().fill(Tone.raised) } }
    }

    private func type(_ i: Int, _ band: QxEqBandValue) -> some View {
        Menu {
            ForEach(QxFilter.allCases) { filter in
                Toggle(filter.label, isOn: Binding(get: { band.filter == filter },
                                                   set: { _ in controller.editBand(i) { $0.filter = filter } }))
            }
        } label: {
            HStack(spacing: 0) {
                Text(verbatim: band.filter.label.uppercased()).lineLimit(1).fixedSize()
                Spacer(minLength: 2)
                Text(verbatim: "▾")
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: "Band \(i + 1) filter type"))
            .accessibilityValue(Text(verbatim: band.filter.label))
        }
        .menuStyle(.button)
        .buttonStyle(.block(.outline, height: 20, fills: true))
        .menuIndicator(.hidden)
        .frame(width: 106)
    }

    private func chip(_ i: Int, _ band: QxEqBandValue, muted: Bool) -> some View {
        Button { controller.setBandMuted(i, !muted) } label: {
            Text(verbatim: "\(i + 1)")
                .font(Face.label)
                .foregroundStyle(muted || band.filter == .bypass ? Tone.muted : Tone.key)
                .frame(width: 28, height: 18)
                .background {
                    if muted || band.filter == .bypass {
                        Rectangle().strokeBorder(Tone.edge, lineWidth: 1)
                    } else {
                        Rectangle().fill(Region.of(Double(band.freq)).ink)
                    }
                }
                .frame(height: 22)
                .contentShape(Rectangle())
                .accessibilityLabel(Text(verbatim: muted ? "Unmute band \(i + 1)" : "Mute band \(i + 1)"))
        }
        .buttonStyle(.bare)
        .disabled(band.filter == .bypass && !muted)
        .help(muted ? "Bring this band back — its gain hasn't changed"
                    : "Silence this band, keeping its gain")
    }

    private func commit(_ i: Int, _ change: @escaping (inout QxEqBandValue, Double) -> Void) -> (Double) -> Void {
        let controller = controller
        return { value in controller.editBand(i) { change(&$0, value) } }
    }

    private func begin(_ i: Int) {
        selected = i
        editing = i
    }

    private func end(_ i: Int) {
        if editing == i { editing = nil }
    }
}
