import SwiftUI

struct DevicePane: View {
    @Binding var part: Int
    @EnvironmentObject private var controller: QudelixController

    var body: some View {
        VStack(spacing: 8) {
            Segment("Device section", selection: $part,
                    items: [(0, "On the 5K"), (1, "Battery"), (2, "This app")])
            ScrollView { section }
        }
        .padding(14)
    }

    @ViewBuilder
    private var section: some View {
        switch part {
        case 1:
            BatteryHistoryView()
        case 2:
            VStack(alignment: .leading, spacing: 10) {
                AboutView()
                DiagnosticsView()
            }
        default:
            if controller.isReady {
                VStack(alignment: .leading, spacing: 10) {
                    UsbAudioRow()
                    DeviceSettingsView()
                }
            } else {
                DeviceAbsence()
            }
        }
    }
}
