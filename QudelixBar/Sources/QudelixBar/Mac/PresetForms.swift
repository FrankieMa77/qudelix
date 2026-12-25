import SwiftUI

@MainActor
final class SlotForm: ObservableObject {
    @Published var renaming: Int?
    @Published var draft = ""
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
