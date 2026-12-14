import Foundation
import MorrowKit

/// Demo mode: the design's screens with sample data and no keys or audio. Used for screenshots and to look around.
enum Demo {
    static func starterShows() -> [Show] { [] }

    static func populate(_ store: Store, making: Bool = false) {
        var s = Settings()
        s.name = "Bri"
        s.interestList = ["e-ink displays", "fintech"]
        store.settings = s

        let today = Day.string()
        let cal = Calendar.current
        func show(_ name: String, _ topic: String, _ cadence: String, _ minutes: Int, _ colour: (String, String),
                  _ letter: String, _ guest: String, made: Int?) -> Show {
            var sh = Show(id: name.lowercased().replacingOccurrences(of: " ", with: "-"), name: name, topic: topic,
                          cadence: cadence, minutes: minutes, colorHex: colour.0, inkHex: colour.1, letter: letter,
                          guest: CastMember(key: "guest", name: guest, voiceID: "onwK4e9ZLuTAKqWW03F9", colorHex: colour.0,
                                            role: .guest, persona: "An expert on \(topic)."))
            sh.lastMade = made.flatMap { cal.date(byAdding: .day, value: -$0, to: Date()) }
            sh.episodeCount = made == nil ? 0 : 6
            return sh
        }
        let p = Studio.palette
        let topicShows = [
            show("THE SOLDER HOUR", "Hardware", "Weekly", 18, p[0], "S", "Priya", made: nil),
            show("LEDGER", "Fintech", "Daily", 6, p[1], "$", "Omar", made: 0),
            show("KEYFRAME", "Motion design", "Fridays", 12, p[2], "K", "Lena", made: 3),
            show("ADMIT", "Admissions", "Tuesdays", 10, p[3], "A", "Dev", made: nil),
        ]
        store.shows = topicShows

        store.save(episode: making ? makingEpisode(today) : episode(today))
        var older = episode(Day.string(Date().addingTimeInterval(-86400)))
        older.id = "demo-213"; older.number = 213; older.title = "The Great Printer Standoff"; older.finished = true
        older.created = Date().addingTimeInterval(-86400)
        store.save(episode: older)
        var ledger = Episode(id: "demo-ledger", showID: "ledger", number: 6, title: "Cards, but make them virtual",
                             subtitle: "Fintech", day: today, cast: [.juno, .ravi] + [topicShows[1].guest!])
        ledger.stage = .ready
        ledger.chapters = [Chapter(id: 0, key: "new", title: "What's new", teaser: "virtual cards everywhere", minutes: 2, stage: .ready),
                           Chapter(id: 1, key: "deep", title: "Deep dive", teaser: "how interchange works", minutes: 3, stage: .ready),
                           Chapter(id: 2, key: "take", title: "The take", teaser: "omar is not convinced", minutes: 1, stage: .ready)]
        ledger.chunks = [AudioChunk(file: "", duration: 120, chapter: 0), AudioChunk(file: "", duration: 180, chapter: 1),
                         AudioChunk(file: "", duration: 60, chapter: 2)]
        ledger.sources = [SourceLink(title: "The quiet rise of virtual cards", url: "https://example.com/virtual-cards"),
                          SourceLink(title: "Interchange, explained", url: "https://example.com/interchange")]
        ledger.notes = "Why every startup suddenly issues virtual cards, how interchange pays for it, and Omar's case that it won't last."
        ledger.created = Date().addingTimeInterval(-3600)
        store.save(episode: ledger)

        store.interests = [Interest(term: "E-ink displays", score: 6, mentions: 3),
                           Interest(term: "fintech", score: 5, mentions: 2, pinned: true),
                           Interest(term: "motion design", score: 3, mentions: 1)]
        var bible = ShowBible(); bible.nextEpisodeNumber = 215
        store.bible = bible

        let pod = Podcast(title: "Signal & Noise", author: "Two engineers", artworkURL: "", feedURL: "https://example.com/feed",
                          summary: "Hardware, honestly.")
        let pod2 = Podcast(title: "Gulf Business Daily", author: "Newsroom", artworkURL: "", feedURL: "https://example.com/feed2")
        store.podcasts = [pod, pod2]
        store.podcastEpisodes = [
            PodcastEpisode(id: "p1", podcastID: pod.id, title: "E-ink, explained", published: Date().addingTimeInterval(-86400),
                           audioURL: "https://example.com/1.mp3", duration: 2900, summary: "Why paper-like screens are back."),
            PodcastEpisode(id: "p2", podcastID: pod.id, title: "Solder basics", published: Date().addingTimeInterval(-8 * 86400),
                           audioURL: "https://example.com/2.mp3", duration: 1800, summary: "Irons, flux, regret."),
            PodcastEpisode(id: "p3", podcastID: pod2.id, title: "Dubai's metro expansion", published: Date(),
                           audioURL: "https://example.com/3.mp3", duration: 1200, summary: "The Blue Line, costed."),
        ]
    }

    /// EP 214, as on the Today and Now playing PNGs: 1:40 + 2:10 + 1:30 + 3:44.
    static func episode(_ day: String) -> Episode {
        var e = Episode(id: "demo-214", showID: Show.dailyID, number: 214, title: "Tuition Moves, Venues Wobble",
                        subtitle: "With Juno & Ravi", day: day, cast: [.juno, .ravi])
        e.stage = .ready
        let script: [(String, String, String, Double, [(String, String)])] = [
            ("your_day", "Your day", "tuition moved to 5", 100, [
                ("juno", "[laughs] Good morning, Bri! This is Morrow, episode two-fourteen."),
                ("ravi", "Monday. Again. Somehow."),
                ("juno", "Big one first: physics tuition moved to five, not four."),
                ("ravi", "So you get an extra hour to pretend you did the worksheet."),
            ]),
            ("needs_you", "HCB", "two replies waiting", 130, [
                ("ravi", "Two HCB replies are waiting. One's from Hollow Pines, whose card got declined."),
                ("juno", "Looks like a category block. Lift it and tell Maya to retry, and you're done."),
                ("ravi", "Short and sweet. Five minutes, tops."),
                ("juno", "The other one's a receipts question. Easy."),
            ]),
            ("stardust", "Stardust", "venue hold ends thu", 90, [
                ("juno", "Stardust! The venue hold ends Thursday."),
                ("ravi", "And nobody has signed anything. Classic."),
            ]),
            ("your_topics", "Your topics", "e-ink, fintech", 224, [
                ("juno", "Your topics: e-ink came up three times this week. We noticed."),
                ("ravi", "Dubai is testing e-ink road signs. Low power, readable in the sun."),
                ("juno", "And in fintech, virtual cards are eating the world."),
                ("ravi", "That's the show. Go be on time for once."),
            ]),
        ]
        var lineID = 0
        for (i, (key, title, teaser, dur, lines)) in script.enumerated() {
            var ch = Chapter(id: i, key: key, title: title, teaser: teaser, minutes: dur / 60, stage: .ready)
            let step = dur / Double(lines.count)
            for (n, (who, text)) in lines.enumerated() {
                // Put the HCB exchange where the PNG shows it: Juno's line at 3:12.
                let start = i == 1 ? [70.0, 88.0, 104.0, 112.0][n] : Double(n) * step
                let end = i == 1 ? [87.0, 103.0, 111.0, 125.0][n] : start + step - 0.5
                ch.lines.append(Line(id: lineID, speaker: who, text: text, chunk: i, start: start, end: end))
                lineID += 1
            }
            e.chapters.append(ch)
            e.chunks.append(AudioChunk(file: "", duration: dur, chapter: i))
        }
        e.sources = [SourceLink(title: "Dubai trials e-ink road signs", url: "https://example.com/eink-signs")]
        return e
    }

    /// Today's show while it's still being made (for the "making" screenshot).
    static func makingEpisode(_ day: String) -> Episode {
        var e = episode(day)
        e.stage = .recording
        e.chunks = [e.chunks[0]]
        e.chapters[1].stage = .recording
        e.chapters[2].stage = .writing
        e.chapters[3].stage = .writing
        for i in 1..<4 { for n in e.chapters[i].lines.indices { e.chapters[i].lines[n].chunk = nil } }
        return e
    }
}
