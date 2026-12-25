import SwiftUI

@MainActor
final class StageReadings: ObservableObject {
    struct Values: Equatable {
        var balance: BalanceFeatures?
        var currentLevelDb: Double?
        var exposureDays: [DayExposure] = []
        var sourceCorrelation: Double?
        var limiterGainReductionDb: Double = 0
        var loudnessShelfDb: Double = 0
        var bassGuardBoostDb: Double = 0
        var bassGuardCeilingDb: Double = 0
        var bassGuardGainReductionDb: Double = 0
        var earLevel: EarLevelEstimate = .unavailable
        var earLevelAverageDb: Double?
        var earAnchor: EarVolumeAnchor?
    }

    @Published var values = Values()
}

struct Live<Content: View>: View {
    @ObservedObject var readings: StageReadings
    @ViewBuilder let content: (StageReadings.Values) -> Content

    var body: some View { content(readings.values) }
}
