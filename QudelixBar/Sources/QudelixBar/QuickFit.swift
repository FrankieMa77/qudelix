import Foundation

enum QuickFitPlan: Equatable {
    case fit(AutoEqEntry)
    case choose(query: String, note: String)

    @MainActor
    static func decide(name: String, entries: [AutoEqEntry]) -> QuickFitPlan {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let needle = HeadphoneSuggestions.normalized(trimmed)
        guard needle.count >= HeadphoneSuggestions.minNeedleLength else {
            return .choose(query: trimmed,
                           note: "Search for your headphones to fit a correction \u{2014} "
                               + "the name isn't set or is too short to match.")
        }
        let key = HeadphoneSuggestions.modelKey(trimmed)
        let exact = entries.filter { HeadphoneSuggestions.modelKey($0.title) == key }
        if let best = exact.min(by: {
            (HeadphoneSuggestions.sourceRank($0.source), $0.title, $0.path)
                < (HeadphoneSuggestions.sourceRank($1.source), $1.title, $1.path)
        }) {
            return .fit(best)
        }
        let shown = SafeText.scrubbed(trimmed, limit: 48)
        let typed = HeadphoneSuggestions.typedModel(trimmed)
        let direct = rankByTitle(entries, query: typed) { $0.title }
        if Set(direct.map { HeadphoneSuggestions.modelKey($0.title) }).count > 1 {
            return .choose(query: typed,
                           note: "More than one measurement matches \(shown) \u{2014} pick the right one.")
        }
        let unsure = "No exact match for \(shown) \u{2014} pick yours if it is listed."
        if !rankByModel(entries, query: typed, title: { $0.title }).isEmpty {
            return .choose(query: typed, note: unsure)
        }
        if let closest = HeadphoneSuggestions.matches(for: trimmed, in: entries).first {
            return .choose(query: closest.title, note: unsure)
        }
        if let related = HeadphoneSuggestions.relatives(for: trimmed, in: entries) {
            return .choose(query: related.family,
                           note: "No measurement for \(SafeText.scrubbed(trimmed, limit: 48)) "
                               + "\u{2014} showing the \(SafeText.scrubbed(related.family, limit: 48)) family.")
        }
        return .choose(query: trimmed,
                       note: "No measurement found for \(SafeText.scrubbed(trimmed, limit: 48)) "
                           + "\u{2014} try another spelling.")
    }
}
