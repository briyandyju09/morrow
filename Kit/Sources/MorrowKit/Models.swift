import Foundation

/// A voice on a show: one of the two hosts, or a show's recurring guest.
public struct CastMember: Codable, Hashable, Identifiable {
    public enum Role: String, Codable { case host, guest }
    public var id: String { key }
    public var key: String          // what the script uses: "juno", "ravi", "guest"
    public var name: String
    public var voiceID: String
    public var colorHex: String
    public var role: Role
    public var persona: String

    public init(key: String, name: String, voiceID: String, colorHex: String, role: Role, persona: String) {
        self.key = key; self.name = name; self.voiceID = voiceID; self.colorHex = colorHex; self.role = role
        self.persona = persona
    }

    public static let juno = CastMember(key: "juno", name: "Juno", voiceID: "cgSgspJ2msm6clMCkdW9", colorHex: "E8452C",
                                        role: .host, persona: "Warm, quick, a little chaotic. Lifts things, cracks first, "
                                            + "starts the bits. Calls the listener by name now and then.")
    public static let ravi = CastMember(key: "ravi", name: "Ravi", voiceID: "cjVigY5qzO86Huf0OWal", colorHex: "2B3A8F",
                                        role: .host, persona: "Dry, deadpan, precise. The straight man who secretly "
                                            + "loves the bits. Short sentences. Rare, devastating roasts.")
}

public struct SourceLink: Codable, Hashable, Identifiable {
    public var id: String { url }
    public var title: String
    public var url: String
    public var site: String
    public init(title: String, url: String, site: String = "") {
        self.title = title; self.url = url
        self.site = site.isEmpty ? (URL(string: url)?.host ?? "").replacingOccurrences(of: "www.", with: "") : site
    }
}

/// One spoken line. `chunk`, `start` and `end` are filled in once it's recorded: times are within that chunk's file.
public struct Line: Codable, Hashable, Identifiable {
    public var id: Int
    public var speaker: String
    public var text: String
    public var chunk: Int?
    public var start: Double?
    public var end: Double?
    public init(id: Int, speaker: String, text: String, chunk: Int? = nil, start: Double? = nil, end: Double? = nil) {
        self.id = id; self.speaker = speaker; self.text = text; self.chunk = chunk; self.start = start; self.end = end
    }
}

/// One recorded audio file. Episodes play as a queue of chunks, in order.
public struct AudioChunk: Codable, Hashable {
    public var file: String         // relative to the store's audio folder
    public var duration: Double
    public var chapter: Int
    public init(file: String, duration: Double, chapter: Int) { self.file = file; self.duration = duration; self.chapter = chapter }
}

public enum Stage: String, Codable { case queued, writing, recording, ready, failed }

public struct Chapter: Codable, Hashable, Identifiable {
    public var id: Int
    public var key: String
    public var title: String
    public var teaser: String
    public var minutes: Double
    public var facts: [String]
    public var lines: [Line]
    public var stage: Stage
    public var error: String?
    public init(id: Int, key: String, title: String, teaser: String, minutes: Double, facts: [String] = [],
                lines: [Line] = [], stage: Stage = .queued, error: String? = nil) {
        self.id = id; self.key = key; self.title = title; self.teaser = teaser; self.minutes = minutes; self.facts = facts
        self.lines = lines; self.stage = stage; self.error = error
    }
}

public struct Episode: Codable, Hashable, Identifiable {
    public var id: String
    public var showID: String
    public var number: Int
    public var title: String
    public var subtitle: String
    public var created: Date
    public var day: String          // local yyyy-MM-dd
    public var chapters: [Chapter]
    public var chunks: [AudioChunk]
    public var sources: [SourceLink]
    public var notes: String
    public var cast: [CastMember]
    public var stage: Stage
    public var error: String?
    public var position: Double
    public var finished: Bool
    public var costUSD: Double
    public var characters: Int

    public init(id: String = UUID().uuidString, showID: String, number: Int, title: String, subtitle: String = "",
                created: Date = Date(), day: String, cast: [CastMember]) {
        self.id = id; self.showID = showID; self.number = number; self.title = title; self.subtitle = subtitle
        self.created = created; self.day = day; self.chapters = []; self.chunks = []; self.sources = []; self.notes = ""
        self.cast = cast; self.stage = .writing; self.error = nil; self.position = 0; self.finished = false
        self.costUSD = 0; self.characters = 0
    }

    /// Recorded length so far.
    public var duration: Double { chunks.reduce(0) { $0 + $1.duration } }
    /// What it will probably be once everything is recorded (for the "9 MIN" label while it's still being made).
    public var expectedDuration: Double {
        let recorded = Set(chunks.map(\.chapter))
        let pending = chapters.filter { !recorded.contains($0.id) && $0.stage != .failed }.reduce(0) { $0 + $1.minutes * 60 }
        return duration + pending
    }
    public var minutesLabel: String { "\(max(1, Int((stage == .ready ? duration : expectedDuration) / 60 + 0.5))) MIN" }

    /// Start time of each chunk on the episode's timeline.
    public var chunkOffsets: [Double] {
        var t = 0.0, out: [Double] = []
        for c in chunks { out.append(t); t += c.duration }
        return out
    }

    public func chapterStart(_ id: Int) -> Double? {
        guard let i = chunks.firstIndex(where: { $0.chapter == id }) else { return nil }
        return chunkOffsets[i]
    }

    public func chapterDuration(_ id: Int) -> Double {
        let d = chunks.filter { $0.chapter == id }.reduce(0) { $0 + $1.duration }
        return d > 0 ? d : (chapters.first { $0.id == id }?.minutes ?? 0) * 60
    }

    public var allLines: [Line] { chapters.flatMap(\.lines) }

    /// The line being spoken at a point on the timeline (nil before the first recorded line).
    public func line(at time: Double) -> Line? {
        let offsets = chunkOffsets
        var best: Line?
        for l in allLines {
            guard let c = l.chunk, c < offsets.count, let s = l.start else { continue }
            if offsets[c] + s <= time + 0.05 { best = l } else { break }
        }
        return best
    }

    public func chapter(at time: Double) -> Int? {
        let offsets = chunkOffsets
        guard let i = offsets.lastIndex(where: { $0 <= time + 0.01 }) else { return chapters.first?.id }
        return chunks[i].chapter
    }

    public func cast(for key: String) -> CastMember? { cast.first { $0.key == key } }
}

/// A Morrow show. The daily show is a Show too (isDaily), so episodes always belong to one.
public struct Show: Codable, Hashable, Identifiable {
    public var id: String
    public var name: String
    public var topic: String
    public var cadence: String       // a label: "Daily", "Weekly", "Fridays"
    public var minutes: Int
    public var colorHex: String
    public var inkHex: String
    public var letter: String
    public var guest: CastMember?
    public var tone: String
    public var pinned: Bool
    public var isDaily: Bool
    public var created: Date
    public var lastMade: Date?
    public var episodeCount: Int

    public init(id: String = UUID().uuidString, name: String, topic: String, cadence: String, minutes: Int,
                colorHex: String, inkHex: String, letter: String, guest: CastMember?, tone: String = "",
                pinned: Bool = true, isDaily: Bool = false, created: Date = Date()) {
        self.id = id; self.name = name; self.topic = topic; self.cadence = cadence; self.minutes = minutes
        self.colorHex = colorHex; self.inkHex = inkHex; self.letter = letter; self.guest = guest; self.tone = tone
        self.pinned = pinned; self.isDaily = isDaily; self.created = created; self.lastMade = nil; self.episodeCount = 0
    }

    public static let dailyID = "daily"
    public static let daily = Show(id: dailyID, name: "Your Morning", topic: "your day", cadence: "Daily", minutes: 9,
                                   colorHex: "E8452C", inkHex: "111111", letter: "M", guest: nil, pinned: false,
                                   isDaily: true, created: Date(timeIntervalSince1970: 0))

    /// Is a new episode due? Used for the NEW badge (episodes themselves are only made when you tap play).
    public func isDue(now: Date = Date(), calendar: Calendar = .current) -> Bool {
        guard let last = lastMade else { return true }
        let c = cadence.lowercased()
        if c.contains("daily") { return !calendar.isDate(last, inSameDayAs: now) }
        let days = calendar.dateComponents([.day], from: last, to: now).day ?? 0
        if let wd = calendar.weekdaySymbols.firstIndex(where: { c.hasPrefix($0.lowercased()) }) {
            return calendar.component(.weekday, from: now) == wd + 1 && days >= 1
        }
        return days >= 7
    }
}

// MARK: - Real podcasts

public struct Podcast: Codable, Hashable, Identifiable {
    public var id: String { feedURL }
    public var title: String
    public var author: String
    public var artworkURL: String
    public var feedURL: String
    public var summary: String
    public var lastChecked: Date?
    public init(title: String, author: String, artworkURL: String, feedURL: String, summary: String = "") {
        self.title = title; self.author = author; self.artworkURL = artworkURL; self.feedURL = feedURL; self.summary = summary
    }
}

public struct PodcastEpisode: Codable, Hashable, Identifiable {
    public var id: String
    public var podcastID: String
    public var title: String
    public var published: Date?
    public var audioURL: String
    public var duration: Double?
    public var summary: String
    public var localFile: String?
    public var position: Double
    public var finished: Bool
    public init(id: String, podcastID: String, title: String, published: Date?, audioURL: String, duration: Double?,
                summary: String) {
        self.id = id; self.podcastID = podcastID; self.title = title; self.published = published; self.audioURL = audioURL
        self.duration = duration; self.summary = summary; self.localFile = nil; self.position = 0; self.finished = false
    }
}

// MARK: - Interests

public struct Interest: Codable, Hashable, Identifiable {
    public var id: String { Interest.normalize(term) }
    public var term: String
    public var score: Double
    public var mentions: Int
    public var pinned: Bool         // from the list you edit: always counts
    public var dismissed: Bool      // "not interested" on a suggestion
    public var lastSeen: Date
    public init(term: String, score: Double = 0, mentions: Int = 0, pinned: Bool = false, lastSeen: Date = Date()) {
        self.term = term; self.score = score; self.mentions = mentions; self.pinned = pinned; self.dismissed = false
        self.lastSeen = lastSeen
    }
    public static func normalize(_ s: String) -> String {
        s.lowercased().trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
            .replacingOccurrences(of: "  ", with: " ")
    }
}

// MARK: - Things the daily show talks about

public struct Item: Codable, Hashable {
    public var source: String       // "gmail:work", "slack", "github", "intercom", "calendar", "reminders"
    public var kind: String
    public var title: String
    public var detail: String
    public var who: String
    public var when: Date?
    public var url: String?
    public init(source: String, kind: String, title: String, detail: String = "", who: String = "", when: Date? = nil,
                url: String? = nil) {
        self.source = source; self.kind = kind; self.title = title; self.detail = detail; self.who = who; self.when = when
        self.url = url
    }
}

public struct Story: Codable, Hashable {
    public var topic: String
    public var title: String
    public var url: String
    public var published: String
    public var text: String
    public init(topic: String, title: String, url: String, published: String, text: String) {
        self.topic = topic; self.title = title; self.url = url; self.published = published; self.text = text
    }
}
