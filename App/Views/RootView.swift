import MorrowKit
import SwiftUI

struct RootView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var player: Player

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                switch model.tab {
                case .today: TodayView()
                case .shows: ShowsView()
                case .library: LibraryView()
                case .you: YouView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            if player.source != nil && !model.showPlayer && model.tab != .today {
                MiniPlayer()
            }
            TabBar()
        }
        .background(Palette.paper.ignoresSafeArea())
        .preferredColorScheme(.light)
        .overlay(alignment: .top) { NoticeBanner() }
        .fullScreenCover(isPresented: $model.showPlayer) {
            NowPlayingView().environmentObject(model).environmentObject(player).environmentObject(model.listener)
        }
    }
}

struct TabBar: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            Divider2()
            HStack {
                item(.today, "Today", "sun.max")
                item(.shows, "Shows", "square.grid.2x2")
                item(.library, "Library", "books.vertical")
                item(.you, "You", "person")
            }
            .padding(.top, 8)
            .padding(.bottom, 4)
        }
        .background(Palette.paper.ignoresSafeArea(edges: .bottom))
    }

    func item(_ tab: AppModel.Tab, _ title: String, _ icon: String) -> some View {
        let on = model.tab == tab
        return Button { Haptic.tap(); model.tab = tab } label: {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 19, weight: on ? .semibold : .regular))
                Text(title).font(.ui(11))
            }
            .foregroundColor(on ? Palette.ink : Palette.faint)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct MiniPlayer: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var player: Player

    var body: some View {
        HStack(spacing: 12) {
            art.frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.ui(14)).foregroundColor(Palette.paper).lineLimit(1)
                Text(subtitle).font(.ui(12, .regular)).foregroundColor(Palette.nightDim).lineLimit(1)
            }
            Spacer()
            Button { player.toggle() } label: {
                Image(systemName: player.isPlaying || player.waiting ? "pause.fill" : "play.fill")
                    .font(.system(size: 18)).foregroundColor(Palette.paper).frame(width: 44, height: 44)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(Palette.night)
        .onTapGesture { model.showPlayer = true }
    }

    @ViewBuilder var art: some View {
        if let e = player.episode, let s = model.show(e.showID), !s.isDaily {
            ShowTile(show: s, nameSize: 0.1, letterSize: 40)
        } else if case let (_, p)? = player.podcast {
            Artwork(url: p.artworkURL, title: p.title)
        } else {
            RoundedRectangle(cornerRadius: 8).fill(Palette.red)
                .overlay(Text("M").font(.display(22)).foregroundColor(Palette.ink))
        }
    }

    var title: String { player.episode?.title ?? player.podcast?.0.title ?? "" }
    var subtitle: String {
        if let e = player.episode {
            let ch = e.chapter(at: player.time).flatMap { id in e.chapters.first { $0.id == id }?.title } ?? ""
            return player.waiting ? "Recording… starts in a moment" : ch
        }
        return player.podcast?.1.title ?? ""
    }
}

struct NoticeBanner: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        if let n = model.notice {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.circle.fill").foregroundColor(Palette.red)
                Text(n).font(.ui(14, .medium)).foregroundColor(Palette.paper).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button { model.notice = nil } label: { Image(systemName: "xmark").foregroundColor(Palette.nightDim) }
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 14).fill(Palette.ink))
            .padding(.horizontal, 12)
            .padding(.top, 6)
            .transition(.move(edge: .top).combined(with: .opacity))
            .onTapGesture { model.notice = nil }
        }
    }
}
