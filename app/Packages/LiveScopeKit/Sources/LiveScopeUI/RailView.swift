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

/// The 5-slot feature rail (01 F2) as readout strips: slot position carries the Map colour while its feature stays.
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

    /// The label as the strip shows it: at most 28 characters, ending in an ellipsis when cut (01 section 8).
    public static func displayedLabel(_ name: String) -> String { RailChip.truncated(name) }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(slots.enumerated()), id: \.offset) { slot, item in
                ZStack {
                    if let item {
                        RailChip(item: item, slot: slot, hue: Tokens.mapPalette[slot % Tokens.mapPalette.count], isSelected: item.feature == spotlightFeature)
                            .id(item.feature)
                            .transition(chipTransition)
                            .onTapGesture { onSelect(item.feature) }
                            .onLongPressGesture { onOpenDetail(item.feature) }
                            .accessibilityAddTraits(.isButton)
                            .accessibilityAction(named: "Show details") { onOpenDetail(item.feature) }
                    } else {
                        EmptyRailSlot(slot: slot)
                            .transition(.opacity)
                    }
                }
            }
        }
        .animation(LevelMotion.chipAnimation(reduceMotion: reduceMotion), value: slots.map { $0?.feature })
    }

    /// A strip slides in from just above its slot, toward the level control at the top (01 F4); under Reduce
    /// Motion only its opacity changes.
    private var chipTransition: AnyTransition {
        reduceMotion ? .opacity : .offset(y: -6).combined(with: .opacity)
    }
}

/// A readout strip: slot index, crop, label, the value in mono, and a thin meter in the slot's Map colour. The
/// Spotlight strip shows its index in the accent with an underline, so colour is never the only cue (01 section 8).
struct RailChip: View {
    let item: RailItem
    let slot: Int
    let hue: Color
    var isSelected = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: Tokens.Space.s) {
            SlotIndex(slot: slot, isSelected: isSelected)
            CatalogThumbnail(image: item.thumbnail, side: Tokens.Rail.thumbnail, fallbackTint: hue)
            VStack(alignment: .leading, spacing: Tokens.Space.xxs + 1) {
                HStack(alignment: .firstTextBaseline, spacing: Tokens.Space.xs) {
                    Text(Self.truncated(item.name))
                        .font(Tokens.TypeScale.label)
                        .lineLimit(Tokens.Rail.labelLines)
                        .truncationMode(.tail)
                        .foreground(Palette.primaryText)
                    Spacer(minLength: 0)
                    Text(String(format: "%.2f", item.strength))
                        .font(Tokens.TypeScale.numeric)
                        .foreground(Palette.secondaryText)
                }
                MeterLine(value: item.strength, fill: hue)
            }
        }
        .frame(minHeight: Tokens.Rail.chipHeight)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.accessibilityText(for: item))
        .accessibilityIdentifier("railItem")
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

/// "01"-"05" in mono; the selected slot's index is the accent, underlined.
struct SlotIndex: View {
    let slot: Int
    var isSelected = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Text(String(format: "%02d", slot + 1))
            .font(Tokens.TypeScale.numeric)
            .foregroundStyle(color)
            // Never squeezed: a narrow proposal would otherwise drop the index in a crowded row.
            .fixedSize()
            .padding(.bottom, 3)
            .overlay(alignment: .bottom) {
                Rectangle().fill(isSelected ? Palette.accent.resolve(scheme) : .clear).frame(height: Tokens.Rail.selectedBorder)
            }
            .accessibilityHidden(true)
    }

    private var color: Color {
        (isSelected ? Palette.accent : Palette.secondaryText).resolve(scheme)
    }
}

/// An empty slot keeps the rail's height and rhythm: its index and a dashed hairline where the meter would be.
struct EmptyRailSlot: View {
    let slot: Int
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: Tokens.Space.s) {
            SlotIndex(slot: slot)
            Line()
                .stroke(Palette.hairline.resolve(scheme), style: StrokeStyle(lineWidth: 1, dash: [2, 4]))
                .frame(height: 1)
        }
        .frame(minHeight: Tokens.Rail.chipHeight)
        .accessibilityHidden(true)
    }
}

/// A horizontal line through the middle of its frame.
nonisolated struct Line: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        }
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
        .overlay(RoundedRectangle(cornerRadius: Tokens.Radius.thumbnail, style: .continuous).strokeBorder(Palette.thumbnailEdge, lineWidth: 0.5))
    }
}
