import SwiftUI

@MainActor
final class ShellForm: ObservableObject {
    @Published var messageOpen = false { didSet { if !messageOpen { pending = nil } } }
    @Published var pending: AutoEqEntry?
    var announced: String?
}
