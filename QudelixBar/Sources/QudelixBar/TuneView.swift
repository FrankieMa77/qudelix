import SwiftUI

struct TuneView: View {
    @EnvironmentObject var controller: QudelixController
    @EnvironmentObject var stageState: StageState
    @EnvironmentObject var tuner: ABTuner
    @EnvironmentObject var tones: ToneTester
    @EnvironmentObject var blind: BlindTuner
    @EnvironmentObject var automation: EqAutomation

    enum Method: String, CaseIterable, Identifiable {
        case compare = "Compare"
        case shape = "Shape"
        case tones = "Tones"
        case check = "Blind"
        case trim = "Trim"
        var id: String { rawValue }

        static func opening(tones: ToneTester.Phase, tuner: ABTuner.Phase,
                            blind: BlindTuner.Phase, blindMode: BlindTuner.Mode,
                            stored: Method) -> Method {
            if tones != .idle { return .tones }
            if tuner != .idle { return .compare }
            if blind != .idle {
                switch blindMode {
                case .trim: return .trim
                case .bypass: return .check
                case .shape: return .shape
                }
            }
            return stored
        }
    }
    @AppStorage("tune.method") private var storedMethod = Method.compare.rawValue
    @State var method: Method = .compare
    @State private var saveGate = SlotSaveGate()

    struct SlotSaveRequest: Identifiable, Equatable {
        enum Source { case compare, shape }
        let slot: Int
        let source: Source
        var id: Int { slot }
    }

    struct SlotSaveGate {
        private(set) var pending: SlotSaveRequest?

        mutating func request(slot: Int, source: SlotSaveRequest.Source,
                              names: [Int: String]) -> SlotSaveRequest? {
            let request = SlotSaveRequest(slot: slot, source: source)
            guard names[slot] != nil else { return request }
            pending = request
            return nil
        }

        mutating func clear() { pending = nil }
    }

    static func commit(_ request: SlotSaveRequest, tuner: ABTuner, blind: BlindTuner,
                       controller: QudelixController) {
        switch request.source {
        case .compare: tuner.keepResult(controller)
        case .shape: blind.keepResult(controller)
        }
        controller.savePreset(request.slot)
    }

    func requestSave(slot: Int, source: SlotSaveRequest.Source) {
        guard let request = saveGate.request(slot: slot, source: source,
                                             names: controller.presetNames) else { return }
        Self.commit(request, tuner: tuner, blind: blind, controller: controller)
    }

    #if DEBUG
    static var previewToneBlocker: ToneTester.Blocker??
    #endif

    var toneBlocker: ToneTester.Blocker? {
        #if DEBUG
        if let preview = Self.previewToneBlocker { return preview }
        #endif
        return ToneTester.blocker(controller)
    }

    var body: some View {
        TuneFill {
            VStack(spacing: 0) {
                if tuner.phase == .idle && tones.phase == .idle && blind.phase == .idle {
                    Segment("Tuning method", selection: $method,
                            items: Method.allCases.map { ($0, $0.rawValue) })
                        .padding(.horizontal, Metric.margin)
                        .padding(.vertical, 10)
                }
                page
            }
        }
        .padding(-TuneView.hostInset)
        .onChange(of: tones.phase) { _, phase in
            stageState.engine.processor.setMuted(phase == .running)
        }
        .onAppear {
            if !controller.byEarSessionActive {
                tuner.abandon(controller)
                blind.abandon(controller)
                tones.abandon(controller)
            }
            method = Method.opening(
                tones: tones.phase, tuner: tuner.phase, blind: blind.phase,
                blindMode: blind.mode, stored: Method(rawValue: storedMethod) ?? .compare)
        }
        .onChange(of: method) { _, new in storedMethod = new.rawValue }
        .onChange(of: controller.byEarSessionActive) { _, active in
            guard !active else { return }
            tuner.abandon(controller)
            blind.abandon(controller)
            tones.abandon(controller)
        }
        .onDisappear {
            tuner.abandon(controller)
            blind.abandon(controller)
            tones.abandon(controller)
            stageState.engine.processor.setMuted(false)
            if tones.phase == .running { tones.stop(controller) }
        }
        .confirmationDialog(Text(PresetsView.overwriteTitle),
                            isPresented: Binding(
                                get: { saveGate.pending != nil },
                                set: { if !$0 { saveGate.clear() } }),
                            titleVisibility: .visible,
                            presenting: saveGate.pending) { request in
            Button(PresetsView.saveHereLabel, role: .destructive) {
                saveGate.clear()
                Self.commit(request, tuner: tuner, blind: blind, controller: controller)
            }
            Button("Cancel", role: .cancel) { saveGate.clear() }
        } message: { request in
            Text(verbatim: PresetsView.overwriteMessage(
                slot: request.slot, name: controller.presetNames[request.slot] ?? ""))
        }
    }

    static let hostInset: CGFloat = 14

    @ViewBuilder private var page: some View {
        switch method {
        case .compare:
            switch tuner.phase {
            case .idle:     compareStart
            case .running:  compareSession
            case .finished: compareResult
            }
        case .shape:
            switch blind.phase {
            case .idle:     shapeStart
            case .running:  blindSession
            case .finished: shapeResult
            }
        case .tones:
            switch tones.phase {
            case .idle:     toneStart
            case .running:  toneSession
            case .finished: toneResult
            }
        case .check:
            switch blind.phase {
            case .idle:     checkStart
            case .running:  blindSession
            case .finished: checkResult
            }
        case .trim:
            switch blind.phase {
            case .idle:     trimStart
            case .running:  blindSession
            case .finished: trimResult
            }
        }
    }

    static func sanityCheck(pairs: Int, guesses: Int) -> String {
        let repeated = pairs == 1
            ? "1 pair was the same setting twice"
            : "\(pairs) pairs were the same setting twice"
        return "Sanity check: " + repeated + "; you called a winner in \(guesses)."
    }
}
