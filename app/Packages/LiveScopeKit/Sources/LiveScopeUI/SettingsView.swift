import LiveScopeCore
import SwiftUI

/// Build and model facts for About (01 S6).
public struct AboutInfo: Equatable, Sendable {
    public let contract: Int
    public let saeID: String
    public let layer: Int
    public let appVersion: String
    public let photoCreditCount: Int

    public init(contract: Int, saeID: String, layer: Int, appVersion: String, photoCreditCount: Int) {
        self.contract = contract
        self.saeID = saeID
        self.layer = layer
        self.appVersion = appVersion
        self.photoCreditCount = photoCreditCount
    }
}

/// Credits of one bundled sample photo, from `SamplePhotos/attributions.json` (written by
/// scripts/fetch-sample-photos.sh from the gallery's ATTRIBUTION.md).
public struct SamplePhotoCredit: Codable, Equatable, Sendable {
    public let file: String
    public let photo: String
    public let imageID: String
    public let author: String
    public let authorURL: String
    public let originalURL: String
    public let license: String
    public let licenseURL: String
    public let changes: String

    public init(
        file: String, photo: String, imageID: String, author: String, authorURL: String, originalURL: String, license: String,
        licenseURL: String, changes: String
    ) {
        self.file = file
        self.photo = photo
        self.imageID = imageID
        self.author = author
        self.authorURL = authorURL
        self.originalURL = originalURL
        self.license = license
        self.licenseURL = licenseURL
        self.changes = changes
    }

    /// The credits beside the bundled sample photos; empty when no photos (or no credits file) are bundled.
    public static func load(from samplePhotoDirectory: URL) -> [SamplePhotoCredit] {
        guard let data = try? Data(contentsOf: samplePhotoDirectory.appending(path: "attributions.json")) else { return [] }
        return (try? JSONDecoder().decode([SamplePhotoCredit].self, from: data)) ?? []
    }

    /// The About line: author with link, original, licence with link, and what was changed.
    public var text: String {
        "\(author) (\(authorURL)); original: \(originalURL); \(license) (\(licenseURL)); modified: \(changes)"
    }
}

/// S6 Settings and About (01 section 7).
public struct SettingsView: View {
    let settings: AppSettings
    let about: AboutInfo?
    let samplePhotoCredits: [SamplePhotoCredit]
    let isDebugBuild: Bool
    var onChange: (AppSettings) -> Void = { _ in }
    var onShowIntro: () -> Void = {}
    var onShowPhotoCredits: () -> Void = {}
    var onClose: () -> Void = {}
    private var scrolls = true
    @Environment(\.colorScheme) private var scheme

    public init(
        settings: AppSettings, about: AboutInfo?, samplePhotoCredits: [SamplePhotoCredit] = [], isDebugBuild: Bool,
        onChange: @escaping (AppSettings) -> Void = { _ in }, onShowIntro: @escaping () -> Void = {},
        onShowPhotoCredits: @escaping () -> Void = {}, onClose: @escaping () -> Void = {}
    ) {
        self.settings = settings
        self.about = about
        self.samplePhotoCredits = samplePhotoCredits
        self.isDebugBuild = isDebugBuild
        self.onChange = onChange
        self.onShowIntro = onShowIntro
        self.onShowPhotoCredits = onShowPhotoCredits
        self.onClose = onClose
    }

    /// The same page with its content laid out plainly from the top and clipped at the bottom: what snapshots render,
    /// since `ImageRenderer` leaves scroll view content out (ADR-031).
    public func unscrolled() -> SettingsView {
        var copy = self
        copy.scrolls = false
        return copy
    }

    public var body: some View {
        page {
            if scrolls {
                ScrollView { content }
            } else {
                content.fixedSize(horizontal: false, vertical: true)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .clipped()
            }
        }
    }

    private func page(@ViewBuilder body: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: Tokens.Space.m) {
            HStack {
                Text("Settings").font(Tokens.TypeScale.title).foreground(Palette.primaryText).accessibilityAddTraits(.isHeader)
                Spacer()
                CloseButton(action: onClose)
            }
            body()
        }
        .padding(.horizontal, Tokens.Space.m)
        .padding(.top, Tokens.Space.m)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Palette.surface.resolve(scheme))
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.m) {
            group {
                VStack(alignment: .leading, spacing: Tokens.Space.xs) {
                    HStack {
                        Text("Overlay strength").font(Tokens.TypeScale.label).foreground(Palette.primaryText)
                        Spacer()
                        Text(String(format: "%.0f%%", settings.overlayStrength * 100)).font(Tokens.TypeScale.numeric).foreground(Palette.secondaryText)
                    }
                    StrengthSlider(value: settings.overlayStrength, range: AppSettings.overlayStrengthRange) { value in
                        var next = settings
                        next.setOverlayStrength(value)
                        onChange(next)
                    }
                }
                ToggleChip(title: "Show HUD", isOn: settings.showsHUD) { update { $0.showsHUD.toggle() } }
                ToggleChip(title: "Show unlabelled features", isOn: settings.showsUnlabelled) { update { $0.showsUnlabelled.toggle() } }
                if isDebugBuild {
                    ToggleChip(title: "Stabilisation off (debug)", isOn: settings.isStabilisationOff) { update { $0.isStabilisationOff.toggle() } }
                    ToggleChip(title: "Stability counters in the HUD (debug)", isOn: settings.showsStabilityCounters) {
                        update { $0.showsStabilityCounters.toggle() }
                    }
                }
                QuietButton(title: "Show intro again", action: onShowIntro)
            }
            AboutSection(about: about, samplePhotoCredits: samplePhotoCredits, onShowPhotoCredits: onShowPhotoCredits)
        }
        .padding(.bottom, Tokens.Space.l)
    }

    private func update(_ change: (inout AppSettings) -> Void) {
        var next = settings
        change(&next)
        onChange(next)
    }

    private func group(@ViewBuilder _ rows: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: Tokens.Space.s) { rows() }
            .padding(Tokens.Space.s)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Tokens.Radius.chip, style: .continuous).fill(Palette.raised.resolve(scheme)))
    }
}

/// About (01 S6): what LiveScope is, one diagram, credits from 12-licensing, photo credits, build info.
public struct AboutSection: View {
    let about: AboutInfo?
    /// Shown only when sample photos are bundled.
    var samplePhotoCredits: [SamplePhotoCredit] = []
    var onShowPhotoCredits: () -> Void
    @Environment(\.colorScheme) private var scheme

    static let paragraphs = [
        "LiveScope shows what a vision transformer sees. DINOv2 splits each frame into a 16 x 16 grid of patches and describes every patch with 384 numbers.",
        "A sparse autoencoder, trained for this app, rewrites those numbers as a few active features out of 8,192: patterns the model has learned, such as fur or a car roof. Labels come from a vision-language model and were checked on held-out examples.",
        "The features are nested in three levels. Coarse uses the first 512, Mid the first 2,048 and Fine all 8,192, so the same patch can read as an animal at Coarse and as a dog's eye at Fine.",
        "Ablate removes one feature's exact contribution and runs the rest of the network. If the model's answer changes more than when a comparable feature is removed, the model really uses that feature. The answer comes from an ImageNet classifier, so features it does not need show little effect. Everything runs on this device; nothing is uploaded.",
    ]

    static let noWarrantySentence = "Google: \u{201C}we make no representations or warranties regarding the license status of each image and you should verify the license for each image yourself.\u{201D}"

    static func credits(layer: Int?) -> [(title: String, detail: String)] {
        let split = layer.map { "converted to Core ML and split after block \($0) (a modified work)" } ?? "converted to Core ML (a modified work)"
        return [
            ("DINOv2 ViT-S/14 with registers, Meta", "Apache License 2.0; model weights and the ImageNet linear head, \(split)."),
            ("COCO 2017", "Used only to train the sparse autoencoder; no COCO image is shown or redistributed. Images follow the Flickr Terms of Use."),
            ("Open Images V7, Google", "Example crops from validation images listed as CC BY 2.0, cropped and resized; credits below. \(noWarrantySentence)"),
            ("Qwen3-VL-8B-Instruct, Alibaba", "Apache License 2.0; labelled and checked the features offline, not shipped."),
            ("ImageNet class names", "WordNet synset lemmas (Princeton University); ImageNet (Deng et al., 2009)."),
        ]
    }

    /// Credit lines as plain text, for tests.
    public static func creditsForTesting(layer: Int) -> [String] {
        credits(layer: layer).map { "\($0.title): \($0.detail)" }
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.s) {
            SectionHeader(title: "About")
            PipelineDiagram()
            ForEach(Self.paragraphs, id: \.self) { paragraph in
                Text(paragraph).font(Tokens.TypeScale.label).foreground(Palette.secondaryText).fixedSize(horizontal: false, vertical: true)
            }
            SectionHeader(title: "Credits").padding(.top, Tokens.Space.xs)
            ForEach(Self.credits(layer: about?.layer), id: \.title) { credit in
                VStack(alignment: .leading, spacing: 2) {
                    Text(credit.title).font(Tokens.TypeScale.label).foreground(Palette.primaryText)
                    Text(credit.detail).font(Tokens.TypeScale.caption).foreground(Palette.secondaryText).fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }
            if !samplePhotoCredits.isEmpty {
                Text("Sample photos (Open Images V7)").font(Tokens.TypeScale.label).foreground(Palette.primaryText)
                    .padding(.top, Tokens.Space.xxs)
                ForEach(Array(samplePhotoCredits.enumerated()), id: \.element.file) { index, credit in
                    Text(verbatim: "\(index + 1). \(credit.photo): \(credit.text)")
                        .font(Tokens.TypeScale.caption).foreground(Palette.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
            }
            Button(action: onShowPhotoCredits) {
                HStack {
                    Text("Photo credits\(about.map { " (\($0.photoCreditCount) images)" } ?? "")").font(Tokens.TypeScale.label).foreground(Palette.primaryText)
                    Spacer()
                    Image(systemName: "chevron.right").foreground(Palette.secondaryText)
                }
                .frame(minHeight: Tokens.Control.minimumTapTarget)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if let about {
                Text("LiveScope \(about.appVersion) · model contract \(about.contract) · SAE \(about.saeID) · layer \(about.layer)")
                    .font(Tokens.TypeScale.numeric).foreground(Palette.secondaryText)
            }
        }
    }
}

/// The one About diagram: frame to patches to features to levels.
struct PipelineDiagram: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: Tokens.Space.xs) {
            step("Frame", "224 px")
            arrow
            step("Patches", "16 x 16")
            arrow
            step("Features", "8,192")
            arrow
            step("Levels", "512 · 2,048 · 8,192")
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Frame, 224 pixels, to 256 patches, to 8,192 features, in three levels")
    }

    private var arrow: some View {
        Image(systemName: "arrow.right").font(.system(size: 11, weight: .semibold)).foreground(Palette.secondaryText)
    }

    private func step(_ title: String, _ detail: String) -> some View {
        VStack(spacing: 2) {
            Text(title).font(Tokens.TypeScale.caption).foreground(Palette.primaryText)
            Text(detail).font(.system(size: 9, weight: .medium).monospacedDigit()).foreground(Palette.secondaryText)
                .multilineTextAlignment(.center)
        }
        .padding(.vertical, Tokens.Space.xs)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: Tokens.Radius.control, style: .continuous).fill(Palette.raised.resolve(scheme)))
    }
}

/// A slider drawn from shapes (rasterises in snapshots), with VoiceOver adjust actions.
struct StrengthSlider: View {
    let value: Double
    let range: ClosedRange<Double>
    var onChange: (Double) -> Void
    @Environment(\.colorScheme) private var scheme

    static let step = 0.05

    var body: some View {
        GeometryReader { proxy in
            let fraction = (value - range.lowerBound) / (range.upperBound - range.lowerBound)
            ZStack(alignment: .leading) {
                Rectangle().fill(Palette.hairline.resolve(scheme)).frame(height: 2)
                Rectangle().fill(Palette.primaryText.resolve(scheme)).frame(width: proxy.size.width * fraction, height: 2)
                // The thumb is an index line in the accent, like the level scale's.
                RoundedRectangle(cornerRadius: 1).fill(Palette.accent.resolve(scheme))
                    .frame(width: 3, height: 22)
                    .offset(x: (proxy.size.width - 3) * fraction)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                let fraction = min(max(drag.location.x / proxy.size.width, 0), 1)
                onChange(range.lowerBound + fraction * (range.upperBound - range.lowerBound))
            })
        }
        .frame(height: Tokens.Control.minimumTapTarget)
        .accessibilityElement()
        .accessibilityLabel("Overlay strength")
        .accessibilityValue(String(format: "%.0f percent", value * 100))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: onChange(min(value + Self.step, range.upperBound))
            case .decrement: onChange(max(value - Self.step, range.lowerBound))
            @unknown default: break
            }
        }
    }
}

/// The photo credits from `attributions.json`, lazily listed.
public struct PhotoCreditsView: View {
    let attributions: [CatalogBundle.Attribution]
    var onClose: () -> Void
    @Environment(\.colorScheme) private var scheme

    public init(attributions: [CatalogBundle.Attribution], onClose: @escaping () -> Void) {
        self.attributions = attributions
        self.onClose = onClose
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.s) {
            HStack {
                Text("Photo credits").font(Tokens.TypeScale.title).foreground(Palette.primaryText)
                Spacer()
                CloseButton(action: onClose)
            }
            Text("Example crops come from Open Images V7 validation images, cropped and resized. \(AboutSection.noWarrantySentence)")
                .font(Tokens.TypeScale.caption).foreground(Palette.secondaryText).fixedSize(horizontal: false, vertical: true)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Tokens.Space.xs) {
                    ForEach(Array(attributions.enumerated()), id: \.offset) { _, credit in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(credit.author.isEmpty ? "Unknown author" : credit.author).font(Tokens.TypeScale.label).foreground(Palette.primaryText)
                            Text([credit.license, credit.originalURL].filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(Tokens.TypeScale.caption).foreground(Palette.secondaryText).lineLimit(1).truncationMode(.middle)
                        }
                    }
                }
            }
        }
        .padding(Tokens.Space.m)
        .background(Palette.surface.resolve(scheme))
    }
}
