import XCTest
@testable import MorrowKit

func fixture(_ name: String) throws -> Data {
    let url = try XCTUnwrap(Bundle.module.url(forResource: name, withExtension: nil, subdirectory: "Fixtures"))
    return try Data(contentsOf: url)
}

final class ScriptTests: XCTestCase {
    let cast = [CastMember.juno, CastMember.ravi]

    func testSpeakersMapAndUnknownAlternates() {
        let raw: [JSON] = [["speaker": "Juno", "text": "Morning!"], ["speaker": "RAVI", "text": "Is it."],
                           ["speaker": "narrator", "text": "Who's this?"], ["speaker": "", "text": "  "]]
        let lines = Script.normalize(raw, cast: cast)
        XCTAssertEqual(lines.map(\.speaker), ["juno", "ravi", "juno"])
        XCTAssertEqual(lines.map(\.id), [0, 1, 2])
    }

    func testCleanKeepsAllowedTagsOnly() {
        XCTAssertEqual(Script.clean("[laughs] OK *fine* (sighs) see https://x.com/a [camera pans] [SARCASTIC] sure"),
                       "[laughs] OK fine [sighs] see [sarcastic] sure")
        XCTAssertEqual(Script.clean("It's at 5 (or maybe 6)."), "It's at 5 (or maybe 6).")
    }

    func testLongLinesSplitAtSentences() {
        let long = Array(repeating: "This sentence is about forty characters.", count: 80).joined(separator: " ")
        let lines = Script.normalize([["speaker": "ravi", "text": long]], cast: cast)
        XCTAssertGreaterThan(lines.count, 1)
        XCTAssertTrue(lines.allSatisfy { $0.text.count <= ElevenLabs.maxChars - 100 && $0.speaker == "ravi" })
        XCTAssertEqual(lines.map(\.text).joined(separator: " "), long)
    }

    func testChunksRespectLimitAndStartSmall() {
        let lines = (0..<40).map { Line(id: $0, speaker: $0 % 2 == 0 ? "juno" : "ravi",
                                        text: String(repeating: "word ", count: 30)) }
        let chunks = Script.chunks(lines)
        XCTAssertEqual(chunks.first?.count, 3)
        XCTAssertTrue(chunks.allSatisfy { Script.spokenChars($0) <= ElevenLabs.maxChars })
        XCTAssertEqual(chunks.flatMap { $0 }.map(\.id), Array(0..<40))
    }
}

final class ElevenLabsTests: XCTestCase {
    func testTakeTimesPerInputLine() throws {
        let d = try XCTUnwrap(try JSONSerialization.jsonObject(with: fixture("dialogue.json")) as? JSON)
        let take = try ElevenLabs.parseTake(d, inputCount: 3, characters: 60)
        XCTAssertEqual(take.audio, Data("ID3fakeaudio".utf8))
        XCTAssertEqual(take.times[0]?.start, 0)
        XCTAssertEqual(take.times[1]?.start, 2.5)
        XCTAssertEqual(take.times[1]?.end, 5.0)            // two segments merged
        XCTAssertEqual(take.times[2]?.start, 5.0)          // untimed line slotted after the last one
        XCTAssertEqual(take.duration, 5.45, accuracy: 0.01)
    }
}

final class EpisodeTests: XCTestCase {
    func testTimelineLookups() {
        var e = Episode(showID: "daily", number: 1, title: "t", day: "2026-12-14", cast: [.juno, .ravi])
        e.chapters = [Chapter(id: 0, key: "a", title: "A", teaser: "", minutes: 1,
                              lines: [Line(id: 0, speaker: "juno", text: "hi", chunk: 0, start: 0, end: 2),
                                      Line(id: 1, speaker: "ravi", text: "yo", chunk: 1, start: 0.5, end: 3)]),
                      Chapter(id: 1, key: "b", title: "B", teaser: "", minutes: 2,
                              lines: [Line(id: 1000, speaker: "juno", text: "next", chunk: 2, start: 0, end: 4)])]
        e.chunks = [AudioChunk(file: "x", duration: 2.2, chapter: 0), AudioChunk(file: "y", duration: 3.1, chapter: 0),
                    AudioChunk(file: "z", duration: 4.2, chapter: 1)]
        XCTAssertEqual(e.duration, 9.5, accuracy: 0.001)
        XCTAssertEqual(e.line(at: 1)?.id, 0)
        XCTAssertEqual(e.line(at: 2.8)?.id, 1)
        XCTAssertEqual(e.line(at: 6)?.id, 1000)
        XCTAssertEqual(e.chapter(at: 6), 1)
        XCTAssertEqual(e.chapterStart(1) ?? -1, 5.3, accuracy: 0.001)
        XCTAssertEqual(e.minutesLabel, "1 MIN")
    }

    func testShowIsDue() {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
        let monday = Date(timeIntervalSince1970: 1_797_206_400)   // Mon 14 Dec 2026 00:00 UTC
        var s = Show(name: "LEDGER", topic: "fintech", cadence: "Daily", minutes: 6, colorHex: "", inkHex: "",
                     letter: "L", guest: nil)
        XCTAssertTrue(s.isDue(now: monday, calendar: cal))
        s.lastMade = monday.addingTimeInterval(3600)
        XCTAssertFalse(s.isDue(now: monday.addingTimeInterval(7200), calendar: cal))
        s.cadence = "Fridays"
        XCTAssertFalse(s.isDue(now: monday.addingTimeInterval(86400 * 3), calendar: cal))   // Thursday
        XCTAssertTrue(s.isDue(now: monday.addingTimeInterval(86400 * 4), calendar: cal))    // Friday
        s.cadence = "Weekly"
        XCTAssertTrue(s.isDue(now: monday.addingTimeInterval(86400 * 8), calendar: cal))
    }
}

final class BudgetTests: XCTestCase {
    func testCapSharesAndLength() {
        var saved: [SpendEntry] = []
        let b = Budget(cap: 1.0, persist: { saved = $0 })
        XCTAssertTrue(b.canSpend(0.9))
        b.record(.daily, 0.46, what: "x")
        XCTAssertTrue(b.frugal(.daily))
        XCTAssertFalse(b.frugal(.topics))
        b.record(.topics, 0.3, what: "y")
        XCTAssertTrue(b.frugal(.cutin))                 // day is 76% spent
        XCTAssertEqual(b.lengthFactor(), 0.7)
        XCTAssertThrowsError(try b.check(0.3))
        XCTAssertEqual(saved.count, 2)
        XCTAssertEqual(b.left, 0.24, accuracy: 0.0001)
    }

    func testResetsAtUTCMidnight() {
        var now = Date(timeIntervalSince1970: 1_797_206_400 - 60)
        let b = Budget(cap: 1, now: { now })
        b.record(.daily, 0.9, what: "")
        XCTAssertEqual(b.spentToday(), 0.9, accuracy: 0.001)
        now = now.addingTimeInterval(120)
        XCTAssertEqual(b.spentToday(), 0)
    }
}

final class ParsingTests: XCTestCase {
    func testJSONFromChattyReply() {
        XCTAssertEqual(parseJSONObject("```json\n{\"a\": 1}\n```")?["a"] as? Int, 1)
        XCTAssertEqual((parseJSONObject("Sure! {\"b\": [1,2]} ok")?["b"] as? [Int]), [1, 2])
        XCTAssertNil(parseJSONObject("no json"))
    }

    func testRSS() throws {
        let feed = try RSS.parse(try fixture("feed.xml"), podcastID: "p")
        XCTAssertEqual(feed.title, "Signal & Noise")
        XCTAssertEqual(feed.author, "Test Studio")
        XCTAssertEqual(feed.image, "https://example.com/art.jpg")
        XCTAssertEqual(feed.summary, "A show about hardware .")
        XCTAssertEqual(feed.episodes.map(\.id), ["ep-2", "ep-1"])
        XCTAssertEqual(feed.episodes[0].duration, 3723)
        XCTAssertEqual(feed.episodes[1].duration, 754)
        XCTAssertNotNil(feed.episodes[0].published)
    }

    func testRedaction() {
        XCTAssertEqual(Redact.text("mail maya@hcb.org or call +971 50 123 4567, token ghp_abcdefghijk123"),
                       "mail (email) or call (number), token (token)")
        XCTAssertEqual(Redact.body("Thanks!\n\n> old quoted\nOn Mon, Maya wrote:\nmore"), "Thanks!")
    }
}

final class InterestsTests: XCTestCase {
    func testSignalsAndSuggestion() {
        var list = Interests.apply([.mentioned(term: "E-ink displays", count: 3), .mentioned(term: "fintech", count: 1)], to: [])
        list = Interests.apply([.skipped(term: "fintech"), .skipped(term: "fintech")], to: list)
        XCTAssertNil(list.first { $0.id == "fintech" })
        let s = Interests.suggestion(list, shows: [])
        XCTAssertEqual(s?.term, "E-ink displays")
        let show = Show(name: "PAPERLIKE", topic: "e-ink displays", cadence: "Weekly", minutes: 10, colorHex: "",
                        inkHex: "", letter: "P", guest: nil)
        XCTAssertNil(Interests.suggestion(list, shows: [show]))
        let pinned = Interests.syncPinned(list, terms: ["motion design"])
        XCTAssertEqual(Interests.top(pinned).first, "motion design")
    }

    func testServiceErrorsStayReadable() {
        XCTAssertEqual(ServiceError("Podcast feed", 404, "<!doctype html><html>").errorDescription, "Podcast feed couldn't find that (404).")
        XCTAssertEqual(ServiceError("Feed", 500, "<html><body>oops</body></html>").errorDescription, "Feed said 500.")
        XCTAssertEqual(ServiceError("Hack Club AI", 400, #"{"error":{"message":"bad model"}}"#).errorDescription, "Hack Club AI said 400: bad model")
        XCTAssertEqual(ServiceError("Exa", 500, "line one\nline two").errorDescription, "Exa said 500: line one")
        XCTAssertEqual(ServiceError("ElevenLabs", 400, #"{"detail":{"message":"voice not found"}}"#).errorDescription, "ElevenLabs said 400: voice not found")
        XCTAssertEqual(ServiceError("Composio", 403, #"{"error":{"message":"requires \"tool_execution\" write access"}}"#).errorDescription,
                       "Composio key can't run tools. In Composio › Settings › API keys, give it tool_execution (write) access, or make a new key.")
        XCTAssertEqual(ServiceError("Slack", 403, "").errorDescription, "Slack didn't accept the key. Check it in You › Keys.")
    }

    func testNewsTopicsBecomeSearchTerms() {
        XCTAssertEqual(FreeNews.searchTerms("Tech, AI and Hack Club: the most important news today"), #"Tech OR AI OR "Hack Club""#)
        XCTAssertEqual(FreeNews.searchTerms("Dubai and the UAE"), #"Dubai OR "the UAE""#)
        XCTAssertEqual(FreeNews.searchTerms("Science and fun stuff"), "Science")
        XCTAssertEqual(FreeNews.searchTerms("World headlines"), "World headlines")
        XCTAssertEqual(FreeNews.searchTerms("e-ink displays"), "e-ink displays")
    }

    func testRawLinesFindsTheDialogue() {
        func n(_ j: JSON) -> [String] { Script.normalize(Script.rawLines(j), cast: [.juno, .ravi]).map { "\($0.speaker)|\($0.text)" } }
        XCTAssertEqual(n(["lines": [["speaker": "Juno", "text": "Hi"]]]), ["juno|Hi"])
        XCTAssertEqual(n(["dialogue": [["who": "RAVI", "line": "Yo"]]]), ["ravi|Yo"])
        XCTAssertEqual(n(["chapter": ["title": "x", "turns": [["host": "juno", "content": "A"]]]]), ["juno|A"])
        XCTAssertEqual(n(["script": "Juno: one\nRavi: two"]), ["juno|one", "ravi|two"])
        XCTAssertEqual(n(["title": "Today: news", "lines": ["Ravi: hey"]]), ["ravi|hey"])
        XCTAssertEqual(n(["title": "Today: news"]), [])
    }
}
