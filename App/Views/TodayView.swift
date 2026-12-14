import MorrowKit
import SwiftUI

struct TodayView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var player: Player

    var episode: Episode? { model.today ?? (model.isMaking(Show.dailyID) ? nil : model.latestDaily) }
    var making: Bool { model.isMaking(Show.dailyID) }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("MORROW").font(.display(30)).foregroundColor(Palette.ink)
                    Spacer()
                    Button { model.tab = .you } label: {
                        Image(systemName: "slider.horizontal.3").font(.system(size: 20, weight: .medium))
                            .foregroundColor(Palette.ink).frame(width: 40, height: 40, alignment: .trailing)
                    }
                }
                .padding(.top, 12)

                Text(subtitle).font(.ui(15, .medium)).foregroundColor(Palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 10)

                if !model.hasKeys && !model.demo && episode == nil {
                    SetupCard().padding(.top, 18)
                } else {
                    TodayCard(episode: episode, making: making).padding(.top, 18)
                    if let e = episode, !e.chapters.isEmpty {
                        Text(model.today == nil ? "IN THE LATEST SHOW" : "IN TODAY'S SHOW").label()
                            .padding(.top, 24).padding(.bottom, 6)
                        ForEach(Array(e.chapters.enumerated()), id: \.element.id) { i, ch in
                            Button {
                                if e.chapterStart(ch.id) != nil { model.play(e, chapter: ch.id) }
                            } label: {
                                ChapterRow(index: i, chapter: ch, duration: e.chapterDuration(ch.id),
                                           active: player.episode?.id == e.id && player.isPlaying && e.chapter(at: player.time) == ch.id)
                            }
                            .buttonStyle(.plain)
                            Divider2()
                        }
                    }
                    if let e = model.today, e.stage == .failed || (e.error != nil && !making) {
                        HStack {
                            Text(e.chunks.isEmpty ? "Today's show didn't get made." : "Some of today's show didn't record.")
                                .font(.ui(14, .medium)).foregroundColor(Palette.grey)
                            Spacer()
                            Pill(title: "Try again") { model.makeDaily() }
                        }
                        .padding(.top, 18)
                    } else if model.today == nil && !making && model.hasKeys {
                        HStack {
                            Spacer()
                            Pill(title: "Make today's show") { model.makeDaily() }
                        }
                        .padding(.top, 18)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
    }

    var subtitle: String {
        let hosts = model.settings.hosts.map(\.name).joined(separator: " and ")
        guard model.hasKeys || model.demo || episode != nil else { return "\(model.greeting). Let's set up your show." }
        if making {
            if let e = model.makingEpisode(Show.dailyID), !e.chunks.isEmpty {
                return "\(model.greeting). \(hosts) are still recording, but you can start listening."
            }
            return "\(model.greeting). \(hosts) are making today's show."
        }
        if model.today != nil { return "\(model.greeting). \(hosts) made today's show." }
        return "\(model.greeting)."
    }
}

struct TodayCard: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var player: Player
    var episode: Episode?
    var making: Bool

    var playingThis: Bool { episode.map { player.episode?.id == $0.id } ?? false }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("EP. \(episode?.number ?? model.store.bible.nextEpisodeNumber) · YOUR MORNING").label(Palette.ink)
                Spacer()
                Text(episode?.minutesLabel ?? "…").label(Palette.ink)
            }
            DateArt(episode: episode, size: 84).padding(.top, 18)
            Spacer(minLength: 12)
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 10) {
                    Waveform(seed: episode?.id ?? "today", progress: playingThis ? player.time / max(player.duration, 1) : 0,
                             playedColor: Palette.paper)
                        .frame(width: 210, height: 26)
                        .opacity(status == nil ? 1 : 0.35)
                    Text(status ?? "With \(model.settings.hosts.map(\.name).joined(separator: " & "))")
                        .font(.ui(13)).foregroundColor(Palette.ink)
                        .lineLimit(1).minimumScaleFactor(0.8)
                }
                Spacer()
                Button { Haptic.press(); playingThis ? player.toggle() : model.playToday() } label: {
                    ZStack {
                        Circle().fill(Palette.ink).frame(width: 64, height: 64)
                        if making && (episode?.chunks.isEmpty ?? true) && !player.waiting {
                            ProgressView().progressViewStyle(CircularProgressViewStyle(tint: Palette.red))
                        } else {
                            Image(systemName: playingThis && (player.isPlaying || player.waiting) ? "pause.fill" : "play.fill")
                                .font(.system(size: 22)).foregroundColor(Palette.red)
                                .offset(x: playingThis && player.isPlaying ? 0 : 2)
                        }
                    }
                }
                .buttonStyle(.plain)
                .disabled(episode == nil && !making)
            }
        }
        .padding(16)
        .frame(height: 300)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Palette.red))
        .onTapGesture {
            guard episode?.chunks.isEmpty == false else { return }
            if playingThis { model.showPlayer = true } else { model.playToday() }
        }
    }

    /// What's happening while it's being made.
    var status: String? {
        guard making else { return nil }
        let e = model.makingEpisode(Show.dailyID)
        guard let e, !e.chapters.isEmpty else { return "Reading your inboxes and the news…" }
        if let c = e.chapters.first(where: { $0.stage == .recording }) {
            return e.chunks.isEmpty ? "Recording \(c.title)…" : "Ready to play · recording \(c.title)"
        }
        if e.chunks.isEmpty { return "Writing the script…" }
        return "Finishing up…"
    }
}

struct SetupCard: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("LET'S MAKE YOUR FIRST SHOW").label(Palette.yellow, size: 11)
            Text("Morrow writes and records your show right here on the phone, with Hack Club AI and ElevenLabs. "
                 + "Paste those two keys and Juno and Ravi get to work. Gmail, Slack, GitHub and HCB are optional extras.")
                .font(.ui(15, .medium)).foregroundColor(Palette.paper).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Pill(title: "Add keys", fill: Palette.yellow) { model.tab = .you }
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Palette.ink))
    }
}
