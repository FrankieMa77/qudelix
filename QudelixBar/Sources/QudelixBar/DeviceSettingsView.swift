import SwiftUI

struct DeviceSettingsView: View {
    struct Fact: Identifiable, Equatable {
        var label: String
        var value: String
        var help = ""
        var id: String { label }
    }

    @EnvironmentObject var controller: QudelixController
    @EnvironmentObject var stageState: StageState
    @State private var bitDepth: Int?

    private static let stored = "Stored on the 5K, so they persist across apps and reboots."

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let mode = controller.usbFsMode {
                usbAudio(mode)
            }
            channelTrim
            volumeLimit
            if let filter = controller.dacFilterType {
                dacFilter(filter)
            }
            readOnlyFacts
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Device settings"))
        .onAppear { readBitDepth() }
        .onChange(of: stageState.qudelixUsbOutput?.id) { readBitDepth() }
    }

    private func readBitDepth() {
        bitDepth = stageState.qudelixUsbOutput.flatMap { AudioOutputs.outputBitDepth($0.id) }
    }

    static func running(rate: Double, bits: Int?) -> String {
        let depth = bits.map { ", \($0)-bit" } ?? ""
        return "The 5K runs at \(RateStatus.kHz(rate)) kHz" + depth
    }

    static func rateName(_ mode: Int) -> String {
        let labels = QudelixController.usbFsModeLabels
        return labels.indices.contains(mode) ? labels[mode] : "–"
    }

    static func rateNote(_ mode: Int) -> String {
        if mode == 4 {
            return "Rates the 5K offers over USB — changing restarts its USB connection"
        }
        return "The 5K is pinned to \(rateName(mode)) "
            + "over USB — macOS can't offer the others until the "
            + "device does. Change it here (its USB connection "
            + "restarts for a moment)."
    }

    private func usbAudio(_ mode: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            SectionHeader(title: "USB audio",
                          trailing: stageState.qudelixUsbOutput.map {
                              Self.running(rate: $0.sampleRate, bits: bitDepth)
                          } ?? "")
            BlockMenu(title: "Rates offered over USB", value: Self.rateName(mode), fills: true) {
                ForEach(0..<QudelixController.usbFsModeLabels.count, id: \.self) { i in
                    Toggle(isOn: Binding(get: { i == mode },
                                         set: { if $0 { controller.setUsbFsMode(i) } })) {
                        Text(verbatim: QudelixController.usbFsModeLabels[i])
                    }
                }
            }
            .help(mode == 4 ? "The 5K offers all rates over USB."
                            : "Rates the 5K offers over USB — changing restarts its USB connection")
            note(Self.rateNote(mode))
        }
    }

    private var trimmed: Bool {
        controller.trimLeftDb != 0 || controller.trimRightDb != 0
    }

    private var channelTrim: some View {
        VStack(alignment: .leading, spacing: 4) {
            SectionHeader(title: "Channel trim")
                .help(Self.stored)
            VStack(spacing: 0) {
                sliderRow("Left", name: "Left channel trim",
                          value: Binding(get: { controller.trimLeftDb },
                                         set: { controller.setTrimLeft($0) }),
                          range: controller.trimRange, step: 0.1, places: 1)
                sliderRow("Right", name: "Right channel trim",
                          value: Binding(get: { controller.trimRightDb },
                                         set: { controller.setTrimRight($0) }),
                          range: controller.trimRange, step: 0.1, places: 1)
            }
            HStack(spacing: 8) {
                note("Pull one side down to centre an off-centre image, or to "
                     + "match ears that aren't.")
                if trimmed {
                    BlockButton("Centre", height: 22) {
                        controller.setTrimLeft(0)
                        controller.setTrimRight(0)
                    }
                    .fixedSize()
                }
            }
        }
    }

    private var volumeLimit: some View {
        VStack(alignment: .leading, spacing: 4) {
            SectionHeader(title: "Volume limit")
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("Volume limit section"))
                .accessibilityAddTraits(.isHeader)
                .help(Self.stored)
            sliderRow("Limit", name: "Volume limit",
                      value: Binding(get: { controller.volumeLimitDb },
                                     set: { controller.setVolumeLimit($0.rounded()) }),
                      range: controller.volumeLimitRange, step: 1, places: 0)
            note("The ceiling the volume slider can reach. Lower it and the "
                 + "whole range moves with it.")
        }
    }

    private func sliderRow(_ label: String, name: String, value: Binding<Double>,
                           range: ClosedRange<Double>, step: Double, places: Int) -> some View {
        let enabled = controller.canWriteNow
        return HStack(spacing: 10) {
            Text(verbatim: label.uppercased())
                .font(Face.label)
                .foregroundStyle(enabled ? Tone.secondary : Tone.muted)
                .frame(width: 96, alignment: .leading)
                .accessibilityHidden(true)
            InkSlider(title: name, value: value, range: range, step: step,
                      keyStep: step, format: DisplayFormat.accessibleDecibels)
                .frame(height: 24)
                .disabled(!enabled)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(verbatim: Num.plain(value.wrappedValue, places))
                    .font(Face.value)
                    .foregroundStyle(enabled ? Tone.text : Tone.muted)
                Text(verbatim: "DB")
                    .font(Face.data)
                    .foregroundStyle(Tone.muted)
            }
            .lineLimit(1)
            .fixedSize()
            .frame(width: 72, alignment: .trailing)
            .accessibilityHidden(true)
        }
        .frame(height: Metric.row)
    }

    private func dacFilter(_ current: Int) -> some View {
        let names = QxStatusParser.dacFilters
        return VStack(alignment: .leading, spacing: 4) {
            SectionHeader(title: "DAC filter")
                .help(Self.stored)
            BlockMenu(title: "DAC filter", value: names.indices.contains(current) ? names[current] : "–",
                      fills: true, caps: false) {
                ForEach(names.indices, id: \.self) { i in
                    Toggle(isOn: Binding(get: { i == current },
                                         set: { if $0 { controller.setDacFilter(i) } })) {
                        Text(verbatim: names[i])
                    }
                }
            }
            .disabled(!controller.canWriteNow)
            .help("How the DAC reconstructs the signal between samples. The "
                  + "differences are subtle enough that most listeners won't "
                  + "hear them — this just names what's running.")
        }
    }

    static func facts(power: String?, care: Bool?, low: Bool, crossfeed: Int?) -> [Fact] {
        var facts: [Fact] = []
        if let power {
            facts.append(Fact(label: "Power", value: power))
        }
        if let care {
            facts.append(Fact(label: "Battery care", value: care ? "On" : "Off",
                              help: "Battery care stops the charge short of full. Charging "
                                  + "to 100% and staying there is what wears a lithium "
                                  + "cell, so it earns its keep on a 5K that lives on a "
                                  + "USB port."))
        }
        if low {
            facts.append(Fact(label: "Battery", value: "the 5K reports it as low"))
        }
        if let crossfeed {
            facts.append(Fact(label: "Crossfeed", value: crossfeed == 0 ? "Off" : "\(crossfeed)"))
        }
        return facts
    }

    @ViewBuilder
    private var readOnlyFacts: some View {
        let facts = Self.facts(power: controller.chargeSummary, care: controller.batteryCare,
                               low: controller.batteryLow, crossfeed: controller.crossfeedLevel)
        if !facts.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                SectionHeader(title: "Set in the official app")
                    .help("Set these in the official app for now.")
                ForEach(facts) { fact in
                    row(fact)
                }
            }
        }
    }

    private func row(_ fact: Fact) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(verbatim: fact.label.uppercased())
                .font(Face.label)
                .foregroundStyle(Tone.muted)
                .frame(width: 112, alignment: .leading)
            Text(verbatim: fact.value)
                .font(Face.caption)
                .foregroundStyle(Tone.text)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .frame(height: 18)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: fact.label))
        .accessibilityValue(Text(verbatim: fact.value))
        .help(fact.help)
    }

    private func note(_ text: String) -> some View {
        Text(verbatim: text)
            .font(Face.note)
            .foregroundStyle(Tone.muted)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
