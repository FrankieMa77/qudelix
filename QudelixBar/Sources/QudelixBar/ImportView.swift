import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct ImportView: View {
    @EnvironmentObject var controller: QudelixController
    @EnvironmentObject var stageState: StageState

    @ObservedObject private var autoEq: AutoEqIndex
    @ObservedObject private var optimizer: AutoEqService

    @EnvironmentObject private var find: FindForm
    @State private var optimizedResults: [CorrectionCandidate] = []
    @State private var publishedResults: [CorrectionCandidate] = []

    init(autoEq: AutoEqIndex? = nil, optimizer: AutoEqService? = nil) {
        _autoEq = ObservedObject(wrappedValue: autoEq ?? AutoEqIndex.shared)
        _optimizer = ObservedObject(wrappedValue: optimizer ?? AutoEqService.shared)
    }

    private var limits: DeviceEQLimits { .qudelix(bandCount: controller.bandCount) }

    var body: some View {
        let editable = controller.eqControlsEnabled
        VStack(alignment: .leading, spacing: 8) {
            Segment("Correction source", selection: source,
                    items: [(FindForm.Mode.optimized, "Fit to my device"), (.published, "Published preset")],
                    height: 24)
                .help(find.mode == .optimized
                      ? "Ask AutoEq's optimizer for a correction that already fits this device"
                      : "Download AutoEq's published preset as-is")
            BlockField(title: "Search AutoEq", text: $autoEq.query, prompt: "e.g. HD 650", onSubmit: prepareActive)
            Group {
                if let candidate = find.chosen {
                    FindChosen(candidate: candidate, targets: optimizer.targets, cutoffHz: detectedCutoffHz,
                               editable: editable) { apply(candidate) }
                } else {
                    switch find.mode {
                    case .optimized: optimizedSection
                    case .published: publishedSection
                    }
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)
            files(editable: editable)
        }
        .frame(width: Metric.content)
        .frame(idealHeight: Self.idealHeight, maxHeight: Self.height)
        .frame(maxWidth: .infinity)
        .onAppear {
            #if DEBUG
            if let seed = controller.previewAutoEq {
                autoEq.seedForPreview(seed.entries, query: seed.query)
                optimizer.seedForPreview(seed.entries.map {
                    AutoEqModel(name: $0.title,
                                measurements: [AutoEqMeasurement(source: $0.source,
                                                                 form: "over-ear",
                                                                 rig: nil)])
                })
                refreshResults()
                return
            }
            #endif
            prepareActive()
            refreshResults()
        }
        .onChange(of: find.mode) { _, _ in prepareActive() }
        .onChange(of: autoEq.query) { _, _ in refreshResults() }
        .onChange(of: optimizer.models) { _, _ in refreshResults() }
        .onChange(of: autoEq.entries) { _, _ in refreshResults() }
        .onChange(of: optimizer.targets) { _, loaded in
            find.selectedTarget = AutoEqService.targetSelection(
                find.selectedTarget, pickedByUser: find.targetPickedByUser, in: loaded)
        }
    }

    private static let height: CGFloat = 460
    private static let idealHeight: CGFloat = 448

    private var source: Binding<FindForm.Mode> {
        Binding(get: { find.mode }, set: {
            find.chosen = nil
            find.mode = $0
        })
    }

    private func files(editable: Bool) -> some View {
        HStack(spacing: Metric.gap) {
            BlockButton("Import file\u{2026}", fills: true) { openFile() }
                .disabled(!editable)
                .help(controller.eqControlsHelp ?? "")
            BlockButton("Paste", fills: true) { pasteText() }
                .disabled(!editable)
                .help(controller.eqControlsHelp
                      ?? "Import a correction from text on the clipboard — the "
                      + "filter list as published sites print it. Nothing on "
                      + "the clipboard that looks like one, nothing happens.")
            BlockButton("Export", fills: true) { saveFile() }
                .disabled(!controller.isLinked)
        }
    }

    private func prepareActive() {
        activeSource.prepare()
    }

    private var activeSource: any CorrectionSource {
        find.mode == .optimized ? optimizer : autoEq
    }

    private func refreshResults() {
        let optimized = optimizer.search(autoEq.query)
        if optimized != optimizedResults { optimizedResults = optimized }
        let published = autoEq.search(autoEq.query)
        if published != publishedResults { publishedResults = published }
    }

    private var detectedCutoffHz: Double? {
        let kHz: Double
        switch stageState.qualityVerdict {
        case .lossy(let k), .lossyHigh(let k): kHz = k
        default: return nil
        }
        guard kHz.isFinite else { return nil }
        let hz = kHz * 1000
        guard hz >= CorrectionOptions.minCorrectionHz, hz < 20000 else { return nil }
        return hz
    }

    private var requestedCeilingHz: Double? {
        find.limitToSourceCutoff ? detectedCutoffHz : nil
    }

    @ViewBuilder
    private var optimizedSection: some View {
        switch optimizer.state {
        case .idle, .loading:
            FindBusy(words: "Loading \(optimizer.displayName)…")
        case .failed(let msg):
            FindFailure(words: "Couldn't load \(optimizer.displayName): \(msg)") { optimizer.prepare() }
        case .ready:
            candidateList(optimizedResults,
                          total: optimizer.models.count,
                          noun: "headphones")
        }
    }

    @ViewBuilder
    private var publishedSection: some View {
        switch autoEq.state {
        case .idle, .loading:
            FindBusy(words: "Loading \(autoEq.displayName)…")
        case .failed(let msg):
            FindFailure(words: "Couldn't load \(autoEq.displayName): \(msg)") { autoEq.loadIfNeeded() }
        case .ready:
            candidateList(publishedResults,
                          total: autoEq.entries.count,
                          noun: "presets")
        }
    }

    private func candidateList(_ results: [CorrectionCandidate],
                               total: Int, noun: String) -> some View {
        FindResults(results: results, total: total, noun: noun, query: autoEq.query) { find.chosen = $0 }
    }

    private func apply(_ candidate: CorrectionCandidate) {
        guard find.applyGate.begin(candidate.id) else { return }
        let source = activeSource
        let options = CorrectionOptions(bassBoostGain: find.bassBoost, tilt: find.tilt,
                                        target: find.selectedTarget,
                                        maxCorrectionHz: requestedCeilingHz).quantized()
        let form = find
        Task {
            defer { form.applyGate.finish(candidate.id) }
            do {
                let result = try await source.correction(for: candidate, shapedFor: limits,
                                                         options: options)
                if controller.apply(result.file, named: candidate.title) {
                    controller.landReference(ReferenceCurve(
                        file: result.file, source: source.displayName,
                        headphone: candidate.title, options: options))
                }
                var parts = [result.provenance]
                if let applied = controller.lastImportSummary { parts.append(applied) }
                parts.append(contentsOf: result.warnings)
                controller.lastImportSummary = parts.joined(separator: " · ")
                form.lastPreference = result.preference
            } catch {
                controller.lastImportSummary = AutoEqService.describe(error)
                form.lastPreference = nil
            }
            form.appliedID = candidate.id
            form.appliedSummary = controller.lastImportSummary
        }
    }

    private func pasteText() {
        find.lastPreference = nil
        guard let text = NSPasteboard.general.string(forType: .string),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            controller.lastImportSummary = "There is no text on the clipboard."
            return
        }
        controller.importText(text)
    }

    private func openFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.plainText, .text]
        panel.allowsOtherFileTypes = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.message = "Choose a parametric EQ file (AutoEq / Equalizer APO format)"
        AppDelegate.runFilePanel(panel) { [find] response in
            guard response == .OK, let url = panel.url else { return }
            find.lastPreference = nil
            controller.importFile(at: url)
        }
    }

    private func saveFile() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = "QudelixEQ.txt"
        panel.message = "Save the current EQ"
        AppDelegate.runFilePanel(panel) { response in
            guard response == .OK, let url = panel.url else { return }
            controller.exportFile(to: url)
        }
    }
}

struct ImportApplyGate: Equatable {
    private(set) var applying: String?

    var isBusy: Bool { applying != nil }

    func isApplying(_ id: String) -> Bool { applying == id }

    mutating func begin(_ id: String) -> Bool {
        guard applying == nil else { return false }
        applying = id
        return true
    }

    mutating func finish(_ id: String) {
        guard applying == id else { return }
        applying = nil
    }
}
