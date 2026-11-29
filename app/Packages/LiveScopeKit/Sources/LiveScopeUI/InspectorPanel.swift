import CoreGraphics
import LiveScopeCore
import SwiftUI

/// What S2 shows for the tapped patch of the frozen frame.
public struct Inspection: Equatable {
    public struct Row: Equatable, Identifiable {
        public var id: Int { row.feature }
        public let row: InspectorRow
        public let crops: [CGImage]
        /// Where the feature fires on this frame, per patch 0...1, for the row's mini-map; empty hides it.
        public let firing: [Float]

        public init(row: InspectorRow, crops: [CGImage], firing: [Float] = []) {
            self.row = row
            self.crops = crops
            self.firing = firing
        }

        public static func == (lhs: Row, rhs: Row) -> Bool {
            lhs.row == rhs.row && lhs.crops.count == rhs.crops.count && lhs.firing == rhs.firing
        }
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

/// S2 Inspector content on the instrument panel: the patch and its one action (Resume), then readout rows grouped
/// by level under mono section headers.
public struct InspectorPanel: View {
    let inspection: Inspection
    var onResume: () -> Void = {}
    var onOpenFeature: (Int) -> Void = { _ in }
    var onAblate: (Int) -> Void = { _ in }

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
            Capsule().fill(Palette.hairline.dark).frame(width: 36, height: 4).frame(maxWidth: .infinity)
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
                .fill(Palette.surface.dark)
                .stroke(Palette.hairline.dark, lineWidth: Tokens.Instrument.hairline))
        // Part of the always-dark capture screen, also when shown on its own.
        .environment(\.colorScheme, .dark)
    }

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                SectionHeader(title: "Patch")
                Text("\(inspection.patch / inspection.gridSide + 1)·\(inspection.patch % inspection.gridSide + 1)")
                    .font(Tokens.TypeScale.numericLarge)
                    .foreground(Palette.primaryText)
                Text(subtitle.uppercased())
                    .font(Tokens.TypeScale.numeric)
                    .tracking(Tokens.TypeScale.monoTracking)
                    .foreground(Palette.secondaryText)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Patch \(inspection.patch / inspection.gridSide + 1)·\(inspection.patch % inspection.gridSide + 1), \(subtitle)")
            Spacer()
            PrimaryButton(title: "Resume", action: onResume)
        }
    }

    private var subtitle: String {
        let count = inspection.rows.count
        let features = count == 1 ? "1 active feature" : "\(count) active features"
        return inspection.isSample ? "\(features) · sample photo" : features
    }

    private var rowList: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.xs) { groups }
            .padding(.bottom, Tokens.Space.m)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var groups: some View {
        ForEach(MatryoshkaLevel.allCases, id: \.self) { level in
            let rows = inspection.rows.filter { $0.row.group == level.group }
            if !rows.isEmpty {
                SectionHeader(title: "\(level.title) · \(level.dictionarySize)")
                    .padding(.top, Tokens.Space.xxs)
                VStack(spacing: 0) {
                    ForEach(rows) { row in
                        InspectorRowView(row: row, gridSide: inspection.gridSide, onOpen: { onOpenFeature(row.row.feature) }, onAblate: { onAblate(row.row.feature) })
                        HairlineDivider()
                    }
                }
            }
        }
    }
}

/// One readout row: where the feature fires, its label and meter, the value in mono, two crops, and Ablate.
struct InspectorRowView: View {
    let row: Inspection.Row
    let gridSide: Int
    var onOpen: () -> Void
    var onAblate: () -> Void = {}
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: Tokens.Space.xs) {
            openButton
            // The row's two actions are sibling buttons: open S4, or ablate on this frozen frame (01 S2).
            QuietButton(title: "Ablate", action: onAblate)
                .accessibilityLabel("Ablate \(row.row.name)")
        }
    }

    private var openButton: some View {
        Button(action: onOpen) {
            HStack(spacing: Tokens.Space.s) {
                if !row.firing.isEmpty {
                    DotMiniMap(values: row.firing, side: gridSide, tint: Palette.primaryText.resolve(scheme))
                }
                VStack(alignment: .leading, spacing: Tokens.Space.xxs + 1) {
                    HStack(spacing: Tokens.Space.xxs + 2) {
                        ConfidenceDot(isLabelShown: row.row.isLabelShown)
                        Text(row.row.name).font(Tokens.TypeScale.label).foreground(Palette.primaryText).lineLimit(1)
                        Spacer(minLength: 0)
                        Text(String(format: "%.2f", row.row.strength)).font(Tokens.TypeScale.numeric).foreground(Palette.secondaryText)
                    }
                    MeterLine(value: row.row.strength, fill: Palette.primaryText.resolve(scheme))
                }
                HStack(spacing: Tokens.Space.xxs) {
                    ForEach(Array(row.crops.prefix(Inspection.cropsPerRow).enumerated()), id: \.offset) { _, crop in
                        CatalogThumbnail(image: crop, side: Tokens.Rail.thumbnail)
                    }
                }
            }
            .frame(minHeight: Tokens.Control.minimumTapTarget + Tokens.Space.xxs)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(row.row.name), strength \(Int((row.row.strength * 100).rounded())) percent")
        .accessibilityHint(row.row.isLabelShown ? "Opens details" : "Label not checked. Opens details")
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
            .frame(width: 6, height: 6)
            .accessibilityHidden(true)
    }
}

/// The tapped patch: corner brackets in the accent with a dark halo, legible on any image (05 section 4).
struct PatchOutline: View {
    let rect: CGRect

    var body: some View {
        let length = rect.width * 0.35
        ZStack {
            CornerBrackets(inset: 0, length: length)
                .stroke(Color.black.opacity(0.55), style: StrokeStyle(lineWidth: 4, lineCap: .square))
            CornerBrackets(inset: 0, length: length)
                .stroke(Palette.accent.dark, style: StrokeStyle(lineWidth: 2, lineCap: .square))
        }
        .frame(width: rect.width + 4, height: rect.height + 4)
        .position(x: rect.midX, y: rect.midY)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
