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
    @EnvironmentObject private var library: PresetLibrary
    @EnvironmentObject private var studio: AIPresetStudio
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
        .background(HostWindowReader(host: host, opening: NSPopover.didShowNotification))
        .onAppear {
            forms.ai.watch(studio, library: library, controller: controller)
            forms.slots.watch(controller)
        }
        .onChange(of: editingBand, initial: true) { _, band in
            profileRules.editingNow = band != nil
        }
    }

    @ViewBuilder
    private var paneArea: some View {
        if metrics.paneHeight < Metric.pane {
            ListScroll { paneContent }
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
            PresetsView(part: $part)
        case .importing:
            PresetsView(part: .constant(2))
        case .tune:
            if controller.isReady {
                ListScroll(inset: -6) { TuneView() }
            } else {
                DeviceAbsence()
            }
        case .stage:
            ListScroll(inset: -6) { StageView(part: $part) }
        case .level:
            ListScroll(inset: -6) { LevelView(part: $part) }
        case .device:
            DevicePane(part: $part)
        }
    }
}
