import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

/// Keyless sources used when Exa is unavailable (out of balance, rate-limited, down):
/// Google News RSS for recent headlines, Wikipedia for background on a topic.
public enum FreeNews {
    /// Recent headlines on a query. Google News only gives headline, outlet and date, which is enough
    /// for the hosts to talk about the news; Wikipedia fills in background for topic shows.
    public static func headlines(_ query: String, topic: String, hours: Double = 30, count: Int = 5) async throws -> [Story] {
        let days = max(1, Int((hours / 24).rounded(.up)))
        let url = HTTP.url("https://news.google.com/rss/search",
                           ["q": "\(query) when:\(days)d", "hl": "en-US", "gl": "US", "ceid": "US:en"])
        let data = try await HTTP.send(try HTTP.request("GET", url, timeout: 20), service: "Google News")
        return Array(NewsRSS.parse(data, topic: topic).prefix(count))
    }

    /// Plain-text background from the top Wikipedia articles for a topic.
    public static func background(_ topic: String, count: Int = 2, chars: Int = 1500) async throws -> [Story] {
        let url = HTTP.url("https://en.wikipedia.org/w/api.php", [
            "action": "query", "generator": "search", "gsrsearch": topic, "gsrlimit": String(count),
            "prop": "extracts", "exintro": "1", "explaintext": "1", "exchars": String(chars), "format": "json",
        ])
        let d = try await HTTP.object("GET", url, headers: ["User-Agent": "Morrow/1.0 (podcast app)"],
                                      service: "Wikipedia", timeout: 20)
        let pages = (d.obj("query")?.obj("pages") ?? [:]).values.compactMap { $0 as? JSON }
        return pages
            .sorted { ($0.num("index") ?? 0) < ($1.num("index") ?? 0) }
            .compactMap { p in
                guard let title = p.str("title"), let text = p.str("extract"), !text.isEmpty else { return nil }
                let slug = title.replacingOccurrences(of: " ", with: "_")
                    .addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? title
                return Story(topic: topic, title: "\(title) (Wikipedia)", url: "https://en.wikipedia.org/wiki/\(slug)",
                             published: "", text: text)
            }
    }
}

/// Reads news RSS items: title, link, date, outlet, and a plain-text description.
public final class NewsRSS: NSObject, XMLParserDelegate {
    private var items: [Story] = []
    private var item: [String: String]?
    private var text = ""
    private let topic: String

    init(topic: String) { self.topic = topic }

    public static func parse(_ data: Data, topic: String) -> [Story] {
        let r = NewsRSS(topic: topic)
        let p = XMLParser(data: data)
        p.delegate = r
        _ = p.parse()
        return r.items
    }

    public func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
                       attributes: [String: String] = [:]) {
        text = ""
        if name == "item" { item = [:] }
    }

    public func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }
    public func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) { text += String(decoding: CDATABlock, as: UTF8.self) }

    public func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        text = ""
        guard item != nil else { return }
        if name == "item", let i = item {
            item = nil
            guard var title = i["title"], let link = i["link"] else { return }
            let source = i["source"] ?? ""
            // Google News appends " - Outlet" to every headline.
            if !source.isEmpty, title.hasSuffix(" - \(source)") { title = String(title.dropLast(source.count + 3)) }
            var desc = RSS.strip(i["description"] ?? "")
            if desc.hasPrefix(title) || desc.count < 40 { desc = "" }   // Google's description just repeats the headline
            let published = RSS.date(i["pubDate"]).map(isoString) ?? ""
            let body = [source.isEmpty ? nil : "Reported by \(source).", desc.isEmpty ? nil : desc]
                .compactMap { $0 }.joined(separator: " ")
            items.append(Story(topic: topic, title: title, url: link, published: published, text: body))
            return
        }
        if ["title", "link", "pubDate", "description", "source"].contains(name), !t.isEmpty, item?[name] == nil {
            item?[name] = t
        }
    }
}
