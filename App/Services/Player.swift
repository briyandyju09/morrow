import AVFoundation
import MediaPlayer
import MorrowKit
import UIKit

/// Plays Morrow episodes (a queue of recorded chunks that keeps growing while the episode is still being made),
/// real podcast episodes, and cut-in clips. Lock screen and Control Centre controls included.
@MainActor
final class Player: NSObject, ObservableObject {
    enum Source: Equatable {
        case episode(String)
        case podcast(String)
    }

    @Published private(set) var source: Source?
    @Published private(set) var episode: Episode?
    @Published private(set) var podcast: (PodcastEpisode, Podcast)?
    @Published private(set) var isPlaying = false
    @Published private(set) var waiting = false        // tapped play, audio still being recorded
    @Published private(set) var time: Double = 0
    @Published private(set) var duration: Double = 0
    @Published var rate: Float = 1 { didSet { if isPlaying { applyRate() } } }
    @Published private(set) var clip: CutInClip?       // a cut-in answer playing over a paused episode
    @Published private(set) var clipTime: Double = 0

    var demo = false
    var store: Store?
    var onFinished: ((Episode) -> Void)?
    var onSkippedChapter: ((Episode, Int) -> Void)?
    var onPodcastProgress: ((PodcastEpisode) -> Void)?

    private let queue = AVQueuePlayer()
    private var items: [ObjectIdentifier: Int] = [:]      // AVPlayerItem → chunk index
    private var enqueued = 0                                // chunks put in the queue so far
    private var observer: Any?
    private var clipPlayer: AVPlayer?
    private var clipObserver: Any?
    private var demoTimer: Timer?
    private var lastSave = Date()
    private var wantsPlay = false

    override init() {
        super.init()
        queue.automaticallyWaitsToMinimizeStalling = true
        queue.actionAtItemEnd = .advance
        observer = queue.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.25, preferredTimescale: 600), queue: .main) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        NotificationCenter.default.addObserver(self, selector: #selector(itemEnded(_:)), name: .AVPlayerItemDidPlayToEndTime, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(interrupted(_:)),
                                               name: AVAudioSession.interruptionNotification, object: nil)
        setupRemote()
    }

    // MARK: - Loading

    /// Start (or switch to) a Morrow episode. If nothing is recorded yet it waits and starts by itself.
    func load(_ e: Episode, autoplay: Bool = true, at position: Double? = nil) {
        if source == .episode(e.id) {
            sync(e)
            if autoplay && !isPlaying { play() }
            return
        }
        save()
        stopAll()
        source = .episode(e.id)
        episode = e
        podcast = nil
        duration = e.stage == .ready ? e.duration : e.expectedDuration
        let start = position ?? (e.finished ? 0 : e.position)
        time = min(start, max(0, e.duration - 1))
        rebuild(from: time)
        wantsPlay = autoplay
        if autoplay { play() }
        updateNowPlaying()
    }

    /// New chunks recorded while you listen: add them to the end of the queue.
    func sync(_ e: Episode) {
        guard source == .episode(e.id) else { return }
        episode = e
        duration = e.stage == .ready ? e.duration : max(e.expectedDuration, e.duration)
        guard !demo else { return }
        while enqueued < e.chunks.count {
            append(chunk: enqueued, of: e)
        }
        if waiting && wantsPlay && queue.currentItem != nil {
            waiting = false
            play()
        }
        updateNowPlaying()
    }

    func loadPodcast(_ ep: PodcastEpisode, of p: Podcast, autoplay: Bool = true) {
        save()
        stopAll()
        source = .podcast(ep.id)
        podcast = (ep, p)
        episode = nil
        let url: URL? = ep.localFile.flatMap { f in store.map { $0.downloads.appendingPathComponent(f) } } ?? URL(string: ep.audioURL)
        guard let url else { return }
        let item = AVPlayerItem(url: url)
        item.audioTimePitchAlgorithm = .timeDomain
        queue.insert(item, after: nil)
        duration = ep.duration ?? 0
        time = ep.finished ? 0 : ep.position
        if time > 0 { item.seek(to: CMTime(seconds: time, preferredTimescale: 600), completionHandler: nil) }
        wantsPlay = autoplay
        if autoplay { play() }
        updateNowPlaying()
    }

    private func rebuild(from t: Double) {
        queue.removeAllItems()
        items = [:]
        guard let e = episode, !demo else { enqueued = episode?.chunks.count ?? 0; return }
        let offsets = e.chunkOffsets
        let first = offsets.lastIndex(where: { $0 <= t + 0.01 }) ?? 0
        enqueued = first
        while enqueued < e.chunks.count { append(chunk: enqueued, of: e) }
        if let item = queue.items().first, first < offsets.count {
            item.seek(to: CMTime(seconds: max(0, t - offsets[first]), preferredTimescale: 600), completionHandler: nil)
        }
    }

    private func append(chunk i: Int, of e: Episode) {
        defer { enqueued = i + 1 }
        guard let store, i < e.chunks.count else { return }
        let item = AVPlayerItem(url: store.audioURL(e.chunks[i].file))
        item.audioTimePitchAlgorithm = .timeDomain
        items[ObjectIdentifier(item)] = i
        queue.insert(item, after: queue.items().last)
    }

    // MARK: - Controls

    func play() {
        activateSession()
        wantsPlay = true
        if demo { startDemo(); return }
        if queue.currentItem == nil {
            // Nothing recorded yet (or we reached the end of what exists while it's still being made).
            if let e = episode, e.stage != .ready && e.stage != .failed { waiting = true; isPlaying = false; return }
            if let e = episode, e.duration > 0 { time = 0; rebuild(from: 0) }
        }
        queue.play()
        applyRate()
        isPlaying = true
        waiting = false
        updateNowPlaying()
    }

    func pause() {
        wantsPlay = false
        waiting = false
        queue.pause()
        demoTimer?.invalidate()
        isPlaying = false
        save()
        updateNowPlaying()
    }

    func toggle() { isPlaying || waiting ? pause() : play() }

    func seek(to t: Double) {
        let target = max(0, min(t, max(duration - 0.5, 0)))
        time = target
        if case .podcast = source {
            queue.currentItem?.seek(to: CMTime(seconds: target, preferredTimescale: 600), completionHandler: nil)
        } else if !demo {
            let recorded = episode?.duration ?? 0
            rebuild(from: min(target, max(recorded - 0.5, 0)))
            if isPlaying { queue.play(); applyRate() }
        }
        updateNowPlaying()
    }

    func skip(_ by: Double) { seek(to: time + by) }

    func nextChapter() {
        guard let e = episode else { skip(30); return }
        let current = e.chapter(at: time) ?? 0
        if let start = e.chapterStart(current), time - start < e.chapterDuration(current) * 0.3 {
            onSkippedChapter?(e, current)
        }
        if let next = e.chapters.first(where: { $0.id > current && e.chapterStart($0.id) != nil }), let s = e.chapterStart(next.id) {
            seek(to: s)
        }
    }

    func playChapter(_ id: Int, of e: Episode) {
        if source != .episode(e.id) { load(e, autoplay: false) }
        if let s = e.chapterStart(id) { seek(to: s) }
        play()
    }

    func cycleRate() {
        let rates: [Float] = [1, 1.2, 1.5, 1.8, 0.8]
        rate = rates[((rates.firstIndex(of: rate) ?? 0) + 1) % rates.count]
    }

    private func applyRate() {
        if isPlaying || wantsPlay { queue.rate = rate }
        clipPlayer?.rate = rate
    }

    // MARK: - Cut-ins

    func pauseForCutIn() {
        queue.pause()
        demoTimer?.invalidate()
    }

    func playClip(_ c: CutInClip) {
        clip = c
        clipTime = 0
        activateSession()
        let p = AVPlayer(url: c.file)
        clipPlayer = p
        clipObserver = p.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.2, preferredTimescale: 600), queue: .main) { [weak self] t in
            Task { @MainActor in self?.clipTime = t.seconds }
        }
        p.play()
        p.rate = rate
    }

    /// Back to the show after a cut-in (or if it failed).
    func resumeAfterCutIn() {
        if let o = clipObserver { clipPlayer?.removeTimeObserver(o) }
        clipObserver = nil
        clipPlayer?.pause()
        clipPlayer = nil
        clip = nil
        if wantsPlay { play() }
    }

    // MARK: - Ticking

    private func tick() {
        guard !demo, clip == nil else { return }
        switch source {
        case .podcast:
            if let item = queue.currentItem {
                time = item.currentTime().seconds.isFinite ? item.currentTime().seconds : time
                let d = item.duration.seconds
                if d.isFinite && d > 0 { duration = d }
            }
        case .episode:
            guard let e = episode, let item = queue.currentItem, let i = items[ObjectIdentifier(item)] else { break }
            let offsets = e.chunkOffsets
            if i < offsets.count {
                let t = item.currentTime().seconds
                time = offsets[i] + (t.isFinite ? t : 0)
            }
        case nil: break
        }
        if isPlaying && queue.timeControlStatus == .paused && queue.currentItem == nil { reachedEnd() }
        if Date().timeIntervalSince(lastSave) > 10 { save() }
    }

    @objc nonisolated private func itemEnded(_ n: Notification) {
        let ended = n.object as? AVPlayerItem
        Task { @MainActor in
            if let ended, ended === self.clipPlayer?.currentItem {
                self.resumeAfterCutIn()
                return
            }
            if let ended, self.items[ObjectIdentifier(ended)] != nil || self.podcast != nil, self.queue.items().count <= 1 {
                self.reachedEnd()
            }
        }
    }

    private func reachedEnd() {
        guard let e = episode else {
            if case .podcast = source, var p = podcast?.0 { p.finished = true; p.position = 0; podcast?.0 = p; onPodcastProgress?(p) }
            isPlaying = false
            updateNowPlaying()
            return
        }
        if e.stage != .ready && e.stage != .failed {
            waiting = true          // caught up with the recording; resumes when the next chunk lands
            isPlaying = false
            return
        }
        isPlaying = false
        wantsPlay = false
        var done = e
        done.finished = true
        done.position = 0
        episode = done
        store?.save(episode: done)
        onFinished?(done)
        updateNowPlaying()
    }

    private func save() {
        lastSave = Date()
        if var e = episode, let store {
            e.position = time
            if let fresh = store.episode(e.id) { var f = fresh; f.position = time; f.finished = e.finished; store.save(episode: f) }
            episode?.position = e.position
        }
        if var p = podcast?.0 {
            p.position = time
            podcast?.0 = p
            onPodcastProgress?(p)
        }
    }

    private func stopAll() {
        queue.pause()
        queue.removeAllItems()
        items = [:]
        enqueued = 0
        demoTimer?.invalidate()
        isPlaying = false
        waiting = false
    }

    // MARK: - Demo mode (screenshots, no audio)

    private func startDemo() {
        isPlaying = true
        demoTimer?.invalidate()
        demoTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.time = min(self.duration, self.time + 0.25 * Double(self.rate))
            }
        }
    }

    func demoPosition(_ t: Double) { time = t }

    // MARK: - System

    private func activateSession() {
        let s = AVAudioSession.sharedInstance()
        try? s.setCategory(.playback, mode: .spokenAudio, policy: .longFormAudio, options: [])
        try? s.setActive(true)
    }

    @objc nonisolated private func interrupted(_ n: Notification) {
        guard let raw = n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
        let resume = (n.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt)
            .map { AVAudioSession.InterruptionOptions(rawValue: $0).contains(.shouldResume) } ?? false
        Task { @MainActor in
            if type == .began {
                if self.isPlaying { self.queue.pause(); self.isPlaying = false }
            } else if resume && self.wantsPlay {
                self.play()
            }
        }
    }

    private func setupRemote() {
        let c = MPRemoteCommandCenter.shared()
        c.playCommand.addTarget { [weak self] _ in Task { @MainActor in self?.play() }; return .success }
        c.pauseCommand.addTarget { [weak self] _ in Task { @MainActor in self?.pause() }; return .success }
        c.togglePlayPauseCommand.addTarget { [weak self] _ in Task { @MainActor in self?.toggle() }; return .success }
        c.skipForwardCommand.preferredIntervals = [15]
        c.skipBackwardCommand.preferredIntervals = [15]
        c.skipForwardCommand.addTarget { [weak self] _ in Task { @MainActor in self?.skip(15) }; return .success }
        c.skipBackwardCommand.addTarget { [weak self] _ in Task { @MainActor in self?.skip(-15) }; return .success }
        c.nextTrackCommand.addTarget { [weak self] _ in Task { @MainActor in self?.nextChapter() }; return .success }
        c.changePlaybackPositionCommand.addTarget { [weak self] ev in
            guard let e = ev as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            Task { @MainActor in self?.seek(to: e.positionTime) }
            return .success
        }
    }

    private func updateNowPlaying() {
        var info: [String: Any] = [
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: time,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? Double(rate) : 0,
        ]
        if let e = episode {
            let chapter = e.chapter(at: time).flatMap { id in e.chapters.first { $0.id == id }?.title }
            info[MPMediaItemPropertyTitle] = chapter.map { "\(e.title) · \($0)" } ?? e.title
            info[MPMediaItemPropertyArtist] = "Morrow · " + e.cast.map(\.name).joined(separator: " & ")
            info[MPMediaItemPropertyArtwork] = Self.artwork(for: e)
        } else if case let (ep, p)? = podcast {
            info[MPMediaItemPropertyTitle] = ep.title
            info[MPMediaItemPropertyArtist] = p.title
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = source == nil ? nil : info
    }

    private static var artCache: [String: MPMediaItemArtwork] = [:]
    private static func artwork(for e: Episode) -> MPMediaItemArtwork {
        if let a = artCache[e.id] { return a }
        let size = CGSize(width: 600, height: 600)
        let img = UIGraphicsImageRenderer(size: size).image { ctx in
            UIColor(red: 0.91, green: 0.27, blue: 0.17, alpha: 1).setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            let (a, b) = DateArt.lines(e.day)
            let font = UIFont(name: "Anton-Regular", size: 190) ?? .boldSystemFont(ofSize: 160)
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor(white: 0.07, alpha: 1)]
            (a as NSString).draw(at: CGPoint(x: 36, y: 40), withAttributes: attrs)
            (b as NSString).draw(at: CGPoint(x: 36, y: 280), withAttributes: attrs)
        }
        let art = MPMediaItemArtwork(boundsSize: size) { _ in img }
        artCache[e.id] = art
        return art
    }
}
