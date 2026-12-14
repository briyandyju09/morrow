import Foundation

/// Strip things the hosts never need before text goes to a model: email addresses, phone numbers, long digit runs
/// (account, card, ticket numbers), tokens. Names and subjects stay: the show is about your day.
public enum Redact {
    static let rules: [(String, String)] = [
        (#"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}"#, "(email)"),
        (#"\b(?:xox[abposr]|ghp|gho|github_pat|sk|tk|pk)[-_][A-Za-z0-9_-]{8,}"#, "(token)"),
        (#"\+?\d[\d \-()]{8,}\d"#, "(number)"),
        (#"\b[A-Z]{2}\d{2}[A-Z0-9]{10,30}\b"#, "(account)"),   // IBAN
    ]

    public static func text(_ s: String) -> String {
        var t = s
        for (p, r) in rules { t = t.replacingOccurrences(of: p, with: r, options: .regularExpression) }
        return t
    }

    /// Mail bodies: drop quoted replies and signatures, squash whitespace, cap length.
    public static func body(_ s: String, max: Int = 600) -> String {
        var lines: [String] = []
        for l in s.components(separatedBy: .newlines) {
            let t = l.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix(">") { continue }
            if t.range(of: #"^On .+ wrote:$"#, options: .regularExpression) != nil { break }
            if t == "--" || t.hasPrefix("Sent from my") { break }
            if !t.isEmpty { lines.append(t) }
        }
        let joined = lines.joined(separator: " ").replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        return text(String(joined.prefix(max)))
    }
}
