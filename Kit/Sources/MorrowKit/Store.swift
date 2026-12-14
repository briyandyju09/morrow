import Foundation

/// Plain JSON files plus an audio folder. A few hundred records at most, so no database.
public final class Store {
    public let root: URL
    public var audio: URL { root.appendingPathComponent("audio", isDirectory: true) }
    public var downloads: URL { root.appendingPathComponent("downloads", isDirectory: true) }
    private let lock = NSLock()
    private let enc: JSONEncoder = {
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = [.sortedKeys]; return e
    }()
    private let dec: JSONDecoder = { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }()

    public init(root: URL) {
        self.root = root
        for dir in [root, root.appendingPathComponent("audio"), root.appendingPathComponent("downloads"),
                    root.appendingPathComponent("episodes")] {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
    }

    public func load<T: Decodable>(_ type: T.Type, _ name: String) -> T? {
        lock.lock(); defer { lock.unlock() }
        guard let data = try? Data(contentsOf: root.appendingPathComponent(name)) else { return nil }
        return try? dec.decode(T.self, from: data)
    }

    public func save<T: Encodable>(_ value: T, _ name: String) {
        lock.lock(); defer { lock.unlock() }
        guard let data = try? enc.encode(value) else { return }
        let url = root.appendingPathComponent(name)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }

    // MARK: typed helpers

    public var settings: Settings {
        get { load(Settings.self, "settings.json") ?? Settings() }
        set { save(newValue, "settings.json") }
    }

    public var shows: [Show] {
        get { load([Show].self, "shows.json") ?? [] }
        set { save(newValue, "shows.json") }
    }

    public func episode(_ id: String) -> Episode? { load(Episode.self, "episodes/\(id).json") }
    public func save(episode: Episode) { save(episode, "episodes/\(episode.id).json") }

    public func episodes() -> [Episode] {
        let dir = root.appendingPathComponent("episodes")
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }
            .compactMap { load(Episode.self, "episodes/\($0.lastPathComponent)") }
            .sorted { $0.created > $1.created }
    }

    public func deleteEpisode(_ e: Episode) {
        try? FileManager.default.removeItem(at: root.appendingPathComponent("episodes/\(e.id).json"))
        try? FileManager.default.removeItem(at: audio.appendingPathComponent(e.id, isDirectory: true))
    }

    public func audioURL(_ file: String) -> URL { audio.appendingPathComponent(file) }

    public var podcasts: [Podcast] {
        get { load([Podcast].self, "podcasts.json") ?? [] }
        set { save(newValue, "podcasts.json") }
    }

    public var podcastEpisodes: [PodcastEpisode] {
        get { load([PodcastEpisode].self, "podcast-episodes.json") ?? [] }
        set { save(newValue, "podcast-episodes.json") }
    }

    public var interests: [Interest] {
        get { load([Interest].self, "interests.json") ?? [] }
        set { save(newValue, "interests.json") }
    }

    public var bible: ShowBible {
        get { load(ShowBible.self, "bible.json") ?? ShowBible() }
        set { save(newValue, "bible.json") }
    }

    /// Message titles from recent days: what "From your week" counts topics in.
    public var weekLog: [WeekNote] {
        get { load([WeekNote].self, "week-log.json") ?? [] }
        set { save(Array(newValue.filter { $0.day > Date().addingTimeInterval(-8 * 86400) }.suffix(600)), "week-log.json") }
    }

    /// Disk used by Morrow audio and downloads, for the You tab.
    public func bytesUsed() -> Int64 {
        var total: Int64 = 0
        for dir in [audio, downloads] {
            let e = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: [.fileSizeKey])
            while let u = e?.nextObject() as? URL {
                total += Int64((try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            }
        }
        return total
    }
}

/// Running gags and callbacks, so the hosts remember yesterday.
public struct ShowBible: Codable, Hashable {
    public var gags: [String] = []
    public var lastEpisodes: [String] = []      // "EP 213 · title"
    public var nextEpisodeNumber: Int = 1
    public init() {}
    public mutating func remember(gag: String?, episode: String) {
        if let g = gag?.trimmingCharacters(in: .whitespaces), !g.isEmpty { gags = Array((gags + [g]).suffix(12)) }
        lastEpisodes = Array((lastEpisodes + [episode]).suffix(7))
    }
}

public struct WeekNote: Codable, Hashable {
    public var day: Date
    public var source: String
    public var text: String
    public init(day: Date, source: String, text: String) { self.day = day; self.source = source; self.text = text }
}

public enum Day {
    public static func string(_ date: Date = Date(), tz: TimeZone = .current) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = tz
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }
    public static func utc(_ date: Date = Date()) -> String { string(date, tz: TimeZone(identifier: "UTC")!) }
}
