import SwiftUI

@MainActor
final class ShellForm: ObservableObject {
    @Published var messageOpen = false
    var announced: String?
}
