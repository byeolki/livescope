import LiveScopeRender
import SwiftUI

/// LiveScope design tokens (ADR-030). Screens read sizes, colours and type only from here.
public enum Tokens {
    /// Spacing scale in points.
    public enum Space {
        public static let xxs: CGFloat = 4
        public static let xs: CGFloat = 8
        public static let s: CGFloat = 12
        public static let m: CGFloat = 16
        public static let l: CGFloat = 24
        public static let xl: CGFloat = 32
    }

    /// Type scale on the system font; numbers use monospaced digits so live values do not jitter.
    public enum TypeScale {
        public static let title = Font.system(size: 20, weight: .semibold)
        public static let headline = Font.system(size: 15, weight: .semibold)
        public static let body = Font.system(size: 15, weight: .regular)
        public static let label = Font.system(size: 13, weight: .medium)
        public static let caption = Font.system(size: 11, weight: .medium)
        public static let groupHeader = Font.system(size: 11, weight: .semibold)
        public static let numeric = Font.system(size: 11, weight: .medium).monospacedDigit()
    }

    public enum Radius {
        public static let chip: CGFloat = 12
        public static let control: CGFloat = 10
        public static let sheet: CGFloat = 20
        public static let thumbnail: CGFloat = 6
    }

    /// Rail chip and rail panel metrics (01 F2: 5 chips, horizontal, tap target >= 44 pt).
    public enum Rail {
        public static let chipCount = 5
        public static let chipHeight: CGFloat = 100
        public static let thumbnail: CGFloat = 36
        public static let strengthBar: CGFloat = 3
        public static let selectedBorder: CGFloat = 2
        public static let labelLines = 2
        public static let maxLabelCharacters = 28
    }

    public enum Control {
        public static let minimumTapTarget: CGFloat = 44
        public static let capsuleHeight: CGFloat = 36
    }

    /// The 5 Map hues assigned to rail slots: Okabe and Ito's colour-blind-safe set (Okabe & Ito 2008,
    /// "Color Universal Design"), checked for deuteranopia, protanopia and tritanopia separation.
    public static let mapPaletteRGB: [SIMD3<Float>] = [
        SIMD3(0.902, 0.624, 0.000), // orange
        SIMD3(0.337, 0.706, 0.914), // sky blue
        SIMD3(0.000, 0.620, 0.451), // bluish green
        SIMD3(0.941, 0.894, 0.259), // yellow
        SIMD3(0.800, 0.475, 0.655), // reddish purple
    ]

    /// `mapPaletteRGB` as SwiftUI colours, one per rail slot.
    public static let mapPalette: [Color] = mapPaletteRGB.map { Color(red: Double($0.x), green: Double($0.y), blue: Double($0.z)) }

    /// Spotlight heat map: deep indigo to pale yellow, lightness rising monotonically in OKLab.
    public static let spotlightColorMap = ColorMap(anchors: [
        SIMD3(0.16, 0.07, 0.38),
        SIMD3(0.62, 0.12, 0.52),
        SIMD3(0.96, 0.42, 0.22),
        SIMD3(1.00, 0.93, 0.62),
    ])

    /// Overlay strength range and default (01 S6).
    public static let overlayStrengthRange: ClosedRange<Double> = 0.3...0.9
    public static let overlayStrengthDefault = 0.6
}

/// Semantic colours with a light and a dark value; dark is a deep neutral, never black (house-style 21).
public struct SemanticColor: Sendable {
    let light: Color
    let dark: Color

    public func resolve(_ scheme: ColorScheme) -> Color { scheme == .dark ? dark : light }
}

public enum Palette {
    /// The page behind the camera panel.
    public static let page = SemanticColor(light: Color(white: 0.965), dark: Color(red: 0.067, green: 0.071, blue: 0.082))
    /// First elevation (rail panel, sheets).
    public static let surface = SemanticColor(light: .white, dark: Color(red: 0.110, green: 0.118, blue: 0.137))
    /// Second elevation (rows inside a sheet).
    public static let raised = SemanticColor(light: Color(white: 0.945), dark: Color(red: 0.149, green: 0.157, blue: 0.180))
    public static let hairline = SemanticColor(light: Color(white: 0, opacity: 0.10), dark: Color(white: 1, opacity: 0.10))
    public static let primaryText = SemanticColor(light: Color(white: 0.08), dark: Color(white: 0.95))
    public static let secondaryText = SemanticColor(light: Color(white: 0.38), dark: Color(white: 0.66))
    /// Brand accent: one meaning, the primary action. Lightened in dark so text on it keeps AA contrast.
    public static let accent = SemanticColor(light: Color(red: 0.247, green: 0.255, blue: 0.851), dark: Color(red: 0.494, green: 0.506, blue: 1.000))
    public static let onAccent = SemanticColor(light: .white, dark: Color(red: 0.05, green: 0.05, blue: 0.12))
    /// Error text only.
    public static let error = SemanticColor(light: Color(red: 0.75, green: 0.13, blue: 0.13), dark: Color(red: 1.0, green: 0.45, blue: 0.42))

    /// Chrome over the camera image: identical in light and dark because the camera area is (01 section 8).
    public static let overCamera = Color(white: 0, opacity: 0.48)
    public static let overCameraText = Color.white
    public static let overCameraSecondaryText = Color(white: 1, opacity: 0.72)
    public static let cameraBackground = Color.black
}

/// Resolves a semantic colour against the view's appearance.
struct Themed: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    let color: SemanticColor
    let isBackground: Bool

    func body(content: Content) -> some View {
        if isBackground {
            content.background(color.resolve(scheme))
        } else {
            content.foregroundStyle(color.resolve(scheme))
        }
    }
}

public extension View {
    func foreground(_ color: SemanticColor) -> some View { modifier(Themed(color: color, isBackground: false)) }
    func background(_ color: SemanticColor) -> some View { modifier(Themed(color: color, isBackground: true)) }
}
