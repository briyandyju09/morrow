import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public typealias JSON = [String: Any]

public struct ServiceError: Error, LocalizedError, Equatable {
    public var service: String
    public var status: Int
    public var message: String
    public init(_ service: String, _ status: Int, _ message: String) {
        self.service = service; self.status = status; self.message = message
    }
    public var errorDescription: String? {
        switch status {
        case 401: return "\(service) didn't accept the key. Check it in You › Keys."
        case 403:
            if message.contains("tool_execution") {
                return "\(service) key can't run tools. In Composio › Settings › API keys, give it tool_execution (write) access, or make a new key."
            }
            let d = detail
            return d.isEmpty ? "\(service) didn't accept the key. Check it in You › Keys." : "\(service) refused: \(d)"
        case 429: return "\(service) is rate-limiting us. Try again in a minute."
        case 0: return "\(service): \(message)"
        case 404: return "\(service) couldn't find that (404)."
        default:
            let d = detail
            return d.isEmpty ? "\(service) said \(status)." : "\(service) said \(status): \(d)"
        }
    }

    /// A short, readable reason: the API's own error message if it sent JSON, never an HTML page.
    public var detail: String {
        let t = message.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.hasPrefix("<") { return "" }
        if let data = t.data(using: .utf8), let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            for k in ["error", "detail"] {
                if let e = j[k] as? [String: Any], let m = e["message"] as? String { return String(m.prefix(140)) }
            }
            if let m = (j["error"] as? String) ?? (j["message"] as? String) ?? (j["detail"] as? String) { return String(m.prefix(140)) }
        }
        let line = t.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        return line.count > 140 ? String(line.prefix(140)) + "…" : line
    }
}

public enum HTTP {
    public static let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 120
        c.timeoutIntervalForResource = 300
        return URLSession(configuration: c)
    }()

    /// Lets tests answer requests without the network.
    public static var stub: ((URLRequest) throws -> (Data, Int))?

    public static func send(_ req: URLRequest, service: String) async throws -> Data {
        if let stub {
            let (data, status) = try stub(req)
            if status >= 400 { throw ServiceError(service, status, String(decoding: data, as: UTF8.self)) }
            return data
        }
        let holder = TaskHolder()
        let (data, status): (Data, Int) = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { cont in
                let t = session.dataTask(with: req) { data, resp, err in
                    if let err { cont.resume(throwing: ServiceError(service, 0, err.localizedDescription)); return }
                    cont.resume(returning: (data ?? Data(), (resp as? HTTPURLResponse)?.statusCode ?? 0))
                }
                holder.set(t)
                t.resume()
            }
        } onCancel: { holder.cancel() }
        if status >= 400 || status == 0 {
            throw ServiceError(service, status, String(decoding: data.prefix(600), as: UTF8.self))
        }
        return data
    }

    public static func request(_ method: String, _ url: URL, headers: [String: String] = [:], body: Any? = nil,
                               timeout: TimeInterval = 120) throws -> URLRequest {
        var r = URLRequest(url: url, timeoutInterval: timeout)
        r.httpMethod = method
        for (k, v) in headers { r.setValue(v, forHTTPHeaderField: k) }
        if let body {
            r.httpBody = try JSONSerialization.data(withJSONObject: body)
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return r
    }

    public static func json(_ method: String, _ url: URL, headers: [String: String] = [:], body: Any? = nil,
                            service: String, timeout: TimeInterval = 120) async throws -> Any {
        var h = headers
        h["Accept"] = h["Accept"] ?? "application/json"
        let data = try await send(try request(method, url, headers: h, body: body, timeout: timeout), service: service)
        if data.isEmpty { return JSON() }
        do { return try JSONSerialization.jsonObject(with: data) } catch {
            throw ServiceError(service, 0, "unreadable reply: \(String(decoding: data.prefix(200), as: UTF8.self))")
        }
    }

    public static func object(_ method: String, _ url: URL, headers: [String: String] = [:], body: Any? = nil,
                              service: String, timeout: TimeInterval = 120) async throws -> JSON {
        (try await json(method, url, headers: headers, body: body, service: service, timeout: timeout) as? JSON) ?? [:]
    }

    public static func url(_ base: String, _ query: [String: String] = [:]) -> URL {
        var c = URLComponents(string: base)!
        if !query.isEmpty { c.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) } }
        return c.url!
    }
}

/// Lets a cancelled Swift task cancel its network request (so timeouts actually free things up).
final class TaskHolder {
    private let lock = NSLock()
    private var task: URLSessionDataTask?
    private var cancelled = false
    func set(_ t: URLSessionDataTask) {
        lock.lock(); task = t; let c = cancelled; lock.unlock()
        if c { t.cancel() }
    }
    func cancel() {
        lock.lock(); cancelled = true; let t = task; lock.unlock()
        t?.cancel()
    }
}

// Small helpers for digging through loosely shaped JSON.
public extension Dictionary where Key == String, Value == Any {
    func str(_ k: String) -> String? {
        if let s = self[k] as? String { return s }
        if let n = self[k] as? NSNumber { return n.stringValue }
        return nil
    }
    func num(_ k: String) -> Double? {
        if let n = self[k] as? NSNumber { return n.doubleValue }
        if let s = self[k] as? String { return Double(s) }
        return nil
    }
    func obj(_ k: String) -> JSON? { self[k] as? JSON }
    func arr(_ k: String) -> [JSON] { (self[k] as? [Any])?.compactMap { $0 as? JSON } ?? [] }
}

public func isoDate(_ s: String?) -> Date? {
    guard let s, !s.isEmpty else { return nil }
    let f = ISO8601DateFormatter()
    if let d = f.date(from: s) { return d }
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return f.date(from: s)
}

public func isoString(_ d: Date) -> String { ISO8601DateFormatter().string(from: d) }
