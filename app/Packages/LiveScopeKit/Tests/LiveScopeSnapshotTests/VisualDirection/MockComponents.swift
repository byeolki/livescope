import LiveScopeCore
import LiveScopeUI
import SwiftUI

/// Level control and actions in one row, grouped in capsules over the camera (house-style 16).
struct MockTopBar: View {
    var level: MatryoshkaLevel = .fine

    var body: some View {
        HStack {
            HStack(spacing: 0) {
                ForEach(MatryoshkaLevel.allCases, id: \.self) { item in
                    Text(item.title)
                        .font(Tokens.TypeScale.label)
                        .foregroundStyle(item == level ? Color.black : Palette.overCameraText)
                        .padding(.horizontal, Tokens.Space.s)
                        .frame(height: Tokens.Control.capsuleHeight - 6)
                        .background(Capsule().fill(item == level ? Color.white : .clear))
                }
            }
            .padding(3)
            .background(Capsule().fill(Palette.overCamera))
            Spacer()
            HStack(spacing: Tokens.Space.l) {
                Image(systemName: "square.grid.2x2")
                Image(systemName: "ellipsis")
            }
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(Palette.overCameraText)
            .padding(.horizontal, Tokens.Space.m)
            .frame(height: Tokens.Control.capsuleHeight)
            .background(Capsule().fill(Palette.overCamera))
        }
    }
}

struct MockHUD: View {
    var body: some View {
        Text("31 fps · model 4.7 / 9.1 ms · nominal")
            .font(Tokens.TypeScale.numeric)
            .foregroundStyle(Palette.overCameraSecondaryText)
            .padding(.horizontal, Tokens.Space.xs)
            .padding(.vertical, 2)
            .background(Capsule().fill(Palette.overCamera))
    }
}

/// A catalog crop; features without crops get a designed tile in their slot colour instead of a grey box.
struct Thumbnail: View {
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

/// A rail chip: crop, label, live strength bar in the slot's Map colour; the selected chip adds a border.
struct MockRailChip: View {
    enum Style { case panel, overCamera }

    let item: MockRailItem
    var isSelected = false
    var style: Style = .panel
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let hue = Tokens.mapPalette[item.slot]
        VStack(alignment: .leading, spacing: Tokens.Space.xxs) {
            Thumbnail(image: item.thumbnail, side: Tokens.Rail.thumbnail, fallbackTint: hue)
            Text(item.name)
                .font(Tokens.TypeScale.caption)
                .lineLimit(Tokens.Rail.labelLines)
                .truncationMode(.tail)
                .foregroundStyle(style == .panel ? Palette.primaryText.resolve(scheme) : Palette.overCameraText)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            Spacer(minLength: 0)
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(style == .panel ? Palette.hairline.resolve(scheme) : Color.white.opacity(0.2))
                    Capsule().fill(hue).frame(width: proxy.size.width * item.strength)
                }
            }
            .frame(height: Tokens.Rail.strengthBar)
        }
        .padding(Tokens.Space.xs)
        .frame(height: Tokens.Rail.chipHeight)
        .background(
            RoundedRectangle(cornerRadius: Tokens.Radius.chip, style: .continuous)
                .fill(style == .panel ? Palette.raised.resolve(scheme) : Palette.overCamera))
        .overlay(
            RoundedRectangle(cornerRadius: Tokens.Radius.chip, style: .continuous)
                .strokeBorder(isSelected ? hue : .clear, lineWidth: Tokens.Rail.selectedBorder))
    }
}

/// The tapped patch outline: 2 pt white rounded rectangle with a dark 1 pt halo (05 section 4).
struct PatchOutline: View {
    let rect: CGRect

    var body: some View {
        RoundedRectangle(cornerRadius: 3, style: .continuous)
            .strokeBorder(Color.black.opacity(0.55), lineWidth: 4)
            .overlay(RoundedRectangle(cornerRadius: 3, style: .continuous).inset(by: 1).strokeBorder(.white, lineWidth: 2))
            .frame(width: rect.width + 4, height: rect.height + 4)
            .position(x: rect.midX, y: rect.midY)
    }
}

/// S2 inspector sheet content: title and the one action in one row, rows grouped by level.
struct MockInspectorSheet: View {
    let patch: Int
    let side: Int
    let rows: [MockInspectorRow]
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.s) {
            Capsule().fill(Palette.hairline.resolve(scheme)).frame(width: 36, height: 5).frame(maxWidth: .infinity)
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Patch \(patch / side + 1)·\(patch % side + 1)").font(Tokens.TypeScale.title).foreground(Palette.primaryText)
                    Text("\(rows.count) active features").font(Tokens.TypeScale.caption).foreground(Palette.secondaryText)
                }
                Spacer()
                Text("Resume")
                    .font(Tokens.TypeScale.headline)
                    .foreground(Palette.onAccent)
                    .padding(.horizontal, Tokens.Space.m)
                    .frame(height: Tokens.Control.minimumTapTarget)
                    .background(Capsule().fill(Palette.accent.resolve(scheme)))
            }
            ForEach(MatryoshkaLevel.allCases, id: \.self) { level in
                let levelRows = rows.filter { $0.level == level }
                if !levelRows.isEmpty {
                    Text(level.title.uppercased())
                        .font(Tokens.TypeScale.groupHeader)
                        .tracking(0.6)
                        .foreground(Palette.secondaryText)
                        .padding(.top, Tokens.Space.xxs)
                    VStack(spacing: 0) {
                        ForEach(levelRows) { row in
                            MockInspectorRowView(row: row)
                            if row.id != levelRows.last?.id { Divider().overlay(Palette.hairline.resolve(scheme)) }
                        }
                    }
                    .padding(.horizontal, Tokens.Space.s)
                    .background(RoundedRectangle(cornerRadius: Tokens.Radius.chip, style: .continuous).fill(Palette.raised.resolve(scheme)))
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Tokens.Space.m)
        .padding(.top, Tokens.Space.xs)
        .frame(maxHeight: .infinity, alignment: .top)
        .clipped()
    }
}

struct MockInspectorRowView: View {
    let row: MockInspectorRow
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: Tokens.Space.s) {
            Circle()
                .strokeBorder(Palette.primaryText.resolve(scheme), lineWidth: row.isLabelShown ? 0 : 1.2)
                .background(Circle().fill(row.isLabelShown ? Palette.primaryText.resolve(scheme) : .clear))
                .frame(width: 7, height: 7)
            VStack(alignment: .leading, spacing: Tokens.Space.xxs + 1) {
                Text(row.name).font(Tokens.TypeScale.label).foreground(Palette.primaryText).lineLimit(1)
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Palette.hairline.resolve(scheme))
                        Capsule().fill(Palette.primaryText.resolve(scheme).opacity(0.8)).frame(width: proxy.size.width * row.strength)
                    }
                }
                .frame(height: Tokens.Rail.strengthBar)
            }
            HStack(spacing: Tokens.Space.xxs) {
                ForEach(Array(row.crops.enumerated()), id: \.offset) { _, crop in Thumbnail(image: crop, side: 32) }
            }
            Text("Ablate")
                .font(Tokens.TypeScale.label)
                .foreground(Palette.accent)
                .frame(minWidth: Tokens.Control.minimumTapTarget, minHeight: Tokens.Control.minimumTapTarget)
        }
    }
}
