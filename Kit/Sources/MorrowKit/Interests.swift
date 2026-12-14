import Foundation

/// What you're into, from three places: your messages and work, how you listen, and the list you edit.
/// Scores decay so last month's obsession fades unless it keeps coming up.
public enum Interests {
    public enum Signal {
        case mentioned(term: String, count: Int)   // from the week's messages
        case finished(term: String)                 // listened to the end
        case skipped(term: String)                  // skipped a chapter or episode about it
        case replayed(term: String)
        case moreLikeThis(term: String)
        case followedPodcast(term: String)
    }

    public static func apply(_ signals: [Signal], to list: [Interest], now: Date = Date()) -> [Interest] {
        var by = Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        // Fade a little every time (half-life of roughly three weeks of daily updates).
        for k in by.keys where by[k]?.pinned == false { by[k]?.score *= 0.97 }
        for s in signals {
            let (term, delta, mentions): (String, Double, Int)
            switch s {
            case .mentioned(let t, let n): (term, delta, mentions) = (t, min(Double(n), 6) * 1.0, n)
            case .finished(let t): (term, delta, mentions) = (t, 1.5, 0)
            case .skipped(let t): (term, delta, mentions) = (t, -1.5, 0)
            case .replayed(let t): (term, delta, mentions) = (t, 1.0, 0)
            case .moreLikeThis(let t): (term, delta, mentions) = (t, 4, 0)
            case .followedPodcast(let t): (term, delta, mentions) = (t, 3, 0)
            }
            let key = Interest.normalize(term)
            guard !key.isEmpty, key.count <= 60 else { continue }
            var i = by[key] ?? Interest(term: term.trimmingCharacters(in: .whitespacesAndNewlines))
            i.score = max(-5, i.score + delta)
            i.mentions += mentions
            if delta > 0 { i.lastSeen = now }
            by[key] = i
        }
        return by.values.filter { $0.pinned || $0.score > 0.2 || $0.dismissed }.sorted { $0.score > $1.score }
    }

    /// Your edited list always counts, at the top.
    public static func syncPinned(_ list: [Interest], terms: [String]) -> [Interest] {
        var by = Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let want = Set(terms.map(Interest.normalize))
        for k in by.keys { by[k]?.pinned = want.contains(k) }
        for t in terms where by[Interest.normalize(t)] == nil { by[Interest.normalize(t)] = Interest(term: t, score: 5, pinned: true) }
        return Array(by.values).sorted { ($0.pinned ? 100 : 0) + $0.score > ($1.pinned ? 100 : 0) + $1.score }
    }

    /// Topics for the "Your topics" segment.
    public static func top(_ list: [Interest], _ n: Int = 4) -> [String] {
        list.filter { !$0.dismissed && ($0.pinned || $0.score > 1) }
            .sorted { ($0.pinned ? 2 : 0) + $0.score > ($1.pinned ? 2 : 0) + $1.score }.prefix(n).map(\.term)
    }

    /// "E-ink displays came up 3 times. Make it a show?" The strongest topic from your week that isn't a show yet.
    public static func suggestion(_ list: [Interest], shows: [Show], now: Date = Date()) -> Interest? {
        let taken = Set(shows.map { Interest.normalize($0.topic) } + shows.map { Interest.normalize($0.name) })
        return list.filter { !$0.dismissed && !taken.contains($0.id) && $0.mentions >= 3
                             && now.timeIntervalSince($0.lastSeen) < 8 * 86400 }
            .max { $0.mentions + Int($0.score) < $1.mentions + Int($1.score) }
    }
}
