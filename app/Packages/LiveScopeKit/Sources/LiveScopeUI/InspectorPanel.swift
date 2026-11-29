import CoreGraphics
import LiveScopeCore
import SwiftUI

/// What S2 shows for the tapped patch of the frozen frame.
public struct Inspection: Equatable {
    public struct Row: Equatable, Identifiable {
        public var id: Int { row.feature }
        public let row: InspectorRow
        public let crops: [CGImage]

        public init(row: InspectorRow, crops: [CGImage]) {
            self.row = row
            self.crops = crops
        }

        public static func == (lhs: Row, rhs: Row) -> Bool { lhs.row == rhs.row && lhs.crops.count == rhs.crops.count }
    }

    public let patch: Int
    public let gridSide: Int
    public let level: MatryoshkaLevel
    public let rows: [Row]
    /// Frozen on a sample photo (S2 `frozenSample`) rather than a camera frame.
    public let isSample: Bool

    public init(patch: Int, gridSide: Int, level: MatryoshkaLevel, rows: [Row], isSample: Bool) {
        self.patch = patch
        self.gridSide = gridSide
        self.level = level
        self.rows = rows
        self.isSample = isSample
    }

    /// The S2 state this inspection renders.
    public var screenState: ScreenState {
        if rows.isEmpty { return .inspectorEmpty }
        return isSample ? .inspectorFrozenSample : .inspectorDefault
    }

    /// Up to 2 crops per row (01 section 7, S2; 04 section 4 tiers).
    public static let cropsPerRow = 2
}

/// S2 Inspector content: title and its one action (Resume) in one row, then rows grouped by level.
public struct InspectorPanel: View {
    let inspection: Inspection
    var onResume: () -> Void = {}
    var onOpenFeature: (Int) -> Void = { _ in }
    var onAblate: (Int) -> Void = { _ in }
    @Environment(\.colorScheme) private var scheme

    public init(
        inspection: Inspection, onResume: @escaping () -> Void = {}, onOpenFeature: @escaping (Int) -> Void = { _ in },
        onAblate: @escaping (Int) -> Void = { _ in }
    ) {
        self.inspection = inspection
        self.onResume = onResume
        self.onOpenFeature = onOpenFeature
        self.onAblate = onAblate
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.s) {
            Capsule().fill(Palette.hairline.resolve(scheme)).frame(width: 36, height: 5).frame(maxWidth: .infinity)
                .accessibilityHidden(true)
            header
            if inspection.rows.isEmpty {
                Text(InspectorRows.emptyMessage(level: inspection.level))
                    .font(Tokens.TypeScale.label)
                    .foreground(Palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            } else {
                // Only overflow scrolls (house-style 14); laid out plainly the rows also rasterise in
                // ImageRenderer snapshots, which leave scroll view content out.
                ViewThatFits(in: .vertical) {
                    rowList
                    ScrollView { rowList }
                }
            }
        }
        .padding(.horizontal, Tokens.Space.m)
        .padding(.top, Tokens.Space.xs)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(
            UnevenRoundedRectangle(topLeadingRadius: Tokens.Radius.sheet, topTrailingRadius: Tokens.Radius.sheet, style: .continuous)
                .fill(Palette.surface.resolve(scheme))
                .shadow(color: .black.opacity(0.18), radius: 10, y: -2))
    }

    private var title: String {
        "Patch \(inspection.patch / inspection.gridSide + 1)·\(inspection.patch % inspection.gridSide + 1)"
    }

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Tokens.TypeScale.title).foreground(Palette.primaryText)
                Text(subtitle).font(Tokens.TypeScale.caption).foreground(Palette.secondaryText)
            }
            .accessibilityElement(children: .combine)
            Spacer()
            Button(action: onResume) {
                Text("Resume")
                    .font(Tokens.TypeScale.headline)
                    .foreground(Palette.onAccent)
                    .padding(.horizontal, Tokens.Space.l)
                    .frame(minHeight: Tokens.Control.minimumTapTarget)
                    .background(Capsule().fill(Palette.accent.resolve(scheme)))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
        }
    }

    private var subtitle: String {
        let count = inspection.rows.count
        let features = count == 1 ? "1 active feature" : "\(count) active features"
        return inspection.isSample ? "\(features) · sample photo" : features
    }

    private var rowList: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.s) { groups }
            .padding(.bottom, Tokens.Space.m)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var groups: some View {
        ForEach(MatryoshkaLevel.allCases, id: \.self) { level in
            let rows = inspection.rows.filter { $0.row.group == level.group }
            if !rows.isEmpty {
                Text(level.title.uppercased())
                    .font(Tokens.TypeScale.groupHeader)
                    .tracking(0.6)
                    .foreground(Palette.secondaryText)
                    .padding(.top, Tokens.Space.xxs)
                    .accessibilityAddTraits(.isHeader)
                VStack(spacing: 0) {
                    ForEach(rows) { row in
                        InspectorRowView(row: row, onOpen: { onOpenFeature(row.row.feature) }, onAblate: { onAblate(row.row.feature) })
                        if row.id != rows.last?.id {
                            Rectangle().fill(Palette.hairline.resolve(scheme)).frame(height: 0.5)
                        }
                    }
                }
                .padding(.horizontal, Tokens.Space.s)
                .background(RoundedRectangle(cornerRadius: Tokens.Radius.chip, style: .continuous).fill(Palette.raised.resolve(scheme)))
            }
        }
    }
}

struct InspectorRowView: View {
    let row: Inspection.Row
    var onOpen: () -> Void
    var onAblate: () -> Void = {}
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: Tokens.Space.xs) {
            openButton
            // The row's two actions are sibling buttons: open S4, or ablate on this frozen frame (01 S2).
            Button("Ablate", action: onAblate)
                .font(Tokens.TypeScale.label)
                .foreground(Palette.accent)
                .frame(minWidth: Tokens.Control.minimumTapTarget, minHeight: Tokens.Control.minimumTapTarget)
                .buttonStyle(.plain)
                .accessibilityLabel("Ablate \(row.row.name)")
        }
    }

    private var openButton: some View {
        Button(action: onOpen) {
            HStack(spacing: Tokens.Space.s) {
                ConfidenceDot(isLabelShown: row.row.isLabelShown)
                VStack(alignment: .leading, spacing: Tokens.Space.xxs + 1) {
                    Text(row.row.name).font(Tokens.TypeScale.label).foreground(Palette.primaryText).lineLimit(1)
                    StrengthBar(value: row.row.strength, fill: Palette.primaryText.resolve(scheme).opacity(0.8))
                }
                HStack(spacing: Tokens.Space.xxs) {
                    ForEach(Array(row.crops.prefix(Inspection.cropsPerRow).enumerated()), id: \.offset) { _, crop in
                        CatalogThumbnail(image: crop, side: 32)
                    }
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foreground(Palette.secondaryText)
            }
            .frame(minHeight: Tokens.Control.minimumTapTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(row.row.name), strength \(Int((row.row.strength * 100).rounded())) percent")
        .accessibilityHint(row.row.isLabelShown ? "" : "Label not checked")
    }
}

/// Filled: the label passed checks. Hollow: a hidden or interim label.
struct ConfidenceDot: View {
    let isLabelShown: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let color = Palette.primaryText.resolve(scheme)
        Circle()
            .strokeBorder(color, lineWidth: isLabelShown ? 0 : 1.2)
            .background(Circle().fill(isLabelShown ? color : .clear))
            .frame(width: 7, height: 7)
            .accessibilityHidden(true)
    }
}

/// The tapped patch: a 2 pt white rounded outline with a dark 1 pt halo, legible on any image (05 section 4).
struct PatchOutline: View {
    let rect: CGRect

    var body: some View {
        RoundedRectangle(cornerRadius: 3, style: .continuous)
            .strokeBorder(Color.black.opacity(0.55), lineWidth: 4)
            .overlay(RoundedRectangle(cornerRadius: 3, style: .continuous).inset(by: 1).strokeBorder(.white, lineWidth: 2))
            .frame(width: rect.width + 4, height: rect.height + 4)
            .position(x: rect.midX, y: rect.midY)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
