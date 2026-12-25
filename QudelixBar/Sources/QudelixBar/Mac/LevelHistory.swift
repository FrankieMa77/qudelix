import SwiftUI

struct LevelHistory: View {
    @Binding var part: Int
    @EnvironmentObject private var stageState: StageState
    @State private var confirmingDelete = false

    private static let offText = "Nothing is recorded while this is off. Tracking reads the Mac's output level only — it "
        + "never touches the audio path."
    private static let meteringText = "Metering rides the Soundstage engine while it runs."

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Live(readings: stageState.readings) { numbers($0.exposureDays) }
            Live(readings: stageState.readings) { days($0.exposureDays) }
        }
        .confirmationDialog(Text(LevelView.historyDeleteTitle), isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { stageState.clearExposureHistory() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(LevelView.historyDeleteMessage)
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text(verbatim: "LISTENING TODAY").font(Face.label).foregroundStyle(Tone.muted).fixedSize()
                .accessibilityLabel(Text("Listening today"))
                .accessibilityAddTraits(.isHeader)
            Rectangle().fill(Tone.rule).frame(height: 1)
            SmallSwitch(title: "TRACK", spoken: "Track listening levels",
                        isOn: Binding(get: { stageState.levelTracking }, set: { stageState.setLevelTracking($0) }), height: 20)
                .fixedSize()
                .help(stageState.stage.enabled ? Self.offText + " " + Self.meteringText : Self.offText)
        }
        .frame(height: 18)
    }

    private func sentence(_ text: String) -> some View {
        Text(verbatim: text)
            .font(Face.note)
            .foregroundStyle(Tone.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func numbers(_ exposureDays: [DayExposure]) -> some View {
        let key = StageState.dayKey()
        let today = exposureDays.first { $0.day == key && $0.audibleSeconds > 0 }
        let paused = "Paused — nothing new is being added."
        return HStack(spacing: 0) {
            if let today {
                HStack(spacing: 28) {
                    stat("Listened", LevelView.duration(today.audibleSeconds))
                    stat("Loud", LevelView.duration(today.loudSeconds), heavy: today.loudSeconds > 3600)
                    stat("Average", average(today))
                }
                if !stageState.levelTracking {
                    Spacer(minLength: 12)
                    sentence(paused)
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 120, alignment: .trailing)
                }
            } else if !stageState.levelTracking {
                sentence(exposureDays.isEmpty ? Self.offText : paused)
            } else {
                sentence("Nothing listened to today yet.")
            }
        }
        .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
    }

    private func average(_ day: DayExposure) -> String {
        guard day.energySum > 0 else { return "–" }
        return Num.plain(10 * log10(day.energySum / max(day.audibleSeconds, 1)), 0) + " dBFS"
    }

    private func stat(_ label: String, _ value: String, heavy: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: label.uppercased()).font(Face.label).foregroundStyle(Tone.muted)
            HStack(spacing: 6) {
                if heavy { Rectangle().fill(Tone.text).frame(width: 9, height: 9) }
                Text(verbatim: value).font(Face.value)
            }
        }
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: label))
        .accessibilityValue(Text(verbatim: heavy ? "\(value), a lot" : value))
    }

    @ViewBuilder private func days(_ exposureDays: [DayExposure]) -> some View {
        if !exposureDays.isEmpty {
            let key = StageState.dayKey()
            let history = Array(exposureDays.filter { $0.day != key }.suffix(7).reversed())
            let title = history.isEmpty ? "Listening history"
                : "Previous \(history.count) day\(history.count == 1 ? "" : "s")"
            Fold(title: title, isOpen: Binding(get: { part == 1 }, set: { part = $0 ? 1 : 0 })) {
                content(history, longest: max(exposureDays.map(\.audibleSeconds).max() ?? 1, 1))
            }
            .background { if part == 1 { RevealOnOpen() } }
        }
    }

    private func content(_ history: [DayExposure], longest: Double) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(history, id: \.day) { row($0, longest: longest) }
            if !history.isEmpty {
                HStack(spacing: 14) {
                    swatch("Loud", Tone.text)
                    swatch("Listened", Tone.edge)
                }
                .padding(.leading, 62)
                .frame(height: 20)
            }
            sentence("Recorded as digital signal level (dBFS), not as sound pressure — the estimate above is the closest "
                     + "this app gets to that.")
                .padding(.top, 4)
            BlockButton("Delete", height: 22) { confirmingDelete = true }
                .help("Deletes every day recorded so far, from disk too.")
                .padding(.top, 8)
        }
    }

    private func swatch(_ name: String, _ tone: Tone) -> some View {
        HStack(spacing: 6) {
            Rectangle().fill(tone).frame(width: 9, height: 9).accessibilityHidden(true)
            Text(verbatim: name.uppercased()).font(Face.data).foregroundStyle(Tone.muted)
        }
    }

    private func row(_ day: DayExposure, longest: Double) -> some View {
        let listened = LevelView.duration(day.audibleSeconds)
        return HStack(spacing: 10) {
            Text(verbatim: LevelView.shortDate(day.day)).font(Face.data).foregroundStyle(Tone.secondary)
                .frame(width: 52, alignment: .leading)
            DayBar(listened: day.audibleSeconds / longest, loud: day.loudSeconds / longest)
            Text(verbatim: listened).font(Face.data).frame(width: 60, alignment: .trailing)
        }
        .lineLimit(1)
        .frame(height: 18)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: LevelView.shortDate(day.day)))
        .accessibilityValue(Text(verbatim: "\(listened), \(LevelView.duration(day.loudSeconds)) loud"))
    }
}

private struct DayBar: View {
    let listened: Double
    let loud: Double

    var body: some View {
        Canvas { context, size in
            func width(_ share: Double) -> CGFloat {
                share.isFinite && share > 0 ? max(size.width * CGFloat(min(share, 1)), 2) : 0
            }
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .style(Tone.raised))
            context.fill(Path(CGRect(x: 0, y: 0, width: width(listened), height: size.height)), with: .style(Tone.edge))
            context.fill(Path(CGRect(x: 0, y: 0, width: width(loud), height: size.height)), with: .style(Tone.text))
        }
        .frame(height: 8)
        .accessibilityHidden(true)
    }
}
