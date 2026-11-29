import LiveScopeRender
import SwiftUI

/// LiveScope design tokens (ADR-030), direction A "Instrument": a precision optical instrument with dark
/// hardware panels, SF Mono numerals and one warm amber accent. Screens read sizes, colours and type only from here.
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

    /// SF Pro for words, SF Mono for every number. Text styles keep Dynamic Type on iOS; each size equals its
    /// style's default size so iOS and the Mac (fixed sizes, same layout) render the same references.
    public enum TypeScale {
        public static let title = scaled(20, .title3, weight: .semibold)
        public static let headline = scaled(15, .subheadline, weight: .semibold)
        public static let body = scaled(15, .subheadline, weight: .regular)
        public static let label = scaled(13, .footnote, weight: .medium)
        public static let caption = scaled(11, .caption2, weight: .medium)
        /// Small-caps section headers and scale labels; callers uppercase the text and add `monoTracking`.
        public static let groupHeader = scaled(11, .caption2, weight: .medium, design: .monospaced)
        /// Every live or measured number.
        public static let numeric = scaled(11, .caption2, weight: .regular, design: .monospaced)
        /// Numbers set in a label-sized row, such as the S4 catalog stats.
        public static let numericLabel = scaled(13, .footnote, weight: .regular, design: .monospaced)
        /// Numbers that lead a row, such as a readout's top-class probability.
        public static let numericLarge = scaled(20, .title3, weight: .light, design: .monospaced)
        /// The debug HUD line.
        public static let hud = scaled(11, .caption2, weight: .regular, design: .monospaced)
        public static let monoTracking: CGFloat = 0.8

        private static func scaled(_ size: CGFloat, _ style: Font.TextStyle, weight: Font.Weight, design: Font.Design = .default) -> Font {
            #if os(iOS)
            .system(style, design: design, weight: weight)
            #else
            .system(size: size, weight: weight, design: design)
            #endif
        }
    }

    public enum Radius {
        public static let chip: CGFloat = 10
        public static let control: CGFloat = 8
        public static let sheet: CGFloat = 16
        public static let thumbnail: CGFloat = 3
        /// Glass panels over the image: squarer than a capsule, like machined hardware.
        public static let glass: CGFloat = 10
    }

    /// Rail readout strips (01 F2: 5 slots, tap target >= 44 pt).
    public enum Rail {
        public static let chipCount = 5
        /// One readout strip; the whole rail is `chipCount` strips.
        public static let chipHeight: CGFloat = 44
        public static let thumbnail: CGFloat = 28
        public static let strengthBar: CGFloat = 1.5
        public static let selectedBorder: CGFloat = 2
        public static let labelLines = 1
        public static let maxLabelCharacters = 28
    }

    public enum Layout {
        /// The panel's readable width on wide screens (iPad); phones use their full width.
        public static let panelMaxWidth: CGFloat = 600
    }

    public enum Control {
        public static let minimumTapTarget: CGFloat = 44
        public static let capsuleHeight: CGFloat = 36
        /// The circular shutter-style camera toggle.
        public static let shutter: CGFloat = 56
        public static let filmFrame: CGFloat = 48
        /// The visible height of a compact capsule control (Ablate) inside its 44 pt tap target.
        public static let compactCapsule: CGFloat = 26
    }

    /// Marks drawn on and around the analysed square.
    public enum Instrument {
        public static let hairline: CGFloat = 1
        public static let bracketLength: CGFloat = 16
        public static let bracketWidth: CGFloat = 1.5
        public static let bracketInset: CGFloat = 10
        /// Side of the 16 x 16 dot mini-map in S2-S5 rows.
        public static let miniMap: CGFloat = 30
        public static let miniMapLarge: CGFloat = 56
        /// S4 example crops: about the catalog's 80 px crop size, 4 to a row.
        public static let exampleCrop: CGFloat = 80
        /// Level scale: distance between stops and the height of a major tick.
        public static let scaleStop: CGFloat = 58
        public static let majorTick: CGFloat = 8
        public static let minorTick: CGFloat = 4
    }

    /// The 5 Map hues, one per rail slot: equal OKLCH lightness 0.78 and chroma 0.085 at hues 245, 190, 140, 105
    /// and 15, so the dots read as a quiet set on the photo, none is purple, and every hue is at least 30 degrees
    /// from the amber accent (72).
    public static let mapPaletteRGB: [SIMD3<Float>] = [
        SIMD3(0.537, 0.743, 0.920), // blue
        SIMD3(0.447, 0.789, 0.766), // teal
        SIMD3(0.607, 0.773, 0.570), // green
        SIMD3(0.749, 0.733, 0.479), // olive
        SIMD3(0.912, 0.633, 0.650), // rose
    ]

    /// `mapPaletteRGB` as SwiftUI colours, one per rail slot.
    public static let mapPalette: [Color] = mapPaletteRGB.map { Color(red: Double($0.x), green: Double($0.y), blue: Double($0.z)) }

    /// Spotlight glow: deep umber to the amber accent to pale warm white, lightness rising monotonically, so the
    /// focused feature is the accent element on the image.
    public static let spotlightColorMap = ColorMap(anchors: [
        SIMD3(0.20, 0.11, 0.03),
        SIMD3(0.62, 0.34, 0.06),
        SIMD3(1.00, 0.70, 0.27),
        SIMD3(1.00, 0.92, 0.74),
    ])

    /// Overlay strength range and default (01 S6).
    public static let overlayStrengthRange: ClosedRange<Double> = 0.3...0.9
    public static let overlayStrengthDefault = 0.6
}

/// Semantic colours with a light and a dark value. The capture screen (S1, S2, S5) always resolves dark; sheets
/// follow the system.
public struct SemanticColor: Sendable {
    let light: Color
    let dark: Color

    public func resolve(_ scheme: ColorScheme) -> Color { scheme == .dark ? dark : light }
}

/// Contrast of text on these surfaces is measured in docs/plans/livescope-visual-v2.report.md.
public enum Palette {
    /// The page behind the camera panel.
    public static let page = SemanticColor(light: Color(red: 0.964, green: 0.967, blue: 0.973), dark: Color(red: 0.036, green: 0.040, blue: 0.046))
    /// First elevation: the instrument panel under the image, sheets.
    public static let surface = SemanticColor(light: .white, dark: Color(red: 0.069, green: 0.073, blue: 0.080))
    /// Second elevation: grouped rows inside a panel or sheet.
    public static let raised = SemanticColor(light: Color(red: 0.937, green: 0.941, blue: 0.949), dark: Color(red: 0.103, green: 0.109, blue: 0.118))
    public static let hairline = SemanticColor(light: Color(white: 0, opacity: 0.12), dark: Color(white: 1, opacity: 0.12))
    public static let primaryText = SemanticColor(light: Color(white: 0.08), dark: Color(white: 1, opacity: 0.93))
    public static let secondaryText = SemanticColor(light: Color(white: 0.40), dark: Color(white: 1, opacity: 0.62))
    /// The one accent, warm amber: the selected value or the primary action, nothing else. Darkened in light so
    /// text on white keeps AA contrast.
    public static let accent = SemanticColor(light: Color(red: 0.598, green: 0.338, blue: 0.0), dark: Color(red: 1.0, green: 0.70, blue: 0.27))
    /// The filled primary action: the same amber in both appearances with near-black text (11.07:1), so it never
    /// turns into the darker light-mode text accent.
    public static let primaryFill = Color(red: 1.0, green: 0.70, blue: 0.27)
    public static let onPrimaryFill = Color(red: 0.036, green: 0.040, blue: 0.046)
    public static let onAccent = SemanticColor(light: .white, dark: Color(red: 0.036, green: 0.040, blue: 0.046))
    /// Error text only.
    public static let error = SemanticColor(light: Color(red: 0.75, green: 0.13, blue: 0.13), dark: Color(red: 1.0, green: 0.45, blue: 0.42))

    /// Dark glass panels over the image, identical in light and dark because the image area always is. Solid
    /// translucency rather than a blur material, so text contrast holds over a white photo and snapshots render it.
    public static let glass = Color(red: 0.04, green: 0.04, blue: 0.045, opacity: 0.80)
    public static let glassHairline = Color(white: 1, opacity: 0.14)
    public static let glassText = Color(white: 1, opacity: 0.93)
    public static let glassSecondaryText = Color(white: 1, opacity: 0.62)
    /// Corner brackets and leader lines drawn straight on the image.
    public static let instrumentMark = Color(white: 1, opacity: 0.85)
    /// Edge of crops and film frames, visible on dark panels and light sheets alike.
    public static let thumbnailEdge = Color(white: 0.5, opacity: 0.35)
    public static let cameraBackground = Color(red: 0.036, green: 0.040, blue: 0.046)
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

    /// A dark glass panel with a hairline edge, for chrome over the image.
    func glassPanel(cornerRadius: CGFloat = Tokens.Radius.glass) -> some View {
        background(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(Palette.glass)
                .strokeBorder(Palette.glassHairline, lineWidth: Tokens.Instrument.hairline))
    }
}

/// A mono small-caps section header (S2-S5).
struct SectionHeader: View {
    let title: String

    var body: some View {
        Text(title.uppercased())
            .font(Tokens.TypeScale.groupHeader)
            .tracking(Tokens.TypeScale.monoTracking)
            .fixedSize(horizontal: false, vertical: true)
            .foreground(Palette.secondaryText)
            .accessibilityAddTraits(.isHeader)
    }
}
