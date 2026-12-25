import CoreAudio
import SwiftUI

struct DeviceHeader: View {
    @EnvironmentObject var controller: QudelixController
    @EnvironmentObject var stageState: StageState
    @Environment(\.paneLink) private var link
    @State private var availableRates: [Double] = []
    @State private var bitDepth: Int?

    var body: some View {
        let device = stageState.qudelixUsbOutput
        let facts = facts(device)
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 0) {
                nameMenu.frame(height: 30)
                detail(facts, device: device).frame(height: 20)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            seal
        }
        .padding(.horizontal, Metric.margin)
        .frame(width: Metric.width, height: Metric.header)
        .onAppear {
            stageState.checkCallNow()
            stageState.watcher.refreshNow()
            readDeviceFacts(stageState.qudelixUsbOutput?.id)
        }
        .onChange(of: device?.id) { _, id in readDeviceFacts(id) }
    }

    private func readDeviceFacts(_ id: AudioDeviceID?) {
        availableRates = id.map { AudioOutputs.availableNominalRates($0) } ?? []
        bitDepth = id.flatMap { AudioOutputs.outputBitDepth($0) }
    }

    private func status(_ device: AudioOutput?) -> (word: String, sentence: String, cutoffHz: Double?) {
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
            currentRate: device?.sampleRate ?? 0,
            autoSetRate: stageState.autoSetRate))
    }

    private func facts(_ device: AudioOutput?) -> HeaderFacts {
        HeaderFacts.make(linked: connected, supported: controller.isReady || !connected,
                         firmware: controller.firmwareVersion, link: controller.link,
                         usbRate: device?.sampleRate, inputSource: controller.inputSource,
                         codec: controller.codecLabel, sampleRate: controller.sampleRate,
                         percent: controller.batteryPercent, charging: controller.charging,
                         chargerConnected: controller.chargerConnected,
                         onCall: stageState.callActive, stream: status(device).word)
    }

    private var nameMenu: some View {
        let line = statusLine
        return Menu {
            Button(line) {}
                .disabled(true)
            Button("Re-read the device") { controller.refresh() }
                .disabled(!connected)
                .help("Refresh from device")
            Button("Battery graph") { link.open(.device, 1) }
            Button("Device settings") { link.open(.device, 0) }
                .help("Device settings — channel trim, volume limit")
            if controller.hasPinnedBluetoothDevice {
                Button("Forget the remembered Bluetooth device") { controller.forgetBluetoothDevice() }
                    .help("Forget the remembered Bluetooth device and look for another")
            }
        } label: {
            HStack(spacing: 7) {
                Text(verbatim: deviceName.uppercased())
                    .font(Face.device)
                    .foregroundStyle(Tone.text)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text(verbatim: "▾").font(Face.label).foregroundStyle(Tone.muted)
            }
            .contentShape(Rectangle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: deviceName))
            .accessibilityValue(Text(verbatim: line))
        }
        .menuStyle(.button)
        .buttonStyle(.bare)
        .menuIndicator(.hidden)
        .help(line)
    }

    private func detail(_ facts: HeaderFacts, device: AudioOutput?) -> some View {
        ViewThatFits(in: .horizontal) {
            row(facts, device: device, step: 0)
            row(facts, device: device, step: 1)
            row(facts, device: device, step: 2)
        }
    }

    private func row(_ facts: HeaderFacts, device: AudioOutput?, step: Int) -> some View {
        HStack(spacing: 14) {
            if let note = facts.note {
                plain(note)
            }
            if let rate = facts.usbRate, let device {
                rateMenu(device, rate: rate)
            } else if !facts.words.isEmpty {
                plain(facts.line(short: step > 0))
            }
            if let battery = facts.battery {
                batteryButton(battery, bare: step > 1)
            }
            if facts.onCall {
                callButton
            } else if !facts.stream.isEmpty && step < 2 {
                plain(facts.stream)
                    .help(device == nil ? "" : status(device).sentence)
            }
        }
        .fixedSize()
    }

    private func plain(_ text: String) -> some View {
        Text(verbatim: text.uppercased())
            .font(Face.label)
            .foregroundStyle(Tone.secondary)
            .lineLimit(1)
            .accessibilityLabel(Text(verbatim: text))
    }

    private func rateMenu(_ device: AudioOutput, rate: String) -> some View {
        let playable = StagePolicy.playbackRates(availableRates)
        let rates = playable.isEmpty ? [device.sampleRate] : playable
        return Menu {
            rateChoices(device, rates: rates)
            Divider()
            autoRateItems(device)
            Divider()
            Button("Detecting without switching is in the Level pane") { link.open(.level, 0) }
            if controller.usbFsMode != nil {
                Button("What the 5K offers\u{2026}") { link.open(.device, 0) }
            }
        } label: {
            rateLabel(rate)
        }
        .menuStyle(.button)
        .buttonStyle(.bare)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(Self.rateHelp)
    }

    @ViewBuilder
    private func rateChoices(_ device: AudioOutput, rates: [Double]) -> some View {
        if let bits = bitDepth {
            Button("\(bits)-bit") {}
                .disabled(true)
        }
        ForEach(rates, id: \.self) { value in
            rateChoice(value, device: device)
        }
        if stageState.callActive {
            Button(Self.pausedForCall) {}
                .disabled(true)
        }
    }

    private func rateChoice(_ value: Double, device: AudioOutput) -> some View {
        let chosen = Binding<Bool>(get: { device.sampleRate == value },
                                   set: { _ in stageState.setNominalRate(value, for: device, manual: true) })
        return Toggle("\(RateStatus.kHz(value)) kHz", isOn: chosen)
            .disabled(stageState.callActive)
            .help("The rate macOS runs this output at — the same setting as "
                  + "Audio MIDI Setup.")
    }

    @ViewBuilder
    private func autoRateItems(_ device: AudioOutput) -> some View {
        let sentence = status(device).sentence
        let chosen = Binding<Bool>(get: { stageState.qualityMasterOn },
                                   set: { stageState.setQualityMaster($0) })
        Toggle("Auto rate", isOn: chosen)
            .help(Self.autoRateHelp)
        Button(sentence.prefix(1).uppercased() + sentence.dropFirst()) {}
            .disabled(true)
    }

    private func rateLabel(_ rate: String) -> some View {
        Text(verbatim: "USB · \(rate.uppercased()) ▾")
            .font(Face.label)
            .foregroundStyle(Tone.secondary)
            .frame(height: 20)
            .contentShape(Rectangle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: "USB sample rate"))
            .accessibilityValue(Text(verbatim: rate))
    }

    private static let pausedForCall = "Paused during your call — while the microphone is in use the "
        + "rate follows the call, and changing it here would cut the call's audio."

    private static let autoRateHelp = "Measures whether what's playing is lossy or lossless "
        + "and matches the USB rate: lossless → 44.1 kHz "
        + "(bit-perfect), lossy → the rate you picked. Separate "
        + "detection/switching toggles live in the Level pane."

    private static let rateHelp = "The rate macOS runs the Qudelix at — the same setting as "
        + "Audio MIDI Setup. macOS resamples anything at a different "
        + "rate and never switches this automatically, so match your "
        + "library: most music is 44.1 kHz, most video 48 kHz. "
        + "While Soundstage is on, audio is processed on the Mac and "
        + "resampling happens regardless."

    private func batteryButton(_ battery: HeaderFacts.Battery, bare: Bool) -> some View {
        Button { link.open(.device, 1) } label: {
            Text(verbatim: battery.text(bare: bare).uppercased())
                .font(Face.label)
                .foregroundStyle(battery.warns ? Tone.sealText : Tone.secondary)
                .lineLimit(1)
                .frame(height: 20)
                .contentShape(Rectangle())
                .accessibilityLabel(Text(verbatim: batteryAccessibility(battery.percent)))
                .accessibilityValue(Text(verbatim: battery.word == "plugged in" ? battery.word : ""))
        }
        .buttonStyle(.bare)
        .accessibilityHint("Shows the battery graph")
        .help(batteryHelp(battery.percent) + "\nClick for the discharge graph")
    }

    private var callButton: some View {
        Button { stageState.releaseCall() } label: {
            Text(verbatim: "ON A CALL")
                .font(Face.label)
                .foregroundStyle(Tone.text)
                .lineLimit(1)
                .frame(height: 20)
                .contentShape(Rectangle())
                .accessibilityLabel(Text(verbatim: "On a call — click to end call mode"))
        }
        .buttonStyle(.bare)
        .help(StagePolicy.callBadgeHelp(stageState.callWitnesses))
    }

    private var seal: some View {
        let isOn = controller.eqEnabled && controller.isReady
        return Button { controller.setEqEnabled(!isOn) } label: {
            SealFace(isOn: isOn)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: "Equalizer"))
                .accessibilityValue(Text(verbatim: isOn ? "On" : "Off"))
                .accessibilityAddTraits(.isToggle)
        }
        .buttonStyle(.bare)
        .disabled(!controller.isReady || controller.byEarSessionActive)
        .help(controller.eqControlsHelp ?? "")
    }

    private var connected: Bool { controller.isLinked }
    private var deviceName: String {
        guard case .connected(let n) = controller.connection else { return "Qudelix" }
        let cleaned = QudelixController.displayName(A2dpGuard.deviceBaseName(n))
        return cleaned.isEmpty ? "Qudelix" : cleaned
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

private struct SealFace: View {
    let isOn: Bool

    var body: some View {
        ZStack {
            if isOn {
                Rectangle().fill(Tone.seal)
            } else {
                Rectangle().strokeBorder(Tone.edge, lineWidth: 2)
            }
            SealPhones(tone: isOn ? .onSeal : .edge).offset(y: isOn ? 0 : -6)
            if !isOn {
                Text(verbatim: "OFF")
                    .font(Face.region)
                    .foregroundStyle(Tone.muted)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, 3)
            }
        }
        .frame(width: 44, height: 44)
        .contentShape(Rectangle())
    }
}

private struct SealPhones: View {
    let tone: Tone

    private func cup(at x: CGFloat) -> Path {
        var path = Path()
        path.addArc(center: CGPoint(x: x, y: 25.5), radius: 3, startAngle: .degrees(180),
                    endAngle: .degrees(0), clockwise: false)
        path.addArc(center: CGPoint(x: x, y: 30.5), radius: 3, startAngle: .degrees(0),
                    endAngle: .degrees(180), clockwise: false)
        path.closeSubpath()
        return path
    }

    var body: some View {
        Canvas { context, _ in
            var band = Path()
            band.addArc(center: CGPoint(x: 22, y: 22), radius: 9.5, startAngle: .degrees(180),
                        endAngle: .degrees(0), clockwise: false)
            context.stroke(band, with: .style(tone), lineWidth: 3)
            for side in [-1.0, 1] {
                context.fill(Path(CGRect(x: 22 + side * 9.5 - 1.5, y: 21.5, width: 3, height: 3)), with: .style(tone))
                context.fill(cup(at: 22 + side * 9.3), with: .style(tone))
            }
        }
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
                      value: Binding(get: { linked ? controller.volumeDb : controller.volumeRange.lowerBound },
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
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: linked ? Num.plain(controller.volumeDb) + " dB" : "–"))
        }
        .padding(.horizontal, Metric.margin)
        .frame(height: Metric.volume)
    }
}

struct UsbAudioRow: View {
    @EnvironmentObject var stageState: StageState
    @EnvironmentObject var controller: QudelixController

    var body: some View {
        if stageState.qudelixUsbOutput != nil, let fsMode = controller.usbFsMode {
            VStack(alignment: .leading, spacing: 6) {
                SectionHeader(title: "USB audio")
                BlockMenu(title: "Rates offered", value: fsMode == 4 ? "all rates" : Self.shortFsLabel(fsMode),
                          fills: true) {
                    Section("Rates the 5K offers over USB — changing "
                            + "restarts its USB connection") {
                        ForEach(0..<QudelixController.usbFsModeLabels.count, id: \.self) { idx in
                            Toggle(QudelixController.usbFsModeLabels[idx],
                                   isOn: Binding(get: { idx == fsMode },
                                                 set: { _ in controller.setUsbFsMode(idx) }))
                        }
                    }
                }
                .help(fsMode == 4
                      ? "The 5K offers all rates over USB."
                      : "The 5K is pinned to \(QudelixController.usbFsModeLabels[fsMode]) "
                        + "over USB — macOS can't offer the others until the "
                        + "device does. Change it here (its USB connection "
                        + "restarts for a moment).")
            }
        }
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
