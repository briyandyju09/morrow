import Foundation

// Read-only readers for the daily show. Each returns Items; none of them can send, post or change anything.

// MARK: - Gmail (4 accounts) through Composio

public final class Gmail {
    static let api = "https://backend.composio.dev/api/v3"
    let secrets: SecretStore
    public init(secrets: SecretStore) { self.secrets = secrets }
    var headers: [String: String] { ["x-api-key": secrets.get(.composio) ?? ""] }
    public var configured: Bool { secrets.get(.composio) != nil }

    public struct Account: Hashable { public var id: String; public var userID: String; public var email: String }

    public func accounts() async throws -> [Account] {
        let d = try await HTTP.object("GET", HTTP.url("\(Self.api)/connected_accounts",
                                                      ["toolkit_slugs": "gmail", "statuses": "ACTIVE", "limit": "50"]),
                                      headers: headers, service: "Composio", timeout: 30)
        return d.arr("items").compactMap { i in
            guard let id = i.str("id") ?? i.str("nanoid") else { return nil }
            let status = (i.str("status") ?? "ACTIVE").uppercased()
            guard status == "ACTIVE" || status == "CONNECTED" else { return nil }
            return Account(id: id, userID: i.str("user_id") ?? i.str("userId") ?? "", email: firstEmail(i) ?? "")
        }
    }

    func run(_ slug: String, _ args: JSON, account: Account) async throws -> JSON {
        var body: JSON = ["arguments": args, "connected_account_id": account.id]
        if !account.userID.isEmpty { body["user_id"] = account.userID }
        let url = URL(string: "\(Self.api)/tools/execute/\(slug)")!
        var d: JSON
        do {
            d = try await HTTP.object("POST", url, headers: headers, body: body, service: "Composio", timeout: 90)
        } catch let e as ServiceError where e.status == 400 && e.message.lowercased().contains("version") {
            body["version"] = "latest"
            d = try await HTTP.object("POST", url, headers: headers, body: body, service: "Composio", timeout: 90)
        }
        if (d["successful"] as? Bool) == false { throw ServiceError("Composio", 0, d.str("error") ?? "\(slug) failed") }
        let data = d.obj("data") ?? d
        return data.obj("response_data") ?? data
    }

    struct Message {
        var id: String, thread: String, from: String, subject: String, text: String, date: Date, labels: [String]
    }

    func fetch(_ query: String, max: Int, payload: Bool, account: Account) async throws -> [Message] {
        let d = try await run("GMAIL_FETCH_EMAILS", ["query": query, "max_results": max, "include_payload": payload,
                                                     "user_id": "me"], account: account)
        return d.arr("messages").map { m in
            let preview = m.obj("preview") ?? [:]
            let ms = m.num("internalDate").map { Date(timeIntervalSince1970: $0 / 1000) }
            return Message(id: m.str("messageId") ?? m.str("id") ?? "", thread: m.str("threadId") ?? "",
                           from: m.str("sender") ?? "", subject: m.str("subject") ?? preview.str("subject") ?? "",
                           text: m.str("messageText") ?? preview.str("body") ?? m.str("snippet") ?? "",
                           date: isoDate(m.str("messageTimestamp")) ?? ms ?? Date(),
                           labels: (m["labelIds"] as? [String]) ?? [])
        }
    }

    /// New mail in the last day, plus threads where you asked something and nobody has answered yet.
    public func brief(label: (Account) -> String) async throws -> (inbox: [Item], waiting: [Item]) {
        var inbox: [Item] = [], waiting: [Item] = []
        for acct in try await accounts() {
            let name = label(acct)
            let new = try await fetch("in:inbox newer_than:1d -category:promotions -category:social -category:forums",
                                      max: 15, payload: true, account: acct)
            for m in new where !m.labels.contains("SPAM") {
                inbox.append(Item(source: "gmail:\(name)", kind: m.labels.contains("UNREAD") ? "unread" : "read",
                                  title: m.subject, detail: Redact.body(m.text, max: 400), who: displayName(m.from),
                                  when: m.date))
            }
            let sent = try await fetch("in:sent newer_than:6d older_than:2d", max: 10, payload: true, account: acct)
            let asked = sent.filter { $0.text.contains("?") }
            guard !asked.isEmpty else { continue }
            let recent = try await fetch("newer_than:6d -in:sent", max: 50, payload: false, account: acct)
            var lastIn: [String: Date] = [:]
            for m in recent { lastIn[m.thread] = max(lastIn[m.thread] ?? .distantPast, m.date) }
            var seen = Set<String>()
            for m in asked where !seen.contains(m.thread) {
                seen.insert(m.thread)
                if let r = lastIn[m.thread], r > m.date { continue }
                let days = Int(Date().timeIntervalSince(m.date) / 86400)
                waiting.append(Item(source: "gmail:\(name)", kind: "waiting_on", title: m.subject,
                                    detail: "You asked \(days) days ago: \(Redact.body(m.text, max: 200))",
                                    who: "", when: m.date))
            }
        }
        return (inbox, waiting)
    }

    func displayName(_ from: String) -> String {
        if let lt = from.firstIndex(of: "<") {
            let n = from[..<lt].trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            if !n.isEmpty { return n }
        }
        return Redact.text(from)
    }

    func firstEmail(_ any: Any) -> String? {
        if let s = any as? String, s.range(of: #"^[^@\s]+@[^@\s]+\.[a-z]{2,}$"#, options: [.regularExpression, .caseInsensitive]) != nil {
            return s.lowercased()
        }
        if let d = any as? JSON { for k in d.keys.sorted() { if let e = firstEmail(d[k]!) { return e } } }
        if let a = any as? [Any] { for v in a { if let e = firstEmail(v) { return e } } }
        return nil
    }
}

// MARK: - Slack (user token, read only)

public final class Slack {
    let secrets: SecretStore
    private var names: [String: String] = [:]
    public init(secrets: SecretStore) { self.secrets = secrets }
    public var configured: Bool { secrets.get(.slack) != nil }

    func api(_ method: String, _ params: [String: String] = [:]) async throws -> JSON {
        let d = try await HTTP.object("GET", HTTP.url("https://slack.com/api/\(method)", params),
                                      headers: ["Authorization": "Bearer \(secrets.get(.slack) ?? "")"],
                                      service: "Slack", timeout: 30)
        if (d["ok"] as? Bool) != true { throw ServiceError("Slack", d.str("error") == "invalid_auth" ? 401 : 0,
                                                           d.str("error") ?? "\(method) failed") }
        return d
    }

    func name(_ uid: String) async -> String {
        if let n = names[uid] { return n }
        let u = (try? await api("users.info", ["user": uid]))?.obj("user") ?? [:]
        let n = u.obj("profile")?.str("display_name").flatMap { $0.isEmpty ? nil : $0 } ?? u.str("real_name") ?? "someone"
        names[uid] = n
        return n
    }

    /// Slack markup as people would read it: <url|label> → label, <@U1> → their name, <#C1|general> → #general,
    /// bare links and :emoji: dropped.
    func readable(_ text: String, me: String) async -> String {
        var t = text
        for uid in Set(t.matches(#"<@([A-Z0-9]+)(?:\|[^>]*)?>"#)) {
            let n = uid == me ? "you" : await name(uid)
            t = t.replacingOccurrences(of: #"<@\#(uid)(?:\|[^>]*)?>"#, with: "@\(n)", options: .regularExpression)
        }
        t = t.replacingOccurrences(of: #"<#[A-Z0-9]+\|([^>]*)>"#, with: "#$1", options: .regularExpression)
        t = t.replacingOccurrences(of: #"<!(here|channel|everyone)[^>]*>"#, with: "@$1", options: .regularExpression)
        t = t.replacingOccurrences(of: #"<[^>|]+\|([^>]+)>"#, with: "$1", options: .regularExpression)
        t = t.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: #":[a-z0-9_+\-]+:"#, with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: "&amp;", with: "&").replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
        return t.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }

    /// DMs to you, mentions of you, and the channels you watch, over the last `hours`.
    public func brief(channels: [String], hours: Double = 24) async throws -> [Item] {
        let me = try await api("auth.test")
        let uid = me.str("user_id") ?? ""
        let since = Date().addingTimeInterval(-hours * 3600).timeIntervalSince1970
        var items: [Item] = []

        let convs = try await api("conversations.list", ["types": "im,mpim", "exclude_archived": "true", "limit": "200"])
        for ch in convs.arr("channels") {
            let upd = ch.num("updated") ?? 0
            if (upd > 1e11 ? upd / 1000 : upd) < since - 60 { continue }
            guard let id = ch.str("id") else { continue }
            let hist = try await api("conversations.history", ["channel": id, "oldest": String(format: "%.6f", since),
                                                               "limit": "15"])
            for m in hist.arr("messages") where m["subtype"] == nil && m.str("user") != uid {
                items.append(Item(source: "slack", kind: "dm", title: Redact.text(String(await readable(m.str("text") ?? "", me: uid).prefix(300))),
                                  who: await name(m.str("user") ?? ""), when: slackDate(m.str("ts"))))
            }
        }
        if let res = try? await api("search.messages", ["query": "<@\(uid)>", "sort": "timestamp", "count": "20"]) {
            for m in res.obj("messages")?.arr("matches") ?? [] {
                guard let ts = m.str("ts"), (Double(ts) ?? 0) > since, m.str("user") != uid else { continue }
                var who = m.str("username") ?? ""
                if who.isEmpty { who = await name(m.str("user") ?? "") }
                items.append(Item(source: "slack", kind: "mention",
                                  title: Redact.text(String(await readable(m.str("text") ?? "", me: uid).prefix(300))),
                                  detail: "#\(m.obj("channel")?.str("name") ?? "")",
                                  who: who, when: slackDate(ts)))
            }
        }
        if !channels.isEmpty {
            let want = Set(channels.map { $0.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "# ")) })
            var cursor = ""
            var ids: [String: String] = [:]
            for _ in 0..<5 {
                let d = try await api("conversations.list", ["types": "public_channel,private_channel",
                                                             "exclude_archived": "true", "limit": "1000", "cursor": cursor])
                for c in d.arr("channels") {
                    if let n = c.str("name")?.lowercased(), want.contains(n), let id = c.str("id") { ids[n] = id }
                }
                cursor = d.obj("response_metadata")?.str("next_cursor") ?? ""
                if cursor.isEmpty || ids.count == want.count { break }
            }
            for (n, id) in ids {
                let hist = (try? await api("conversations.history", ["channel": id, "limit": "20",
                                                                     "oldest": String(format: "%.6f", since)])) ?? [:]
                for m in hist.arr("messages") where m["subtype"] == nil && m.str("user") != uid {
                    items.append(Item(source: "slack", kind: "channel",
                                      title: Redact.text(String(await readable(m.str("text") ?? "", me: uid).prefix(240))), detail: "#\(n)",
                                      who: await name(m.str("user") ?? ""), when: slackDate(m.str("ts"))))
                }
            }
        }
        return items
    }

    func slackDate(_ ts: String?) -> Date? { ts.flatMap(Double.init).map { Date(timeIntervalSince1970: $0) } }
}

// MARK: - GitHub

public final class GitHub {
    let secrets: SecretStore
    public init(secrets: SecretStore) { self.secrets = secrets }
    public var configured: Bool { secrets.get(.github) != nil }
    var headers: [String: String] {
        ["Authorization": "Bearer \(secrets.get(.github) ?? "")", "Accept": "application/vnd.github+json",
         "X-GitHub-Api-Version": "2022-11-28"]
    }

    func get(_ path: String, _ q: [String: String] = [:]) async throws -> Any {
        try await HTTP.json("GET", HTTP.url("https://api.github.com\(path)", q), headers: headers, service: "GitHub",
                            timeout: 30)
    }

    public func brief(ciRepos: [String]) async throws -> [Item] {
        var items: [Item] = []
        let since = isoString(Date().addingTimeInterval(-86400))
        for n in (try await get("/notifications", ["since": since, "per_page": "30"]) as? [JSON]) ?? [] {
            let s = n.obj("subject") ?? [:]
            items.append(Item(source: "github", kind: n.str("reason") ?? "notification", title: s.str("title") ?? "",
                              detail: "\(s.str("type") ?? "") in \(n.obj("repository")?.str("full_name") ?? "")",
                              when: isoDate(n.str("updated_at"))))
        }
        if let d = try await get("/search/issues", ["q": "is:open is:pr review-requested:@me", "per_page": "10"]) as? JSON {
            for i in d.arr("items") {
                let repo = (i.str("repository_url") ?? "").components(separatedBy: "/repos/").last ?? ""
                items.append(Item(source: "github", kind: "review_requested", title: i.str("title") ?? "",
                                  detail: "PR in \(repo) by \(i.obj("user")?.str("login") ?? "someone")",
                                  when: isoDate(i.str("updated_at"))))
            }
        }
        for repo in ciRepos {
            guard let d = try? await get("/repos/\(repo)/actions/runs", ["per_page": "5", "status": "completed"]) as? JSON
            else { continue }
            if let r = d.arr("workflow_runs").first, r.str("conclusion") == "failure" {
                items.append(Item(source: "github", kind: "ci_red", title: "\(r.str("name") ?? "CI") failed on \(repo)",
                                  detail: "branch \(r.str("head_branch") ?? "?"): \(r.str("display_title") ?? "")",
                                  when: isoDate(r.str("updated_at"))))
            }
        }
        return items
    }
}

// MARK: - Intercom (HCB)

public final class Intercom {
    let secrets: SecretStore
    public init(secrets: SecretStore) { self.secrets = secrets }
    public var configured: Bool { secrets.get(.intercom) != nil }
    var headers: [String: String] {
        ["Authorization": "Bearer \(secrets.get(.intercom) ?? "")", "Intercom-Version": "2.11"]
    }

    /// Open conversations assigned to you where the customer spoke last.
    public func brief(adminID: String) async throws -> [Item] {
        var aid = adminID
        if aid.isEmpty {
            aid = try await HTTP.object("GET", URL(string: "https://api.intercom.io/me")!, headers: headers,
                                        service: "Intercom", timeout: 20).str("id") ?? ""
        }
        let since = Int(Date().addingTimeInterval(-4 * 86400).timeIntervalSince1970)
        let q: JSON = ["query": ["operator": "AND", "value": [
            ["field": "admin_assignee_id", "operator": "=", "value": aid],
            ["field": "state", "operator": "=", "value": "open"],
            ["field": "updated_at", "operator": ">", "value": since],
        ]], "pagination": ["per_page": 30]]
        let d = try await HTTP.object("POST", URL(string: "https://api.intercom.io/conversations/search")!,
                                      headers: headers, body: q, service: "Intercom", timeout: 30)
        var items: [Item] = []
        for c in d.arr("conversations") {
            let st = c.obj("statistics") ?? [:]
            let contact = st.num("last_contact_reply_at") ?? 0, admin = st.num("last_admin_reply_at") ?? 0
            if admin > 0 && admin >= contact { continue }
            let src = c.obj("source") ?? [:]
            let author = src.obj("author") ?? [:]
            let subject = plain(src.str("subject") ?? "")
            items.append(Item(source: "intercom", kind: "ticket",
                              title: subject.isEmpty ? "HCB ticket from \(author.str("name") ?? "someone")" : subject,
                              detail: Redact.body(plain(src.str("body") ?? ""), max: 400), who: author.str("name") ?? "",
                              when: contact > 0 ? Date(timeIntervalSince1970: contact) : nil))
        }
        return items
    }

    func plain(_ html: String) -> String {
        html.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "&nbsp;", with: " ").replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }
}

// MARK: - Weather (Open-Meteo, free, no key)

public enum Weather {
    public static func line(lat: Double, lon: Double, place: String) async -> String? {
        let url = HTTP.url("https://api.open-meteo.com/v1/forecast", [
            "latitude": String(lat), "longitude": String(lon), "timezone": "auto", "forecast_days": "1",
            "current": "temperature_2m,apparent_temperature,weather_code,wind_speed_10m",
            "daily": "temperature_2m_max,temperature_2m_min,precipitation_probability_max,uv_index_max",
        ])
        guard let d = try? await HTTP.object("GET", url, service: "Weather", timeout: 15) else { return nil }
        let c = d.obj("current") ?? [:], day = d.obj("daily") ?? [:]
        func first(_ k: String) -> Double? { (day[k] as? [Any])?.first.flatMap { ($0 as? NSNumber)?.doubleValue } }
        guard let t = c.num("temperature_2m") else { return nil }
        var s = "\(place): \(describe(Int(c.num("weather_code") ?? 0))), \(Int(t.rounded()))°C"
        if let f = c.num("apparent_temperature"), abs(f - t) >= 2 { s += " (feels \(Int(f.rounded())))" }
        if let hi = first("temperature_2m_max"), let lo = first("temperature_2m_min") {
            s += ", high \(Int(hi.rounded())) low \(Int(lo.rounded()))"
        }
        if let p = first("precipitation_probability_max"), p >= 20 { s += ", \(Int(p))% chance of rain" }
        if let uv = first("uv_index_max"), uv >= 8 { s += ", UV \(Int(uv)) (very high)" }
        if let w = c.num("wind_speed_10m"), w >= 30 { s += ", windy (\(Int(w)) km/h)" }
        return s
    }

    static func describe(_ code: Int) -> String {
        switch code {
        case 0: return "clear"
        case 1, 2: return "partly cloudy"
        case 3: return "overcast"
        case 45, 48: return "foggy"
        case 51...57: return "drizzle"
        case 61...67, 80...82: return "rain"
        case 71...77, 85, 86: return "snow (somehow)"
        case 95...99: return "thunderstorms"
        default: return "mixed"
        }
    }
}
