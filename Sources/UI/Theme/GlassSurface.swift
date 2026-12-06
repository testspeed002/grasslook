import SwiftUI

private struct GrasslookFloatingGlassModifier: ViewModifier {
    let cornerRadius: CGFloat
    let tint: Color?

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let strokeOpacity: Double = colorSchemeContrast == .increased ? 0.35 : 0.12

        if reduceTransparency {
            content
                .background(Color(nsColor: .windowBackgroundColor), in: shape)
                .overlay(shape.strokeBorder(Color.primary.opacity(strokeOpacity), lineWidth: colorSchemeContrast == .increased ? 1.5 : 1))
        } else if #available(macOS 26, *) {
            content
                .glassEffect(tint.map { .regular.tint($0) } ?? .regular, in: .rect(cornerRadius: cornerRadius))
                .overlay(
                    shape.strokeBorder(
                        Color.primary.opacity(colorSchemeContrast == .increased ? 0.35 : 0),
                        lineWidth: colorSchemeContrast == .increased ? 1.5 : 0
                    )
                )
        } else {
            content
                .background(.regularMaterial, in: shape)
                .overlay(shape.strokeBorder(Color.primary.opacity(strokeOpacity), lineWidth: colorSchemeContrast == .increased ? 1.5 : 1))
        }
    }
}

private struct GrasslookPrimaryButtonStyleModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            content
                .buttonStyle(.glassProminent)
                .tint(ForestTheme.actionPrimaryBackground)
        } else {
            content
                .buttonStyle(.borderedProminent)
                .tint(ForestTheme.actionPrimaryBackground)
        }
    }
}

extension View {
    /// Applies a floating Liquid Glass surface on macOS 26+ with material and high-contrast fallbacks.
    @ViewBuilder
    public func grasslookFloatingGlass(
        cornerRadius: CGFloat = ForestTheme.Radius.l,
        tint: Color? = nil
    ) -> some View {
        modifier(GrasslookFloatingGlassModifier(cornerRadius: cornerRadius, tint: tint))
    }

    /// Applies the primary tinted button style appropriate for the host macOS version.
    @ViewBuilder
    public func grasslookPrimaryButtonStyle() -> some View {
        modifier(GrasslookPrimaryButtonStyleModifier())
    }
}
