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
        if url.contains("/exa/search") {
            return reply(["results": [["title": "UAE launches e-ink road signs", "url": "https://news.example/1",
                                       "publishedDate": "2026-12-13", "text": "Dubai is testing low-power signs."]],
                          "costDollars": ["total": 0.005]])
        }
        if url.contains("/chat/completions") {
            let sys = ((body["messages"] as? [JSON])?.first?["content"] as? String) ?? ""
            let content: JSON
            if sys.contains("You are the producer") {
                content = ["title": "Tuition Tuesday Energy", "gag": "Ravi's sponsor: Sand Inc.",
                           "chapters": [["key": "your_day", "title": "Your day", "teaser": "tuition at five",
                                         "minutes": 1, "facts": ["Physics tuition 17:00"]],
                                        ["key": "news", "title": "News", "teaser": "e-ink road signs", "minutes": 1,
                                         "facts": ["Dubai tests e-ink signs"]]]]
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
            let inputs = body.arr("inputs")
            lock.lock(); elInputs.append(inputs); lock.unlock()
            var segs: [JSON] = []
            for (i, _) in inputs.enumerated() {
                segs.append(["voice_id": "v", "start_time_seconds": Double(i) * 2, "end_time_seconds": Double(i) * 2 + 1.8,
                             "character_start_index": 0, "character_end_index": 1, "dialogue_input_index": i])
            }
            return reply(["audio_base64": Data("mp3".utf8).base64EncodedString(), "voice_segments": segs])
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
}
