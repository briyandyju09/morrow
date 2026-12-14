import MorrowKit
import SwiftUI

struct NowPlayingView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var player: Player
    @Environment(\.dismiss) var dismiss
    @Environment(\.verticalSizeClass) var vSize
    var forceLandscape = false
    @State private var chapters = false
    @State private var scrubbing: Double?

    var landscape: Bool { forceLandscape || vSize == .compact }

    var body: some View {
        ZStack {
            Palette.night.ignoresSafeArea()
            if landscape { landscapeBody } else { portraitBody }
        }
        .preferredColorScheme(.dark)
        .statusBar(hidden: landscape)
        .sheet(isPresented: $chapters) {
            ChapterSheet().environmentObject(model).environmentObject(player)
        }
        .gesture(DragGesture().onEnded { g in
            if g.translation.height > 120 && abs(g.translation.width) < 80 && !landscape { dismiss() }
        })
    }

    // MARK: Portrait (Now playing.png)

    var portraitBody: some View {
        VStack(spacing: 0) {
            HStack {
                Button { model.showPlayer = false } label: {
                    Image(systemName: "chevron.down").font(.system(size: 18, weight: .semibold)).frame(width: 40, height: 40, alignment: .leading)
                }
                Spacer()
                Text(header).font(.ui(13)).tracking(0.6)
                Spacer()
                Button { chapters = true } label: {
                    Image(systemName: "text.alignright").font(.system(size: 18, weight: .medium)).frame(width: 40, height: 40, alignment: .trailing)
                }
                .disabled(player.episode == nil)
            }
            .foregroundColor(Palette.paper)
            .padding(.top, 4)

            if player.episode != nil {
                HostsRow().padding(.top, 10)
                TranscriptView(big: 23, small: 15, before: 2, after: 1)
                    .padding(.top, 22)
                    .frame(maxHeight: .infinity, alignment: .top)
            } else {
                PodcastArt().frame(maxHeight: .infinity)
            }

            ProgressSegments(scrubbing: $scrubbing).padding(.top, 12)
            HStack {
                Text(clock(scrubbing ?? player.time))
                Spacer()
                if let next = nextChapterTitle { Text("Next: \(next)") }
                Spacer()
                Text("−" + clock(max(0, player.duration - (scrubbing ?? player.time))))
            }
            .font(.ui(12, .medium)).foregroundColor(Palette.nightDim).monospacedDigit()
            .padding(.top, 8)

            Controls(size: 72).padding(.top, 16)

            if player.episode != nil {
                CutInButton(compact: false).padding(.top, 20)
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 12)
        .overlay(CutInOverlay())
    }

    // MARK: Landscape (Now playing (landscape).png)

    var landscapeBody: some View {
        HStack(alignment: .top, spacing: 24) {
            VStack(spacing: 14) {
                Group {
                    if let e = player.episode {
                        CoverArt(episode: e)
                    } else {
                        PodcastArt()
                    }
                }
                .aspectRatio(1, contentMode: .fit)
                .frame(maxHeight: .infinity)
                Controls(size: 56, showsNext: false)
                if player.episode != nil { CutInButton(compact: true) }
            }
            .frame(width: 220)

            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text(header).font(.ui(13)).tracking(0.6).foregroundColor(Palette.paper)
                    Spacer()
                    if let e = player.episode {
                        HStack(spacing: 6) {
                            ForEach(e.cast) { c in MiniAvatar(member: c, speaking: speaking == c.key) }
                        }
                    }
                    if !forceLandscape {
                        Button { model.showPlayer = false } label: {
                            Image(systemName: "chevron.down").font(.system(size: 16, weight: .semibold)).foregroundColor(Palette.nightDim)
                                .frame(width: 32, height: 32)
                        }
                    }
                }
                if player.episode != nil {
                    TranscriptView(big: 21, small: 14, before: 1, after: 0).padding(.top, 18)
                } else {
                    Spacer()
                }
                Spacer(minLength: 8)
                ProgressSegments(scrubbing: $scrubbing)
                HStack {
                    Text(clock(scrubbing ?? player.time))
                    Spacer()
                    if let next = nextChapterTitle { Text("Next: \(next)") }
                    Spacer()
                    Text("−" + clock(max(0, player.duration - (scrubbing ?? player.time))))
                }
                .font(.ui(12, .medium)).foregroundColor(Palette.nightDim).monospacedDigit()
                .padding(.top, 8)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 18)
        .overlay(CutInOverlay())
    }

    // MARK: Helpers

    var header: String {
        if let e = player.episode {
            guard let id = e.chapter(at: player.time), let i = e.chapters.firstIndex(where: { $0.id == id }) else {
                return "EP. \(e.number)"
            }
            return String(format: "%02d · ", i + 1) + e.chapters[i].title.uppercased()
        }
        return player.podcast?.1.title.uppercased() ?? ""
    }

    var speaking: String? {
        guard let e = player.episode else { return nil }
        return e.line(at: player.time)?.speaker
    }

    var nextChapterTitle: String? {
        guard let e = player.episode, let id = e.chapter(at: player.time),
              let i = e.chapters.firstIndex(where: { $0.id == id }), i + 1 < e.chapters.count else { return nil }
        return e.chapters[(i + 1)...].first { $0.stage != .failed }?.title
    }
}

// MARK: - Hosts

struct HostsRow: View {
    @EnvironmentObject var player: Player

    var body: some View {
        let e = player.episode
        let speaker = player.clip?.lines.last { ($0.start ?? 0) <= player.clipTime }?.speaker ?? e?.line(at: player.time)?.speaker
        HStack(spacing: 14) {
            ForEach(e?.cast ?? []) { c in
                Avatar(member: c, speaking: speaker == c.key && (player.isPlaying || player.clip != nil))
            }
            Spacer()
        }
    }
}

struct Avatar: View {
    var member: CastMember
    var speaking: Bool

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                if speaking {
                    Circle().stroke(Color(hex: member.colorHex), lineWidth: 2).frame(width: 56, height: 56)
                    Circle().fill(Color(hex: member.colorHex)).frame(width: 46, height: 46)
                } else {
                    RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(hex: member.colorHex).opacity(0.75))
                        .frame(width: 46, height: 46)
                }
                Text(String(member.name.prefix(1))).font(.display(22)).foregroundColor(Palette.paper.opacity(speaking ? 1 : 0.6))
            }
            .frame(width: 56, height: 56)
            VStack(alignment: .leading, spacing: 4) {
                Text(member.name).font(.ui(14)).foregroundColor(speaking ? Palette.paper : Palette.nightDim)
                if speaking {
                    EqualizerBars(color: Color(hex: member.colorHex)).frame(width: 16, height: 10)
                }
            }
        }
        .animation(.easeInOut(duration: 0.2), value: speaking)
    }
}

struct MiniAvatar: View {
    var member: CastMember
    var speaking: Bool
    var body: some View {
        ZStack {
            if speaking {
                Circle().fill(Color(hex: member.colorHex))
            } else {
                RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color(hex: member.colorHex).opacity(0.75))
            }
            Text(String(member.name.prefix(1))).font(.display(14)).foregroundColor(Palette.paper)
        }
        .frame(width: 26, height: 26)
    }
}

// MARK: - Transcript

struct TranscriptView: View {
    @EnvironmentObject var player: Player
    var big: CGFloat
    var small: CGFloat
    var before: Int
    var after: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let clip = player.clip {
                Text("YOU CUT IN").label(Palette.yellow, size: 10)
                let current = clip.lines.lastIndex { ($0.start ?? 0) <= player.clipTime } ?? 0
                lines(clip.lines, current: current, cast: player.episode?.cast ?? [])
            } else if let e = player.episode {
                let all = e.allLines.filter { $0.chunk != nil }
                if let l = e.line(at: player.time), let i = all.firstIndex(where: { $0.id == l.id }) {
                    lines(all, current: i, cast: e.cast)
                } else if player.waiting || all.isEmpty {
                    waitingView(e)
                } else if let first = all.first {
                    line(first, current: true, cast: e.cast)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(.easeInOut(duration: 0.25), value: player.episode?.line(at: player.time)?.id)
    }

    @ViewBuilder func lines(_ all: [Line], current: Int, cast: [CastMember]) -> some View {
        let lo = max(0, current - before), hi = min(all.count - 1, current + after)
        if lo <= hi {
            ForEach(Array(all[lo...hi])) { l in
                line(l, current: l.id == all[current].id, cast: cast)
                    .transition(.opacity)
            }
        }
    }

    func line(_ l: Line, current: Bool, cast: [CastMember]) -> some View {
        let member = cast.first { $0.key == l.speaker }
        let name = (member?.name ?? l.speaker).uppercased()
        let spoken = l.text.replacingOccurrences(of: #"\[[a-z ]+\]\s*"#, with: "", options: .regularExpression)
        return (Text(name + "  ").font(.ui(current ? 13 : 11)).foregroundColor(Palette.label(for: member))
                + Text(spoken).font(current ? .ui(big) : .ui(small, .regular))
                .foregroundColor(current ? Palette.paper : Palette.nightDim))
            .lineSpacing(current ? 3 : 2)
            .fixedSize(horizontal: false, vertical: true)
    }

    func waitingView(_ e: Episode) -> some View {
        let recording = e.chapters.first { $0.stage == .recording || $0.stage == .writing }
        return VStack(alignment: .leading, spacing: 10) {
            ProgressView().progressViewStyle(CircularProgressViewStyle(tint: Palette.paper))
            Text(e.chapters.isEmpty ? "Juno and Ravi are reading up…"
                 : "Recording \(recording?.title.lowercased() ?? "the next bit")…")
                .font(.ui(big)).foregroundColor(Palette.paper)
            Text("It starts by itself the moment it's ready.").font(.ui(small, .regular)).foregroundColor(Palette.nightDim)
        }
    }
}

// MARK: - Progress

struct ProgressSegments: View {
    @EnvironmentObject var player: Player
    @Binding var scrubbing: Double?

    var body: some View {
        GeometryReader { geo in
            let segs = segments
            let total = max(segs.reduce(0) { $0 + $1.length }, 1)
            let gap: CGFloat = 4
            let usable = geo.size.width - gap * CGFloat(max(segs.count - 1, 0))
            let t = scrubbing ?? player.time
            HStack(spacing: gap) {
                ForEach(Array(segs.enumerated()), id: \.offset) { i, s in
                    let w = usable * CGFloat(s.length / total)
                    let filled = max(0, min(1, (t - s.start) / max(s.length, 0.01)))
                    ZStack(alignment: .leading) {
                        Capsule().fill(Palette.nightRule)
                        Capsule().fill(s.recorded ? Palette.chapterColor(s.colorIndex, dark: true) : Palette.nightBorder)
                            .frame(width: w * CGFloat(filled))
                    }
                    .frame(width: max(w, 2), height: 4)
                    .opacity(s.recorded ? 1 : 0.5)
                }
            }
            .frame(height: 24)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { g in scrubbing = Double(max(0, min(1, g.location.x / geo.size.width))) * total }
                .onEnded { _ in
                    if let s = scrubbing { player.seek(to: s) }
                    scrubbing = nil
                })
        }
        .frame(height: 24)
    }

    struct Seg { var start: Double; var length: Double; var colorIndex: Int; var recorded: Bool }

    var segments: [Seg] {
        guard let e = player.episode else {
            return [Seg(start: 0, length: max(player.duration, 1), colorIndex: 1, recorded: true)]
        }
        var out: [Seg] = []
        var t = 0.0
        for (i, ch) in e.chapters.enumerated() where ch.stage != .failed {
            let recorded = e.chapterStart(ch.id) != nil
            let len = e.chapterDuration(ch.id)
            out.append(Seg(start: t, length: max(len, 1), colorIndex: i, recorded: recorded))
            t += len
        }
        return out.isEmpty ? [Seg(start: 0, length: 1, colorIndex: 0, recorded: false)] : out
    }
}

// MARK: - Controls

struct Controls: View {
    @EnvironmentObject var player: Player
    var size: CGFloat
    var showsNext = true

    var body: some View {
        HStack {
            if showsNext {
                rateButton
                Spacer()
            }
            Button { Haptic.tap(); player.skip(-15) } label: {
                Image(systemName: "gobackward").font(.system(size: size * 0.33, weight: .medium))
            }
            Spacer()
            Button { Haptic.press(); player.toggle() } label: {
                ZStack {
                    Circle().fill(Palette.paper).frame(width: size, height: size)
                    if player.waiting {
                        ProgressView().progressViewStyle(CircularProgressViewStyle(tint: Palette.ink))
                    } else {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: size * 0.3)).foregroundColor(Palette.ink)
                            .offset(x: player.isPlaying ? 0 : 2)
                    }
                }
            }
            Spacer()
            Button { Haptic.tap(); player.skip(15) } label: {
                Image(systemName: "goforward").font(.system(size: size * 0.33, weight: .medium))
            }
            Spacer()
            if showsNext {
                Button { Haptic.tap(); player.nextChapter() } label: {
                    Image(systemName: "forward.end").font(.system(size: size * 0.28, weight: .medium))
                }
            } else {
                rateButton
            }
        }
        .foregroundColor(Palette.paper)
        .buttonStyle(.plain)
    }

    var rateButton: some View {
        Button { Haptic.tap(); player.cycleRate() } label: {
            Text(String(format: "%g×", player.rate)).font(.ui(14)).frame(minWidth: 36)
        }
    }
}

// MARK: - Cut in

struct CutInButton: View {
    @EnvironmentObject var model: AppModel
    var compact: Bool

    var body: some View {
        Button {
            Haptic.press()
            if model.cutIn == .listening { model.endCutIn() } else { model.beginCutIn() }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: model.cutIn == .listening ? "stop.fill" : "mic")
                    .font(.system(size: 16, weight: .medium)).foregroundColor(Palette.junoLabel)
                Text(label).font(.ui(compact ? 15 : 16)).foregroundColor(Palette.paper)
            }
            .frame(maxWidth: .infinity)
            .frame(height: compact ? 46 : 54)
            .background(Capsule().fill(Palette.nightRaised))
            .overlay(Capsule().stroke(Palette.nightBorder, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(busy)
        .opacity(busy ? 0.5 : 1)
    }

    var busy: Bool {
        switch model.cutIn {
        case .thinking, .answering: return true
        default: return false
        }
    }

    var label: String {
        switch model.cutIn {
        case .listening: return "Done, ask them"
        case .thinking: return "They're on it…"
        case .answering: return "Answering…"
        default: return compact ? "Ask the hosts" : "Cut in and ask the hosts"
        }
    }
}

/// What you're saying, then "thinking", then errors. The answer itself plays in the transcript.
struct CutInOverlay: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var listener: Listener

    var body: some View {
        Group {
            switch model.cutIn {
            case .listening:
                card {
                    Text("LISTENING").label(Palette.junoLabel, size: 11)
                    Text(listener.partial.isEmpty ? "Ask anything about the show, or your day…" : listener.partial)
                        .font(.ui(20)).foregroundColor(listener.partial.isEmpty ? Palette.nightDim : Palette.paper)
                        .fixedSize(horizontal: false, vertical: true)
                }
            case .thinking(let q):
                card {
                    HStack(spacing: 8) {
                        ProgressView().progressViewStyle(CircularProgressViewStyle(tint: Palette.yellow)).scaleEffect(0.8)
                        Text("WRITING YOUR ANSWER").label(Palette.yellow, size: 11)
                    }
                    Text("“\(q)”").font(.ui(18)).foregroundColor(Palette.paper).fixedSize(horizontal: false, vertical: true)
                }
            case .failed(let msg):
                card {
                    Text("COULDN'T CUT IN").label(Palette.red, size: 11)
                    Text(msg).font(.ui(15, .medium)).foregroundColor(Palette.paper).fixedSize(horizontal: false, vertical: true)
                    Button("OK") { model.dismissCutInError() }.font(.ui(15)).foregroundColor(Palette.yellow)
                }
            default:
                EmptyView()
            }
        }
        .animation(.easeInOut(duration: 0.2), value: model.cutIn)
    }

    func card<C: View>(@ViewBuilder _ c: () -> C) -> some View {
        VStack {
            Spacer()
            VStack(alignment: .leading, spacing: 10) { c() }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(18)
                .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Palette.nightRaised))
                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Palette.nightBorder, lineWidth: 1))
                .padding(.horizontal, 16)
                .padding(.bottom, 96)
        }
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

// MARK: - Art

struct CoverArt: View {
    @EnvironmentObject var model: AppModel
    var episode: Episode

    var body: some View {
        if let s = model.show(episode.showID), !s.isDaily {
            ShowTile(show: s, badge: "EP. \(episode.number) · \(episode.minutesLabel)", nameSize: 34, letterSize: 200)
        } else {
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Palette.red)
                VStack(alignment: .leading) {
                    HStack {
                        Text("EP. \(episode.number)").label(Palette.ink, size: 11)
                        Spacer()
                        Text(episode.minutesLabel).label(Palette.ink, size: 11)
                    }
                    Spacer()
                    DateArt(episode: episode, size: 58)
                }
                .padding(14)
            }
        }
    }
}

struct PodcastArt: View {
    @EnvironmentObject var player: Player
    var body: some View {
        if case let (ep, p)? = player.podcast {
            VStack(alignment: .leading, spacing: 14) {
                Artwork(url: p.artworkURL, title: p.title).aspectRatio(1, contentMode: .fit).frame(maxWidth: 260)
                Text(ep.title).font(.ui(20)).foregroundColor(Palette.paper).lineLimit(3)
                Text(p.title).font(.ui(14, .medium)).foregroundColor(Palette.nightDim)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// MARK: - Chapters

struct ChapterSheet: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var player: Player
    @Environment(\.dismiss) var dismiss
    @Environment(\.openURL) var openURL

    var body: some View {
        ScrollView(showsIndicators: false) {
            if let e = player.episode {
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Text("EP. \(e.number) · \(e.minutesLabel)").label(Palette.nightDim)
                        Spacer()
                        Button("Done") { dismiss() }.font(.ui(15)).foregroundColor(Palette.paper)
                    }
                    .padding(.top, 20)
                    Text(e.title).font(.display(30)).foregroundColor(Palette.paper).padding(.top, 8)
                    ForEach(Array(e.chapters.enumerated()), id: \.element.id) { i, ch in
                        Button {
                            if let s = e.chapterStart(ch.id) { player.seek(to: s); if !player.isPlaying { player.play() }; dismiss() }
                        } label: {
                            HStack(alignment: .firstTextBaseline) {
                                Text(String(format: "%02d", i + 1)).font(.ui(15)).foregroundColor(Palette.chapterColor(i, dark: true))
                                    .frame(width: 34, alignment: .leading)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(ch.title).font(.ui(16)).foregroundColor(Palette.paper)
                                    if !ch.teaser.isEmpty { Text(ch.teaser).font(.ui(13, .regular)).foregroundColor(Palette.nightDim) }
                                }
                                Spacer()
                                Text(e.chapterStart(ch.id) == nil ? (ch.stage == .failed ? "skipped" : "recording") : clock(e.chapterDuration(ch.id)))
                                    .font(.ui(13, .regular)).foregroundColor(Palette.nightDim)
                            }
                            .padding(.vertical, 12)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        Divider2(color: Palette.nightRule)
                    }
                    if !e.notes.isEmpty {
                        Text("SHOW NOTES").label(Palette.nightDim).padding(.top, 22).padding(.bottom, 6)
                        Text(e.notes).font(.ui(15, .regular)).foregroundColor(Palette.paper).fixedSize(horizontal: false, vertical: true)
                    }
                    if !e.sources.isEmpty {
                        Text("SOURCES").label(Palette.nightDim).padding(.top, 22).padding(.bottom, 6)
                        ForEach(e.sources) { s in
                            Button { if let u = URL(string: s.url) { openURL(u) } } label: {
                                HStack {
                                    Text(s.title).font(.ui(14)).foregroundColor(Palette.paper).multilineTextAlignment(.leading)
                                    Spacer()
                                    Image(systemName: "arrow.up.right").font(.system(size: 12)).foregroundColor(Palette.nightDim)
                                }
                                .padding(.vertical, 9)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 30)
            }
        }
        .background(Palette.night.ignoresSafeArea())
        .preferredColorScheme(.dark)
    }
}
