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
    public let strengthText: String
    public let crops: [CGImage]

    public init(feature: Int, catalog: FeatureCatalog, images: CatalogImages) {
        let entry = catalog.features[feature]
        self.feature = feature
        isLabelShown = entry.labelShown && !catalog.interim
        title = isLabelShown || entry.labelSource == .manual ? entry.label : FeatureDetailCopy.unlabelledTitle
        level = MatryoshkaLevel(rawValue: min(entry.group, MatryoshkaLevel.fine.rawValue)) ?? .fine
        confidence = catalog.interim ? nil : FeatureDetailCopy.confidence(for: entry)
        isDense = entry.dense
        frequencyText = FeatureBrowser.frequencyText(entry.frequency)
        strengthText = FeatureDetailCopy.strengthText(scale: entry.scale)
        crops = images.thumbnails(feature: feature, limit: FeatureDetailCopy.cropLimit(for: entry, catalog: catalog))
    }

    /// The S4 state this detail renders.
    public var screenState: ScreenState {
        if isDense { return .featureDetailDense }
        return isLabelShown ? .featureDetailDefault : .featureDetailUnlabelled
    }

    public static func == (lhs: FeatureDetail, rhs: FeatureDetail) -> Bool {
        lhs.feature == rhs.feature && lhs.title == rhs.title && lhs.crops.count == rhs.crops.count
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
            HStack {
                Button("Ablate", action: onAblate)
                    .font(Tokens.TypeScale.headline)
                    .foreground(Palette.accent)
                    .frame(minHeight: Tokens.Control.minimumTapTarget)
                    .buttonStyle(.plain)
                Spacer()
                Button(action: onFindInCamera) {
                    Label("Find in camera", systemImage: "scope")
                        .font(Tokens.TypeScale.headline)
                        .foreground(Palette.onAccent)
                        .padding(.horizontal, Tokens.Space.l)
                        .frame(minHeight: Tokens.Control.minimumTapTarget)
                        .background(Capsule().fill(Palette.accent.resolve(scheme)))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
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
            Text(detail.title).font(Tokens.TypeScale.title).foreground(detail.isLabelShown ? Palette.primaryText : Palette.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text("\(detail.level.title) · Feature #\(detail.feature)").font(Tokens.TypeScale.caption).foreground(Palette.secondaryText)
            if let confidence = detail.confidence {
                Text(confidence).font(Tokens.TypeScale.label).foreground(Palette.secondaryText).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var bodyContent: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.m) {
            if detail.isDense {
                Label(FeatureDetailCopy.denseNote, systemImage: "circle.grid.3x3.fill")
                    .font(Tokens.TypeScale.label)
                    .foreground(Palette.secondaryText)
                    .padding(Tokens.Space.s)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: Tokens.Radius.control, style: .continuous).fill(Palette.raised.resolve(scheme)))
            }
            cropGrid
            if !detail.isLabelShown {
                Text(detail.crops.isEmpty ? FeatureDetailCopy.noExamplesNote : FeatureDetailCopy.unlabelledExamplesNote)
                    .font(Tokens.TypeScale.caption).foreground(Palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: Tokens.Space.xxs) {
                stat("Fires", detail.frequencyText)
                stat("Typical strength", "\(detail.strengthText) (99th percentile activation)")
            }
        }
        .padding(.top, Tokens.Space.m)
    }

    private var cropGrid: some View {
        let columns = [GridItem(.flexible(), spacing: Tokens.Space.xs), GridItem(.flexible(), spacing: Tokens.Space.xs)]
        return LazyVGrid(columns: columns, spacing: Tokens.Space.xs) {
            ForEach(Array(detail.crops.enumerated()), id: \.offset) { _, crop in
                Image(decorative: crop, scale: 1).resizable().interpolation(.medium)
                    .aspectRatio(1, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: Tokens.Radius.control, style: .continuous))
            }
        }
        .accessibilityLabel("\(detail.crops.count) example crops")
    }

    private func stat(_ name: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(name).font(Tokens.TypeScale.label).foreground(Palette.secondaryText)
            Spacer()
            Text(value).font(Tokens.TypeScale.label).foreground(Palette.primaryText).multilineTextAlignment(.trailing)
        }
        .accessibilityElement(children: .combine)
    }
}
