import AppKit
import SwiftUI

/// Forest green and evening dusk color palettes for Grasslook.
public enum ForestTheme {
    /// Standard spacing scale for Grasslook layouts.
    public enum Spacing {
        public static let xs: CGFloat = 4
        public static let s: CGFloat = 8
        public static let m: CGFloat = 14
        public static let l: CGFloat = 20
        public static let xl: CGFloat = 28
    }

    /// Standard corner radius scale for Grasslook surfaces.
    public enum Radius {
        public static let s: CGFloat = 8
        public static let m: CGFloat = 12
        public static let l: CGFloat = 20
    }

    /// Dark pine green (#0B1C13)
    public static let deepPine = Color(red: 0.04, green: 0.11, blue: 0.07)

    /// Dark forest green (#1A4329)
    public static let forest = Color(red: 0.10, green: 0.26, blue: 0.16)

    /// Medium green (#2D6A4F)
    public static let lush = Color(red: 0.18, green: 0.42, blue: 0.31)

    /// Accent green (#40916C)
    public static let foliage = Color(red: 0.25, green: 0.57, blue: 0.42)

    /// Sage green (#52B788)
    public static let sage = Color(red: 0.32, green: 0.72, blue: 0.53)

    /// Light green (#74C69D)
    public static let leaf = Color(red: 0.45, green: 0.78, blue: 0.62)

    /// Pale green (#D8F3DC)
    public static let mist = Color(red: 0.85, green: 0.95, blue: 0.86)

    // MARK: - Evening Dusk Palette

    /// Primary dusk lavender accent for rings and icons.
    public static let duskAccent = Color(red: 0.68, green: 0.60, blue: 0.86)

    /// Soft dusk highlight accent.
    public static let duskSecondaryAccent = Color(red: 0.76, green: 0.70, blue: 0.90)

    /// Deep indigo base for dusk action buttons.
    public static let duskDeep = Color(red: 0.25, green: 0.23, blue: 0.42)

    /// Mid-indigo ring start color for dusk gradients.
    public static let duskRingStart = Color(red: 0.38, green: 0.34, blue: 0.58)

    /// Mid-tone indigo for dusk breathing aura.
    public static let duskBubbleMid = Color(red: 0.22, green: 0.20, blue: 0.38)

    /// Opaque dark forest scrim for break overlay backdrops.
    public static let surfaceScrim = Color(red: 0.04, green: 0.08, blue: 0.06)

    /// Opaque dark dusk scrim for evening break overlay backdrops.
    public static let surfaceScrimDusk = Color(red: 0.06, green: 0.05, blue: 0.13)

    /// Opaque AppKit scrim color for secondary break scrim panels.
    public static func scrimNSColor(isDusk: Bool) -> NSColor {
        isDusk
            ? NSColor(red: 0.06, green: 0.05, blue: 0.13, alpha: 1.0)
            : NSColor(red: 0.04, green: 0.08, blue: 0.06, alpha: 1.0)
    }

    // MARK: - Role-Named Action & Status Tokens

    /// Primary action button background (WCAG AA/AAA with white foreground).
    public static let actionPrimaryBackground = adaptiveColor(
        light: NSColor(red: 0.14, green: 0.36, blue: 0.23, alpha: 1.0),
        dark: NSColor(red: 0.20, green: 0.46, blue: 0.33, alpha: 1.0),
        highContrastLight: NSColor(red: 0.07, green: 0.22, blue: 0.13, alpha: 1.0),
        highContrastDark: NSColor(red: 0.15, green: 0.40, blue: 0.27, alpha: 1.0)
    )

    /// Warning badge/banner background fill.
    public static let statusWarningFill = adaptiveColor(
        light: NSColor(red: 0.90, green: 0.55, blue: 0.05, alpha: 0.18),
        dark: NSColor(red: 1.00, green: 0.72, blue: 0.28, alpha: 0.22),
        highContrastLight: NSColor(red: 0.85, green: 0.45, blue: 0.00, alpha: 0.26),
        highContrastDark: NSColor(red: 1.00, green: 0.76, blue: 0.32, alpha: 0.30)
    )

    /// Warning badge/banner foreground text.
    public static let statusWarningText = adaptiveColor(
        light: NSColor(red: 0.58, green: 0.31, blue: 0.00, alpha: 1.0),
        dark: NSColor(red: 1.00, green: 0.72, blue: 0.28, alpha: 1.0),
        highContrastLight: NSColor(red: 0.44, green: 0.22, blue: 0.00, alpha: 1.0),
        highContrastDark: NSColor(red: 1.00, green: 0.84, blue: 0.48, alpha: 1.0)
    )

    // MARK: - Adaptive Contrast Tokens (WCAG AA in Light & Dark Mode)

    /// High-contrast forest accent text for light and dark surfaces.
    public static let adaptiveAccentText = adaptiveColor(
        light: NSColor(red: 0.10, green: 0.26, blue: 0.16, alpha: 1.0),
        dark: NSColor(red: 0.45, green: 0.78, blue: 0.62, alpha: 1.0)
    )

    /// High-contrast dusk accent text for light and dark surfaces.
    public static let adaptiveDuskText = adaptiveColor(
        light: NSColor(red: 0.24, green: 0.18, blue: 0.46, alpha: 1.0),
        dark: NSColor(red: 0.84, green: 0.79, blue: 0.96, alpha: 1.0)
    )

    /// Adaptive forest-tinted button background fill.
    public static let adaptiveForestButtonFill = adaptiveColor(
        light: NSColor(red: 0.10, green: 0.26, blue: 0.16, alpha: 0.16),
        dark: NSColor(red: 0.10, green: 0.26, blue: 0.16, alpha: 0.50)
    )

    /// High-contrast foreground text for forest/lush tinted buttons.
    public static let adaptiveForestButtonText = adaptiveColor(
        light: NSColor(red: 0.04, green: 0.11, blue: 0.07, alpha: 1.0),
        dark: NSColor(red: 0.85, green: 0.95, blue: 0.86, alpha: 1.0)
    )

    /// Adaptive dusk-tinted button background fill.
    public static let adaptiveDuskButtonFill = adaptiveColor(
        light: NSColor(red: 0.32, green: 0.26, blue: 0.54, alpha: 0.18),
        dark: NSColor(red: 0.68, green: 0.60, blue: 0.86, alpha: 0.34)
    )

    /// High-contrast foreground text for dusk tinted buttons.
    public static let adaptiveDuskButtonText = adaptiveColor(
        light: NSColor(red: 0.16, green: 0.11, blue: 0.34, alpha: 1.0),
        dark: NSColor(red: 0.94, green: 0.92, blue: 0.99, alpha: 1.0)
    )

    // MARK: - Gradients

    /// Gradient for progress rings.
    public static var lushGradient: LinearGradient {
        LinearGradient(
            colors: [lush, sage],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    /// High-contrast primary forest button gradient for white text.
    public static var primaryActionGradient: LinearGradient {
        LinearGradient(
            colors: [forest, lush],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    /// Gradient for dusk countdown rings.
    public static var duskRingGradient: LinearGradient {
        LinearGradient(
            colors: [duskRingStart, duskAccent],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    /// High-contrast primary dusk button gradient for white text.
    public static var duskActionGradient: LinearGradient {
        LinearGradient(
            colors: [duskDeep, duskRingStart],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    /// Gradient for breathing animations.
    public static var atmosphericGradient: RadialGradient {
        RadialGradient(
            colors: [
                foliage.opacity(0.40),
                lush.opacity(0.20),
                Color.clear
            ],
            center: .center,
            startRadius: 20,
            endRadius: 130
        )
    }

    /// Gradient for dusk breathing animations.
    public static var duskAtmosphericGradient: RadialGradient {
        RadialGradient(
            colors: [
                duskAccent.opacity(0.36),
                duskBubbleMid.opacity(0.22),
                Color.clear
            ],
            center: .center,
            startRadius: 20,
            endRadius: 130
        )
    }

    private static func adaptiveColor(
        light: NSColor,
        dark: NSColor,
        highContrastLight: NSColor? = nil,
        highContrastDark: NSColor? = nil
    ) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let isHighContrast = appearance.bestMatch(from: [
                .accessibilityHighContrastAqua,
                .accessibilityHighContrastDarkAqua,
                .accessibilityHighContrastVibrantLight,
                .accessibilityHighContrastVibrantDark
            ]) != nil
                && [
                    NSAppearance.Name.accessibilityHighContrastAqua,
                    .accessibilityHighContrastDarkAqua,
                    .accessibilityHighContrastVibrantLight,
                    .accessibilityHighContrastVibrantDark
                ].contains(appearance.name)

            if isHighContrast {
                return isDark ? (highContrastDark ?? dark) : (highContrastLight ?? light)
            }
            return isDark ? dark : light
        })
    }
}
