import Foundation

/// Hack Club AI: OpenAI-compatible chat plus Exa search, behind one key. Spend is metered by Budget.
public final class HackClubAI {
    public static let base = "https://ai.hackclub.com/proxy/v1"
    let secrets: SecretStore
    let budget: Budget
    public private(set) var prices: [String: (prompt: Double, completion: Double)] = [:]
    public private(set) var freeModels: [String] = []
    /// Reasoning efforts each model accepts, from /models. Most models here think by default, and thinking
    /// tokens count against max_tokens: left on, a 1,500-token reply can come back with no text at all.
    public private(set) var efforts: [String: [String]] = [:]
    /// Set when Exa fails (e.g. Hack Club's Exa balance runs out); news uses free sources until then.
    public private(set) var exaPausedUntil: Date?

    public init(secrets: SecretStore, budget: Budget) { self.secrets = secrets; self.budget = budget }

    var headers: [String: String] { ["Authorization": "Bearer \(secrets.get(.hackClubAI) ?? "")"] }
    public var configured: Bool { secrets.get(.hackClubAI) != nil }

    /// Model prices from /models, so spend can be estimated before and counted after. Free models are noted:
    /// cheap jobs try them first.
    public func refreshPrices() async {
        guard let d = try? await HTTP.object("GET", URL(string: "\(Self.base)/models")!, headers: headers,
                                             service: "Hack Club AI", timeout: 20) else { return }
        var p: [String: (Double, Double)] = [:], free: [String] = [], eff: [String: [String]] = [:]
        for m in d.arr("data") {
            guard let id = m.str("id") else { continue }
            if let r = m.obj("reasoning"), let e = r["supported_efforts"] as? [String] { eff[id] = e }
            let pr = m.obj("pricing") ?? [:]
            let a = pr.num("prompt") ?? 0, b = pr.num("completion") ?? 0
            p[id] = (a, b)
            if a == 0 && b == 0 && pr["prompt"] != nil { free.append(id) }
        }
        if !p.isEmpty { prices = p; freeModels = free; efforts = eff }
    }

    func estimate(_ model: String, promptChars: Int, maxTokens: Int) -> Double {
        let p = prices[model] ?? (0.000001, 0.000005)
        return Double(promptChars) / 3.5 * p.prompt + Double(maxTokens) * p.completion
    }

    /// The lightest reasoning a model allows: none where possible. Unknown models get "none" too;
    /// the proxy drops what a model doesn't support.
    public func reasoningEffort(_ model: String) -> String {
        guard let e = efforts[model], !e.isEmpty, !e.contains("none") else { return "none" }
        for level in ["minimal", "low", "medium", "high", "xhigh", "max"] where e.contains(level) { return level }
        return e[0]
    }

    /// One chat completion. Returns the text.
    public func chat(_ messages: [JSON], model: String, purpose: Purpose, json: Bool = false, maxTokens: Int = 1200,
                     temperature: Double = 0.8, what: String = "") async throws -> String {
        guard configured else { throw ServiceError("Hack Club AI", 401, "no key") }
        let effort = reasoningEffort(model)
        // A model that must think needs room for it on top of the reply.
        let tokens = effort == "none" ? maxTokens : maxTokens * 4
        do {
            return try await complete(messages, model: model, purpose: purpose, json: json, maxTokens: tokens,
                                      effort: effort, temperature: temperature, what: what)
        } catch let e as EmptyReply {
            // Ran out of room (usually thinking). One retry with more room and the lightest reasoning.
            return try await complete(messages, model: model, purpose: purpose, json: json,
                                      maxTokens: max(tokens * 3, 4000), effort: effort, temperature: temperature,
                                      what: what, finishReason: e.finishReason)
        }
    }

    struct EmptyReply: Error { var finishReason: String }

    func complete(_ messages: [JSON], model: String, purpose: Purpose, json: Bool, maxTokens: Int, effort: String,
                  temperature: Double, what: String, finishReason retryOf: String? = nil) async throws -> String {
        let chars = messages.reduce(0) { $0 + (($1["content"] as? String)?.count ?? 0) }
        try budget.check(estimate(model, promptChars: chars, maxTokens: maxTokens) * 0.5)
        var body: JSON = ["model": model, "messages": messages, "max_tokens": maxTokens, "temperature": temperature,
                          "usage": ["include": true], "reasoning": ["effort": effort, "exclude": true]]
        if json { body["response_format"] = ["type": "json_object"] }
        let d = try await HTTP.object("POST", URL(string: "\(Self.base)/chat/completions")!, headers: headers, body: body,
                                      service: "Hack Club AI", timeout: 150)
        let usage = d.obj("usage") ?? [:]
        let cost = usage.num("cost") ?? {
            let p = prices[model] ?? (0.000001, 0.000005)
            return (usage.num("prompt_tokens") ?? 0) * p.prompt + (usage.num("completion_tokens") ?? 0) * p.completion
        }()
        budget.record(purpose, cost, what: what.isEmpty ? model : "\(what) · \(model)")
        if let err = d.obj("error") {
            throw ServiceError("Hack Club AI", Int(err.num("code") ?? 0), err.str("message") ?? "error from \(model)")
        }
        let choice = d.arr("choices").first ?? [:]
        let text = Self.text(of: choice.obj("message") ?? [:])
        if !text.isEmpty { return text }
        let finish = choice.str("finish_reason") ?? choice.str("native_finish_reason") ?? "unknown"
        if retryOf == nil { throw EmptyReply(finishReason: finish) }
        throw ServiceError("Hack Club AI", 0, "\(model) sent an empty reply (stopped: \(finish)). Try another model in You › Sources.")
    }

    /// The reply text, whether `content` is a string or a list of parts.
    static func text(of message: JSON) -> String {
        if let s = message["content"] as? String { return s.trimmingCharacters(in: .whitespacesAndNewlines) }
        if let parts = message["content"] as? [JSON] {
            return parts.compactMap { ($0["type"] as? String ?? "text") == "text" ? $0["text"] as? String : nil }
                .joined().trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return ""
    }

    /// Chat that must come back as JSON. Retries once with a nudge if the first reply won't parse.
    public func json(system: String, user: String, model: String, purpose: Purpose, maxTokens: Int = 1500,
                     temperature: Double = 0.8, what: String = "") async throws -> JSON {
        var msgs: [JSON] = [["role": "system", "content": system], ["role": "user", "content": user]]
        for attempt in 0..<2 {
            let text = try await chat(msgs, model: model, purpose: purpose, json: true, maxTokens: maxTokens,
                                      temperature: temperature, what: what)
            if let obj = parseJSONObject(text) { return obj }
            if attempt == 0 {
                msgs.append(["role": "assistant", "content": text])
                msgs.append(["role": "user", "content": "That wasn't valid JSON. Reply with only the JSON object."])
            }
        }
        throw ServiceError("Hack Club AI", 0, "\(model) didn't return JSON")
    }

    /// Exa through Hack Club AI: search, contents, findSimilar, answer.
    public func exa(_ endpoint: String, _ body: JSON, purpose: Purpose) async throws -> JSON {
        guard configured else { throw ServiceError("Exa", 401, "no key") }
        try budget.check(0.01)
        let d = try await HTTP.object("POST", URL(string: "\(Self.base)/exa/\(endpoint)")!, headers: headers, body: body,
                                      service: "Exa", timeout: 60)
        budget.record(purpose, d.obj("costDollars")?.num("total") ?? 0.006, what: "exa \(endpoint)")
        return d
    }

    /// Recent articles on a query, ready for a script. Exa first; if Exa fails (often: Hack Club's Exa
    /// balance is empty) it pauses for 6 hours and Google News headlines stand in.
    public func news(_ query: String, topic: String, hours: Double = 30, count: Int = 5, purpose: Purpose,
                     chars: Int = 700, category: String? = "news") async throws -> [Story] {
        if exaPausedUntil.map({ $0 > Date() }) != true {
            do {
                let found = try await exaNews(query, topic: topic, hours: hours, count: count, purpose: purpose,
                                              chars: chars, category: category)
                if !found.isEmpty { return found }
            } catch let e as BudgetExceeded {
                throw e
            } catch {
                exaPausedUntil = Date().addingTimeInterval(6 * 3600)
            }
        }
        return try await FreeNews.headlines(query, topic: topic, hours: hours, count: count)
    }

    func exaNews(_ query: String, topic: String, hours: Double, count: Int, purpose: Purpose,
                 chars: Int, category: String?) async throws -> [Story] {
        var body: JSON = ["query": query, "numResults": count, "type": "auto",
                          "startPublishedDate": isoString(Date().addingTimeInterval(-hours * 3600)),
                          "contents": ["text": ["maxCharacters": chars]]]
        if let category { body["category"] = category }
        let d = try await exa("search", body, purpose: purpose)
        if let err = d.str("error") { throw ServiceError("Exa", 0, err) }
        return d.arr("results").compactMap { r in
            guard let title = r.str("title"), let url = r.str("url") else { return nil }
            return Story(topic: topic, title: title, url: url, published: r.str("publishedDate") ?? "",
                         text: (r.str("text") ?? r.str("summary") ?? "").trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }
}

/// Pull a JSON object out of a model reply: tolerates ```json fences and chatter around it.
public func parseJSONObject(_ text: String) -> JSON? {
    var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if t.hasPrefix("```") {
        t = t.components(separatedBy: "\n").dropFirst().joined(separator: "\n")
        if let r = t.range(of: "```", options: .backwards) { t = String(t[..<r.lowerBound]) }
    }
    if let d = t.data(using: .utf8), let o = (try? JSONSerialization.jsonObject(with: d)) as? JSON { return o }
    guard let a = t.firstIndex(of: "{"), let b = t.lastIndex(of: "}"), a < b else { return nil }
    let slice = String(t[a...b])
    return (try? JSONSerialization.jsonObject(with: Data(slice.utf8))) as? JSON
}
