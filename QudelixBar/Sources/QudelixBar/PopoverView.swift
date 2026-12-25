import Combine
import SwiftUI

extension QudelixController {
    var eqControlsEnabled: Bool { canEditEqNow && !byEarSessionActive }

    static let tuningSessionHelp = "A tuning session is running \u{2014} finish or stop it in Tune to edit the EQ."

    var eqControlsHelp: String? { byEarSessionActive ? Self.tuningSessionHelp : nil }
}

@MainActor
struct PopoverForms {
    var shell = ShellForm()
    var slots = SlotForm()
    var library = LibraryForm()
    var find = FindForm()
    var ai = AIForm()
    var device = DeviceForm()
}

struct PopoverView: View {
    enum Pane: String, CaseIterable, Identifiable {
        case equalizer = "EQ"
        case presets = "Presets"
        case importing = "Import"
        case tune = "Tune"
        case stage = "Stage"
        case level = "Level"
        case device = "Device"
        var id: String { rawValue }
        var needsDevice: Bool {
            switch self {
            case .presets, .stage, .level, .device: return false
            default: return true
            }
        }
        static let tabs = allCases.filter { $0 != .importing }
    }

    private static let findPart = 2

    @EnvironmentObject var controller: QudelixController
    @EnvironmentObject private var profileRules: ProfileRules
    @EnvironmentObject private var metrics: PopoverMetrics
    @AppStorage("eq.view") private var equalizerPart = 0
    @State private var pane: Pane = .equalizer
    @State private var parts: [Pane: Int]
    @State private var editingBand: Int?
    @State private var selectedBand: Int?
    @State private var forms: PopoverForms
    @State private var host = HostWindowRef()

    init(parts: [Pane: Int] = [:], band: Int? = nil, forms: PopoverForms? = nil) {
        _parts = State(initialValue: parts)
        _selectedBand = State(initialValue: band)
        _forms = State(initialValue: forms ?? PopoverForms())
    }

    var body: some View {
        VStack(spacing: 0) {
            DeviceHeader()
                .frame(width: Metric.width, height: Metric.header)
                .onAppear { if let requested = controller.previewPane { show(requested) } }
                .onChange(of: controller.paneRequests) { _, _ in
                    guard let requested = controller.paneRequest,
                          controller.isReady || !requested.needsDevice else { return }
                    show(requested)
                }
            VolumeControl()
                .frame(width: Metric.width, height: Metric.volume)
            ShellTabs(pane: $pane)
            ShellStrip()
            paneArea
            ShellBar()
        }
        .frame(width: Metric.width)
        .printed()
        .environment(\.inksDrained, !controller.eqEnabled || !controller.isReady)
        .environment(\.paneLink, PaneLink { target, part in open(target, part: part) })
        .environmentObject(forms.shell)
        .environmentObject(forms.slots)
        .environmentObject(forms.library)
        .environmentObject(forms.find)
        .environmentObject(forms.ai)
        .environmentObject(forms.device)
        .background(HostWindowReader(host: host))
        .onChange(of: editingBand, initial: true) { _, band in
            profileRules.editingNow = band != nil
        }
    }

    @ViewBuilder
    private var paneArea: some View {
        if metrics.paneHeight < Metric.pane {
            ScrollView { paneContent }
                .frame(height: metrics.paneHeight)
        } else {
            paneContent
        }
    }

    private var paneContent: some View {
        PaneHost(pane: pane, part: part(of: pane), selected: $selectedBand, editing: $editingBand)
            .frame(width: Metric.width, height: Metric.pane, alignment: .top)
            .clipped()
    }

    private func part(of pane: Pane) -> Binding<Int> {
        if pane == .equalizer { return $equalizerPart }
        return Binding(get: { parts[pane] ?? 0 }, set: { parts[pane] = $0 })
    }

    private func open(_ target: Pane, part number: Int) {
        if target == .importing {
            open(.presets, part: Self.findPart)
            return
        }
        part(of: target).wrappedValue = number
        pane = target
    }

    private func show(_ requested: Pane) {
        if requested == .importing {
            open(.presets, part: Self.findPart)
        } else {
            pane = requested
        }
    }
}

struct PaneHost: View {
    let pane: PopoverView.Pane
    @Binding var part: Int
    @Binding var selected: Int?
    @Binding var editing: Int?
    @EnvironmentObject private var controller: QudelixController

    var body: some View {
        switch pane {
        case .equalizer:
            if controller.isReady {
                EqualizerPane(part: $part, selected: $selected, editing: $editing)
            } else {
                DeviceAbsence()
            }
        case .presets:
            ScrollView { PresetsView(part: $part).padding(14) }
        case .importing:
            ScrollView { PresetsView(part: .constant(2)).padding(14) }
        case .tune:
            if controller.isReady {
                ScrollView { TuneView().padding(14) }
            } else {
                DeviceAbsence()
            }
        case .stage:
            ScrollView { StageView(part: $part).padding(14) }
        case .level:
            ScrollView { LevelView(part: $part).padding(14) }
        case .device:
            DevicePane(part: $part)
        }
    }
}

private final class HostWindowRef {
    weak var window: NSWindow?
}

private struct HostWindowReader: NSViewRepresentable {
    let host: HostWindowRef

    func makeNSView(context: Context) -> NSView {
        Anchor(host: host)
    }

    func updateNSView(_ view: NSView, context: Context) {}

    private final class Anchor: NSView {
        let host: HostWindowRef
        private var shown: AnyCancellable?

        init(host: HostWindowRef) {
            self.host = host
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { nil }

        override func viewDidMoveToWindow() {
            host.window = window
            shown = nil
            guard window != nil else { return }
            shown = NotificationCenter.default.publisher(for: NSPopover.didShowNotification)
                .receive(on: DispatchQueue.main)
                .sink { [weak self] note in
                    guard let self,
                          let popover = note.object as? NSPopover,
                          popover.contentViewController?.view.window === self.window
                    else { return }
                    self.dropTextFocus()
                }
            dropTextFocus()
        }

        private func dropTextFocus() {
            DispatchQueue.main.async { [weak self] in
                guard let window = self?.window, window.firstResponder is NSText else { return }
                window.makeFirstResponder(nil)
            }
        }
    }
}
