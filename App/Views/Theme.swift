import SwiftUI
import MorrowKit

/// Colours and type from the Morrow design PNGs.
enum Palette {
    static let paper = Color(hex: "F1F0EB")
    static let ink = Color(hex: "111111")
    static let red = Color(hex: "E8452C")
    static let yellow = Color(hex: "E4F04A")
    static let green = Color(hex: "1F6B4A")
    static let pink = Color(hex: "F2A7C3")
    static let blue = Color(hex: "2340D9")
    static let grey = Color(hex: "6B6A66")
    static let faint = Color(hex: "8A8984")
    static let rule = Color(hex: "E2E1DA")
    // Now playing (dark)
    static let night = Color(hex: "111111")
    static let nightRaised = Color(hex: "1C1C1A")
    static let nightRule = Color(hex: "34342F")
    static let nightBorder = Color(hex: "3A3A36")
    static let nightDim = Color(hex: "8A8A85")
    static let raviLabel = Color(hex: "8C9BE8")
    static let junoLabel = Color(hex: "F07A60")

    /// Chapter numbers and progress segments cycle through these.
    static let chapter: [Color] = [red, Color(hex: "3F5BEF"), green, ink, Color(hex: "C59A00"), Color(hex: "B0457A")]
    static func chapterColor(_ i: Int, dark: Bool = false) -> Color {
        let c = chapter[i % chapter.count]
        return dark && i % chapter.count == 3 ? paper : c
    }

    /// A host's label colour on the dark player.
    static func label(for member: CastMember?) -> Color {
        guard let m = member else { return nightDim }
        switch m.key {
        case "juno": return junoLabel
        case "ravi": return raviLabel
        default: return Color(hex: m.colorHex).opacity(0.9)
        }
    }
}

extension Color {
    init(hex: String) {
        let s = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        var v: UInt64 = 0
        Scanner(string: s).scanHexInt64(&v)
        self.init(.sRGB, red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255,
                  blue: Double(v & 0xFF) / 255, opacity: 1)
    }
}

extension Font {
    /// The condensed display face (MORROW, MON 14 DEC, show names).
    static func display(_ size: CGFloat) -> Font { .custom("Anton-Regular", fixedSize: size) }

    enum Inter { case regular, medium, semibold }
    static func ui(_ size: CGFloat, _ w: Inter = .semibold) -> Font {
        switch w {
        case .regular: return .custom("InterTight-Regular", fixedSize: size)
        case .medium: return .custom("InterTight-Medium", fixedSize: size)
        case .semibold: return .custom("InterTight-SemiBold", fixedSize: size)
        }
    }
}

extension Text {
    /// Small caps-style labels: "IN TODAY'S SHOW", "EP. 214 · YOUR MORNING".
    func label(_ color: Color = Palette.grey, size: CGFloat = 12) -> some View {
        self.font(.ui(size)).tracking(0.8).foregroundColor(color)
    }
}

func clock(_ seconds: Double) -> String {
    guard seconds.isFinite, seconds >= 0 else { return "0:00" }
    let s = Int(seconds.rounded())
    return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60)
        : String(format: "%d:%02d", s / 60, s % 60)
}

enum Haptic {
    static func tap() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    static func press() { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
}

extension View {
    /// Anton's line box is 1.5 em tall but its capitals are 0.86 em. This trims the box to the
    /// capitals so stacked display lines sit tight (ascent 1.18 em, descent 0.33 em).
    func capsOnly(_ size: CGFloat) -> some View {
        padding(.top, -size * 0.31).padding(.bottom, -size * 0.32)
    }
}
