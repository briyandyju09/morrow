import Foundation

/// Everything the daily show could talk about, gathered fresh when you open the app.
public struct Brief {
    public var name = ""
    public var date = Date()
    public var timeZone = TimeZone.current
    public var weather: String?
    public var calendar: [Item] = []
    public var reminders: [Item] = []
    public var mail: [Item] = []
    public var waiting: [Item] = []
    public var slack: [Item] = []
    public var github: [Item] = []
    public var intercom: [Item] = []
    public var study: [Item] = []
    public var news: [Story] = []
    public var topicNews: [Story] = []
    public var topics: [String] = []
    public var failed: [String] = []

    public init() {}

    /// How much is going on: the daily show's length follows this.
    public var weight: Int {
        calendar.count + reminders.count + min(mail.count, 8) + waiting.count + min(slack.count, 8) + github.count
            + intercom.count * 2 + study.count + min(news.count, 6) / 2 + min(topicNews.count, 4) / 2
    }

    public var dateLine: String { format("EEEE d MMMM") }

    func format(_ f: String, _ d: Date? = nil) -> String {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_GB"); df.timeZone = timeZone; df.dateFormat = f
        return df.string(from: d ?? date)
    }

    func when(_ d: Date?) -> String {
        guard let d else { return "" }
        let mins = Int(date.timeIntervalSince(d) / 60)
        if mins >= 0 && mins < 60 { return "\(max(mins, 1))m ago" }
        if mins >= 60 && mins < 24 * 60 { return "\(mins / 60)h ago" }
        if mins < 0 {
            let cal = Calendar(identifier: .gregorian)
            var c = cal; c.timeZone = timeZone
            return c.isDate(d, inSameDayAs: date) ? "today \(format("HH:mm", d))" : format("EEE HH:mm", d)
        }
        return format("EEE d MMM", d)
    }

    func list(_ items: [Item], max: Int) -> String {
        items.prefix(max).map { i in
            var s = "- [\(i.source)\(i.kind.isEmpty ? "" : " \(i.kind)")]"
            if !i.who.isEmpty { s += " \(i.who):" }
            s += " \(i.title)"
            if !i.detail.isEmpty { s += " — \(i.detail)" }
            let w = when(i.when)
            if !w.isEmpty { s += " (\(w))" }
            return s
        }.joined(separator: "\n") + (items.count > max ? "\n- …and \(items.count - max) more" : "")
    }

    func stories(_ s: [Story], max: Int, chars: Int) -> String {
        s.prefix(max).enumerated().map { i, st in
            "[\(i + 1)] (\(st.topic)) \(st.title)\n\(String(st.text.prefix(chars)))"
        }.joined(separator: "\n\n")
    }

    /// The material, as the producer and writers see it.
    public func text(segments: Set<String>) -> String {
        var parts: [String] = ["TODAY: \(dateLine), it's \(format("HH:mm")) where \(name.isEmpty ? "the listener" : name) is."]
        if segments.contains(DailySegment.yourDay.rawValue) {
            if let weather { parts.append("WEATHER: \(weather)") }
            if !calendar.isEmpty { parts.append("CALENDAR (today and tomorrow morning):\n" + list(calendar, max: 12)) }
            if !reminders.isEmpty { parts.append("REMINDERS due:\n" + list(reminders, max: 10)) }
        }
        if segments.contains(DailySegment.needsYou.rawValue) {
            if !intercom.isEmpty { parts.append("HCB SUPPORT TICKETS waiting on a reply:\n" + list(intercom, max: 8)) }
            if !slack.isEmpty { parts.append("SLACK (DMs, mentions, watched channels):\n" + list(slack, max: 14)) }
            if !mail.isEmpty { parts.append("EMAIL (last 24h, 4 inboxes):\n" + list(mail, max: 18)) }
            if !github.isEmpty { parts.append("GITHUB:\n" + list(github, max: 10)) }
            if !waiting.isEmpty { parts.append("WAITING ON (asked, no reply yet):\n" + list(waiting, max: 8)) }
        }
        if segments.contains(DailySegment.study.rawValue) {
            parts.append(study.isEmpty ? "STUDY: nothing school-related on the calendar or reminders."
                         : "STUDY (deadlines, tests, classes):\n" + list(study, max: 8))
        }
        if segments.contains(DailySegment.news.rawValue), !news.isEmpty {
            parts.append("NEWS (pick the best, be accurate):\n" + stories(news, max: 14, chars: 500))
        }
        if segments.contains(DailySegment.yourTopics.rawValue) {
            if !topics.isEmpty { parts.append("THEIR INTERESTS: " + topics.joined(separator: ", ")) }
            if !topicNews.isEmpty { parts.append("NEW IN THEIR TOPICS:\n" + stories(topicNews, max: 8, chars: 450)) }
        }
        if !failed.isEmpty {
            parts.append("COULDN'T READ today (mention lightly once, maybe as a joke): " + failed.joined(separator: ", "))
        }
        return parts.joined(separator: "\n\n")
    }

    /// Short notes for the week log ("From your week" counts topics in these).
    public var weekNotes: [WeekNote] {
        let now = date
        return (mail.map { ("gmail", $0.title + " — " + String($0.detail.prefix(140))) }
                + slack.map { ("slack", String($0.title.prefix(180))) }
                + github.map { ("github", $0.title) }
                + intercom.map { ("intercom", $0.title) }
                + calendar.map { ("calendar", $0.title) })
            .map { WeekNote(day: now, source: $0.0, text: $0.1) }
    }

    public var newsSources: [SourceLink] { (news + topicNews).map { SourceLink(title: $0.title, url: $0.url) } }
}
