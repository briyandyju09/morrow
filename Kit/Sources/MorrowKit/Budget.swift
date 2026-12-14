import Foundation

public enum Purpose: String, Codable, CaseIterable {
    case daily, topics, cutin, interests
    public var share: Double {
        switch self { case .daily: return 0.45; case .topics: return 0.30; case .cutin: return 0.15; case .interests: return 0.10 }
    }
    public var label: String {
        switch self { case .daily: return "Daily show"; case .topics: return "Topic shows"; case .cutin: return "Cut-ins"
        case .interests: return "Interests" }
    }
}

public struct SpendEntry: Codable, Hashable {
    public var ts: Date
    public var day: String          // UTC day: Hack Club AI's limit resets at midnight UTC (04:00 in Dubai)
    public var purpose: Purpose
    public var usd: Double
    public var what: String
}

public struct BudgetExceeded: Error, LocalizedError {
    public var errorDescription: String? {
        "That's today's Hack Club AI budget used up. It resets at midnight UTC (4am in Dubai)."
    }
}

/// The $1/day meter. Every Morrow request is something you started (opening the app, tapping play, cutting in),
/// so nothing is refused until the cap. The shares decide when to switch to the cheaper model and shorter
/// episodes, so one hungry purpose can't eat everyone's lunch.
public final class Budget {
    public private(set) var entries: [SpendEntry]
    public var cap: Double
    private let lock = NSLock()
    private let persist: ([SpendEntry]) -> Void
    private let now: () -> Date

    public init(cap: Double, entries: [SpendEntry] = [], now: @escaping () -> Date = Date.init,
                persist: @escaping ([SpendEntry]) -> Void = { _ in }) {
        self.cap = cap; self.entries = entries; self.now = now; self.persist = persist
    }

    public convenience init(store: Store, cap: Double) {
        self.init(cap: cap, entries: store.load([SpendEntry].self, "spend.json") ?? [],
                  persist: { [weak store] in store?.save($0, "spend.json") })
    }

    public func spentToday(_ p: Purpose? = nil) -> Double {
        lock.lock(); defer { lock.unlock() }
        let day = Day.utc(now())
        return entries.filter { $0.day == day && (p == nil || $0.purpose == p) }.reduce(0) { $0 + $1.usd }
    }

    public var left: Double { max(0, cap - spentToday()) }

    public func canSpend(_ estimate: Double) -> Bool { spentToday() + estimate <= cap }

    public func check(_ estimate: Double) throws {
        if !canSpend(estimate) { throw BudgetExceeded() }
    }

    /// Over its share, or the day is mostly spent: use the cheap model and make it shorter.
    public func frugal(_ p: Purpose) -> Bool {
        spentToday(p) > p.share * cap || spentToday() > 0.7 * cap
    }

    /// Multiplier for episode length as money runs low.
    public func lengthFactor() -> Double {
        let f = spentToday() / max(cap, 0.01)
        return f > 0.85 ? 0.5 : f > 0.7 ? 0.7 : 1
    }

    public func record(_ p: Purpose, _ usd: Double, what: String) {
        lock.lock()
        entries.append(SpendEntry(ts: now(), day: Day.utc(now()), purpose: p, usd: max(0, usd), what: what))
        let cutoff = now().addingTimeInterval(-31 * 86400)
        entries.removeAll { $0.ts < cutoff }
        let snapshot = entries
        lock.unlock()
        persist(snapshot)
    }

    public func history(days: Int = 14) -> [(day: String, usd: Double)] {
        lock.lock(); defer { lock.unlock() }
        var by: [String: Double] = [:]
        for e in entries { by[e.day, default: 0] += e.usd }
        return by.sorted { $0.key > $1.key }.prefix(days).map { ($0.key, $0.value) }
    }
}
