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

    init(autoEq: AutoEqIndex? = nil, optimizer: AutoEqService? = nil) {
        self.autoEq = autoEq ?? .shared
        self.optimizer = optimizer ?? .shared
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
}
