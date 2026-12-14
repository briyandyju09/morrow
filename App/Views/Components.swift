import SwiftUI
import MorrowKit

/// A hash that stays the same between launches (Swift's own hashValue doesn't).
func stableHash(_ s: String) -> UInt64 {
    s.utf8.reduce(UInt64(1469598103934665603)) { ($0 ^ UInt64($1)) &* 1099511628211 }
}

/// The bar waveform on the Today card. Bars are fixed per episode so it doesn't jitter.
struct Waveform: View {
    var seed: String
    var bars = 34
    var color = Palette.ink
    var progress: Double = 0
    var playedColor = Palette.ink

    var body: some View {
        GeometryReader { geo in
            let heights = Self.heights(seed: seed, count: bars)
            let w = geo.size.width / CGFloat(bars)
            HStack(alignment: .bottom, spacing: 0) {
                ForEach(0..<bars, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 1)
                        .fill(Double(i) / Double(bars) < progress ? playedColor : color)
                        .frame(width: max(2, w * 0.45), height: geo.size.height * heights[i])
                        .frame(width: w, alignment: .center)
                }
            }
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
    }

    static func heights(seed: String, count: Int) -> [CGFloat] {
        var x = stableHash(seed)
        return (0..<count).map { _ in
            x = x &* 6364136223846793005 &+ 1442695040888963407
            return 0.3 + CGFloat((x >> 33) % 70) / 100
        }
    }
}

/// A show's coloured tile with its giant letter (Shows grid, Library rows, landscape art).
struct ShowTile: View {
    var show: Show
    var badge: String?
    var nameSize: CGFloat = 30
    var letterSize: CGFloat = 150

    var body: some View {
        let ink = Color(hex: show.inkHex)
        ZStack(alignment: .topLeading) {
            Color(hex: show.colorHex)
            Text(show.letter)
                .font(.display(letterSize))
                .foregroundColor(ink.opacity(0.13))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .offset(x: letterSize * 0.12, y: letterSize * 0.2)
            VStack(alignment: .leading, spacing: 0) {
                if let badge {
                    Text(badge).label(ink, size: 11)
                }
                Spacer(minLength: 4)
                Text(show.name)
                    .font(.display(nameSize))
                    .foregroundColor(ink)
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
                    .lineSpacing(-nameSize * 0.18)
            }
            .padding(12)
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

/// The daily episode's art: red, with the date stacked big.
struct DateArt: View {
    var episode: Episode?
    var size: CGFloat = 76

    var body: some View {
        let (a, b) = Self.lines(episode?.day ?? Day.string())
        VStack(alignment: .leading, spacing: -size * 0.12) {
            Text(a).font(.display(size))
            Text(b).font(.display(size)).lineLimit(1).minimumScaleFactor(0.5)
        }
        .foregroundColor(Palette.ink)
    }

    static func lines(_ day: String) -> (String, String) {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
        guard let d = f.date(from: day) else { return ("TODAY", "") }
        f.locale = Locale(identifier: "en_GB")
        f.dateFormat = "EEE"; let wd = f.string(from: d).uppercased()
        f.dateFormat = "d MMM"; let dm = f.string(from: d).uppercased()
        return (wd, dm)
    }
}

/// A row in "In today's show".
struct ChapterRow: View {
    var index: Int
    var chapter: Chapter
    var duration: Double
    var active: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(String(format: "%02d", index + 1))
                .font(.ui(15)).foregroundColor(Palette.chapterColor(index))
                .frame(width: 34, alignment: .leading)
            (Text(chapter.title).font(.ui(16)).foregroundColor(Palette.ink)
             + Text(chapter.teaser.isEmpty ? "" : " · \(chapter.teaser)").font(.ui(15, .regular)).foregroundColor(Palette.grey))
                .lineLimit(1)
            Spacer(minLength: 8)
            trailing
        }
        .padding(.vertical, 9)
        .contentShape(Rectangle())
        .opacity(chapter.stage == .failed ? 0.4 : 1)
    }

    @ViewBuilder var trailing: some View {
        switch chapter.stage {
        case .ready, .recording where duration > 0 && chapter.lines.contains(where: { $0.chunk != nil }):
            HStack(spacing: 6) {
                if active { EqualizerBars(color: Palette.chapterColor(index)).frame(width: 12, height: 11) }
                Text(clock(duration)).font(.ui(14, .regular)).foregroundColor(Palette.grey).monospacedDigit()
            }
        case .failed:
            Text("skipped").font(.ui(13, .regular)).foregroundColor(Palette.faint)
        case .queued:
            Text("~\(clock(chapter.minutes * 60))").font(.ui(14, .regular)).foregroundColor(Palette.faint)
        default:
            HStack(spacing: 6) {
                ProgressView().scaleEffect(0.6).frame(width: 12, height: 12)
                Text(chapter.stage == .writing ? "writing" : "recording").font(.ui(13, .regular)).foregroundColor(Palette.faint)
            }
        }
    }
}

/// Three little bars that bounce while something plays.
struct EqualizerBars: View {
    var color: Color
    var animating = true
    @State private var phase = false

    var body: some View {
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(0..<3, id: \.self) { i in
                RoundedRectangle(cornerRadius: 1).fill(color)
                    .frame(width: 3)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .scaleEffect(y: animating ? (phase ? [0.4, 1, 0.6][i] : [1, 0.5, 0.9][i]) : 0.5, anchor: .bottom)
            }
        }
        .onAppear {
            guard animating else { return }
            withAnimation(.easeInOut(duration: 0.45).repeatForever(autoreverses: true)) { phase.toggle() }
        }
    }
}

/// Pill buttons in the design ("+ New show", "Make it").
struct Pill: View {
    var title: String
    var fill: Color?
    var stroke: Color = Palette.ink
    var text: Color = Palette.ink
    var action: () -> Void

    var body: some View {
        Button(action: { Haptic.tap(); action() }) {
            Text(title).font(.ui(15)).foregroundColor(text)
                .padding(.horizontal, 18).padding(.vertical, 11)
                .background(Capsule().fill(fill ?? .clear))
                .overlay(Capsule().stroke(fill == nil ? stroke : .clear, lineWidth: 1.5))
        }
        .buttonStyle(.plain)
    }
}

/// Big screen titles: MORROW, SHOWS, LIBRARY, YOU.
struct ScreenTitle: View {
    var text: String
    var size: CGFloat = 46
    var body: some View {
        Text(text).font(.display(size)).foregroundColor(Palette.ink)
    }
}

/// The section label + content blocks used on You.
struct Section2<Content: View>: View {
    var title: String
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title.uppercased()).label()
            VStack(alignment: .leading, spacing: 0) { content }
                .padding(.horizontal, 14).padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.55)))
        }
    }
}

struct Divider2: View {
    var color = Palette.rule
    var body: some View { Rectangle().fill(color).frame(height: 1) }
}

/// Podcast artwork with a coloured fallback.
struct Artwork: View {
    var url: String
    var title: String
    var body: some View {
        ZStack {
            Color(hex: Studio.palette[Int(stableHash(title) % UInt64(Studio.palette.count))].0)
            Text(String(title.prefix(1)).uppercased()).font(.display(28)).foregroundColor(Palette.ink.opacity(0.5))
            if let u = URL(string: url), !url.isEmpty {
                AsyncImage(url: u) { img in img.resizable().scaledToFill() } placeholder: { Color.clear }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}
