import AppKit
import SwiftUI

struct ShellBar: View {
    @EnvironmentObject private var controller: QudelixController

    var body: some View {
        let state = controller.isLinked ? "Connected" : "Waiting for device"
        HStack(spacing: 8) {
            StateSquare(isOn: controller.isLinked)
            Text(verbatim: state.uppercased())
                .font(Face.label)
                .foregroundStyle(Tone.secondary)
                .accessibilityLabel(Text(verbatim: state))
            Spacer(minLength: 8)
            Menu {
                Button("Quit \(AboutView.appName)") { NSApp.terminate(nil) }
            } label: {
                Image(systemName: "gearshape")
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
                    .accessibilityLabel("Settings")
            }
            .menuStyle(.button)
            .buttonStyle(FlatButtonStyle())
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .padding(.horizontal, Metric.margin)
        .frame(width: Metric.width, height: Metric.bar)
        .overlay(alignment: .top) { Rectangle().fill(Tone.rule).frame(height: 1) }
    }
}
