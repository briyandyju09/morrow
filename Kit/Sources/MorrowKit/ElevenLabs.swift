import Foundation

/// ElevenLabs v3 Text-to-Dialogue: several voices in one natural take, with timings for each line.
public final class ElevenLabs {
    public static let base = "https://api.elevenlabs.io"
    /// The API asks to keep each request's text at or under 2,000 characters.
    public static let maxChars = 1800
    let secrets: SecretStore
    public var model = "eleven_v3"

    public init(secrets: SecretStore) { self.secrets = secrets }

    var headers: [String: String] { ["xi-api-key": secrets.get(.elevenLabs) ?? ""] }
    public var configured: Bool { secrets.get(.elevenLabs) != nil }

    public struct Take {
        public var audio: Data
        /// Start/end of each input line, in seconds, within this audio.
        public var times: [Int: (start: Double, end: Double)]
        public var duration: Double
        public var characters: Int
    }

    public struct Voice: Hashable, Identifiable {
        public var id: String
        public var name: String
        public var description: String
        public var previewURL: String?
    }

    public func dialogue(_ inputs: [(text: String, voiceID: String)], previousText: String? = nil,
                         nextText: String? = nil, seed: Int? = nil) async throws -> Take {
        guard configured else { throw ServiceError("ElevenLabs", 401, "no key") }
        var body: JSON = ["inputs": inputs.map { ["text": $0.text, "voice_id": $0.voiceID] }, "model_id": model]
        if let p = previousText?.suffix(100), !p.isEmpty { body["previous_text"] = String(p) }
        if let n = nextText?.prefix(100), !n.isEmpty { body["future_text"] = String(n) }
        if let seed { body["seed"] = seed }
        let url = HTTP.url("\(Self.base)/v1/text-to-dialogue/with-timestamps", ["output_format": "mp3_44100_128"])
        let d = try await HTTP.object("POST", url, headers: headers, body: body, service: "ElevenLabs", timeout: 180)
        return try Self.parseTake(d, inputCount: inputs.count, characters: inputs.reduce(0) { $0 + $1.text.count })
    }

    /// Turns the with-timestamps reply into audio plus per-line times.
    static func parseTake(_ d: JSON, inputCount: Int, characters: Int) throws -> Take {
        guard let b64 = d.str("audio_base64"), let audio = Data(base64Encoded: b64) else {
            throw ServiceError("ElevenLabs", 0, "no audio in the reply")
        }
        var times: [Int: (Double, Double)] = [:]
        for s in d.arr("voice_segments") {
            guard let i = s.num("dialogue_input_index").map(Int.init), let a = s.num("start_time_seconds"),
                  let b = s.num("end_time_seconds") else { continue }
            if let old = times[i] { times[i] = (min(old.0, a), max(old.1, b)) } else { times[i] = (a, b) }
        }
        var duration = times.values.map(\.1).max() ?? 0
        let align = d.obj("alignment") ?? d.obj("normalized_alignment") ?? [:]
        if let ends = align["character_end_times_seconds"] as? [Any], let last = ends.last as? NSNumber {
            duration = max(duration, last.doubleValue)
        }
        // Lines the API didn't time (rare): spread them in the gaps so the transcript still moves.
        for i in 0..<inputCount where times[i] == nil {
            let prev = (0..<i).compactMap { times[$0]?.1 }.last ?? 0
            let next = ((i + 1)..<max(inputCount, i + 1)).compactMap { times[$0]?.0 }.first ?? duration
            times[i] = (prev, max(prev, next))
        }
        if duration == 0 { duration = Double(characters) / 15 }
        return Take(audio: audio, times: times, duration: duration + 0.15, characters: characters)
    }

    public func voices() async throws -> [Voice] {
        let d = try await HTTP.object("GET", URL(string: "\(Self.base)/v1/voices")!, headers: headers,
                                      service: "ElevenLabs", timeout: 30)
        return d.arr("voices").compactMap { v in
            guard let id = v.str("voice_id"), let name = v.str("name") else { return nil }
            let labels = v.obj("labels") ?? [:]
            let desc = [labels.str("description") ?? labels.str("descriptive"), labels.str("accent"), labels.str("gender"),
                        labels.str("age")].compactMap { $0 }.joined(separator: " · ")
            return Voice(id: id, name: name, description: desc, previewURL: v.str("preview_url"))
        }.sorted { $0.name < $1.name }
    }

    /// Credits used and left this billing period.
    public func subscription() async throws -> (used: Int, limit: Int, resets: Date?) {
        let d = try await HTTP.object("GET", URL(string: "\(Self.base)/v1/user/subscription")!, headers: headers,
                                      service: "ElevenLabs", timeout: 20)
        let reset = d.num("next_character_count_reset_unix").map { Date(timeIntervalSince1970: $0) }
        return (Int(d.num("character_count") ?? 0), Int(d.num("character_limit") ?? 0), reset)
    }
}
