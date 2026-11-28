import SwiftUI
import UIKit

enum LeonidaTheme {
    static let coralPink = Color(hex: "#FF4F7A")
    static let electricViolet = Color(hex: "#8B3DFF")
    static let deepLagoon = Color(hex: "#0F6B8A")
    static let charcoalGlass = Color(hex: "#141018")
    static let warmIvory = Color(hex: "#F4F1EA")
    static let mutedIvory = Color(hex: "#F4F1EA").opacity(0.68)
    static let cyanGlow = Color(hex: "#00F5D4")

    static let neonGradient = LinearGradient(
        colors: [coralPink, electricViolet],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let hudPanelFill = Color(hex: "#141018").opacity(0.74)
    static let hudBorder = Color.white.opacity(0.14)
}

extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r, g, b: UInt64
        switch cleaned.count {
        case 6:
            (r, g, b) = ((int >> 16) & 0xFF, (int >> 8) & 0xFF, int & 0xFF)
        default:
            (r, g, b) = (255, 79, 122)
        }
        self.init(
            .sRGB,
            red: Double(r) / 255.0,
            green: Double(g) / 255.0,
            blue: Double(b) / 255.0,
            opacity: 1.0
        )
    }
}

extension UIColor {
    convenience init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r = CGFloat((int >> 16) & 0xFF) / 255.0
        let g = CGFloat((int >> 8) & 0xFF) / 255.0
        let b = CGFloat(int & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b, alpha: 1.0)
    }
}
