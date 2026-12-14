import SwiftUI
import UIKit

enum Theme {
    static let bg = Color(hex: 0x14161B)
    static let panel = Color(hex: 0x1E2129)
    static let panel2 = Color(hex: 0x262A33)
    static let line = Color(hex: 0x2D323C)
    static let ink = Color(hex: 0xF2F3F5)
    static let muted = Color(hex: 0x9AA1AD)
    static let accent = Color(hex: 0xFF6B57)
    static let accentInk = Color(hex: 0x1A0C09)
    static let ice = Color(hex: 0x7FD4FF)
}

struct Skin {
    /// Controller body, top and bottom of the gradient.
    let body: Color
    let body2: Color
    let button: Color
    let ink: Color
    /// Dark ring around buttons.
    let rim: Color

    var background: Color { body }

    static let all: [(key: String, name: String, skin: Skin)] = [
        ("graphit", "Graphit", Skin(body: Color(hex: 0x1D1E22), body2: Color(hex: 0x151619), button: Color(hex: 0x27282D),
                                    ink: Color(hex: 0xC4C7CD), rim: Color(hex: 0x0C0D0F))),
        ("koralle", "Koralle", Skin(body: Color(hex: 0x3B1814), body2: Color(hex: 0x2A100D), button: Color(hex: 0x4B1F1A),
                                    ink: Color(hex: 0xFFD6CF), rim: Color(hex: 0x160706))),
        ("eis", "Eis", Skin(body: Color(hex: 0x14334D), body2: Color(hex: 0x0C2236), button: Color(hex: 0x1B4262),
                            ink: Color(hex: 0xCFEAFF), rim: Color(hex: 0x06121D))),
        ("kreide", "Kreide", Skin(body: Color(hex: 0xE9E5DD), body2: Color(hex: 0xD8D3C9), button: Color(hex: 0xF8F6F1),
                                  ink: Color(hex: 0x3A3D44), rim: Color(hex: 0xBDB7AB))),
    ]

    static func named(_ key: String) -> Skin {
        all.first { $0.key == key }?.skin ?? all[0].skin
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}

extension Font {
    /// Outfit (bundled), falls back to the rounded system font.
    private static let outfitName = UIFont.fontNames(forFamilyName: "Outfit").first

    static func outfit(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        if let name = outfitName {
            return .custom(name, size: size).weight(weight)
        }
        return .system(size: size, weight: weight, design: .rounded)
    }
}

enum Haptics {
    private static let generators = [
        UIImpactFeedbackGenerator(style: .light),
        UIImpactFeedbackGenerator(style: .medium),
        UIImpactFeedbackGenerator(style: .heavy),
    ]

    static func tap(_ settings: AppSettings) {
        guard settings.vibration else { return }
        let g = generators[max(0, min(2, settings.vibrationStrength))]
        g.impactOccurred()
        g.prepare()
    }
}

/// Generated cover: colour from the name, initials in the middle.
struct GeneratedCover: View {
    let name: String

    private var hue: Double {
        var h: UInt32 = 7
        for c in name.unicodeScalars { h = (h &* 31 &+ c.value) % 360 }
        return Double(h) / 360
    }

    private var initials: String {
        name.split(whereSeparator: { $0 == " " || $0 == "-" })
            .prefix(2)
            .compactMap { $0.first.map { String($0).uppercased() } }
            .joined()
    }

    var body: some View {
        ZStack {
            RadialGradient(colors: [Color(hue: hue, saturation: 0.55, brightness: 0.85),
                                    Color(hue: hue, saturation: 0.6, brightness: 0.4)],
                           center: UnitPoint(x: 0.3, y: 0.25), startRadius: 0, endRadius: 160)
            Text(initials)
                .font(.outfit(38, .heavy))
                .foregroundColor(.white.opacity(0.92))
        }
    }
}

struct CoverView: View {
    let game: Game
    @EnvironmentObject var library: Library

    var body: some View {
        Group {
            if let img = library.cover(for: game) {
                Image(uiImage: img).resizable().scaledToFill()
            } else {
                GeneratedCover(name: game.name)
            }
        }
        .id(library.coverVersion)
        .aspectRatio(1, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: .black.opacity(0.35), radius: 9, y: 6)
    }
}

extension Date {
    var clapAgo: String {
        let m = Int(Date().timeIntervalSince(self) / 60)
        if m < 1 { return "Gerade eben" }
        if m < 60 { return "Vor \(m) Min." }
        let h = Int((Double(m) / 60).rounded())
        if h < 24 { return "Vor \(h) Std." }
        let d = Int((Double(h) / 24).rounded())
        return d == 1 ? "Gestern" : "Vor \(d) Tagen"
    }
}
