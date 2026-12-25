import SwiftUI

@MainActor
final class DeviceForm: ObservableObject {
    @Published var updateResult: UpdateCheck.Result?
    @Published var checking = false
    @Published var logOpen = false
    var pinnedLines: [String]?
}
