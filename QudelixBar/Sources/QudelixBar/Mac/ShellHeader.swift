import CoreAudio
import SwiftUI

struct DeviceHeader: View {
    @EnvironmentObject var controller: QudelixController
    @EnvironmentObject var stageState: StageState
    @Environment(\.paneLink) private var link

    var body: some View {
        HStack(spacing: 11) {
            ZStack {
                Circle()
                    .fill(connected
                          ? AnyShapeStyle(LinearGradient(colors: [.accentColor, .accentColor.opacity(0.65)],
                                                         startPoint: .top, endPoint: .bottom))
                          : AnyShapeStyle(Color.secondary.opacity(0.25)))
                    .frame(width: 34, height: 34)
                Image(systemName: "headphones")
                    .accessibilityHidden(true)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(connected ? .white : .secondary)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: deviceName)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.tail)
                HStack(spacing: 4) {
                    if let icon = linkIcon {
                        Image(systemName: icon)
                            .accessibilityLabel(linkHelp)
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(.secondary)
                            .help(linkHelp)
                    }
                    Text(verbatim: statusLine)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 4)

            if let batt = controller.batteryPercent {
                Button {
                    link.open(.device, 1)
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: controller.charging ? "bolt.fill" : batteryIcon(batt))
                            .accessibilityHidden(true)
                            .foregroundStyle(batteryColor(batt))
                        Text("\(batt)%")
                            .font(.system(size: 11, weight: .medium).monospacedDigit())
                            .foregroundStyle(!controller.charging
                                             && batt <= BatteryAlerts.veryLowThreshold
                                             ? AnyShapeStyle(.red) : AnyShapeStyle(.primary))
                    }
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(AnyShapeStyle(.quaternary.opacity(0.5)), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: batteryAccessibility(batt)))
                .accessibilityHint("Shows the battery graph")
                .help(batteryHelp(batt) + "\nClick for the discharge graph")
            }

            if stageState.callActive {
                GlyphButton(action: { stageState.releaseCall() }) {
                    Image(systemName: "phone.badge.waveform.fill")
                        .accessibilityLabel("On a call — click to end call mode")
                        .font(.system(size: 11))
                        .foregroundStyle(.orange)
                }
                .help(StagePolicy.callBadgeHelp(stageState.callWitnesses))
            }

            GlyphButton(action: { controller.refresh() }) {
                Image(systemName: "arrow.clockwise")
                    .accessibilityLabel("Re-read the device")
            }
            .disabled(!connected)
            .help("Refresh from device")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .onAppear { stageState.checkCallNow() }
    }

    private var connected: Bool {
        if case .connected = controller.connection { return true }
        return false
    }
    private var deviceName: String {
        guard case .connected(let n) = controller.connection else { return "Qudelix" }
        let cleaned = QudelixController.displayName(A2dpGuard.deviceBaseName(n))
        return cleaned.isEmpty ? "Qudelix" : cleaned
    }
    private var linkIcon: String? {
        switch controller.link {
        case .usb: return "cable.connector"
        case .bluetooth: return "antenna.radiowaves.left.and.right"
        case .none: return nil
        }
    }
    private var linkHelp: String {
        switch controller.link {
        case .usb: return "Connected over USB"
        case .bluetooth: return "Connected over Bluetooth"
        case .none: return "Not connected"
        }
    }
    private var statusLine: String {
        Self.statusLine(connected: connected,
                        firmware: controller.firmwareVersion,
                        codec: controller.codecLabel,
                        sampleRate: controller.sampleRate,
                        inputSource: controller.inputSource,
                        battery: controller.batteryPercent,
                        charging: controller.charging)
    }

    static func statusLine(connected: Bool, firmware: String?, codec: String?,
                           sampleRate: String?, inputSource: String?,
                           battery: Int?, charging: Bool) -> String {
        guard connected else { return "Not connected" }
        var parts: [String] = []
        if let firmware { parts.append("FW \(firmware)") }
        if let battery {
            if charging {
                parts.append("charging")
            } else if battery <= BatteryAlerts.veryLowThreshold {
                parts.append("battery very low")
            } else if battery <= BatteryAlerts.lowThreshold {
                parts.append("battery low")
            }
        }
        if let codec, codec != "None" { parts.append(codec) }
        if let sampleRate, inputSource != "None" { parts.append(sampleRate) }
        if let inputSource, inputSource != "None" { parts.append(inputSource) } else { parts.append("idle") }
        return parts.joined(separator: " · ")
    }
    private func batteryIcon(_ p: Int) -> String {
        switch p {
        case 80...: return "battery.100"
        case 55..<80: return "battery.75"
        case 30..<55: return "battery.50"
        case 10..<30: return "battery.25"
        default: return "battery.0"
        }
    }
    private func batteryColor(_ p: Int) -> Color {
        if controller.charging { return .green }
        if p <= BatteryAlerts.veryLowThreshold { return .red }
        if p <= BatteryAlerts.lowThreshold { return .orange }
        return .secondary
    }
    private func batteryAccessibility(_ p: Int) -> String {
        var text = "Battery \(p) percent"
        if controller.charging {
            text += ", charging"
        } else if p <= BatteryAlerts.veryLowThreshold {
            text += ", very low"
        } else if p <= BatteryAlerts.lowThreshold {
            text += ", low"
        }
        return text
    }

    private func batteryHelp(_ p: Int) -> String {
        if let summary = controller.chargeSummary, !controller.charging,
           controller.chargerConnected {
            var text = "\(summary) — \(p)%"
            if controller.batteryCare == true {
                text += "\nBattery care is on, so it stops short of full."
            }
            return text
        }
        if controller.charging { return "Charging — \(p)%" }
        if p <= BatteryAlerts.veryLowThreshold {
            return "Battery very low — the 5K will shut down soon"
        }
        if p <= BatteryAlerts.lowThreshold { return "Battery low" }
        return "Battery \(p)%"
    }
}

struct VolumeControl: View {
    @EnvironmentObject var controller: QudelixController

    var body: some View {
        let linked = controller.isLinked
        HStack(spacing: 12) {
            BlockToggle("Mute", isOn: Binding(get: { controller.muted },
                                              set: { controller.setMute($0) }),
                        height: 24)
                .disabled(!linked)
                .help(controller.muted ? "Unmute" : "Mute")
            InkSlider(title: "Volume in decibels",
                      value: Binding(get: { controller.volumeDb },
                                     set: { controller.setVolume($0) }),
                      range: controller.volumeRange, step: 0.1, keyStep: 1,
                      format: DisplayFormat.accessibleDecibels)
                .frame(height: 24)
                .disabled(!linked || controller.muted)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(verbatim: linked ? Num.plain(controller.volumeDb) : "–")
                    .font(Face.value)
                    .foregroundStyle(linked && !controller.muted ? Tone.text : Tone.muted)
                Text(verbatim: "DB")
                    .font(Face.data)
                    .foregroundStyle(Tone.muted)
            }
            .lineLimit(1)
            .fixedSize()
            .frame(width: 66, alignment: .trailing)
            .accessibilityHidden(true)
        }
        .padding(.horizontal, Metric.margin)
        .frame(height: Metric.volume)
    }
}

struct UsbAudioRow: View {
    @EnvironmentObject var stageState: StageState

    var body: some View {
        if let device = stageState.qudelixUsbOutput {
            UsbAudioRateRow(device: device)
        }
    }
}

private struct UsbAudioRateRow: View {
    let device: AudioOutput
    @EnvironmentObject var stageState: StageState
    @EnvironmentObject var controller: QudelixController
    @State private var availableRates: [Double]
    @State private var bitDepth: Int?

    init(device: AudioOutput) {
        self.device = device
        _availableRates = State(initialValue: [device.sampleRate])
    }

    var body: some View {
        VStack(spacing: 5) {
            HStack(spacing: 8) {
                Text("USB audio")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                ratePicker(device)
                Text("kHz")
                    .font(.system(size: 9))
                    .foregroundStyle(.tertiary)
                if let bits = bitDepth {
                    Text("\(bits)-bit")
                        .font(.system(size: 9).monospacedDigit())
                        .foregroundStyle(.tertiary)
                }
                if let fsMode = controller.usbFsMode {
                    Menu {
                        Section("Rates the 5K offers over USB — changing "
                                + "restarts its USB connection") {
                            ForEach(0..<QudelixController.usbFsModeLabels.count,
                                    id: \.self) { idx in
                                Button {
                                    controller.setUsbFsMode(idx)
                                } label: {
                                    if idx == fsMode {
                                        Label(QudelixController.usbFsModeLabels[idx],
                                              systemImage: "checkmark")
                                    } else {
                                        Text(QudelixController.usbFsModeLabels[idx])
                                    }
                                }
                            }
                        }
                    } label: {
                        Text(fsMode == 4 ? "all rates" : Self.shortFsLabel(fsMode))
                            .font(.system(size: 10))
                            .foregroundStyle(fsMode == 4
                                             ? AnyShapeStyle(.secondary)
                                             : AnyShapeStyle(Color.cautionText))
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .help(fsMode == 4
                          ? "The 5K offers all rates over USB."
                          : "The 5K is pinned to \(QudelixController.usbFsModeLabels[fsMode]) "
                            + "over USB — macOS can't offer the others until the "
                            + "device does. Change it here (its USB connection "
                            + "restarts for a moment).")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .help("The rate macOS runs the Qudelix at — the same setting as "
                  + "Audio MIDI Setup. macOS resamples anything at a different "
                  + "rate and never switches this automatically, so match your "
                  + "library: most music is 44.1 kHz, most video 48 kHz. "
                  + "While Soundstage is on, audio is processed on the Mac and "
                  + "resampling happens regardless.")

            HStack(spacing: 8) {
                Toggle(isOn: Binding(
                    get: { stageState.qualityMasterOn },
                    set: { stageState.setQualityMaster($0) })) {
                    Text("Auto rate")
                        .font(.system(size: 10))
                }
                .toggleStyle(.checkbox)
                .controlSize(.mini)
                .help("Measures whether what's playing is lossy or lossless "
                      + "and matches the USB rate: lossless → 44.1 kHz "
                      + "(bit-perfect), lossy → the rate you picked. Separate "
                      + "detection/switching toggles live in the Level pane.")
                Text(verbatim: autoStatus(current: device.sampleRate))
                    .font(.system(size: 10))
                    .foregroundStyle(stageState.qualityVerdict?.isLosslessClass == true
                                     && stageState.qualityMasterOn
                                     ? AnyShapeStyle(.green) : AnyShapeStyle(.secondary))
                    .lineLimit(1)
                Spacer()
            }
        }
        .onAppear {
            stageState.watcher.refreshNow()
            refreshDeviceFacts(device.id)
        }
        .onChange(of: device.id) { _, id in refreshDeviceFacts(id) }
    }

    private func ratePicker(_ device: AudioOutput) -> some View {
        let playable = StagePolicy.playbackRates(availableRates)
        let rates = playable.isEmpty ? [device.sampleRate] : playable
        let binding = Binding<Double>(
            get: { device.sampleRate },
            set: { stageState.setNominalRate($0, for: device, manual: true) })
        return Picker("", selection: binding) {
            ForEach(rates, id: \.self) { r in
                Text(RateStatus.kHz(r)).tag(r)
            }
        }
        .pickerStyle(.segmented)
        .controlSize(.mini)
        .labelsHidden()
        .accessibilityLabel("USB sample rate in kilohertz")
        .disabled(stageState.callActive)
        .help(stageState.callActive
              ? "Paused during your call — while the microphone is in use the "
                + "rate follows the call, and changing it here would cut the "
                + "call's audio."
              : "The rate macOS runs this output at — the same setting as "
                + "Audio MIDI Setup.")
    }

    private func refreshDeviceFacts(_ id: AudioDeviceID) {
        availableRates = AudioOutputs.availableNominalRates(id)
        bitDepth = AudioOutputs.outputBitDepth(id)
    }

    private func autoStatus(current: Double) -> String {
        RateStatus.make(RateStatus.Facts(
            detectQuality: stageState.detectQuality,
            autoRate: stageState.autoRate,
            callActive: stageState.callActive,
            failureSummary: stageState.engineFailure?.summary,
            running: stageState.engine.isRunning,
            stageEnabled: stageState.stage.enabled,
            verdict: stageState.qualityVerdict,
            availableRates: availableRates,
            manualRate: stageState.manualRate,
            currentRate: current,
            autoSetRate: stageState.autoSetRate)).sentence
    }

    private static func shortFsLabel(_ idx: Int) -> String {
        switch idx {
        case 0: return "96 only"
        case 1: return "88.2 only"
        case 2: return "48 only"
        case 3: return "44.1 only"
        case 5: return "48 + mic"
        case 6: return "44.1 + mic"
        default: return "?"
        }
    }
}

struct ShellTabs: View {
    @Binding var pane: PopoverView.Pane

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(PopoverView.Pane.tabs.enumerated()), id: \.element) { place, item in
                Button { pane = item } label: {
                    Text(verbatim: item.rawValue.uppercased()).accessibilityLabel(Text(verbatim: item.rawValue))
                }
                .buttonStyle(TabStyle(isOn: item == pane))
                .keyboardShortcut(KeyEquivalent(Character(String(place + 1))), modifiers: .command)
                .accessibilityAddTraits(item == pane ? .isSelected : [])
            }
        }
        .frame(width: Metric.width, height: Metric.tabs)
        .overlay(alignment: .top) { Rectangle().fill(Tone.rule).frame(height: 1).allowsHitTesting(false) }
        .overlay(alignment: .bottom) { Rectangle().fill(Tone.rule).frame(height: 1).allowsHitTesting(false) }
    }
}

private struct TabStyle: ButtonStyle {
    let isOn: Bool

    func makeBody(configuration: Configuration) -> some View {
        Plate(configuration: configuration, isOn: isOn)
    }

    private struct Plate: View {
        let configuration: ButtonStyleConfiguration
        let isOn: Bool
        @State private var hovering = false

        private var background: Tone? {
            if isOn { return .text }
            if configuration.isPressed { return .text }
            return hovering ? .raised : nil
        }

        var body: some View {
            configuration.label
                .font(Face.label)
                .lineLimit(1)
                .foregroundStyle(isOn || configuration.isPressed ? Tone.inverse : Tone.secondary)
                .frame(width: Metric.width / CGFloat(PopoverView.Pane.tabs.count), height: Metric.tabs)
                .background { if let background { Rectangle().fill(background) } }
                .contentShape(Rectangle())
                .onHover { hovering = $0 }
        }
    }
}
