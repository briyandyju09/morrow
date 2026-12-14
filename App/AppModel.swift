import Foundation
import MorrowKit
import SwiftUI
import UIKit

@MainActor
final class AppModel: ObservableObject {
    enum Tab: String { case today, shows, library, you }
    enum CutIn: Equatable { case idle, listening, thinking(String), answering, failed(String) }

    let demo: Bool
    let store: Store
    let secrets: SecretStore
    let keychain: KeychainSecrets?
    let budget: Budget
    let studio: Studio
    let phone = Phone()
    let player = Player()
    let listener = Listener()

    @Published var tab: Tab = .today
    @Published var settings: Settings {
        didSet {
            guard settings != oldValue else { return }
            store.settings = settings
            budget.cap = settings.dailyCapUSD
            if player.rate != settings.rate { player.rate = settings.rate }
        }
    }
    @Published var shows: [Show] = []
    @Published var episodes: [Episode] = []
    @Published var making: [String: String] = [:]          // show id → episode id being made
    @Published var notice: String?
    @Published var podcasts: [Podcast] = []
    @Published var podcastEpisodes: [PodcastEpisode] = []
    @Published var downloading: Set<String> = []
    @Published var interests: [Interest] = []
    @Published var showPlayer = false
    @Published var cutIn: CutIn = .idle
    @Published var credits: (used: Int, limit: Int, resets: Date?)?
    @Published var voices: [ElevenLabs.Voice] = []
    @Published var keysChanged = 0

    private var lastDailyAttempt: Date?
    private var pricesLoaded = false

    init(demo: Bool) {
        self.demo = demo
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        if demo {
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("morrow-demo", isDirectory: true)
            try? FileManager.default.removeItem(at: dir)
            store = Store(root: dir)
            Demo.populate(store)
            secrets = MemorySecrets()
            keychain = nil
        } else {
            store = Store(root: support.appendingPathComponent("Morrow", isDirectory: true))
            let k = KeychainSecrets(folder: store.root)
            secrets = k
            keychain = k
        }
        let s = store.settings
        settings = s
        budget = Budget(store: store, cap: s.dailyCapUSD)
        studio = Studio(store: store, secrets: secrets, budget: budget, phone: phone)
        player.store = store
        player.demo = demo
        player.rate = s.rate
        if store.shows.isEmpty && !demo { store.shows = Demo.starterShows() }
        reload()
        player.onFinished = { [weak self] e in self?.finished(e) }
        player.onSkippedChapter = { [weak self] e, _ in self?.skipped(e) }
        player.onPodcastProgress = { [weak self] p in self?.savePodcast(p) }
    }

    // MARK: - State

    func reload() {
        shows = store.shows
        episodes = store.episodes()
        podcasts = store.podcasts
        podcastEpisodes = store.podcastEpisodes
        interests = Interests.syncPinned(store.interests, terms: settings.interestList)
    }

    var today: Episode? { episodes.first { $0.showID == Show.dailyID && $0.day == Day.string() } }
    var latestDaily: Episode? { today ?? episodes.first { $0.showID == Show.dailyID && !$0.chunks.isEmpty } }
    var hasKeys: Bool { studio.ready.ok }
    var suggestion: Interest? { Interests.suggestion(interests, shows: shows) }
    func show(_ id: String) -> Show? { id == Show.dailyID ? .daily : shows.first { $0.id == id } }
    func episodes(of show: Show) -> [Episode] { episodes.filter { $0.showID == show.id } }

    var greeting: String {
        let h = demo ? 9 : Calendar.current.component(.hour, from: Date())
        let part = h < 12 ? "Morning" : h < 17 ? "Afternoon" : "Evening"
        return settings.name.isEmpty ? part : "\(part), \(settings.name)"
    }

    // MARK: - Opening the app makes today's show

    func becameActive() {
        guard !demo else { return }
        if !pricesLoaded { pricesLoaded = true; Task { await studio.ai.refreshPrices() } }
        Task { await phone.requestAccess() }
        guard hasKeys else { return }
        if today == nil && making[Show.dailyID] == nil,
           lastDailyAttempt.map({ Date().timeIntervalSince($0) > 600 }) ?? true {
            makeDaily()
        }
    }

    func makeDaily() {
        guard making[Show.dailyID] == nil else { return }
        if let old = today { store.deleteEpisode(old); episodes.removeAll { $0.id == old.id } }
        lastDailyAttempt = Date()
        notice = nil
        making[Show.dailyID] = "pending"
        let bg = BackgroundTask("morrow-daily")
        Task {
            defer { bg.end() }
            do {
                try await studio.makeDaily { [weak self] e in Task { @MainActor in self?.received(e) } }
                await learnInterestsOncePerDay()
            } catch {
                notice = error.localizedDescription
            }
            making[Show.dailyID] = nil
        }
    }

    func received(_ e: Episode) {
        if let i = episodes.firstIndex(where: { $0.id == e.id }) { episodes[i] = e } else { episodes.insert(e, at: 0) }
        if making[e.showID] != nil { making[e.showID] = e.id }
        player.sync(e)
        if e.stage == .ready || e.stage == .failed { shows = store.shows }
    }

    // MARK: - Playing

    func play(_ e: Episode, chapter: Int? = nil) {
        if let chapter { player.playChapter(chapter, of: e) } else { player.load(e) }
        showPlayer = true
    }

    func playToday() {
        if let e = today ?? latestDaily { play(e) } else if hasKeys { makeDaily() }
    }

    /// Topic shows are made when you tap play: use today's episode if there is one, else make a fresh one.
    func play(show: Show) {
        if let e = episodes.first(where: { $0.showID == show.id && $0.day == Day.string() && $0.stage != .failed }) {
            play(e); return
        }
        guard hasKeys else { notice = "Add your Hack Club AI and ElevenLabs keys in You › Keys first."; tab = .you; return }
        guard making[show.id] == nil else { return }
        making[show.id] = "pending"
        showPlayer = true
        let bg = BackgroundTask("morrow-topic")
        Task {
            defer { bg.end() }
            let started = Flag()
            do {
                try await studio.makeTopic(show) { [weak self] e in
                    Task { @MainActor in
                        guard let self else { return }
                        self.received(e)
                        if !started.on { started.on = true; self.player.load(e) }
                    }
                }
            } catch {
                notice = error.localizedDescription
            }
            making[show.id] = nil
            shows = store.shows
        }
    }

    func isMaking(_ showID: String) -> Bool { making[showID] != nil }

    func makingEpisode(_ showID: String) -> Episode? {
        guard let id = making[showID] else { return nil }
        return episodes.first { $0.id == id }
    }

    private func finished(_ e: Episode) {
        if let i = episodes.firstIndex(where: { $0.id == e.id }) { episodes[i] = e }
        if let s = show(e.showID), !s.isDaily { signal([.finished(term: s.topic)]) }
    }

    private func skipped(_ e: Episode) {
        if let s = show(e.showID), !s.isDaily { signal([.skipped(term: s.topic)]) }
    }

    // MARK: - Cut in

    func beginCutIn() {
        guard case .idle = cutIn, player.episode != nil else { return }
        Task {
            if demo { cutIn = .listening; return }
            player.pauseForCutIn()
            if let err = await listener.start() { cutIn = .failed(err); player.resumeAfterCutIn(); return }
            cutIn = .listening
        }
    }

    func endCutIn() {
        guard case .listening = cutIn else { return }
        Task {
            let q = demo ? "Wait, what time is tuition again?" : await listener.stop()
            guard !q.isEmpty, let e = player.episode else { cutIn = .idle; if !demo { player.resumeAfterCutIn() }; return }
            cutIn = .thinking(q)
            if demo { try? await Task.sleep(nanoseconds: 1_500_000_000); cutIn = .idle; return }
            do {
                let clip = try await studio.cutIn(question: q, episode: e, at: player.time)
                cutIn = .answering
                player.playClip(clip)
                let deadline = Date().addingTimeInterval(clip.duration / Double(max(player.rate, 0.5)) + 5)
                while player.clip != nil && Date() < deadline { try? await Task.sleep(nanoseconds: 300_000_000) }
                if player.clip != nil { player.resumeAfterCutIn() }
                cutIn = .idle
            } catch {
                cutIn = .failed(error.localizedDescription)
                player.resumeAfterCutIn()
            }
        }
    }

    func dismissCutInError() { cutIn = .idle }

    // MARK: - Shows

    func createShow(topic: String) async -> Show? {
        let t = topic.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        guard hasKeys else { notice = "Add your Hack Club AI key in You › Keys to make shows."; return nil }
        do {
            let s = try await studio.designShow(topic: t)
            save(show: s)
            signal([.moreLikeThis(term: t)])
            return s
        } catch {
            notice = error.localizedDescription
            return nil
        }
    }

    func save(show: Show) {
        var all = store.shows
        if let i = all.firstIndex(where: { $0.id == show.id }) { all[i] = show } else { all.append(show) }
        store.shows = all
        shows = all
    }

    func delete(show: Show) {
        store.shows = store.shows.filter { $0.id != show.id }
        for e in episodes(of: show) { store.deleteEpisode(e) }
        reload()
    }

    func dismissSuggestion(_ i: Interest) {
        var list = store.interests
        if let k = list.firstIndex(where: { $0.id == i.id }) { list[k].dismissed = true } else { var n = i; n.dismissed = true; list.append(n) }
        store.interests = list
        interests = list
    }

    func delete(episode: Episode) {
        store.deleteEpisode(episode)
        episodes.removeAll { $0.id == episode.id }
    }

    func clearOldEpisodes(days: Int = 7) {
        let cutoff = Date().addingTimeInterval(-Double(days) * 86400)
        for e in episodes where e.created < cutoff && player.episode?.id != e.id { store.deleteEpisode(e) }
        reload()
    }

    // MARK: - Interests

    func signal(_ s: [Interests.Signal]) {
        let updated = Interests.syncPinned(Interests.apply(s, to: store.interests), terms: settings.interestList)
        store.interests = updated
        interests = updated
    }

    func setInterestList(_ list: [String]) {
        settings.interestList = list
        interests = Interests.syncPinned(store.interests, terms: list)
        store.interests = interests
    }

    private func learnInterestsOncePerDay() async {
        let key = "interests-learned-day"
        guard UserDefaults.standard.string(forKey: key) != Day.string() else { return }
        await studio.learnInterests()
        UserDefaults.standard.set(Day.string(), forKey: key)
        interests = Interests.syncPinned(store.interests, terms: settings.interestList)
    }

    // MARK: - Keys, voices, credits

    func setKey(_ key: SecretKey, _ value: String) {
        keychain?.set(key, value)
        keysChanged += 1
        if key == .hackClubAI { Task { await studio.ai.refreshPrices() } }
    }

    func hasKey(_ key: SecretKey) -> Bool { secrets.get(key) != nil }

    func refreshVoiceInfo() async {
        guard studio.voice.configured else { return }
        if let c = try? await studio.voice.subscription() { credits = c }
        if voices.isEmpty, let v = try? await studio.voice.voices() { voices = v }
    }

    // MARK: - Real podcasts

    func follow(_ p: Podcast) async {
        guard !podcasts.contains(where: { $0.id == p.id }) else { return }
        podcasts.append(p)
        store.podcasts = podcasts
        signal([.followedPodcast(term: p.title)])
        await refresh(p)
    }

    func unfollow(_ p: Podcast) {
        podcasts.removeAll { $0.id == p.id }
        for e in podcastEpisodes where e.podcastID == p.id {
            if let f = e.localFile { try? FileManager.default.removeItem(at: store.downloads.appendingPathComponent(f)) }
        }
        podcastEpisodes.removeAll { $0.podcastID == p.id }
        store.podcasts = podcasts
        store.podcastEpisodes = podcastEpisodes
    }

    func refresh(_ p: Podcast) async {
        do {
            let (updated, eps) = try await Podcasts.fetch(p)
            if let i = podcasts.firstIndex(where: { $0.id == p.id }) { podcasts[i] = updated }
            let known = Dictionary(podcastEpisodes.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            let merged = eps.prefix(60).map { e -> PodcastEpisode in
                guard let k = known[e.id] else { return e }
                var m = e; m.position = k.position; m.finished = k.finished; m.localFile = k.localFile; return m
            }
            podcastEpisodes = podcastEpisodes.filter { $0.podcastID != p.id } + merged
            store.podcasts = podcasts
            store.podcastEpisodes = podcastEpisodes
        } catch {
            notice = error.localizedDescription
        }
    }

    func refreshStalePodcasts() async {
        guard !demo else { return }
        for p in podcasts where (p.lastChecked ?? .distantPast) < Date().addingTimeInterval(-6 * 3600) {
            await refresh(p)
        }
    }

    func episodes(of p: Podcast) -> [PodcastEpisode] {
        podcastEpisodes.filter { $0.podcastID == p.id }.sorted { ($0.published ?? .distantPast) > ($1.published ?? .distantPast) }
    }

    func download(_ e: PodcastEpisode) async {
        guard let url = URL(string: e.audioURL), !downloading.contains(e.id) else { return }
        downloading.insert(e.id)
        defer { downloading.remove(e.id) }
        do {
            let (tmp, _) = try await URLSession.shared.download(from: url)
            let ext = url.pathExtension.isEmpty ? "mp3" : url.pathExtension
            let name = "\(stableHash(e.id)).\(ext)"
            let dest = store.downloads.appendingPathComponent(name)
            try? FileManager.default.removeItem(at: dest)
            try FileManager.default.moveItem(at: tmp, to: dest)
            var d = e; d.localFile = name
            savePodcast(d)
        } catch {
            notice = "Download failed: \(error.localizedDescription)"
        }
    }

    func removeDownload(_ e: PodcastEpisode) {
        if let f = e.localFile { try? FileManager.default.removeItem(at: store.downloads.appendingPathComponent(f)) }
        var d = e; d.localFile = nil
        savePodcast(d)
    }

    func play(_ e: PodcastEpisode) {
        guard let p = podcasts.first(where: { $0.id == e.podcastID }) else { return }
        player.loadPodcast(e, of: p)
        showPlayer = true
    }

    private func savePodcast(_ e: PodcastEpisode) {
        if let i = podcastEpisodes.firstIndex(where: { $0.id == e.id }) {
            podcastEpisodes[i] = e
        }
        store.podcastEpisodes = podcastEpisodes
    }
}

/// A mutable flag that closures can share.
final class Flag { var on = false }

/// Asks iOS for extra time to finish making an episode after you leave the app, and gives it back when time's up.
final class BackgroundTask {
    private var id: UIBackgroundTaskIdentifier = .invalid
    init(_ name: String) {
        id = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in self?.end() }
    }
    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}
