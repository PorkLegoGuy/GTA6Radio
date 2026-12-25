import AppKit
import SwiftUI

/// Frameless, pure-composited 12-era GTA switcher floating above the macOS Dock.
/// The active playing era stays enlarged; hovering any item produces fluid Dock-style magnification.
struct MacGameSelectorBar: View {
    @ObservedObject var controller: MacAudioController
    var onPointerHoverChanged: (Bool) -> Void

    @State private var hoverCursorIndex: CGFloat?

    var body: some View {
        let games = controller.games
        let hoveredIndex = hoverCursorIndex.map { idx in
            max(0, min(games.count - 1, Int(idx.rounded())))
        }

        GeometryReader { geo in
            let rowWidth = max(1, geo.size.width)

            HStack(spacing: 4) {
                ForEach(Array(games.enumerated()), id: \.element.id) { idx, game in
                    let isSelected = game.id == controller.currentGame.id
                    let isHovered = hoveredIndex == idx
                    let tint = hexColor(game.accentHex)

                    let curve: CGFloat = {
                        guard let cursor = hoverCursorIndex else { return 0 }
                        let d = abs(CGFloat(idx) - cursor)
                        return exp(-(d * d) / 0.95)
                    }()

                    let baseSelectedScale: CGFloat = isSelected ? 1.32 : 1.0
                    let hoverScale: CGFloat = hoverCursorIndex != nil
                        ? (isSelected ? (1.32 + 0.10 * curve) : (1.0 + 0.36 * curve))
                        : 1.0
                    let scale = max(baseSelectedScale, hoverScale)

                    let baseSelectedLift: CGFloat = isSelected ? -5.0 : 0.0
                    let hoverLift: CGFloat = hoverCursorIndex != nil
                        ? (isSelected ? (-5.0 - 3.0 * curve) : (-7.0 * curve))
                        : 0.0
                    let liftY = min(baseSelectedLift, hoverLift)

                    let itemOpacity: Double = {
                        if isSelected || isHovered { return 1.0 }
                        if hoverCursorIndex != nil {
                            return 0.62 + 0.38 * Double(curve)
                        }
                        return 0.62
                    }()
                    let zOrder: Double = isHovered ? 40 : (isSelected ? 25 : (curve > 0.28 ? 15 : 1))

                    Button {
                        controller.triggerDetentClick()
                        controller.selectGame(game, autoPlay: true)
                    } label: {
                        VStack(spacing: 4) {
                            ZStack {
                                if let nsImg = MacLogoCache.shared.image(atAssetPath: game.logoAsset, maxPixelSize: 200) {
                                    Image(nsImage: nsImg)
                                        .resizable()
                                        .scaledToFit()
                                        .frame(maxWidth: 48, maxHeight: 26)
                                } else {
                                    Text(compactTitle(for: game))
                                        .font(.system(size: 10.5, weight: .black, design: .rounded))
                                        .foregroundStyle(.white)
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .frame(height: 26)
                            .shadow(
                                color: (isSelected || isHovered) ? tint.opacity(0.65) : .black.opacity(0.60),
                                radius: (isSelected || isHovered) ? 10 : 4,
                                y: 1
                            )

                            Text(compactTitle(for: game))
                                .font(.system(size: 9.5, weight: (isSelected || isHovered) ? .bold : .medium, design: .rounded))
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                                .foregroundStyle((isSelected || isHovered) ? Color.white : Color.white.opacity(0.74))
                                .shadow(color: .black.opacity(0.85), radius: 5, y: 1)

                            Capsule()
                                .fill(isSelected ? tint : .clear)
                                .frame(width: 18, height: 3)
                                .shadow(color: isSelected ? tint.opacity(0.9) : .clear, radius: 6)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 6)
                        .opacity(itemOpacity)
                        .scaleEffect(scale, anchor: .bottom)
                        .offset(y: liftY)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .zIndex(zOrder)
                }
            }
            .padding(.top, 18)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let loc):
                    let count = max(1, games.count)
                    let usableWidth = max(1, rowWidth - 16)
                    let slotWidth = usableWidth / CGFloat(count)
                    let continuousIdx = max(0, min(CGFloat(count - 1), ((loc.x - 8) / slotWidth) - 0.5))
                    hoverCursorIndex = continuousIdx
                    onPointerHoverChanged(true)
                case .ended:
                    hoverCursorIndex = nil
                    onPointerHoverChanged(false)
                }
            }
            .animation(.interactiveSpring(response: 0.20, dampingFraction: 0.80), value: hoverCursorIndex)
            .animation(.spring(response: 0.28, dampingFraction: 0.76), value: controller.currentGame.id)
        }
        .frame(maxWidth: 1140, minHeight: 86, maxHeight: 86)
    }

    private func compactTitle(for game: GTAGame) -> String {
        switch game.id {
        case "gta1": return "GTA I"
        case "london": return "London"
        case "gta2": return "GTA 2"
        case "gta3": return "GTA III"
        case "vc": return "VC"
        case "sa": return "SA"
        case "lcs": return "LCS"
        case "vcs": return "VCS"
        case "iv": return "GTA IV"
        case "ctw": return "CTW"
        case "v": return "GTA V"
        case "vi": return "GTA VI"
        case "custom": return controller.config.isChinese ? "自建台" : "Self FM"
        default: return game.shortTitle
        }
    }

    private func hexColor(_ hex: String) -> Color {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r = Double((int >> 16) & 0xFF) / 255.0
        let g = Double((int >> 8) & 0xFF) / 255.0
        let b = Double(int & 0xFF) / 255.0
        return Color(red: r, green: g, blue: b)
    }
}
