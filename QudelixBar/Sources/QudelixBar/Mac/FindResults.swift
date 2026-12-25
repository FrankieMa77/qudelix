import SwiftUI

struct FindBusy: View {
    let words: String

    var body: some View {
        HStack(spacing: Metric.gap) {
            BusyMark()
            Text(verbatim: words)
                .font(Face.caption)
                .foregroundStyle(Tone.secondary)
            Spacer(minLength: 0)
        }
    }
}

struct FindFailure: View {
    let words: String
    let retry: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: words)
                .font(Face.body)
                .foregroundStyle(Tone.sealText)
                .fixedSize(horizontal: false, vertical: true)
            BlockButton("Retry", action: retry)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct FindResults: View {
    let results: [CorrectionCandidate]
    let total: Int
    let noun: String
    let query: String
    let pick: (CorrectionCandidate) -> Void

    private static let inset: CGFloat = 8

    var body: some View {
        if query.trimmingCharacters(in: .whitespaces).isEmpty {
            note(Text("\(total) \(noun) available. Start typing to search."))
        } else if results.isEmpty {
            note(Text("No match for “\(query)”."))
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(results.prefix(AutoEqIndex.displayLimit)) { candidate in
                        row(candidate)
                    }
                    if results.count > AutoEqIndex.displayLimit {
                        note(Text("+\(results.count - AutoEqIndex.displayLimit) more — keep typing to narrow it down"))
                            .padding(.horizontal, Self.inset)
                            .padding(.top, 8)
                    }
                }
            }
            .padding(.horizontal, -Self.inset)
        }
    }

    private func note(_ text: Text) -> some View {
        text
            .font(Face.caption)
            .foregroundStyle(Tone.muted)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func row(_ candidate: CorrectionCandidate) -> some View {
        Button {
            pick(candidate)
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: candidate.title)
                    .font(Face.body.weight(.semibold))
                    .foregroundStyle(Tone.text)
                Text(verbatim: candidate.detail)
                    .font(Face.note)
                    .foregroundStyle(Tone.muted)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Self.inset)
            .frame(height: 44)
            .overlay(alignment: .bottom) {
                Rectangle().fill(Tone.rule).frame(height: 1).padding(.horizontal, Self.inset)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: candidate.title))
            .accessibilityValue(Text(verbatim: candidate.detail))
        }
        .buttonStyle(RowButtonStyle())
    }
}
