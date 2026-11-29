import CoreGraphics
import LiveScopeCore
import SwiftUI

/// Everything S4 shows about one feature.
public struct FeatureDetail: Equatable {
    public let feature: Int
    public let title: String
    public let level: MatryoshkaLevel
    public let confidence: String?
    public let isLabelShown: Bool
    public let isDense: Bool
    public let frequencyText: String
    /// Share of catalog patches it fires in, as the stat prints it ("6%", "<1%").
    public let frequencyPercent: String
    public let strengthText: String
    public let crops: [CGImage]
    /// Where the feature fires on the current frame, per patch 0...1; empty when there is no frame or it is not
    /// active there.
    public let firing: [Float]
    public let gridSide: Int

    public init(feature: Int, catalog: FeatureCatalog, images: CatalogImages, firing: [Float] = [], gridSide: Int = PatchGrid(inputSize: 224).side) {
        let entry = catalog.features[feature]
        self.feature = feature
        isLabelShown = entry.labelShown && !catalog.interim
        title = isLabelShown || entry.labelSource == .manual ? entry.label : FeatureDetailCopy.unlabelledTitle
        level = MatryoshkaLevel(rawValue: min(entry.group, MatryoshkaLevel.fine.rawValue)) ?? .fine
        confidence = catalog.interim ? nil : FeatureDetailCopy.confidence(for: entry)
        isDense = entry.dense
        frequencyText = FeatureBrowser.frequencyText(entry.frequency)
        frequencyPercent = entry.frequency < 0.01 ? "<1%" : "\(Int((entry.frequency * 100).rounded()))%"
        strengthText = FeatureDetailCopy.strengthText(scale: entry.scale)
        crops = images.thumbnails(feature: feature, limit: FeatureDetailCopy.cropLimit(for: entry, catalog: catalog))
        self.firing = firing.contains { $0 > 0 } ? firing : []
        self.gridSide = gridSide
    }

    /// The S4 state this detail renders.
    public var screenState: ScreenState {
        if isDense { return .featureDetailDense }
        return isLabelShown ? .featureDetailDefault : .featureDetailUnlabelled
    }

    public static func == (lhs: FeatureDetail, rhs: FeatureDetail) -> Bool {
        lhs.feature == rhs.feature && lhs.title == rhs.title && lhs.crops.count == rhs.crops.count && lhs.firing == rhs.firing
    }
}

/// S4 Feature detail (01 section 7): label, level, id, confidence, example crops, stats, "Find in camera".
public struct FeatureDetailView: View {
    let detail: FeatureDetail
    var onFindInCamera: () -> Void = {}
    var onAblate: () -> Void = {}
    var onClose: () -> Void = {}
    @Environment(\.colorScheme) private var scheme

    public init(detail: FeatureDetail, onFindInCamera: @escaping () -> Void = {}, onAblate: @escaping () -> Void = {}, onClose: @escaping () -> Void = {}) {
        self.detail = detail
        self.onFindInCamera = onFindInCamera
        self.onAblate = onAblate
        self.onClose = onClose
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                header
                Spacer(minLength: Tokens.Space.s)
                CloseButton(action: onClose)
            }
            // Only overflow scrolls; laid out plainly the content also rasterises in snapshots.
            ViewThatFits(in: .vertical) {
                bodyContent
                ScrollView { bodyContent }
            }
            ActionRow {
                AblateButton(featureName: detail.title, action: onAblate)
            } primary: {
                PrimaryButton(title: "Find in camera", systemImage: "scope", action: onFindInCamera)
            }
            .padding(.vertical, Tokens.Space.m)
        }
        .padding(.horizontal, Tokens.Space.m)
        .padding(.top, Tokens.Space.m)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Palette.surface.resolve(scheme))
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.xxs) {
            SectionHeader(title: "\(detail.level.title) · \(detail.level.dictionarySize) · #\(detail.feature)")
            Text(detail.title).font(Tokens.TypeScale.title).foreground(detail.isLabelShown ? Palette.primaryText : Palette.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if let confidence = detail.confidence {
                Text(confidence).font(Tokens.TypeScale.label).foreground(Palette.secondaryText).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var bodyContent: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.m) {
            if detail.isDense {
                Label(FeatureDetailCopy.denseNote, systemImage: "circle.grid.3x3")
                    .font(Tokens.TypeScale.label)
                    .foreground(Palette.secondaryText)
                    .padding(Tokens.Space.s)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: Tokens.Radius.control, style: .continuous).fill(Palette.raised.resolve(scheme)))
            }
            if !detail.firing.isEmpty {
                HStack(spacing: Tokens.Space.s) {
                    DotMiniMap(values: detail.firing, side: detail.gridSide, size: Tokens.Instrument.miniMapLarge, tint: Palette.primaryText.resolve(scheme))
                    VStack(alignment: .leading, spacing: 2) {
                        SectionHeader(title: "In this frame")
                        (Text(verbatim: "\(detail.firing.filter { $0 > 0 }.count) / \(detail.firing.count)").font(Tokens.TypeScale.numericLabel)
                            + Text(" patches fire").font(Tokens.TypeScale.label))
                            .foreground(Palette.primaryText)
                    }
                }
                .accessibilityElement(children: .combine)
            }
            SectionHeader(title: "Examples")
            cropGrid
            if !detail.isLabelShown {
                Text(detail.crops.isEmpty ? FeatureDetailCopy.noExamplesNote : FeatureDetailCopy.unlabelledExamplesNote)
                    .font(Tokens.TypeScale.caption).foreground(Palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: Tokens.Space.xs) {
                SectionHeader(title: "Catalog")
                stat("Share of patches it fires in", detail.frequencyPercent)
                stat("Typical strength (99th percentile)", detail.strengthText)
            }
        }
        .padding(.top, Tokens.Space.m)
    }

    /// Up to 4 crops in one row near their native size (the catalog stores them at 80 px), so they stay sharp.
    private var cropGrid: some View {
        HStack(spacing: Tokens.Space.xs) {
            ForEach(Array(detail.crops.prefix(FeatureDetailView.exampleCount).enumerated()), id: \.offset) { _, crop in
                Image(decorative: crop, scale: 1).resizable().interpolation(.medium)
                    .frame(width: Tokens.Instrument.exampleCrop, height: Tokens.Instrument.exampleCrop)
                    .clipShape(RoundedRectangle(cornerRadius: Tokens.Radius.thumbnail, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Tokens.Radius.thumbnail, style: .continuous).strokeBorder(Palette.thumbnailEdge, lineWidth: 0.5))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(min(detail.crops.count, FeatureDetailView.exampleCount)) example crops")
    }

    static let exampleCount = 4

    private func stat(_ name: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(name).font(Tokens.TypeScale.label).foreground(Palette.secondaryText)
            Spacer()
            Text(value).font(Tokens.TypeScale.numericLabel).foreground(Palette.primaryText).multilineTextAlignment(.trailing)
        }
        .accessibilityElement(children: .combine)
    }
}
