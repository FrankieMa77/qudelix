import Combine
import SwiftUI

@MainActor
final class FindForm: ObservableObject {
    enum Mode { case optimized, published }

    let autoEq: AutoEqIndex
    let optimizer: AutoEqService
    @Published var mode = Mode.optimized
    @Published var chosen: CorrectionCandidate?
    @Published var bassBoost: Double = 0
    @Published var tilt: Double = 0
    @Published var selectedTarget: String?
    @Published var targetPickedByUser = false
    @Published var limitToSourceCutoff = false
    @Published var adjustOpen = false
    @Published var applyGate = ImportApplyGate()
    @Published var lastPreference: PreferenceScore.Reading?
    @Published var appliedID: String?
    @Published var appliedSummary: String?

    private var searches: AnyCancellable?

    init(autoEq: AutoEqIndex? = nil, optimizer: AutoEqService? = nil) {
        self.autoEq = autoEq ?? .shared
        self.optimizer = optimizer ?? .shared
        searches = self.autoEq.$query.removeDuplicates().dropFirst().sink { [weak self] _ in
            guard let self, self.chosen != nil else { return }
            self.chosen = nil
        }
    }
}

@MainActor
final class AIForm: ObservableObject {
    @Published var kind = AIPresetKind.correction
    @Published var note = ""
    @Published var enteringKey = false
    @Published var refreshResearch = false
    @Published var slotChoice: Int?
    @Published var providerOpen: Bool?

    private var watches: Set<AnyCancellable> = []

    func watch(_ studio: AIPresetStudio, library: PresetLibrary, controller: QudelixController) {
        watches = []
        library.$headphoneName
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self, weak studio] name in
                MainActor.assumeIsolated {
                    self?.drop(studio)
                    studio?.refreshDossierInfo(for: name)
                }
            }
            .store(in: &watches)
        controller.$eqGroup
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self, weak studio] _ in
                MainActor.assumeIsolated { self?.drop(studio) }
            }
            .store(in: &watches)
    }

    private func drop(_ studio: AIPresetStudio?) {
        refreshResearch = false
        slotChoice = nil
        studio?.cancel()
        studio?.clearDraft()
    }
}
