import CoreGraphics
import SwiftUI

/// One feature in the rail.
public struct RailItem: Equatable, Identifiable {
    public var id: Int { feature }
    public let feature: Int
    public let name: String
    /// Live strength 0...1 for the bar.
    public let strength: Double
    public let thumbnail: CGImage?

    public init(feature: Int, name: String, strength: Double, thumbnail: CGImage?) {
        self.feature = feature
        self.name = name
        self.strength = min(max(strength, 0), 1)
        self.thumbnail = thumbnail
    }

    public static func == (lhs: RailItem, rhs: RailItem) -> Bool {
        lhs.feature == rhs.feature && lhs.name == rhs.name && lhs.strength == rhs.strength && (lhs.thumbnail == nil) == (rhs.thumbnail == nil)
    }
}

/// The 5-slot feature rail (01 F2): slot position carries the Map colour while its feature stays.
public struct RailView: View {
    let slots: [RailItem?]
    let spotlightFeature: Int?
    var onSelect: (Int) -> Void = { _ in }
    var onOpenDetail: (Int) -> Void = { _ in }

    public init(slots: [RailItem?], spotlightFeature: Int?, onSelect: @escaping (Int) -> Void = { _ in }, onOpenDetail: @escaping (Int) -> Void = { _ in }) {
        self.slots = slots
        self.spotlightFeature = spotlightFeature
        self.onSelect = onSelect
        self.onOpenDetail = onOpenDetail
    }

    /// The label as the chip shows it: at most 28 characters, ending in an ellipsis when cut (01 section 8).
    public static func displayedLabel(_ name: String) -> String { RailChip.truncated(name) }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public var body: some View {
        HStack(spacing: Tokens.Space.xs) {
            ForEach(Array(slots.enumerated()), id: \.offset) { slot, item in
                ZStack {
                    EmptyRailSlot()
                    if let item {
                        RailChip(item: item, hue: Tokens.mapPalette[slot % Tokens.mapPalette.count], isSelected: item.feature == spotlightFeature)
                            .id(item.feature)
                            .transition(chipTransition)
                            .onTapGesture { onSelect(item.feature) }
                            .onLongPressGesture { onOpenDetail(item.feature) }
                            .accessibilityAddTraits(.isButton)
                            .accessibilityAction(named: "Show details") { onOpenDetail(item.feature) }
                    }
                }
            }
        }
        .animation(LevelMotion.chipAnimation(reduceMotion: reduceMotion), value: slots.map { $0?.feature })
    }

    /// A chip grows into its own slot from just below full size, origin toward the level control at the top
    /// (01 F4); under Reduce Motion only its opacity changes.
    private var chipTransition: AnyTransition {
        reduceMotion ? .opacity : .scale(scale: 0.95, anchor: .top).combined(with: .opacity)
    }
}

/// A rail chip: crop, label, live strength bar in the slot's Map colour; the Spotlight chip adds a border, so
/// colour is never the only cue (01 section 8).
struct RailChip: View {
    let item: RailItem
    let hue: Color
    var isSelected = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.xxs) {
            CatalogThumbnail(image: item.thumbnail, side: Tokens.Rail.thumbnail, fallbackTint: hue)
            Text(Self.truncated(item.name))
                .font(Tokens.TypeScale.caption)
                .lineLimit(Tokens.Rail.labelLines)
                .truncationMode(.tail)
                .fixedSize(horizontal: false, vertical: true)
                .foreground(Palette.primaryText)
                .frame(maxWidth: .infinity, alignment: .leading)
            Spacer(minLength: 0)
            StrengthBar(value: item.strength, fill: hue)
        }
        .padding(Tokens.Space.xs)
        .frame(height: Tokens.Rail.chipHeight)
        .background(RoundedRectangle(cornerRadius: Tokens.Radius.chip, style: .continuous).fill(Palette.raised.resolve(scheme)))
        .overlay(
            RoundedRectangle(cornerRadius: Tokens.Radius.chip, style: .continuous)
                .strokeBorder(isSelected ? hue : .clear, lineWidth: Tokens.Rail.selectedBorder))
        .contentShape(RoundedRectangle(cornerRadius: Tokens.Radius.chip, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.accessibilityText(for: item))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// VoiceOver reads the rail as "Feature, <label>, strength <n> percent" (01 section 8).
    static func accessibilityText(for item: RailItem) -> String {
        "Feature, \(item.name), strength \(Int((item.strength * 100).rounded())) percent"
    }

    /// Labels are capped at 28 characters with an ellipsis (01 section 8); the full label is in S4.
    static func truncated(_ name: String) -> String {
        name.count <= Tokens.Rail.maxLabelCharacters ? name : String(name.prefix(Tokens.Rail.maxLabelCharacters - 1)) + "…"
    }
}

/// An empty slot keeps the rail's height and rhythm without a grey placeholder.
struct EmptyRailSlot: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        RoundedRectangle(cornerRadius: Tokens.Radius.chip, style: .continuous)
            .strokeBorder(Palette.hairline.resolve(scheme), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            .frame(height: Tokens.Rail.chipHeight)
            .accessibilityHidden(true)
    }
}

struct StrengthBar: View {
    let value: Double
    let fill: Color
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.hairline.resolve(scheme))
                Capsule().fill(fill).frame(width: proxy.size.width * value)
            }
        }
        .frame(height: Tokens.Rail.strengthBar)
    }
}

/// A catalog crop; features without crops get a tile in their slot colour instead of a grey box.
struct CatalogThumbnail: View {
    let image: CGImage?
    let side: CGFloat
    var fallbackTint: Color = Tokens.mapPalette[0]

    var body: some View {
        Group {
            if let image {
                Image(decorative: image, scale: 1).resizable().interpolation(.medium)
            } else {
                ZStack {
                    fallbackTint.opacity(0.22)
                    Image(systemName: "square.grid.3x3")
                        .font(.system(size: side * 0.4, weight: .medium))
                        .foregroundStyle(fallbackTint)
                }
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: Tokens.Radius.thumbnail, style: .continuous))
    }
}
