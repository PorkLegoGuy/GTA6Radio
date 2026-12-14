import SwiftUI

struct LiquidGlassContainer<Content: View>: View {
    let spacing: CGFloat
    @ViewBuilder let content: () -> Content

    init(spacing: CGFloat = 10, @ViewBuilder content: @escaping () -> Content) {
        self.spacing = spacing
        self.content = content
    }

    var body: some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                content()
            }
        } else {
            content()
        }
        #else
        content()
        #endif
    }
}

private struct LiquidGlassShapeModifier<S: InsettableShape>: ViewModifier {
    let shape: S
    let tint: Color?
    let interactive: Bool

    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            let baseGlass: Glass = tint.map { Glass.regular.tint($0.opacity(0.28)) } ?? .regular
            let resolvedGlass = interactive ? baseGlass.interactive() : baseGlass
            content.glassEffect(resolvedGlass, in: shape)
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
                        shape.fill(tint.opacity(0.22))
                    }
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.36),
                                Color.white.opacity(0.10),
                                Color.white.opacity(0.18)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
                }
            }
    }
}

private struct LiquidGlassSheetBackgroundModifier: ViewModifier {
    func body(content: Content) -> some View {
        content.presentationBackground(.ultraThinMaterial)
    }
}

extension View {
    func liquidGlassCapsule(tint: Color? = nil, interactive: Bool = true) -> some View {
        modifier(LiquidGlassShapeModifier(shape: Capsule(), tint: tint, interactive: interactive))
    }

    func liquidGlassCircle(tint: Color? = nil, interactive: Bool = true) -> some View {
        modifier(LiquidGlassShapeModifier(shape: Circle(), tint: tint, interactive: interactive))
    }

    func liquidGlassRoundedRect(cornerRadius: CGFloat = 18, tint: Color? = nil, interactive: Bool = false) -> some View {
        modifier(
            LiquidGlassShapeModifier(
                shape: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous),
                tint: tint,
                interactive: interactive
            )
        )
    }

    func liquidGlassCard(cornerRadius: CGFloat = 20, tint: Color? = nil, interactive: Bool = false) -> some View {
        liquidGlassRoundedRect(cornerRadius: cornerRadius, tint: tint, interactive: interactive)
    }

    func liquidGlassSheetBackground() -> some View {
        modifier(LiquidGlassSheetBackgroundModifier())
    }
}
