import Foundation

/// What the app provides from the phone itself (EventKit, CoreLocation). Tests use a fake.
public protocol PhoneData: AnyObject {
    func calendar() async -> [Item]
    func reminders() async -> [Item]
    func location() async -> (lat: Double, lon: Double, place: String)?
}

public struct CutInClip {
    public var lines: [Line]
    public var file: URL
    public var duration: Double
}

/// Writes and records episodes. Everything runs on the phone: gather → plan → write chapters (in parallel) →
/// record chapters (in order, so playback can start as soon as the first piece lands).
public final class Studio {
    public let store: Store
    public let ai: HackClubAI
    public let voice: ElevenLabs
    public let budget: Budget
    let secrets: SecretStore
    var phone: PhoneData?
    let gmail: Gmail, slack: Slack, github: GitHub, intercom: Intercom

    public init(store: Store, secrets: SecretStore, budget: Budget, phone: PhoneData?) {
        self.store = store; self.secrets = secrets; self.budget = budget; self.phone = phone
        ai = HackClubAI(secrets: secrets, budget: budget)
        voice = ElevenLabs(secrets: secrets)
        gmail = Gmail(secrets: secrets); slack = Slack(secrets: secrets)
        github = GitHub(secrets: secrets); intercom = Intercom(secrets: secrets)
    }

    var settings: Settings { store.settings }

    public var ready: (ok: Bool, missing: [SecretKey]) {
        let missing = SecretKey.allCases.filter { $0.required && secrets.get($0) == nil }
        return (missing.isEmpty, missing)
    }

    // MARK: - Gathering

    public func gather(now: Date = Date()) async -> Brief {
        let s = settings
        var b = Brief()
        b.name = s.name; b.date = now
        let segs = Set(s.dailySegments)
        let topics = Interests.top(Interests.syncPinned(store.interests, terms: s.interestList))
        b.topics = topics

        async let cal: [Item] = phone?.calendar() ?? []
        async let rem: [Item] = phone?.reminders() ?? []
        async let loc = phone?.location()
        async let mail: Result<(inbox: [Item], waiting: [Item]), Error> = attempt(gmail.configured && segs.contains("needs_you")) {
            try await self.gmail.brief(label: { a in s.gmailLabels[a.id] ?? (a.email.components(separatedBy: "@").first ?? "gmail") })
        }
        async let sl: Result<[Item], Error> = attempt(slack.configured && segs.contains("needs_you")) {
            try await self.slack.brief(channels: s.slackChannels)
        }
        async let gh: Result<[Item], Error> = attempt(github.configured && segs.contains("needs_you")) {
            try await self.github.brief(ciRepos: s.githubCIRepos)
        }
        async let ic: Result<[Item], Error> = attempt(intercom.configured && segs.contains("needs_you")) {
            try await self.intercom.brief(adminID: s.intercomAdminID)
        }
        async let news: [Story] = segs.contains("news") ? gatherNews(s.newsTopics) : []
        async let tnews: [Story] = segs.contains("your_topics") ? gatherTopics(topics) : []

        b.calendar = await cal
        b.reminders = await rem
        let place = await loc
        b.weather = await Weather.line(lat: place?.lat ?? s.homeLat, lon: place?.lon ?? s.homeLon,
                                       place: place?.place ?? s.homeLabel)
        switch await mail {
        case .success(let m): b.mail = m.inbox; b.waiting = m.waiting
        case .failure(let e): if !(e is Skipped) { b.failed.append("Gmail") }
        }
        if case .success(let v) = await sl { b.slack = v } else if case .failure(let e) = await sl, !(e is Skipped) { b.failed.append("Slack") }
        if case .success(let v) = await gh { b.github = v } else if case .failure(let e) = await gh, !(e is Skipped) { b.failed.append("GitHub") }
        if case .success(let v) = await ic { b.intercom = v } else if case .failure(let e) = await ic, !(e is Skipped) { b.failed.append("Intercom") }
        b.news = await news
        b.topicNews = await tnews
        let words = s.studyWords.map { $0.lowercased() }
        b.study = (b.calendar + b.reminders).filter { i in
            let t = (i.title + " " + i.detail).lowercased()
            return words.contains { t.contains($0) }
        }
        return b
    }

    struct Skipped: Error {}

    func attempt<T>(_ enabled: Bool, timeout: Double = 25, _ op: @escaping () async throws -> T) async -> Result<T, Error> {
        guard enabled else { return .failure(Skipped()) }
        do { return .success(try await withTimeout(timeout, op)) } catch { return .failure(error) }
    }

    func gatherNews(_ topics: [String]) async -> [Story] {
        await withTaskGroup(of: [Story].self) { g in
            for t in topics.prefix(5) {
                g.addTask { (try? await withTimeout(20) { try await self.ai.news("\(t): the most important news today", topic: t,
                                                                                 count: 4, purpose: .daily) }) ?? [] }
            }
            var all: [Story] = []
            for await s in g { all += s }
            return dedupe(all)
        }
    }

    func gatherTopics(_ topics: [String]) async -> [Story] {
        await withTaskGroup(of: [Story].self) { g in
            for t in topics.prefix(3) {
                g.addTask { (try? await withTimeout(20) { try await self.ai.news(t, topic: t, hours: 96, count: 3,
                                                                                 purpose: .daily, category: nil) }) ?? [] }
            }
            var all: [Story] = []
            for await s in g { all += s }
            return dedupe(all)
        }
    }

    func dedupe(_ s: [Story]) -> [Story] {
        var seen = Set<String>()
        return s.filter { seen.insert($0.url).inserted && seen.insert($0.title.lowercased()).inserted }
    }

    // MARK: - Daily episode

    public func dailyMinutes(_ b: Brief) -> Double {
        let base = min(14, 5 + Double(b.weight) * 0.35)
        return max(4, base * (1 + 0.35 * settings.lengthBias) * budget.lengthFactor())
    }

    @discardableResult
    public func makeDaily(onUpdate: @escaping (Episode) -> Void) async throws -> Episode {
        let s = settings
        var bible = store.bible
        let number = bible.nextEpisodeNumber
        let builder = Builder(store: store, onUpdate: onUpdate,
                              episode: Episode(showID: Show.dailyID, number: number, title: "Your morning",
                                               subtitle: "With \(s.hosts.map(\.name).joined(separator: " & "))",
                                               day: Day.string(), cast: s.hosts))
        let spentBefore = budget.spentToday()
        builder.publish()
        do {
            let brief = await gather()
            let segs = Set(s.dailySegments)
            let material = brief.text(segments: segs)
            let minutes = dailyMinutes(brief)
            let p = Writer.dailyRundown(name: s.name, number: number, minutes: minutes, cast: s.hosts, segments: segs,
                                        brief: material, bible: bible)
            let plan = try await ai.json(system: p.system, user: p.user, model: s.cheapModel, purpose: .daily,
                                         maxTokens: 1600, temperature: 0.7, what: "daily rundown")
            let chapters = Self.chapters(from: plan)
            guard !chapters.isEmpty else { throw ServiceError("Hack Club AI", 0, "the producer planned an empty show") }
            let gag = plan.str("gag") ?? ""
            builder.update {
                $0.title = (plan.str("title") ?? "Your morning").trimmingCharacters(in: .whitespaces)
                $0.chapters = chapters
                $0.sources = brief.newsSources
            }
            store.weekLog = store.weekLog + brief.weekNotes
            try await produce(builder, purpose: .daily, tone: s.dailyTone, gag: gag, showName: "Morrow",
                              dateLine: brief.dateLine, material: material)
            builder.update { $0.costUSD = self.budget.spentToday() - spentBefore }
            bible.nextEpisodeNumber = number + 1
            bible.remember(gag: gag, episode: "EP \(number) · \(builder.episode.title)")
            store.bible = bible
            return builder.finish()
        } catch {
            builder.fail(error)
            throw error
        }
    }

    // MARK: - Topic episode

    @discardableResult
    public func makeTopic(_ show: Show, onUpdate: @escaping (Episode) -> Void) async throws -> Episode {
        let s = settings
        var cast = s.hosts
        if let g = show.guest { cast.append(g) }
        let number = show.episodeCount + 1
        let builder = Builder(store: store, onUpdate: onUpdate,
                              episode: Episode(showID: show.id, number: number, title: show.name,
                                               subtitle: show.topic, day: Day.string(), cast: cast))
        let spentBefore = budget.spentToday()
        builder.publish()
        do {
            // Research never sinks an episode: Exa, else Google News headlines, plus Wikipedia background when
            // the news is thin. With nothing at all, the hosts explain from what they know and say so.
            var research = (try? await ai.news(show.topic, topic: show.topic, hours: 24 * 21, count: 8, purpose: .topics,
                                               chars: 1200, category: nil)) ?? []
            if research.count < 3 || research.allSatisfy({ $0.text.count < 200 }) {
                research += (try? await FreeNews.background(show.topic)) ?? []
            }
            if research.count < 3 {
                research += (try? await ai.news("\(show.topic) explained", topic: show.topic, hours: 24 * 365 * 3, count: 5,
                                                purpose: .topics, chars: 1200, category: nil)) ?? []
            }
            research = dedupe(research)
            let researchText = research.isEmpty
                ? "No sources could be fetched today. Explain the topic from general knowledge, and don't claim any specific recent news."
                : research.enumerated().map { "[\($0.offset + 1)] \($0.element.title) (\($0.element.published.prefix(10)))\n\($0.element.text)" }
                    .joined(separator: "\n\n")
            let minutes = Double(show.minutes) * (1 + 0.25 * s.lengthBias) * budget.lengthFactor()
            let p = Writer.topicRundown(show: show, number: number, minutes: minutes, cast: cast, research: researchText,
                                        name: s.name)
            let plan = try await ai.json(system: p.system, user: p.user, model: s.cheapModel, purpose: .topics,
                                         maxTokens: 1500, temperature: 0.7, what: "\(show.name) rundown")
            let chapters = Self.chapters(from: plan)
            guard !chapters.isEmpty else { throw ServiceError("Hack Club AI", 0, "the producer planned an empty show") }
            let used = (plan["sources"] as? [Any])?.compactMap { ($0 as? NSNumber)?.intValue } ?? []
            let picked = used.isEmpty ? research : used.compactMap { research.indices.contains($0 - 1) ? research[$0 - 1] : nil }
            builder.update {
                $0.title = plan.str("title") ?? show.name
                $0.notes = plan.str("notes") ?? ""
                $0.chapters = chapters
                $0.sources = picked.map { SourceLink(title: $0.title, url: $0.url) }
            }
            try await produce(builder, purpose: .topics, tone: show.tone.ifEmpty(s.topicTone), gag: plan.str("gag") ?? "",
                              showName: show.name, dateLine: Brief().dateLine, material: researchText)
            builder.update { $0.costUSD = self.budget.spentToday() - spentBefore }
            var shows = store.shows
            if let i = shows.firstIndex(where: { $0.id == show.id }) {
                shows[i].episodeCount = number; shows[i].lastMade = Date()
                store.shows = shows
            }
            return builder.finish()
        } catch {
            builder.fail(error)
            throw error
        }
    }

    static func chapters(from plan: JSON) -> [Chapter] {
        var out: [Chapter] = []
        for c in plan.arr("chapters") {
            guard let title = c.str("title"), !title.isEmpty else { continue }
            let i = out.count
            let facts: [String] = (c["facts"] as? [Any])?.compactMap { $0 as? String } ?? []
            out.append(Chapter(id: i, key: c.str("key") ?? "ch\(i)", title: title,
                               teaser: (c.str("teaser") ?? "").lowercased(), minutes: max(0.5, c.num("minutes") ?? 1.5),
                               facts: facts))
        }
        return out
    }

    // MARK: - Production

    func produce(_ b: Builder, purpose: Purpose, tone: String, gag: String, showName: String, dateLine: String,
                 material: String) async throws {
        let s = settings
        let ep = b.episode
        let count = ep.chapters.count
        // Write every chapter at once (chapter 1 is what you're waiting for, but the rest overlap with recording).
        let writers: [Task<[Line], Error>] = ep.chapters.enumerated().map { i, ch in
            Task {
                let model = self.budget.frugal(purpose) ? s.cheapModel : s.strongModel
                let p = Writer.chapter(index: i, count: count, chapter: ch, rundown: ep.chapters, cast: ep.cast,
                                       tone: tone, gag: gag, name: s.name, showName: showName, number: ep.number,
                                       dateLine: dateLine, chars: Script.chars(minutes: ch.minutes),
                                       material: String(material.prefix(9000)))
                b.update { $0.chapters[i].stage = .writing }
                let out = try await self.ai.json(system: p.system, user: p.user, model: model, purpose: purpose,
                                                 maxTokens: max(600, Script.chars(minutes: ch.minutes) / 2 + 400),
                                                 temperature: 0.9, what: "\(showName) ch\(i + 1)")
                let lines = Script.normalize(Script.rawLines(out), cast: ep.cast, firstID: i * 1000)
                if lines.isEmpty { throw ServiceError("Hack Club AI", 0, "\(model) wrote no lines: \(Script.preview(out))") }
                return lines
            }
        }
        var recordedAny = false
        for i in 0..<count {
            let lines: [Line]
            do { lines = try await writers[i].value } catch {
                if error is BudgetExceeded { writers.forEach { $0.cancel() }; throw error }
                b.update { $0.chapters[i].stage = .failed; $0.chapters[i].error = error.localizedDescription }
                continue
            }
            guard !lines.isEmpty else {
                b.update { $0.chapters[i].stage = .failed; $0.chapters[i].error = "the script came back with no lines" }
                continue
            }
            b.update { $0.chapters[i].lines = lines; $0.chapters[i].stage = .recording; $0.stage = .recording }
            do {
                try await record(chapter: i, lines: lines, into: b)
                recordedAny = true
                b.update { $0.chapters[i].stage = .ready }
            } catch let e as ServiceError where e.service == "ElevenLabs" && [401, 402, 403, 429].contains(e.status) {
                writers.forEach { $0.cancel() }
                throw e
            } catch {
                b.update { $0.chapters[i].stage = .failed; $0.chapters[i].error = error.localizedDescription }
            }
        }
        if !recordedAny { throw ServiceError("Morrow", 0, "nothing could be recorded") }
    }

    func record(chapter i: Int, lines: [Line], into b: Builder) async throws {
        let groups = Script.chunks(lines)
        for (k, group) in groups.enumerated() {
            let cast = b.episode.cast
            let inputs = group.map { l in (text: l.text, voiceID: cast.first { $0.key == l.speaker }?.voiceID ?? cast[0].voiceID) }
            let take = try await voice.dialogue(inputs)
            let rel = "\(b.episode.id)/\(i)-\(k).mp3"
            let url = store.audioURL(rel)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try take.audio.write(to: url, options: .atomic)
            b.update { ep in
                let chunkIndex = ep.chunks.count
                ep.chunks.append(AudioChunk(file: rel, duration: take.duration, chapter: i))
                ep.characters += take.characters
                for (n, l) in group.enumerated() {
                    guard let li = ep.chapters[i].lines.firstIndex(where: { $0.id == l.id }) else { continue }
                    ep.chapters[i].lines[li].chunk = chunkIndex
                    ep.chapters[i].lines[li].start = take.times[n]?.start
                    ep.chapters[i].lines[li].end = take.times[n]?.end
                }
            }
        }
    }

    // MARK: - Cut in

    public func cutIn(question: String, episode: Episode, at time: Double) async throws -> CutInClip {
        let s = settings
        let chapterID = episode.chapter(at: time) ?? 0
        let chapter = episode.chapters.first { $0.id == chapterID }
        let current = episode.line(at: time)
        let all = episode.allLines
        let upto = current.flatMap { c in all.firstIndex { $0.id == c.id } } ?? 0
        let recent = Array(all[max(0, upto - 8)...min(upto, max(0, all.count - 1))].prefix(9))
        let context = (chapter?.facts ?? []).joined(separator: "\n") + "\n"
            + episode.sources.prefix(6).map(\.title).joined(separator: "\n")
        let p = Writer.cutIn(question: question, chapter: chapter?.title ?? "the show", recent: all.isEmpty ? [] : recent,
                             cast: episode.cast, name: s.name, showName: episode.showID == Show.dailyID ? "Morrow" : episode.title,
                             context: context)
        let out = try await ai.json(system: p.system, user: p.user,
                                    model: budget.frugal(.cutin) ? s.cheapModel : s.strongModel, purpose: .cutin,
                                    maxTokens: 500, temperature: 0.8, what: "cut-in")
        var lines = Script.normalize(Script.rawLines(out), cast: episode.cast, firstID: 900_000)
        guard !lines.isEmpty else { throw ServiceError("Hack Club AI", 0, "the hosts had nothing to say: \(Script.preview(out))") }
        let inputs = lines.map { l in (text: l.text, voiceID: episode.cast(for: l.speaker)?.voiceID ?? episode.cast[0].voiceID) }
        let take = try await voice.dialogue(inputs)
        let url = store.audioURL("cutins/\(UUID().uuidString).mp3")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try take.audio.write(to: url, options: .atomic)
        for n in lines.indices { lines[n].start = take.times[n]?.start; lines[n].end = take.times[n]?.end; lines[n].chunk = 0 }
        return CutInClip(lines: lines, file: url, duration: take.duration)
    }

    // MARK: - Interests and new shows

    /// Once a day: count topics in the week's notes and fold them into your interests.
    public func learnInterests() async {
        let notes = store.weekLog
        guard notes.count >= 5 else { return }
        let s = settings
        let p = Writer.interests(notes: notes, name: s.name)
        let model = ai.freeModels.first { $0.contains("instruct") || $0.contains("chat") || $0.contains("llama") }
            ?? ai.freeModels.first ?? s.cheapModel
        guard let out = try? await ai.json(system: p.system, user: p.user, model: model, purpose: .interests,
                                           maxTokens: 600, temperature: 0.3, what: "interests") else { return }
        let signals: [Interests.Signal] = out.arr("topics").compactMap { t in
            guard let term = t.str("term") else { return nil }
            return .mentioned(term: term, count: Int(t.num("count") ?? 1))
        }
        store.interests = Interests.syncPinned(Interests.apply(signals, to: store.interests), terms: s.interestList)
    }

    public static let palette: [(String, String)] = [("E4F04A", "111111"), ("1F6B4A", "F1F0EB"), ("F2A7C3", "111111"),
                                                      ("2340D9", "F1F0EB"), ("E8452C", "111111"), ("111111", "E4F04A")]

    /// Turn a topic into a show: a name, a cadence, a length and a recurring guest with their own voice.
    public func designShow(topic: String) async throws -> Show {
        let s = settings
        let existing = store.shows
        let p = Writer.designShow(topic: topic, existing: existing.map(\.name))
        let out = try await ai.json(system: p.system, user: p.user, model: s.cheapModel, purpose: .topics, maxTokens: 400,
                                    temperature: 0.9, what: "new show")
        let name = (out.str("name") ?? topic).uppercased()
        let colours = Self.palette[existing.count % Self.palette.count]
        let used = Set(existing.compactMap { $0.guest?.voiceID })
        let voiceID = s.guestVoices.first { !used.contains($0) } ?? s.guestVoices.randomElement() ?? CastMember.ravi.voiceID
        let g = out.obj("guest") ?? [:]
        let guest = CastMember(key: "guest", name: g.str("name") ?? "Sam", voiceID: voiceID, colorHex: colours.0,
                               role: .guest, persona: g.str("persona") ?? "A sharp, friendly expert on \(topic).")
        let letter = String(name.split(separator: " ").last?.first ?? name.first ?? "M")
        return Show(name: name, topic: out.str("topic") ?? topic, cadence: out.str("cadence") ?? "Weekly",
                    minutes: Int(min(18, max(6, out.num("minutes") ?? 12))), colorHex: colours.0, inkHex: colours.1,
                    letter: letter, guest: guest)
    }
}

/// Holds an episode while it's being made; every change is saved and handed to the app.
final class Builder {
    private let lock = NSLock()
    private(set) var episode: Episode
    let store: Store
    let onUpdate: (Episode) -> Void

    init(store: Store, onUpdate: @escaping (Episode) -> Void, episode: Episode) {
        self.store = store; self.onUpdate = onUpdate; self.episode = episode
    }

    func update(_ change: (inout Episode) -> Void) {
        lock.lock()
        change(&episode)
        let snapshot = episode
        lock.unlock()
        store.save(episode: snapshot)
        onUpdate(snapshot)
    }

    func publish() { update { _ in } }

    func finish() -> Episode {
        update { $0.stage = .ready; $0.error = nil }
        return episode
    }

    func fail(_ error: Error) {
        update {
            $0.error = error.localizedDescription
            $0.stage = $0.chunks.isEmpty ? .failed : .ready   // keep what was recorded
        }
    }
}

public func withTimeout<T>(_ seconds: Double, _ op: @escaping () async throws -> T) async throws -> T {
    try await withThrowingTaskGroup(of: T.self) { g in
        g.addTask { try await op() }
        g.addTask {
            try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            throw ServiceError("Morrow", 0, "took too long")
        }
        let first = try await g.next()!
        g.cancelAll()
        return first
    }
}
