import AppKit
import SwiftUI

private struct InkFlood: View, Animatable {
    var place: Double

    var animatableData: Double {
        get { place }
        set { place = newValue }
    }

    var body: some View {
        Canvas { context, size in
            let all = Region.allCases
            let held = min(Double(all.count - 1), max(0, place))
            let base = Int(held)
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .style(all[base].ink))
            let share = held - Double(base)
            if share > 0, base + 1 < all.count {
                context.fill(Path(CGRect(x: 0, y: 0, width: size.width * share, height: size.height)),
                             with: .style(all[base + 1].ink))
            }
        }
    }
}

@MainActor
private final class MouseRelease {
    private var monitor: Any?

    func wait(_ done: @escaping () -> Void) {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseUp) { [weak self] event in
            MainActor.assumeIsolated {
                self?.end()
                done()
            }
            return event
        }
    }

    func end() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}

struct EQInspector: View {
    let index: Int
    let band: QxEqBandValue
    @Binding var editing: Int?
    let following: Bool
    let locked: Bool
    @EnvironmentObject private var controller: QudelixController
    @State private var release = MouseRelease()

    var body: some View {
        let region = Region.of(Double(band.freq))
        let muted = controller.isBandMuted(index)
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    Text(verbatim: "BAND \(index + 1) · \(region.name)" + (following ? " · FOLLOWING" : ""))
                        .fixedSize()
                        .accessibilityLabel(Text(verbatim: "Band \(index + 1), \(region.spokenName)"))
                    if !following { typeMenu }
                }
                .font(Face.label)
                .frame(height: 18)
                numbers.id(index)
            }
            Spacer(minLength: 0)
            VStack(spacing: 6) {
                BlockButton("Flat", .ink, fills: true) { controller.zeroBand(index) }
                    .help("Take this band back to nothing")
                BlockButton(muted ? "Unmute" : "Mute", .ink, fills: true,
                            spoken: muted ? "Unmute band \(index + 1)" : "Mute band \(index + 1)") {
                    controller.setBandMuted(index, !muted)
                }
                .disabled(band.filter == .bypass && !muted)
                .help(muted ? "Bring this band back — its gain hasn't changed"
                            : "Silence this band, keeping its gain")
            }
            .frame(width: 64)
        }
        .foregroundStyle(Tone.key)
        .padding(.horizontal, Metric.margin)
        .padding(.top, 9)
        .frame(width: Metric.width, height: 80, alignment: .top)
        .background { InkFlood(place: Double(region.rawValue)).motion(Motion.wipe, value: region) }
        .disabled(locked)
        .onDisappear { release.end() }
    }

    private var typeMenu: some View {
        Menu {
            ForEach(QxFilter.allCases) { filter in
                Toggle(filter.label, isOn: Binding(get: { band.filter == filter },
                                                   set: { _ in controller.editBand(index) { $0.filter = filter } }))
            }
        } label: {
            Text(verbatim: band.filter.label.uppercased() + " ▾")
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: "Band \(index + 1) filter type"))
                .accessibilityValue(Text(verbatim: band.filter.label))
        }
        .menuStyle(.button)
        .buttonStyle(.bare)
        .menuIndicator(.hidden)
        .fixedSize()
        .frame(minHeight: 20)
    }

    private var numbers: some View {
        let hz = Num.hz(Double(band.freq))
        let editsGain = band.filter == .bypass || band.filter.hasGain
        let gain = editsGain ? Num.signed(band.gain) : "–"
        return HStack(spacing: 0) {
            ReadoutField(title: "Band \(index + 1) frequency", shown: hz.number, unit: hz.unit,
                         spoken: "\(hz.number) \(hz.unit)", entry: NumberEntry.formatFrequency(band.freq),
                         help: "Click to type, drag up or down to change",
                         commit: { commit { $0.freq = Int($1) } },
                         read: { typed, shown in
                             NumberEntry.resolve(typed: typed, shown: shown, parse: NumberEntry.parseFrequency,
                                                 format: NumberEntry.formatFrequency).change.map(Double.init)
                         },
                         nudge: { steps in
                             drag {
                                 $0.freq = EQCurveView.clampedFrequency(Double($0.freq) * pow(2, steps / 24),
                                                                        forBand: index, in: controller.bands)
                             }
                         })
                .frame(width: 124, alignment: .leading)
            ReadoutField(title: "Band \(index + 1) gain", shown: gain, unit: "dB",
                         spoken: editsGain ? gain + " dB" : gain, entry: String(format: "%.1f", band.gain),
                         help: "Click to type, drag up or down to change",
                         commit: { commit { $0.gain = EQBands.gain($1) } },
                         read: { typed, shown in
                             NumberEntry.resolve(typed: typed, shown: shown, parse: NumberEntry.parseGain,
                                                 format: { String(format: "%.1f", $0) }).change
                         },
                         nudge: { steps in drag { $0.gain = EQBands.gain($0.gain + steps * 0.1) } })
                .frame(width: 126, alignment: .leading)
                .disabled(!editsGain)
            ReadoutField(title: "Band \(index + 1) Q", shown: NumberEntry.formatQ(band.q), unit: "Q",
                         spoken: NumberEntry.formatQ(band.q), entry: NumberEntry.formatQ(band.q),
                         help: "Width of the band. Higher is narrower.",
                         commit: { commit { $0.q = EQBands.q($1) } },
                         read: { typed, shown in
                             NumberEntry.resolve(typed: typed, shown: shown, parse: NumberEntry.parseQ,
                                                 format: NumberEntry.formatQ).change
                         },
                         nudge: { steps in drag { $0.q = EQBands.q($0.q + steps * 0.05) } })
                .frame(width: 92, alignment: .leading)
        }
    }

    private func commit(_ change: @escaping (inout QxEqBandValue, Double) -> Void) -> (Double) -> Void {
        let caught = index
        let controller = controller
        return { value in controller.editBand(caught) { change(&$0, value) } }
    }

    private func drag(_ change: (inout QxEqBandValue) -> Void) {
        if NSApp.currentEvent?.type == .leftMouseDragged {
            editing = index
            let editing = $editing
            release.wait { editing.wrappedValue = nil }
        }
        controller.editBand(index, change)
    }
}
