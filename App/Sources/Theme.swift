import SwiftUI
import UIKit

extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        var value: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&value)
        let red = Double((value >> 16) & 0xFF) / 255
        let green = Double((value >> 8) & 0xFF) / 255
        let blue = Double(value & 0xFF) / 255
        self.init(red: red, green: green, blue: blue)
    }
}

enum Theme {
    static let canvas = Color("LaunchBackground")
    static let card = Color(uiColor: .secondarySystemGroupedBackground)
    static let accent = Color("AccentColor")
    static let codeBackground = Color(hex: "#14131A")
    static let codeText = Color(hex: "#E7E3F4")

    static let gradient = LinearGradient(
        colors: [Color(hex: "#FFB347"), Color(hex: "#FF6B35"), Color(hex: "#F0437A")],
        startPoint: .topLeading, endPoint: .bottomTrailing)

    /// A two-stop gradient built around an app's theme colour, for its icon tile.
    static func iconGradient(hex: String) -> LinearGradient {
        let base = UIColor(Color(hex: hex))
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
        base.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        let top = UIColor(hue: hue, saturation: max(0, saturation - 0.18), brightness: min(1, brightness + 0.22), alpha: 1)
        let bottom = UIColor(hue: hue, saturation: min(1, saturation + 0.08), brightness: max(0.18, brightness - 0.16), alpha: 1)
        return LinearGradient(colors: [Color(uiColor: top), Color(uiColor: bottom)],
                              startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

/// The rounded icon of a generated app.
struct AppIconTile: View {
    var emoji: String
    var colorHex: String
    var size: CGFloat = 60

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.2237, style: .continuous)
            .fill(Theme.iconGradient(hex: colorHex))
            .frame(width: size, height: size)
            .overlay(
                Text(emoji)
                    .font(.system(size: size * 0.52))
                    .minimumScaleFactor(0.5)
            )
            .overlay(
                RoundedRectangle(cornerRadius: size * 0.2237, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
            )
            .shadow(color: Color(hex: colorHex).opacity(0.28), radius: size * 0.14, y: size * 0.07)
            .accessibilityHidden(true)
    }
}

@MainActor
enum Haptics {
    static func impact(_ style: UIImpactFeedbackGenerator.FeedbackStyle = .light) {
        UIImpactFeedbackGenerator(style: style).impactOccurred()
    }

    static func notify(_ type: UINotificationFeedbackGenerator.FeedbackType) {
        UINotificationFeedbackGenerator().notificationOccurred(type)
    }

    static func selection() {
        UISelectionFeedbackGenerator().selectionChanged()
    }

    /// Plays the style requested by a generated app through `window.Atelier.haptic`.
    static func play(named name: String) {
        switch name {
        case "medium": impact(.medium)
        case "heavy": impact(.heavy)
        case "success": notify(.success)
        case "warning": notify(.warning)
        case "error": notify(.error)
        case "selection": selection()
        default: impact(.light)
        }
    }
}

extension Int {
    /// 12 400 → « 12,4 k »
    var compactTokenCount: String {
        if self >= 1_000_000 { return String(format: "%.1f M", Double(self) / 1_000_000).replacingOccurrences(of: ".", with: ",") }
        if self >= 1_000 { return String(format: "%.1f k", Double(self) / 1_000).replacingOccurrences(of: ".", with: ",") }
        return "\(self)"
    }
}
