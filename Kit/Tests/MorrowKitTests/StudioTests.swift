import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import MorrowKit

final class FakePhone: PhoneData {
    func calendar() async -> [Item] {
        [Item(source: "calendar", kind: "event", title: "Physics tuition", detail: "17:00–18:30", when: Date().addingTimeInterval(3600))]
    }
    func reminders() async -> [Item] { [Item(source: "reminders", kind: "due", title: "Return library book")] }
    func location() async -> (lat: Double, lon: Double, place: String)? { (25.1, 55.2, "Dubai") }
}

/// A fake internet: answers each service the way the real one would.
final class FakeNet {
    var calls: [String] = []
    var elInputs: [[JSON]] = []
    var chatBodies: [JSON] = []
    /// Simulate Hack Club's Exa running out of balance.
    var exaFails = false
    /// Simulate a thinking model using all of max_tokens on the first try.
    var emptyFirstReply = false
    /// How the writer model shapes its script: "lines" (as asked), "strings" ("Juno: …"), "pairs" ({"juno": "…"}).
    var scriptShape = "lines"
    let lock = NSLock()

    func handle(_ r: URLRequest) throws -> (Data, Int) {
        let url = r.url!.absoluteString
        lock.lock(); calls.append(url); lock.unlock()
        let body = r.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) as? JSON } ?? [:]
        func reply(_ o: Any) -> (Data, Int) { (try! JSONSerialization.data(withJSONObject: o), 200) }

        if url.contains("open-meteo") {
            return reply(["current": ["temperature_2m": 24.6, "apparent_temperature": 25, "weather_code": 0],
                          "daily": ["temperature_2m_max": [27], "temperature_2m_min": [19], "precipitation_probability_max": [0]]])
        }
        if url.contains("news.google.com/rss") {
            let rss = """
            <?xml version="1.0"?><rss><channel><title>Google News</title>
            <item><title>InkLeaf folds two E Ink screens into one - Notebookcheck</title>
            <link>https://news.google.com/rss/articles/abc</link><pubDate>Thu, 10 Dec 2026 15:18:00 GMT</pubDate>
            <description>&lt;a href="x"&gt;InkLeaf folds two E Ink screens into one&lt;/a&gt;</description>
            <source url="https://www.notebookcheck.net">Notebookcheck</source></item>
            </channel></rss>
            """
            return (Data(rss.utf8), 200)
        }
        if url.contains("wikipedia.org") {
            return reply(["query": ["pages": ["1": ["index": 1, "title": "E Ink",
                                                    "extract": "E Ink is a brand of electronic paper display technology."]]]])
        }
        if url.contains("/exa/search") {
            if exaFails { return (Data(#"{"error":"Insufficient Exa balance"}"#.utf8), 402) }
            return reply(["results": [["title": "UAE launches e-ink road signs", "url": "https://news.example/1",
                                       "publishedDate": "2026-12-13", "text": "Dubai is testing low-power signs."]],
                          "costDollars": ["total": 0.005]])
        }
        if url.contains("/chat/completions") {
            lock.lock(); chatBodies.append(body); let first = chatBodies.count == 1; lock.unlock()
            if emptyFirstReply && first {
                return reply(["choices": [["message": ["content": ""], "finish_reason": "length"]],
                              "usage": ["prompt_tokens": 1000, "completion_tokens": 1600, "cost": 0.001]])
            }
            let sys = ((body["messages"] as? [JSON])?.first?["content"] as? String) ?? ""
            let content: JSON
            if sys.contains("You are the producer") {
                content = ["title": "Tuition Tuesday Energy", "gag": "Ravi's sponsor: Sand Inc.",
                           "chapters": [["key": "your_day", "title": "Your day", "teaser": "tuition at five",
                                         "minutes": 1, "facts": ["Physics tuition 17:00"]],
                                        ["key": "news", "title": "News", "teaser": "e-ink road signs", "minutes": 1,
                                         "facts": ["Dubai tests e-ink signs"]]]]
            } else if scriptShape == "strings" {
                content = ["script": ["Juno: [laughs] Morning! This is Morrow.", "**Ravi:** Tuition at five.", "Juno: Big day."]]
            } else if scriptShape == "pairs" {
                content = ["lines": [["juno": "Morning! This is Morrow."], ["ravi": "Tuition at five."]]]
            } else {
                content = ["lines": [["speaker": "juno", "text": "[laughs] Morning! This is Morrow."],
                                     ["speaker": "ravi", "text": "Tuition at five."],
                                     ["speaker": "juno", "text": "Big day."]]]
            }
            let text = String(data: try JSONSerialization.data(withJSONObject: content), encoding: .utf8)!
            return reply(["choices": [["message": ["content": text]]],
                          "usage": ["prompt_tokens": 1000, "completion_tokens": 300, "cost": 0.002]])
        }
        if url.contains("text-to-dialogue/with-timestamps") {
            if body["previous_text"] != nil || body["future_text"] != nil {
                return (Data(#"{"detail":{"type":"validation_error","message":"previous_text and future_text are not supported by the 'eleven_v3' model."}}"#.utf8), 400)
            }
            let inputs = body.arr("inputs")
            lock.lock(); elInputs.append(inputs); lock.unlock()
            var segs: [JSON] = []
            for (i, _) in inputs.enumerated() {
                segs.append(["voice_id": "v", "start_time_seconds": Double(i) * 2, "end_time_seconds": Double(i) * 2 + 1.8,
                             "character_start_index": 0, "character_end_index": 1, "dialogue_input_index": i])
            }
            return reply(["audio_base64": Data("mp3".utf8).base64EncodedString(), "voice_segments": segs])
        }
        if url.contains("slack.com/api/users.info") {
            return reply(["ok": true, "user": ["real_name": "Rhys Panopio", "profile": ["display_name": "rhys"]]])
        }
        return (Data("{\"error\":\"unexpected \(url)\"}".utf8), 404)
    }
}

final class StudioTests: XCTestCase {
    var dir: URL!
    var net: FakeNet!

    override func setUp() {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("morrow-\(UUID().uuidString)")
        net = FakeNet()
        let n = net!
        HTTP.stub = { try n.handle($0) }
    }

    override func tearDown() {
        HTTP.stub = nil
        try? FileManager.default.removeItem(at: dir)
    }

    func studio(keys: [SecretKey: String] = [.hackClubAI: "k", .elevenLabs: "k"]) -> (Studio, FakePhone) {
        let store = Store(root: dir)
        var s = Settings(); s.name = "Bri"; s.newsTopics = ["Dubai and the UAE"]
        store.settings = s
        let phone = FakePhone()
        return (Studio(store: store, secrets: MemorySecrets(keys), budget: Budget(cap: 1), phone: phone), phone)
    }

    func testDailyEpisodeEndToEnd() async throws {
        let (st, phone) = studio()
        _ = phone
        var updates: [Episode] = []
        let lock = NSLock()
        let ep = try await st.makeDaily { e in lock.lock(); updates.append(e); lock.unlock() }

        XCTAssertEqual(ep.stage, .ready)
        XCTAssertEqual(ep.title, "Tuition Tuesday Energy")
        XCTAssertEqual(ep.chapters.map(\.title), ["Your day", "News"])
        XCTAssertTrue(ep.chapters.allSatisfy { $0.stage == .ready })
        XCTAssertEqual(ep.chunks.count, 2)
        XCTAssertEqual(ep.chunks.map(\.chapter), [0, 1])
        XCTAssertTrue(ep.allLines.allSatisfy { $0.chunk != nil && $0.start != nil })
        XCTAssertEqual(ep.line(at: ep.chunkOffsets[1] + 2.5)?.id, 1001)
        XCTAssertTrue(FileManager.default.fileExists(atPath: st.store.audioURL(ep.chunks[0].file).path))
        XCTAssertEqual(ep.sources.first?.url, "https://news.example/1")
        XCTAssertGreaterThan(ep.costUSD, 0)

        // Progressive: the app saw chapter 1's audio before chapter 2 had any.
        XCTAssertTrue(updates.contains { $0.chunks.count == 1 && $0.chunks[0].chapter == 0 })
        // Voices: Juno and Ravi's voice ids went to ElevenLabs.
        let voices = Set(net.elInputs.flatMap { $0 }.compactMap { $0["voice_id"] as? String })
        XCTAssertEqual(voices, [CastMember.juno.voiceID, CastMember.ravi.voiceID])
        // The tag survived, the story's URL wasn't read out.
        XCTAssertTrue(ep.allLines.contains { $0.text.hasPrefix("[laughs]") })
        // Remembered for tomorrow.
        XCTAssertEqual(st.store.bible.nextEpisodeNumber, 2)
        XCTAssertEqual(st.store.bible.gags.last, "Ravi's sponsor: Sand Inc.")
        XCTAssertNotNil(st.store.episode(ep.id))
        // Without Gmail/Slack keys those sources are skipped, not reported as failures.
        XCTAssertFalse(net.calls.contains { $0.contains("composio") || $0.contains("slack.com") })
    }

    func testBriefTextAndStudy() async {
        let (st, _) = studio()
        let b = await st.gather()
        XCTAssertEqual(b.study.map(\.title), ["Physics tuition"])
        XCTAssertTrue(b.weather?.hasPrefix("Dubai: clear, 25°C") == true)
        let text = b.text(segments: Set(DailySegment.allCases.map(\.rawValue)))
        XCTAssertTrue(text.contains("CALENDAR"))
        XCTAssertTrue(text.contains("UAE launches e-ink road signs"))
        XCTAssertFalse(text.contains("COULDN'T READ"))
    }

    func testCutInMakesAClip() async throws {
        let (st, _) = studio()
        let ep = try await st.makeDaily { _ in }
        let clip = try await st.cutIn(question: "What time is tuition?", episode: ep, at: 1)
        XCTAssertEqual(clip.lines.count, 3)
        XCTAssertTrue(FileManager.default.fileExists(atPath: clip.file.path))
        XCTAssertGreaterThan(clip.duration, 0)
    }

    func testOutOfBudgetStopsCleanly() async {
        let (st, _) = studio()
        st.budget.record(.daily, 1.0, what: "earlier")
        do {
            _ = try await st.makeDaily { _ in }
            XCTFail("should stop")
        } catch {
            XCTAssertTrue(error is BudgetExceeded, "\(error)")
        }
    }

    func testThinkingModelsAreToldNotToThinkAndEmptyRepliesRetry() async throws {
        net.emptyFirstReply = true
        let (st, _) = studio()
        let ep = try await st.makeDaily { _ in }
        XCTAssertEqual(ep.stage, .ready)
        let first = net.chatBodies[0], second = net.chatBodies[1]
        XCTAssertEqual((first["reasoning"] as? JSON)?["effort"] as? String, "none")
        XCTAssertGreaterThan(second["max_tokens"] as? Int ?? 0, first["max_tokens"] as? Int ?? 0)
    }

    func testExaOutOfBalanceFallsBackToGoogleNews() async throws {
        net.exaFails = true
        let (st, _) = studio()
        let stories = try await st.ai.news("e-ink", topic: "E-ink", purpose: .daily)
        XCTAssertEqual(stories.first?.title, "InkLeaf folds two E Ink screens into one")
        XCTAssertEqual(stories.first?.text, "Reported by Notebookcheck.")
        XCTAssertNotNil(st.ai.exaPausedUntil)
        let exaCalls = net.calls.filter { $0.contains("/exa/") }.count
        _ = try await st.ai.news("fintech", topic: "Fintech", purpose: .daily)
        XCTAssertEqual(net.calls.filter { $0.contains("/exa/") }.count, exaCalls, "Exa stays paused after it fails")
    }

    func testTopicShowWorksWithoutExa() async throws {
        net.exaFails = true
        let (st, _) = studio()
        let show = Show(name: "THE SOLDER HOUR", topic: "E-ink displays", cadence: "Weekly", minutes: 2,
                        colorHex: "E4F04A", inkHex: "111111", letter: "S", guest: nil)
        let ep = try await st.makeTopic(show) { _ in }
        XCTAssertEqual(ep.stage, .ready)
        XCTAssertTrue(ep.sources.contains { $0.url.contains("wikipedia.org") || $0.url.contains("news.google.com") })
    }

    func testScriptsInOtherShapesStillRecord() async throws {
        for shape in ["strings", "pairs"] {
            net.scriptShape = shape
            net.elInputs = []
            let (st, _) = studio()
            let ep = try await st.makeDaily { _ in }
            XCTAssertTrue(ep.chapters.allSatisfy { $0.stage == .ready }, "\(shape): \(ep.chapters.map { $0.error ?? "" })")
            let spoken = net.elInputs.flatMap { $0 }.compactMap { $0["text"] as? String }
            XCTAssertTrue(spoken.contains("Morning! This is Morrow.") || spoken.contains("[laughs] Morning! This is Morrow."), "\(shape)")
            XCTAssertFalse(spoken.contains { $0.contains("Juno:") || $0.contains("*") }, "\(shape)")
        }
    }

    func testSlackMarkupReadsLikeText() async {
        let slack = Slack(secrets: MemorySecrets([.slack: "x"]))
        let t = await slack.readable(":e-mail: <https://airtable.com/x|Scratch Institute> questions · <@U9> and <@U1>, see <#C1|hcb-onboarding> &amp; <https://a.b/c>", me: "U1")
        XCTAssertEqual(t, "Scratch Institute questions · @rhys and @you, see #hcb-onboarding &")
    }
}
