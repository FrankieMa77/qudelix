import Combine
import SwiftUI

@MainActor
final class SlotForm: ObservableObject {
    @Published var renaming: Int?
    @Published var draft = ""

    private var watches: Set<AnyCancellable> = []

    func watch(_ controller: QudelixController) {
        watches = []
        controller.$eqGroup
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] _ in
                MainActor.assumeIsolated { self?.dropRename() }
            }
            .store(in: &watches)
        controller.$connection
            .dropFirst()
            .filter { $0 == .disconnected }
            .sink { [weak self] _ in
                MainActor.assumeIsolated { self?.dropRename() }
            }
            .store(in: &watches)
    }

    private func dropRename() {
        renaming = nil
        draft = ""
    }
}

@MainActor
final class LibraryForm: ObservableObject {
    @Published var renaming: UUID?
    @Published var renameDraft = ""
    @Published var saving = false
    @Published var draftName = ""
    @Published var draftBound = false
    @Published var showOthers = false
}
