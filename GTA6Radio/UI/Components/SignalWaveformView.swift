import SwiftUI

struct SignalWaveformView: View {
    let isActive: Bool
    let accentColor: Color
    var barCount: Int = 18

    var body: some View {
        let totalWidth = CGFloat(max(1, barCount)) * 6 - 3
        TimelineView(.animation(minimumInterval: 1.0 / 20.0, paused: !isActive)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            Canvas(opaque: false, rendersAsynchronously: false) { ctx, size in
                let barW: CGFloat = 3
                let spacing: CGFloat = 3
                let gradient = Gradient(colors: [accentColor, LeonidaTheme.electricViolet])
                let shading = GraphicsContext.Shading.linearGradient(
                    gradient,
                    startPoint: CGPoint(x: 0, y: size.height),
                    endPoint: CGPoint(x: 0, y: 0)
                )

                ctx.opacity = isActive ? 0.92 : 0.26
                for i in 0..<barCount {
                    let wave = isActive
                        ? abs(sin(t * 5.2 + Double(i) * 0.65) * cos(t * 2.1 + Double(i) * 0.3))
                        : 0.12
                    let barH = max(4, CGFloat(wave) * (size.height - 2))
                    let x = CGFloat(i) * (barW + spacing)
                    let y = (size.height - barH) * 0.5
                    let rect = CGRect(x: x, y: y, width: barW, height: barH)
                    ctx.fill(Path(roundedRect: rect, cornerRadius: 1.5), with: shading)
                }
            }
        }
        .frame(width: totalWidth, height: 26)
    }
}

/// Lightweight analog static flash overlay on station changes.
struct StaticGrainFlashOverlay: View {
    let triggerCount: Int
    @State private var opacity: Double = 0

    var body: some View {
        ZStack {
            if opacity > 0.005 {
                LinearGradient(
                    colors: [
                        Color.white.opacity(0.18 * opacity),
                        Color.clear,
                        Color.white.opacity(0.12 * opacity),
                        Color.clear,
                        Color.white.opacity(0.16 * opacity)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .onChange(of: triggerCount) { _, _ in
            opacity = 0.85
            withAnimation(.easeOut(duration: 0.18)) {
                opacity = 0.0
            }
        }
    }
}
