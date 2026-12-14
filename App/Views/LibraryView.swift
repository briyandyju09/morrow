import MorrowKit
import SwiftUI

struct LibraryView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var player: Player
    enum Segment: String, CaseIterable { case morrow = "Morrow", podcasts = "Podcasts", downloads = "Downloads" }
    @State private var segment: Segment = .morrow
    @State private var searching = false
    @State private var openPodcast: Podcast?
    @State private var openEpisode: Episode?

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    ScreenTitle(text: "LIBRARY")
                    Spacer()
                    Button { searching = true } label: {
                        Image(systemName: "magnifyingglass").font(.system(size: 20, weight: .medium)).foregroundColor(Palette.ink)
                            .frame(width: 40, height: 40, alignment: .trailing)
                    }
                }
                .padding(.top, 12)

                HStack(spacing: 8) {
                    ForEach(Segment.allCases, id: \.self) { s in
                        Button { Haptic.tap(); segment = s } label: {
                            Text(s.rawValue).font(.ui(14)).foregroundColor(segment == s ? Palette.paper : Palette.ink)
                                .padding(.horizontal, 14).padding(.vertical, 8)
                                .background(Capsule().fill(segment == s ? Palette.ink : Color.clear))
                                .overlay(Capsule().stroke(segment == s ? Color.clear : Palette.rule, lineWidth: 1.5))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.top, 14)

                switch segment {
                case .morrow: morrow
                case .podcasts: podcasts
                case .downloads: downloads
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .sheet(isPresented: $searching) {
            PodcastSearchView { p in searching = false; openPodcast = p }.environmentObject(model)
        }
        .sheet(item: $openPodcast) { p in
            PodcastDetailView(podcast: p).environmentObject(model).environmentObject(player)
        }
        .sheet(item: $openEpisode) { e in
            EpisodeNotesView(episodeID: e.id).environmentObject(model).environmentObject(player)
        }
        .task { await model.refreshStalePodcasts() }
    }

    // MARK: Morrow episodes

    @ViewBuilder var morrow: some View {
        let inProgress = model.episodes.filter { !$0.finished && $0.position > 5 && !$0.chunks.isEmpty }
        if !inProgress.isEmpty {
            Text("KEEP LISTENING").label().padding(.top, 22).padding(.bottom, 4)
            ForEach(inProgress) { e in
                EpisodeRow(episode: e, show: model.show(e.showID)).onTapGesture { openEpisode = e }
                Divider2()
            }
        }
        Text("ALL EPISODES").label().padding(.top, 22).padding(.bottom, 4)
        if model.episodes.isEmpty {
            Text("Your daily shows and topic episodes land here.").font(.ui(14, .regular)).foregroundColor(Palette.grey).padding(.vertical, 10)
        }
        ForEach(model.episodes) { e in
            HStack(spacing: 12) {
                art(for: e).frame(width: 52, height: 52)
                EpisodeRow(episode: e, show: model.show(e.showID))
            }
            .onTapGesture { openEpisode = e }
            Divider2()
        }
    }

    @ViewBuilder func art(for e: Episode) -> some View {
        if let s = model.show(e.showID), !s.isDaily {
            ShowTile(show: s, nameSize: 0.1, letterSize: 50)
        } else {
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Palette.red)
                DateArt(episode: e, size: 18).padding(6)
            }
        }
    }

    // MARK: Real podcasts

    @ViewBuilder var podcasts: some View {
        if model.podcasts.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text("Follow real podcasts too.").font(.display(28)).foregroundColor(Palette.ink)
                Text("Search Apple's podcast directory and new episodes show up here. Downloads play offline.")
                    .font(.ui(15, .medium)).foregroundColor(Palette.grey).fixedSize(horizontal: false, vertical: true)
                Pill(title: "Find podcasts") { searching = true }
            }
            .padding(.top, 24)
        } else {
            Text("FOLLOWING").label().padding(.top, 22).padding(.bottom, 10)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 14) {
                ForEach(model.podcasts) { p in
                    VStack(alignment: .leading, spacing: 6) {
                        Artwork(url: p.artworkURL, title: p.title).aspectRatio(1, contentMode: .fit)
                        Text(p.title).font(.ui(13)).foregroundColor(Palette.ink).lineLimit(2)
                    }
                    .onTapGesture { openPodcast = p }
                }
            }
            Text("LATEST").label().padding(.top, 24).padding(.bottom, 4)
            let latest = model.podcastEpisodes.sorted { ($0.published ?? .distantPast) > ($1.published ?? .distantPast) }.prefix(25)
            ForEach(Array(latest)) { e in
                PodcastEpisodeRow(episode: e, showPodcast: true)
                Divider2()
            }
        }
    }

    @ViewBuilder var downloads: some View {
        let d = model.podcastEpisodes.filter { $0.localFile != nil }
        Text("DOWNLOADED").label().padding(.top, 22).padding(.bottom, 4)
        if d.isEmpty {
            Text("Tap the arrow on any podcast episode to keep it for offline. Morrow episodes are always saved on the phone.")
                .font(.ui(14, .regular)).foregroundColor(Palette.grey).padding(.vertical, 10).fixedSize(horizontal: false, vertical: true)
        }
        ForEach(d) { e in
            PodcastEpisodeRow(episode: e, showPodcast: true)
            Divider2()
        }
        Text(ByteCountFormatter.string(fromByteCount: model.store.bytesUsed(), countStyle: .file) + " used by Morrow on this phone")
            .font(.ui(12, .regular)).foregroundColor(Palette.faint).padding(.top, 16)
    }
}

struct PodcastEpisodeRow: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var player: Player
    var episode: PodcastEpisode
    var showPodcast = false

    var playing: Bool { player.source == .podcast(episode.id) }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(meta).label(size: 11)
                Text(episode.title).font(.ui(15)).foregroundColor(Palette.ink).lineLimit(2)
                if !episode.summary.isEmpty {
                    Text(episode.summary).font(.ui(13, .regular)).foregroundColor(Palette.grey).lineLimit(2)
                }
            }
            Spacer()
            downloadButton
            Button { Haptic.tap(); playing ? player.toggle() : model.play(episode) } label: {
                Image(systemName: playing && player.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                    .font(.system(size: 32)).foregroundColor(Palette.ink)
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 10)
    }

    @ViewBuilder var downloadButton: some View {
        if model.downloading.contains(episode.id) {
            ProgressView().frame(width: 28)
        } else if episode.localFile != nil {
            Menu {
                Button(role: .destructive) { model.removeDownload(episode) } label: { Label("Remove download", systemImage: "trash") }
            } label: {
                Image(systemName: "arrow.down.circle.fill").font(.system(size: 22)).foregroundColor(Palette.green).frame(width: 28)
            }
        } else {
            Button { Task { await model.download(episode) } } label: {
                Image(systemName: "arrow.down.circle").font(.system(size: 22)).foregroundColor(Palette.grey).frame(width: 28)
            }
            .buttonStyle(.plain)
        }
    }

    var meta: String {
        var parts: [String] = []
        if showPodcast, let p = model.podcasts.first(where: { $0.id == episode.podcastID }) { parts.append(p.title.uppercased()) }
        if let d = episode.published {
            let f = DateFormatter(); f.dateFormat = "d MMM"; parts.append(f.string(from: d).uppercased())
        }
        if let d = episode.duration, d > 0 { parts.append("\(Int(d / 60 + 0.5)) MIN") }
        if episode.finished { parts.append("PLAYED") } else if episode.position > 5, let d = episode.duration {
            parts.append("\(clock(d - episode.position)) LEFT")
        }
        return parts.joined(separator: " · ")
    }
}

struct PodcastSearchView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) var dismiss
    var open: (Podcast) -> Void
    @State private var query = ""
    @State private var results: [Podcast] = []
    @State private var loading = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("FIND PODCASTS").font(.display(30)).foregroundColor(Palette.ink)
                Spacer()
                Button("Close") { dismiss() }.font(.ui(15)).foregroundColor(Palette.grey)
            }
            .padding(.top, 20)
            HStack {
                Image(systemName: "magnifyingglass").foregroundColor(Palette.grey)
                TextField("Search by name or topic", text: $query)
                    .font(.ui(17)).submitLabel(.search).disableAutocorrection(true)
                    .onSubmit(search)
                if loading { ProgressView() }
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.6)))
            .padding(.top, 14)

            if let error { Text(error).font(.ui(14, .regular)).foregroundColor(Palette.red).padding(.top, 10) }

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(results) { p in
                        HStack(spacing: 12) {
                            Artwork(url: p.artworkURL, title: p.title).frame(width: 56, height: 56)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(p.title).font(.ui(15)).foregroundColor(Palette.ink).lineLimit(2)
                                Text(p.author).font(.ui(13, .regular)).foregroundColor(Palette.grey).lineLimit(1)
                            }
                            Spacer()
                            if model.podcasts.contains(where: { $0.id == p.id }) {
                                Image(systemName: "checkmark").foregroundColor(Palette.green)
                            } else {
                                Button { Task { await model.follow(p) } } label: {
                                    Text("Follow").font(.ui(13)).foregroundColor(Palette.ink)
                                        .padding(.horizontal, 12).padding(.vertical, 6)
                                        .overlay(Capsule().stroke(Palette.ink, lineWidth: 1.5))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 10)
                        .contentShape(Rectangle())
                        .onTapGesture { open(p) }
                        Divider2()
                    }
                    if results.isEmpty && !query.isEmpty && !loading && error == nil {
                        Text("Press search to look it up.").font(.ui(14, .regular)).foregroundColor(Palette.faint).padding(.top, 14)
                    }
                    if !model.interests.isEmpty && results.isEmpty {
                        Text("FROM YOUR INTERESTS").label().padding(.top, 22).padding(.bottom, 10)
                        FlowLayout(Interests.top(model.interests, 6)) { t in
                            Button { query = t; search() } label: {
                                Text(t).font(.ui(14, .medium)).foregroundColor(Palette.ink)
                                    .padding(.horizontal, 12).padding(.vertical, 8)
                                    .background(Capsule().stroke(Palette.rule, lineWidth: 1.5))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.top, 8)
            }
        }
        .padding(.horizontal, 18)
        .background(Palette.paper.ignoresSafeArea())
    }

    func search() {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return }
        loading = true; error = nil
        Task {
            do { results = try await Podcasts.search(q) } catch { self.error = error.localizedDescription }
            loading = false
        }
    }
}

struct PodcastDetailView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) var dismiss
    var podcast: Podcast
    @State private var loading = false

    var following: Bool { model.podcasts.contains { $0.id == podcast.id } }
    var current: Podcast { model.podcasts.first { $0.id == podcast.id } ?? podcast }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Spacer()
                    Button { dismiss() } label: { Image(systemName: "xmark").font(.system(size: 16, weight: .semibold)).foregroundColor(Palette.ink).frame(width: 36, height: 36) }
                }
                HStack(alignment: .top, spacing: 14) {
                    Artwork(url: current.artworkURL, title: current.title).frame(width: 110, height: 110)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(current.title).font(.display(26)).foregroundColor(Palette.ink).lineLimit(3)
                        Text(current.author).font(.ui(14, .medium)).foregroundColor(Palette.grey)
                        if following {
                            Menu {
                                Button { Task { await model.refresh(current) } } label: { Label("Check for new episodes", systemImage: "arrow.clockwise") }
                                Button(role: .destructive) { model.unfollow(current); dismiss() } label: { Label("Unfollow", systemImage: "minus.circle") }
                            } label: {
                                Text("Following").font(.ui(13)).foregroundColor(Palette.paper)
                                    .padding(.horizontal, 12).padding(.vertical, 6).background(Capsule().fill(Palette.ink))
                            }
                        } else {
                            Button { loading = true; Task { await model.follow(podcast); loading = false } } label: {
                                Text(loading ? "Following…" : "Follow").font(.ui(13)).foregroundColor(Palette.ink)
                                    .padding(.horizontal, 12).padding(.vertical, 6).overlay(Capsule().stroke(Palette.ink, lineWidth: 1.5))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                if !current.summary.isEmpty {
                    Text(current.summary).font(.ui(14, .regular)).foregroundColor(Palette.grey).lineLimit(5).padding(.top, 14)
                }
                Text("EPISODES").label().padding(.top, 22).padding(.bottom, 4)
                let eps = model.episodes(of: current)
                if eps.isEmpty {
                    Text(following ? "Loading episodes…" : "Follow to see episodes and download them.")
                        .font(.ui(14, .regular)).foregroundColor(Palette.grey).padding(.vertical, 10)
                }
                ForEach(eps) { e in
                    PodcastEpisodeRow(episode: e)
                    Divider2()
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 30)
        }
        .background(Palette.paper.ignoresSafeArea())
    }
}
