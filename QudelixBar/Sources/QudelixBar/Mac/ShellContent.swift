import SwiftUI

extension QudelixController {
    var isLinked: Bool {
        if case .connected = connection { return true }
        return false
    }

    var isReady: Bool {
        if case .unsupported = compatibility { return false }
        return isLinked
    }
}

struct DeviceAbsence: View {
    @EnvironmentObject private var controller: QudelixController

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if case .unsupported(let title, let detail) = controller.compatibility, controller.isLinked {
                EmptyState(headline: title, message: detail)
                note("No settings have been changed.")
                if let firmware = controller.firmwareVersion {
                    note("Reported firmware \(firmware)")
                }
            } else {
                EmptyState(headline: "No Qudelix 5K found",
                           message: "Connect the 5K by USB, or switch it on nearby for Bluetooth. "
                               + "It will appear here automatically.")
            }
        }
        .padding(.leading, Metric.margin)
        .padding(.top, 28)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func note(_ text: String) -> some View {
        Text(verbatim: text)
            .font(Face.caption)
            .foregroundStyle(Tone.secondary)
    }
}
