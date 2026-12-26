import SwiftUI

struct DevicePane: View {
    @Binding var part: Int
    @EnvironmentObject private var controller: QudelixController

    var body: some View {
        VStack(spacing: 8) {
            Segment("Device", selection: $part,
                    items: [(0, "On the 5K"), (1, "Battery"), (2, "This app")])
                .padding(.horizontal, Metric.margin)
                .padding(.top, 12)
            section
        }
    }

    @ViewBuilder
    private var section: some View {
        switch part {
        case 1:
            BatteryHistoryView()
                .padding(.horizontal, Metric.margin)
        case 2:
            ListScroll(inset: -6) {
                VStack(alignment: .leading, spacing: 10) {
                    AboutView()
                    DiagnosticsView()
                }
                .padding(.horizontal, Metric.margin)
                .padding(.bottom, 12)
            }
        default:
            if controller.isReady {
                ListScroll(inset: -6) {
                    DeviceSettingsView()
                        .padding(.horizontal, Metric.margin)
                        .padding(.bottom, 8)
                }
            } else {
                DeviceAbsence()
            }
        }
    }
}
