import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

/// Real podcasts: Apple's free search API to find them, their RSS feeds to list episodes.
public enum Podcasts {
    public static func search(_ term: String) async throws -> [Podcast] {
        let url = HTTP.url("https://itunes.apple.com/search", ["term": term, "media": "podcast", "limit": "25"])
        let d = try await HTTP.object("GET", url, service: "Podcast search", timeout: 20)
        return d.arr("results").compactMap { r in
            guard let feed = r.str("feedUrl"), let title = r.str("collectionName") else { return nil }
            return Podcast(title: title, author: r.str("artistName") ?? "", artworkURL: r.str("artworkUrl600")
                           ?? r.str("artworkUrl100") ?? "", feedURL: feed, summary: r.str("primaryGenreName") ?? "")
        }
    }

    public static func fetch(_ podcast: Podcast) async throws -> (Podcast, [PodcastEpisode]) {
        guard let url = URL(string: podcast.feedURL) else { throw ServiceError("Podcast feed", 0, "bad feed address") }
        let data = try await HTTP.send(try HTTP.request("GET", url, timeout: 30), service: "Podcast feed")
        let feed = try RSS.parse(data, podcastID: podcast.id)
        var p = podcast
        if !feed.title.isEmpty { p.title = feed.title }
        if !feed.author.isEmpty { p.author = feed.author }
        if !feed.image.isEmpty { p.artworkURL = feed.image }
        if !feed.summary.isEmpty { p.summary = feed.summary }
        p.lastChecked = Date()
        return (p, feed.episodes)
    }
}

public final class RSS: NSObject, XMLParserDelegate {
    public struct Feed { public var title = "", author = "", image = "", summary = "", episodes: [PodcastEpisode] = [] }

    private var feed = Feed()
    private let podcastID: String
    private var path: [String] = []
    private var text = ""
    private var item: [String: String]?

    init(podcastID: String) { self.podcastID = podcastID }

    public static func parse(_ data: Data, podcastID: String) throws -> Feed {
        let r = RSS(podcastID: podcastID)
        let p = XMLParser(data: data)
        p.delegate = r
        p.shouldProcessNamespaces = false
        if !p.parse(), r.feed.episodes.isEmpty {
            throw ServiceError("Podcast feed", 0, p.parserError?.localizedDescription ?? "couldn't read the feed")
        }
        return r.feed
    }

    public func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
                       attributes: [String: String] = [:]) {
        path.append(name)
        text = ""
        if name == "item" { item = [:] }
        if name == "enclosure", item != nil, let u = attributes["url"],
           (attributes["type"] ?? "audio").hasPrefix("audio") || u.lowercased().contains(".mp3") || u.lowercased().contains(".m4a") {
            item?["audio"] = u
        }
        if name == "itunes:image", let h = attributes["href"] {
            if item == nil { if feed.image.isEmpty { feed.image = h } } else { item?["image"] = h }
        }
    }

    public func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }
    public func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) { text += String(decoding: CDATABlock, as: UTF8.self) }

    public func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        defer { path.removeLast(); text = "" }
        if name == "item", let i = item {
            item = nil
            guard let audio = i["audio"] else { return }
            feed.episodes.append(PodcastEpisode(id: i["guid"] ?? audio, podcastID: podcastID, title: i["title"] ?? "Episode",
                                                published: RSS.date(i["pubDate"]), audioURL: audio,
                                                duration: RSS.duration(i["itunes:duration"]),
                                                summary: RSS.strip(i["itunes:summary"] ?? i["description"] ?? "")))
            return
        }
        if item != nil {
            if ["title", "guid", "pubDate", "itunes:duration", "description", "itunes:summary"].contains(name), !t.isEmpty,
               item?[name] == nil {
                item?[name] = t
            }
            return
        }
        guard path.count >= 2, path[path.count - 2] == "channel" else {
            if name == "url", path.suffix(2).first == "image", feed.image.isEmpty { feed.image = t }
            return
        }
        switch name {
        case "title": feed.title = t
        case "itunes:author": feed.author = t
        case "description", "itunes:summary": if feed.summary.isEmpty { feed.summary = RSS.strip(t) }
        default: break
        }
    }

    static func date(_ s: String?) -> Date? {
        guard let s else { return nil }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        for fmt in ["EEE, dd MMM yyyy HH:mm:ss Z", "EEE, d MMM yyyy HH:mm:ss Z", "EEE, dd MMM yyyy HH:mm:ss zzz",
                    "dd MMM yyyy HH:mm:ss Z", "yyyy-MM-dd'T'HH:mm:ssZ"] {
            f.dateFormat = fmt
            if let d = f.date(from: s) { return d }
        }
        return nil
    }

    static func duration(_ s: String?) -> Double? {
        guard let s, !s.isEmpty else { return nil }
        let parts = s.split(separator: ":").compactMap { Double($0) }
        guard !parts.isEmpty else { return nil }
        return parts.reduce(0) { $0 * 60 + $1 }
    }

    static func strip(_ html: String) -> String {
        html.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "&amp;", with: "&").replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }
}
