import AppKit
import SwiftUI

/// Fullscreen background refraction view: native macOS 26+ `NSGlassEffectView` (Liquid Glass)
/// with automatic `NSVisualEffectView` (.hudWindow) fallback on macOS 14–15.
struct LiquidGlassBackdropView: NSViewRepresentable {
    var dimOpacity: Double

    func makeNSView(context: Context) -> NSView {
        let clampedDim = CGFloat(max(0.10, min(0.75, dimOpacity)))
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView()
            glass.style = .regular
            glass.cornerRadius = 0
            glass.tintColor = NSColor.black.withAlphaComponent(clampedDim * 0.52)
            glass.autoresizingMask = [.width, .height]
            return glass
        }
        #endif
        let blur = NSVisualEffectView()
        blur.material = .fullScreenUI
        blur.blendingMode = .behindWindow
        blur.state = .active
        blur.appearance = NSAppearance(named: .darkAqua)
        blur.autoresizingMask = [.width, .height]
        return blur
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        let clampedDim = CGFloat(max(0.10, min(0.75, dimOpacity)))
        #if compiler(>=6.2)
        if #available(macOS 26.0, *), let glass = nsView as? NSGlassEffectView {
            glass.tintColor = NSColor.black.withAlphaComponent(clampedDim * 0.52)
            return
        }
        #endif
        if let blur = nsView as? NSVisualEffectView {
            blur.alphaValue = 0.94
        }
    }
}

private struct MacLiquidGlassShapeModifier<S: InsettableShape>: ViewModifier {
    let shape: S
    let tint: Color?
    let interactive: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            let base: Glass = tint.map { Glass.regular.tint($0.opacity(0.28)) } ?? .regular
            let resolved = interactive ? base.interactive() : base
            content.glassEffect(resolved, in: shape)
        } else {
            fallbackGlass(content)
        }
        #else
        fallbackGlass(content)
        #endif
    }

    @ViewBuilder
    private func fallbackGlass(_ content: Content) -> some View {
        content
            .background {
                ZStack {
                    shape.fill(.ultraThinMaterial)
                    if let tint {
                        shape.fill(tint.opacity(0.20))
                    }
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [Color.white.opacity(0.36), Color.white.opacity(0.10), Color.white.opacity(0.18)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
                }
            }
    }
}

extension View {
    func macLiquidGlassCapsule(tint: Color? = nil, interactive: Bool = true) -> some View {
        modifier(MacLiquidGlassShapeModifier(shape: Capsule(), tint: tint, interactive: interactive))
    }

    func macLiquidGlassCircle(tint: Color? = nil, interactive: Bool = true) -> some View {
        modifier(MacLiquidGlassShapeModifier(shape: Circle(), tint: tint, interactive: interactive))
    }

    func macLiquidGlassRoundedRect(cornerRadius: CGFloat = 16, tint: Color? = nil, interactive: Bool = false) -> some View {
        modifier(MacLiquidGlassShapeModifier(shape: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous), tint: tint, interactive: interactive))
    }
}
