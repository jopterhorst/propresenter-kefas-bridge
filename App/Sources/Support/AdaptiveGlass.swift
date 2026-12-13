import SwiftUI

/// Liquid Glass on macOS 26, the standard materials and bordered controls on macOS 15.
///
/// Rules this app follows (Apple's Human Interface Guidelines for Liquid Glass):
/// - System components first: toolbars, the menu bar panel, forms and sheets get glass from the
///   system. Custom glass is only for the floating control layer, never for content (the log,
///   the lyric) and never glass on glass.
/// - Controls that sit together share one `AdaptiveGlassContainer`, so their glass blends.
/// - Only the one primary action is tinted (prominent).
///
/// Run with `-forceMaterialFallback` to see the macOS 15 look on macOS 26.
enum GlassSupport {
    static var isAvailable: Bool {
        if UserDefaults.standard.bool(forKey: "forceMaterialFallback") { return false }
        if #available(macOS 26, *) { return true }
        return false
    }
}

extension View {
    /// A glass (or material) surface in `shape`.
    @ViewBuilder
    func adaptiveGlass<S: InsettableShape>(in shape: S = Capsule(), tint: Color? = nil, interactive: Bool = false) -> some View {
        if #available(macOS 26, *), GlassSupport.isAvailable {
            glassEffect(Self.glass(tint: tint, interactive: interactive), in: shape)
        } else {
            background {
                shape.fill(.regularMaterial)
                if let tint {
                    shape.fill(tint.opacity(0.18))
                }
                shape.strokeBorder(.separator.opacity(0.6), lineWidth: 0.5)
            }
        }
    }

    @available(macOS 26, *)
    private static func glass(tint: Color?, interactive: Bool) -> Glass {
        var glass = Glass.regular
        if let tint { glass = glass.tint(tint) }
        if interactive { glass = glass.interactive() }
        return glass
    }

    /// `.glass` / `.glassProminent` on macOS 26, `.bordered` / `.borderedProminent` before.
    @ViewBuilder
    func adaptiveGlassButtonStyle(prominent: Bool = false) -> some View {
        if #available(macOS 26, *), GlassSupport.isAvailable {
            if prominent {
                buttonStyle(.glassProminent)
            } else {
                buttonStyle(.glass)
            }
        } else {
            if prominent {
                buttonStyle(.borderedProminent)
            } else {
                buttonStyle(.bordered)
            }
        }
    }
}

/// `GlassEffectContainer` on macOS 26, a plain stack before.
struct AdaptiveGlassContainer<Content: View>: View {
    var spacing: CGFloat
    @ViewBuilder var content: Content

    init(spacing: CGFloat = 8, @ViewBuilder content: () -> Content) {
        self.spacing = spacing
        self.content = content()
    }

    var body: some View {
        if #available(macOS 26, *), GlassSupport.isAvailable {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
    }
}
