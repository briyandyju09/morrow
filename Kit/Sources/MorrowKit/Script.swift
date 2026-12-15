import Foundation

/// Turning a model's script into lines the voices can perform.
public enum Script {
    /// Roughly how fast the hosts talk: ~15 characters a second (about 165 words a minute).
    public static let charsPerSecond = 15.0
    public static func seconds(chars: Int) -> Double { Double(chars) / charsPerSecond }
    public static func chars(minutes: Double) -> Int { Int(minutes * 60 * charsPerSecond) }

    /// v3 audio tags the hosts may use. Anything else in [brackets] is dropped so it isn't read aloud.
    public static let allowedTags: Set<String> = [
        "laughs", "laughing", "chuckles", "giggles", "sighs", "exhales", "gasps", "whispers", "excited", "sarcastic",
        "curious", "deadpan", "mischievously", "dramatically", "clears throat", "pause", "short pause", "long pause",
        "playfully", "serious", "thoughtful", "surprised", "happy", "annoyed", "shouting", "singing", "wheezing",
    ]

    /// The dialogue in a model's reply, whatever shape it chose: {"lines": [{"speaker", "text"}]}, other key names
    /// ("script", "dialogue", "who", "line", "content"), {"juno": "…"} pairs, or plain "Juno: …" strings.
    public static func rawLines(_ reply: JSON) -> [JSON] {
        for key in ["lines", "script", "dialogue", "dialog", "turns", "conversation", "transcript"] {
            if let v = reply[key] {
                let l = entries(v, allowText: true)
                if !l.isEmpty { return l }
            }
        }
        for key in reply.keys.sorted() {
            let l = entries(reply[key]!, allowText: false)
            if !l.isEmpty { return l }
        }
        for key in reply.keys.sorted() {
            if let o = reply[key] as? JSON {
                let l = rawLines(o)
                if !l.isEmpty { return l }
            }
        }
        return []
    }

    static let speakerKeys = ["speaker", "who", "name", "host", "character", "role", "voice"]
    static let textKeys = ["text", "line", "content", "dialogue", "says", "utterance", "message"]

    static func entries(_ v: Any, allowText: Bool) -> [JSON] {
        if allowText, let s = v as? String {
            return s.split(whereSeparator: \.isNewline).compactMap { entry(String($0)) }
        }
        guard let a = v as? [Any] else { return [] }
        return a.flatMap { item -> [JSON] in
            if let s = item as? String { return entry(s).map { [$0] } ?? [] }
            guard let o = item as? JSON else { return [] }
            if let text = textKeys.lazy.compactMap({ o.str($0) }).first {
                return [["speaker": speakerKeys.lazy.compactMap { o.str($0) }.first ?? "", "text": text]]
            }
            if o.count == 1, let (k, val) = o.first, let t = val as? String { return [["speaker": k, "text": t]] }
            return []
        }
    }

    /// "Juno: hello", "**Juno:** hello", or just "hello" (the speaker is then guessed).
    static func entry(_ s: String) -> JSON? {
        let t = s.replacingOccurrences(of: "*", with: "").trimmingCharacters(in: .whitespaces)
        if t.isEmpty { return nil }
        guard let colon = t.firstIndex(of: ":") else { return ["speaker": "", "text": t] }
        let who = t[..<colon].trimmingCharacters(in: .whitespaces)
        guard !who.isEmpty, who.count <= 24, who.split(separator: " ").count <= 2 else { return ["speaker": "", "text": t] }
        return ["speaker": who, "text": t[t.index(after: colon)...].trimmingCharacters(in: .whitespaces)]
    }

    /// The start of a reply, for error messages, so a bad reply can be seen instead of guessed at.
    public static func preview(_ reply: JSON) -> String {
        guard let d = try? JSONSerialization.data(withJSONObject: reply, options: [.sortedKeys]) else { return "?" }
        let s = String(decoding: d, as: UTF8.self)
        return s.count > 120 ? String(s.prefix(120)) + "…" : s
    }

    /// Map each raw line to a cast key, clean it, split anything too long, and number the result.
    public static func normalize(_ raw: [JSON], cast: [CastMember], firstID: Int = 0) -> [Line] {
        var out: [Line] = []
        var lastHost = cast.last?.key ?? "ravi"
        for r in raw {
            let who = (r.str("speaker") ?? r.str("who") ?? "").lowercased().trimmingCharacters(in: .whitespaces)
            guard var text = r.str("text") ?? r.str("line") else { continue }
            text = clean(text)
            if text.isEmpty { continue }
            let key: String = cast.first { $0.key == who || $0.name.lowercased() == who }?.key
                ?? (who.contains("guest") ? cast.first { $0.role == .guest }?.key : nil)
                ?? cast.first { $0.role == .host && $0.key != lastHost }?.key ?? lastHost
            lastHost = key
            for piece in split(text, max: ElevenLabs.maxChars - 100) {
                out.append(Line(id: firstID + out.count, speaker: key, text: piece))
            }
        }
        return out
    }

    /// Drop stage directions, unknown tags, markdown and URLs; keep the v3 tags we allow.
    public static func clean(_ s: String) -> String {
        var t = s.replacingOccurrences(of: "*", with: "").replacingOccurrences(of: "_", with: " ")
        t = t.replacingOccurrences(of: #"https?://\S+"#, with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: #"\((?:[^()]*?)\)"#, with: { m in
            // (laughs) style directions → [laughs] if allowed, else gone. Ordinary parentheticals stay.
            let inner = m.dropFirst().dropLast().lowercased()
            return allowedTags.contains(String(inner)) ? "[\(inner)]" : m
        })
        t = t.replacingOccurrences(of: #"\[([^\]]*)\]"#, with: { m in
            let inner = m.dropFirst().dropLast().lowercased().trimmingCharacters(in: .whitespaces)
            return allowedTags.contains(inner) ? "[\(inner)]" : ""
        })
        t = t.replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Split text into pieces of at most `max` characters, at sentence ends where possible.
    public static func split(_ text: String, max: Int) -> [String] {
        guard text.count > max else { return [text] }
        var pieces: [String] = [], current = ""
        let sentences = text.replacingOccurrences(of: #"([.!?…])\s+"#, with: "$1\u{1}", options: .regularExpression)
            .split(separator: "\u{1}").map(String.init)
        for s in sentences {
            if s.count > max {
                if !current.isEmpty { pieces.append(current); current = "" }
                var rest = Substring(s)
                while rest.count > max {
                    let cut = rest.prefix(max)
                    let at = cut.lastIndex(of: " ") ?? cut.endIndex
                    pieces.append(String(rest[..<at]).trimmingCharacters(in: .whitespaces))
                    rest = rest[at...].drop { $0 == " " }
                }
                current = String(rest)
            } else if current.count + s.count + 1 > max {
                pieces.append(current); current = s
            } else {
                current = current.isEmpty ? s : current + " " + s
            }
        }
        if !current.isEmpty { pieces.append(current) }
        return pieces
    }

    /// Group consecutive lines into requests the dialogue API accepts (≤ maxChars of text, ≤ 10 voices).
    public static func chunks(_ lines: [Line], maxChars: Int = ElevenLabs.maxChars) -> [[Line]] {
        var out: [[Line]] = [], cur: [Line] = [], size = 0
        for l in lines {
            let voices = Set(cur.map(\.speaker) + [l.speaker])
            if !cur.isEmpty && (size + l.text.count > maxChars || voices.count > 10) {
                out.append(cur); cur = []; size = 0
            }
            cur.append(l); size += l.text.count
        }
        if !cur.isEmpty { out.append(cur) }
        // A tiny first chunk starts playback sooner; that's what the listener waits for.
        if let first = out.first, first.count > 4, out.count >= 1 {
            let head = Array(first.prefix(3)), tail = Array(first.dropFirst(3))
            out[0] = tail
            out.insert(head, at: 0)
        }
        return out
    }

    public static func spokenChars(_ lines: [Line]) -> Int { lines.reduce(0) { $0 + $1.text.count } }
}

extension String {
    /// The first capture group of every match of `pattern`.
    func matches(_ pattern: String) -> [String] {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = self as NSString
        return re.matches(in: self, range: NSRange(location: 0, length: ns.length)).compactMap { m in
            m.numberOfRanges > 1 && m.range(at: 1).location != NSNotFound ? ns.substring(with: m.range(at: 1)) : nil
        }
    }

    func replacingOccurrences(of pattern: String, with transform: (String) -> String) -> String {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return self }
        let ns = self as NSString
        var result = "", last = 0
        for m in re.matches(in: self, range: NSRange(location: 0, length: ns.length)) {
            result += ns.substring(with: NSRange(location: last, length: m.range.location - last))
            result += transform(ns.substring(with: m.range))
            last = m.range.location + m.range.length
        }
        return result + ns.substring(from: last)
    }
}
