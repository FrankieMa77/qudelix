import SwiftUI

@MainActor
final class ShellForm: ObservableObject {
    @Published var messageOpen = false
}
