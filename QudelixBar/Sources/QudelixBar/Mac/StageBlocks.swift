import AppKit
import SwiftUI

enum PaneInset {
    static let host: CGFloat = 14
}

struct RevealOnOpen: NSViewRepresentable {
    final class Marker: NSView {
        private var revealed = false

        override func setFrameSize(_ newSize: NSSize) {
            super.setFrameSize(newSize)
            needsLayout = true
        }

        override func layout() {
            super.layout()
            guard !revealed, window != nil, bounds.height > 0 else { return }
            revealed = true
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.scrollToVisible(self.bounds)
            }
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func isAccessibilityElement() -> Bool { false }
    }

    func makeNSView(context: Context) -> Marker { Marker() }
    func updateNSView(_ view: Marker, context: Context) {}
}

struct LiveHelp: ViewModifier {
    @ObservedObject var readings: StageReadings
    let text: (StageReadings.Values) -> String

    func body(content: Content) -> some View {
        content.help(text(readings.values))
    }
}

struct StageRow: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step = 1.0
    var origin = 0.0
    var reset: Double?
    var unit = "%"
    var muted = false
    var help = ""
    var labelWidth: CGFloat = 96
    var valueWidth: CGFloat = 72
    var format: (Double) -> String = { Num.plain($0, 0) }

    var body: some View {
        HStack(spacing: 0) {
            Text(verbatim: title.uppercased())
                .font(Face.label)
                .foregroundStyle(muted ? Tone.muted : Tone.secondary)
                .lineLimit(1)
                .frame(width: labelWidth, alignment: .leading)
                .accessibilityHidden(true)
            SliderRow(title: title, value: $value, range: range, step: step, origin: origin, reset: reset, unit: unit,
                      labelWidth: 0, valueWidth: valueWidth, help: help, format: format)
        }
        .help(help)
    }
}

struct SmallSwitch: View {
    let title: String
    let spoken: String
    @Binding var isOn: Bool
    let height: CGFloat

    var body: some View {
        Toggle(isOn: $isOn) {
            Text(verbatim: title).font(Face.label).accessibilityLabel(Text(verbatim: spoken))
        }
        .toggleStyle(BlockToggleStyle(height: height, framed: false))
    }
}

struct StageBlock<Detail: View>: View {
    let title: String
    let spoken: String
    @Binding var isOn: Bool
    let available: Bool
    @ViewBuilder let detail: () -> Detail

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            SmallSwitch(title: title, spoken: spoken, isOn: $isOn, height: 18)
                .disabled(!available)
            HStack(spacing: 6) { detail() }
                .frame(maxWidth: .infinity, minHeight: 18, maxHeight: 18, alignment: .leading)
        }
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity, minHeight: 39, maxHeight: 39)
        .overlay { Rectangle().strokeBorder(Tone.rule, lineWidth: 1).allowsHitTesting(false) }
        .contentShape(Rectangle())
    }
}

struct StageAmount: View {
    let title: String
    let shown: String
    let spoken: String
    var help = ""

    var body: some View {
        Text(verbatim: shown)
            .font(Face.data)
            .foregroundStyle(Tone.secondary)
            .lineLimit(1)
            .frame(width: 50, alignment: .trailing)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: title))
            .accessibilityValue(Text(verbatim: spoken))
            .help(help)
    }
}
