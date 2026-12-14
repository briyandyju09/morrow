import MorrowKit
import SwiftUI

struct ShowsView: View {
    @EnvironmentObject var model: AppModel
    @State private var newShow = false
    @State private var newTopic = ""
    @State private var detail: Show?

    var pinned: [Show] { model.shows.filter(\.pinned) }
    var others: [Show] { model.shows.filter { !$0.pinned } }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center) {
                    ScreenTitle(text: "SHOWS")
                    Spacer()
                    Pill(title: "+ New show") { newTopic = ""; newShow = true }
                }
                .padding(.top, 12)

                if let s = model.suggestion {
                    SuggestionBanner(interest: s) {
                        newTopic = s.term
                        newShow = true
                    } dismiss: { model.dismissSuggestion(s) }
                    .padding(.top, 18)
                }

                if model.shows.isEmpty {
                    EmptyShows { newShow = true }.padding(.top, 24)
                } else {
                    grid("PINNED BY YOU", pinned)
                    if !others.isEmpty { grid("MORE SHOWS", others) }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .sheet(isPresented: $newShow) {
            NewShowView(topic: newTopic) { newShow = false }.environmentObject(model)
        }
        .sheet(item: $detail) { s in
            ShowDetailView(showID: s.id).environmentObject(model).environmentObject(model.player)
        }
    }

    @ViewBuilder func grid(_ title: String, _ shows: [Show]) -> some View {
        if !shows.isEmpty {
            Text(title).label().padding(.top, 24).padding(.bottom, 12)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 18) {
                ForEach(shows) { s in
                    ShowCell(show: s)
                        .onTapGesture { detail = s }
                }
            }
        }
    }
}

struct ShowCell: View {
    @EnvironmentObject var model: AppModel
    var show: Show

    var badge: String {
        var b = show.cadence.uppercased()
        if model.isMaking(show.id) { b += " · MAKING" } else if show.isDue() && show.lastMade != nil || show.episodeCount == 0 { b += " · NEW" }
        return b
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .bottomTrailing) {
                ShowTile(show: show, badge: badge, nameSize: 26, letterSize: 150)
                    .aspectRatio(1, contentMode: .fit)
                Button { Haptic.press(); model.play(show: show) } label: {
                    ZStack {
                        Circle().fill(Color(hex: show.inkHex)).frame(width: 36, height: 36)
                        if model.isMaking(show.id) {
                            ProgressView().progressViewStyle(CircularProgressViewStyle(tint: Color(hex: show.colorHex))).scaleEffect(0.7)
                        } else {
                            Image(systemName: "play.fill").font(.system(size: 13)).foregroundColor(Color(hex: show.colorHex)).offset(x: 1)
                        }
                    }
                }
                .buttonStyle(.plain)
                .padding(10)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(show.name.capitalized).font(.ui(15)).foregroundColor(Palette.ink).lineLimit(1)
                Text("\(show.topic) · \(show.minutes) min").font(.ui(13, .regular)).foregroundColor(Palette.grey).lineLimit(1)
            }
        }
        .contentShape(Rectangle())
    }
}

struct SuggestionBanner: View {
    var interest: Interest
    var make: () -> Void
    var dismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("FROM YOUR WEEK").label(Palette.yellow, size: 11)
                Spacer()
                Button(action: dismiss) { Image(systemName: "xmark").font(.system(size: 12, weight: .semibold)).foregroundColor(Palette.nightDim) }
            }
            HStack(alignment: .bottom, spacing: 12) {
                Text("\(interest.term.prefix(1).uppercased() + interest.term.dropFirst()) came up \(times) this week. Make it a show?")
                    .font(.ui(17)).foregroundColor(Palette.paper)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Pill(title: "Make it", fill: Palette.yellow, action: make)
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Palette.ink))
    }

    var times: String {
        switch interest.mentions {
        case 1: return "once"
        case 2: return "twice"
        default: return "\(interest.mentions) times"
        }
    }
}

struct EmptyShows: View {
    var make: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("No shows yet.").font(.display(30)).foregroundColor(Palette.ink)
            Text("Name any topic and Juno and Ravi bring in a guest who knows it. Episodes are made fresh when you tap play.")
                .font(.ui(15, .medium)).foregroundColor(Palette.grey).fixedSize(horizontal: false, vertical: true)
            Pill(title: "+ New show", action: make)
        }
    }
}

// MARK: - New show

struct NewShowView: View {
    @EnvironmentObject var model: AppModel
    @State var topic: String
    var done: () -> Void
    @State private var working = false
    @State private var made: Show?

    let ideas = ["E-ink displays", "How HCB works under the hood", "Dubai's metro", "Black holes", "Startup finance",
                 "Typography", "Mechanical keyboards", "Space missions"]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("NEW SHOW").font(.display(34)).foregroundColor(Palette.ink)
                Spacer()
                Button("Close", action: done).font(.ui(15)).foregroundColor(Palette.grey)
            }
            .padding(.top, 20)

            if let s = made {
                ShowTile(show: s, badge: s.cadence.uppercased(), nameSize: 40, letterSize: 220)
                    .frame(height: 240).padding(.top, 20)
                Text("\(s.topic) · \(s.minutes) min · with \(s.guest?.name ?? "a guest")")
                    .font(.ui(15, .medium)).foregroundColor(Palette.grey).padding(.top, 12)
                if let p = s.guest?.persona, !p.isEmpty {
                    Text(p).font(.ui(14, .regular)).foregroundColor(Palette.grey).padding(.top, 4)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                HStack {
                    Pill(title: "Done") { done() }
                    Spacer()
                    Pill(title: "Play first episode", fill: Palette.ink, text: Palette.paper) {
                        done()
                        model.play(show: s)
                    }
                }
                .padding(.bottom, 24)
            } else {
                Text("What should it be about?").font(.ui(15, .medium)).foregroundColor(Palette.grey).padding(.top, 18)
                TextField("A topic, as broad or niche as you like", text: $topic)
                    .font(.ui(20))
                    .padding(.vertical, 14)
                    .disableAutocorrection(true)
                    .submitLabel(.go)
                    .onSubmit(create)
                Divider2(color: Palette.ink)
                Text("IDEAS").label().padding(.top, 22).padding(.bottom, 10)
                FlowLayout(ideas + Interests.top(model.interests, 4).filter { t in !ideas.contains { $0.lowercased() == t.lowercased() } }) { idea in
                    Button { topic = idea } label: {
                        Text(idea).font(.ui(14, .medium)).foregroundColor(Palette.ink)
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .background(Capsule().stroke(Palette.rule, lineWidth: 1.5))
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
                HStack {
                    Spacer()
                    if working {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text("Designing your show…").font(.ui(15, .medium)).foregroundColor(Palette.grey)
                        }
                    } else {
                        Pill(title: "Make it", fill: Palette.ink, text: Palette.paper, action: create)
                            .disabled(topic.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
                .padding(.bottom, 24)
            }
        }
        .padding(.horizontal, 20)
        .background(Palette.paper.ignoresSafeArea())
    }

    func create() {
        guard !working, !topic.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        working = true
        Task {
            made = await model.createShow(topic: topic)
            working = false
            if made == nil && model.notice != nil { done() }
        }
    }
}

/// Where FlowLayout has got to while it places chips.
final class FlowCursor { var x: CGFloat = 0; var y: CGFloat = 0 }

/// Wrapping row of chips (iOS 15 has no Layout protocol).
struct FlowLayout<Content: View>: View {
    var items: [String]
    var content: (String) -> Content
    @State private var height: CGFloat = 40

    init(_ items: [String], @ViewBuilder content: @escaping (String) -> Content) {
        self.items = items
        self.content = content
    }

    var body: some View {
        GeometryReader { geo in generate(width: geo.size.width) }
            .frame(height: height)
            .onPreferenceChange(HeightKey.self) { height = $0 }
    }

    private func generate(width: CGFloat) -> some View {
        let pos = FlowCursor()
        let last = items.last
        return ZStack(alignment: .topLeading) {
            ForEach(items, id: \.self) { item in
                content(item)
                    .padding(.trailing, 8).padding(.bottom, 8)
                    .alignmentGuide(.leading) { d in
                        if abs(pos.x - d.width) > width { pos.x = 0; pos.y -= d.height }
                        let result = pos.x
                        if item == last { pos.x = 0 } else { pos.x -= d.width }
                        return result
                    }
                    .alignmentGuide(.top) { _ in
                        let result = pos.y
                        if item == last { pos.y = 0 }
                        return result
                    }
            }
        }
        .background(GeometryReader { g in Color.clear.preference(key: HeightKey.self, value: g.size.height) })
    }

    private struct HeightKey: PreferenceKey {
        static var defaultValue: CGFloat { 0 }
        static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
    }
}

// MARK: - Show detail

struct ShowDetailView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var player: Player
    @Environment(\.dismiss) var dismiss
    var showID: String
    @State private var openEpisode: Episode?
    @State private var confirmDelete = false

    var show: Show? { model.show(showID) }

    var body: some View {
        if let show {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Spacer()
                        Button { dismiss() } label: {
                            Image(systemName: "xmark").font(.system(size: 16, weight: .semibold)).foregroundColor(Palette.ink)
                                .frame(width: 36, height: 36)
                        }
                    }
                    ShowTile(show: show, badge: show.cadence.uppercased(), nameSize: 46, letterSize: 260)
                        .frame(height: 260)
                    Text("\(show.topic) · about \(show.minutes) min · Juno & Ravi\(show.guest.map { " with \($0.name)" } ?? "")")
                        .font(.ui(14, .medium)).foregroundColor(Palette.grey).padding(.top, 12)
                    HStack(spacing: 10) {
                        Pill(title: model.isMaking(show.id) ? "Making…" : "Play new episode", fill: Palette.ink, text: Palette.paper) {
                            dismiss()
                            model.play(show: show)
                        }
                        Pill(title: show.pinned ? "Unpin" : "Pin") {
                            var s = show; s.pinned.toggle(); model.save(show: s)
                        }
                        Spacer()
                        Menu {
                            Picker("Length", selection: Binding(get: { show.minutes }, set: { var s = show; s.minutes = $0; model.save(show: s) })) {
                                ForEach([5, 8, 10, 12, 15, 18, 25], id: \.self) { Text("\($0) min").tag($0) }
                            }
                            Picker("Cadence", selection: Binding(get: { show.cadence }, set: { var s = show; s.cadence = $0; model.save(show: s) })) {
                                ForEach(["Daily", "Weekly", "Mondays", "Tuesdays", "Wednesdays", "Thursdays", "Fridays", "Saturdays", "Sundays"], id: \.self) { Text($0).tag($0) }
                            }
                            Button(role: .destructive) { confirmDelete = true } label: { Label("Delete show", systemImage: "trash") }
                        } label: {
                            Image(systemName: "ellipsis.circle").font(.system(size: 24)).foregroundColor(Palette.ink)
                        }
                    }
                    .padding(.top, 16)

                    Text("EPISODES").label().padding(.top, 26).padding(.bottom, 6)
                    let eps = model.episodes(of: show)
                    if eps.isEmpty {
                        Text("Nothing yet. Tap play and the first one gets made while you listen.")
                            .font(.ui(14, .regular)).foregroundColor(Palette.grey).padding(.vertical, 10)
                    }
                    ForEach(eps) { e in
                        EpisodeRow(episode: e, show: show)
                            .onTapGesture { openEpisode = e }
                        Divider2()
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 30)
            }
            .background(Palette.paper.ignoresSafeArea())
            .sheet(item: $openEpisode) { e in
                EpisodeNotesView(episodeID: e.id).environmentObject(model).environmentObject(player)
            }
            .alert("Delete \(show.name.capitalized)?", isPresented: $confirmDelete) {
                Button("Delete", role: .destructive) { model.delete(show: show); dismiss() }
                Button("Cancel", role: .cancel) {}
            } message: { Text("Its episodes and audio are deleted too.") }
        } else {
            Color.clear.onAppear { dismiss() }
        }
    }
}

struct EpisodeRow: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var player: Player
    var episode: Episode
    var show: Show?

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(meta).label(size: 11)
                Text(episode.title).font(.ui(16)).foregroundColor(Palette.ink).lineLimit(2)
                if !episode.notes.isEmpty {
                    Text(episode.notes).font(.ui(13, .regular)).foregroundColor(Palette.grey).lineLimit(2)
                }
            }
            Spacer()
            Button { Haptic.tap(); playing ? player.toggle() : model.play(episode) } label: {
                Image(systemName: playing && player.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                    .font(.system(size: 34)).foregroundColor(episode.chunks.isEmpty ? Palette.rule : Palette.ink)
            }
            .buttonStyle(.plain)
            .disabled(episode.chunks.isEmpty)
        }
        .padding(.vertical, 12)
        .contentShape(Rectangle())
    }

    var playing: Bool { player.episode?.id == episode.id }

    var meta: String {
        let f = DateFormatter(); f.dateFormat = "d MMM"
        var parts = ["EP. \(episode.number)", f.string(from: episode.created).uppercased(), episode.minutesLabel]
        switch episode.stage {
        case .failed: parts.append("FAILED")
        case .ready: if episode.finished { parts.append("PLAYED") } else if episode.position > 5 { parts.append("\(clock(episode.duration - episode.position)) LEFT") }
        default: parts.append("MAKING")
        }
        return parts.joined(separator: " · ")
    }
}

/// Show notes and sources for one episode.
struct EpisodeNotesView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) var dismiss
    @Environment(\.openURL) var openURL
    var episodeID: String
    @State private var confirmDelete = false

    var episode: Episode? { model.episodes.first { $0.id == episodeID } }

    var body: some View {
        ScrollView(showsIndicators: false) {
            if let e = episode {
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Text("EP. \(e.number) · \(e.minutesLabel)").label(Palette.ink)
                        Spacer()
                        Button { dismiss() } label: { Image(systemName: "xmark").font(.system(size: 16, weight: .semibold)).foregroundColor(Palette.ink) }
                    }
                    .padding(.top, 20)
                    Text(e.title).font(.display(36)).foregroundColor(Palette.ink).padding(.top, 10)
                        .fixedSize(horizontal: false, vertical: true)
                    if !e.notes.isEmpty {
                        Text(e.notes).font(.ui(16, .regular)).foregroundColor(Palette.ink).padding(.top, 10)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    HStack {
                        Pill(title: "Play", fill: Palette.ink, text: Palette.paper) { dismiss(); model.play(e) }
                            .disabled(e.chunks.isEmpty)
                        Spacer()
                    }
                    .padding(.top, 16)

                    Text("CHAPTERS").label().padding(.top, 24).padding(.bottom, 6)
                    ForEach(Array(e.chapters.enumerated()), id: \.element.id) { i, ch in
                        Button { if e.chapterStart(ch.id) != nil { dismiss(); model.play(e, chapter: ch.id) } } label: {
                            ChapterRow(index: i, chapter: ch, duration: e.chapterDuration(ch.id), active: false)
                        }
                        .buttonStyle(.plain)
                        Divider2()
                    }

                    if !e.sources.isEmpty {
                        Text("SOURCES").label().padding(.top, 24).padding(.bottom, 6)
                        ForEach(e.sources) { s in
                            Button { if let u = URL(string: s.url) { openURL(u) } } label: {
                                HStack(alignment: .top) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(s.title).font(.ui(15)).foregroundColor(Palette.ink).multilineTextAlignment(.leading)
                                        Text(s.site.isEmpty ? (URL(string: s.url)?.host ?? s.url) : s.site)
                                            .font(.ui(13, .regular)).foregroundColor(Palette.grey)
                                    }
                                    Spacer()
                                    Image(systemName: "arrow.up.right").font(.system(size: 13)).foregroundColor(Palette.grey)
                                }
                                .padding(.vertical, 10)
                            }
                            .buttonStyle(.plain)
                            Divider2()
                        }
                    }

                    Text(footer(e)).font(.ui(12, .regular)).foregroundColor(Palette.faint).padding(.top, 20)
                    Button(role: .destructive) { confirmDelete = true } label: {
                        Text("Delete episode").font(.ui(14)).foregroundColor(Palette.red)
                    }
                    .padding(.top, 14)
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 30)
            }
        }
        .background(Palette.paper.ignoresSafeArea())
        .alert("Delete this episode?", isPresented: $confirmDelete) {
            Button("Delete", role: .destructive) { if let e = episode { model.delete(episode: e) }; dismiss() }
            Button("Cancel", role: .cancel) {}
        }
    }

    func footer(_ e: Episode) -> String {
        var s = "Made \(e.created.formatted(date: .abbreviated, time: .shortened))"
        if e.costUSD > 0 { s += String(format: " · $%.3f of Hack Club AI", e.costUSD) }
        if e.characters > 0 { s += " · \(e.characters.formatted()) ElevenLabs characters" }
        return s
    }
}
