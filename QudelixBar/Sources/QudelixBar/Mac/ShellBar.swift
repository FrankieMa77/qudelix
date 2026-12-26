import AppKit
import SwiftUI

struct ShellBar: View {
    @EnvironmentObject private var controller: QudelixController
    @EnvironmentObject private var stageState: StageState
    @EnvironmentObject private var micGuard: A2dpGuard
    @EnvironmentObject private var suggestions: HeadphoneSuggestions
    @EnvironmentObject private var form: ShellForm
    @EnvironmentObject private var deviceForm: DeviceForm
    @Environment(\.paneLink) private var link
    @Environment(\.colorScheme) private var scheme

    private static let gearColumn: CGFloat = 40

    static func waitingWords(_ count: Int) -> String {
        count == 1 ? "Another message is waiting" : "\(count) more messages are waiting"
    }

    var body: some View {
        var facts = ShellFacts(controller: controller)
        facts.read(micGuard: micGuard, suggestions: suggestions, controller: controller)
        let message = BarMessage.choose(facts)
        return HStack(spacing: 0) {
            if let message {
                block(message)
                gear.frame(width: Self.gearColumn)
            } else {
                state
                Spacer(minLength: 0)
                gear.padding(.trailing, 10)
            }
        }
        .frame(width: Metric.width, height: Metric.bar)
        .overlay { if message == nil { level } }
        .overlay(alignment: .top) { Rectangle().fill(Tone.rule).frame(height: 1).allowsHitTesting(false) }
        .overlay(alignment: .bottom) {
            if form.messageOpen, let detail = message?.detail, !detail.isEmpty {
                DetailPanel(text: detail, apply: confirmed(message))
                    .offset(y: -Metric.bar)
            }
        }
        .onChange(of: message?.text, initial: true) { _, text in announce(text) }
        .onChange(of: message?.kind) { form.messageOpen = false }
    }

    private func confirmed(_ message: BarMessage?) -> (() -> Void)? {
        guard let message, message.action == .apply, message.replacesUnsaved, controller.eqControlsEnabled,
              let entry = form.pending else { return nil }
        return {
            form.messageOpen = false
            suggestions.accept(entry)
        }
    }

    private func offer(_ entry: AutoEqEntry, _ message: BarMessage) {
        guard message.replacesUnsaved else {
            suggestions.accept(entry)
            return
        }
        form.messageOpen = true
        form.pending = entry
    }

    private var state: some View {
        let word = controller.isLinked ? "Connected" : "Waiting for device"
        return HStack(spacing: 7) {
            StateSquare(isOn: controller.isLinked, tone: .secondary)
            Text(verbatim: word.uppercased())
                .font(Face.label)
                .foregroundStyle(Tone.secondary)
                .accessibilityLabel(Text(verbatim: word))
        }
        .padding(.leading, Metric.margin)
        .help(linkHelp)
    }

    private var linkHelp: String {
        switch controller.link {
        case .usb: return "Connected over USB"
        case .bluetooth: return "Connected over Bluetooth"
        case .none: return "Not connected"
        }
    }

    private var level: some View {
        Live(readings: stageState.readings) { values in
            if let db = values.currentLevelDb, db.isFinite {
                let number = Num.plain(db, 0)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(verbatim: number).font(Face.value).foregroundStyle(Tone.text)
                    Text(verbatim: "DB").font(Face.data).foregroundStyle(Tone.muted)
                }
                .lineLimit(1)
                .frame(width: 80)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: "Output level"))
                .accessibilityValue(Text(verbatim: "\(number) dB"))
                .accessibilityAddTraits(.updatesFrequently)
            }
        }
    }

    private func announce(_ text: String?) {
        guard let text else {
            form.announced = nil
            return
        }
        guard form.announced != text else { return }
        form.announced = text
        AccessibilityNotification.Announcement(text).post()
    }

    private func block(_ message: BarMessage) -> some View {
        HStack(spacing: Metric.gap) {
            if message.busy {
                BusyMark()
                    .environment(\.colorScheme, scheme == .dark ? .light : .dark)
                    .frame(width: 20)
            }
            Text(verbatim: message.text)
                .font(Face.caption.weight(.semibold))
                .foregroundStyle(Tone.inverse)
                .lineLimit(2)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
                .help(message.text)
            actions(message)
            if message.waiting > 0 {
                Text(verbatim: "+\(message.waiting)")
                    .font(Face.data)
                    .foregroundStyle(Tone.inverse)
                    .fixedSize()
                    .help(Self.waitingWords(message.waiting))
                    .accessibilityLabel(Text(verbatim: Self.waitingWords(message.waiting)))
            }
            if !message.detail.isEmpty {
                BlockButton("Details", .inverse, height: 24) { form.messageOpen.toggle() }
                    .fixedSize()
            }
            if message.kind != .silent { close(message.kind) }
        }
        .padding(.leading, Metric.margin)
        .padding(.trailing, 6)
        .frame(width: Metric.width - Self.gearColumn, height: Metric.bar)
        .background { Rectangle().fill(Tone.text) }
    }

    @ViewBuilder
    private func actions(_ message: BarMessage) -> some View {
        switch message.action {
        case .useBuiltInMic:
            BlockButton("Use Built-in Mic", .inverse, height: 24) { micGuard.useBuiltInMic() }
                .fixedSize()
        case .apply:
            let writable = controller.eqControlsEnabled
            if let entry = message.entry {
                BlockButton("Apply", .inverse, height: 24) { offer(entry, message) }
                    .fixedSize()
                    .disabled(!writable)
                    .help(controller.eqControlsHelp ?? "")
            }
            if !message.alternatives.isEmpty {
                Menu {
                    ForEach(message.alternatives) { entry in
                        Button {
                            offer(entry, message)
                        } label: {
                            Text(verbatim: "\(entry.title) (\(entry.source))")
                        }
                    }
                } label: {
                    Text(verbatim: "•••")
                        .accessibilityLabel(Text(verbatim: "Other measurements for these headphones"))
                }
                .menuStyle(.button)
                .buttonStyle(.block(.inverse, height: 24))
                .menuIndicator(.hidden)
                .fixedSize()
                .disabled(!writable)
            }
        case nil:
            EmptyView()
        }
    }

    private func close(_ kind: BarMessage.Kind) -> some View {
        let name: String
        let help: String
        switch kind {
        case .silent:
            name = ""
            help = ""
        case .microphone:
            name = "Leave this microphone alone"
            help = "Leave it — I want this microphone"
        case .summary:
            name = "Close message"
            help = "Close message"
        case .correction:
            name = "Don\u{2019}t offer this correction"
            help = "Hide this \u{2014} it won\u{2019}t be offered again for this name"
        }
        return Button {
            switch kind {
            case .silent: break
            case .microphone: micGuard.ignoreHijack()
            case .summary: controller.lastImportSummary = nil
            case .correction: suggestions.dismiss()
            }
        } label: {
            Text(verbatim: "✕")
                .font(Face.label)
                .foregroundStyle(Tone.inverse)
                .frame(width: 24, height: 24)
                .contentShape(Rectangle())
                .accessibilityLabel(Text(verbatim: name))
        }
        .buttonStyle(.bare)
        .help(help)
    }

    private var gear: some View {
        Menu {
            Button("\(AboutView.appName) \(AboutView.versionLine)") {}
                .disabled(true)
            Menu("Microphone guard") {
                ForEach(A2dpGuard.Mode.allCases) { mode in
                    Toggle(mode.label, isOn: Binding(get: { micGuard.mode == mode },
                                                     set: { _ in micGuard.setMode(mode) }))
                }
            }
            .help("When something takes over your headphones' microphone, "
                  + "Bluetooth playback drops to voice quality — this can "
                  + "leave it alone, warn you, or put the Mac's built-in "
                  + "microphone back.")
            Button("Diagnostics") {
                deviceForm.logOpen = true
                link.open(.device, 2)
            }
            .help("Diagnostics")
            Button("About \(AboutView.appName)") { link.open(.device, 2) }
                .help("About \(AboutView.appName) \(AboutView.versionLine)")
            Divider()
            Button("Quit \(AboutView.appName)") { NSApp.terminate(nil) }
                .help("Quit Qudelix")
        } label: {
            Image(systemName: "gearshape.fill")
                .font(Face.body)
                .foregroundStyle(Tone.text)
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
                .accessibilityLabel("Settings")
        }
        .menuStyle(.button)
        .buttonStyle(.bare)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Settings")
    }
}

private struct DetailPanel: View {
    let text: String
    var apply: (() -> Void)?
    @State private var natural: CGFloat = 40

    private static let limit: CGFloat = 200

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            words
            if let apply {
                BlockButton("Apply", .solid, height: 28, fills: true, spoken: "Apply and replace my curve", action: apply)
                    .padding([.horizontal, .bottom], Metric.margin)
            }
        }
        .frame(width: Metric.width)
        .background { Rectangle().fill(Tone.raised) }
        .overlay { Rectangle().strokeBorder(Tone.edge, lineWidth: 1).allowsHitTesting(false) }
    }

    private var words: some View {
        ScrollView(.vertical) {
            Text(verbatim: text)
                .font(Face.body)
                .foregroundStyle(Tone.text)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(Metric.margin)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { natural = $0 }
        }
        .frame(width: Metric.width, height: min(natural, Self.limit))
    }
}
