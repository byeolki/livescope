import CoreGraphics
import LiveScopeCore
import SwiftUI

/// What S5 shows (01 section 7, S5; 06).
public struct CausalContent: Equatable {
    public enum Mode: Equatable { case frozen, live }

    public enum Readout: Equatable {
        /// First readout not ready yet (under 200 ms): row labels with empty bars, no spinner.
        case computing
        /// Rows for the original's top classes: original, feature removed, control removed.
        case ready(classes: [String], rows: [[Float]])
        /// The feature is not active in this frame.
        case inactive(crops: [CGImage])
        /// The readout model failed; the heatmap keeps working.
        case tailError(reason: String)

        public static func == (lhs: Readout, rhs: Readout) -> Bool {
            switch (lhs, rhs) {
            case (.computing, .computing): true
            case (.ready(let a, let b), .ready(let c, let d)): a == c && b == d
            case (.inactive(let a), .inactive(let b)): a.count == b.count
            case (.tailError(let a), .tailError(let b)): a == b
            default: false
            }
        }
    }

    public var feature: Int
    public var featureName: String
    public var mode: Mode
    public var control: ControlChoice
    public var readout: Readout
    /// Where the feature fires on the frame, per patch 0...1, for the panel's mini-map; empty hides it.
    public var firing: [Float]
    public var gridSide: Int

    public init(
        feature: Int, featureName: String, mode: Mode, control: ControlChoice, readout: Readout, firing: [Float] = [],
        gridSide: Int = PatchGrid(inputSize: 224).side
    ) {
        self.feature = feature
        self.featureName = featureName
        self.mode = mode
        self.control = control
        self.readout = readout
        self.firing = firing
        self.gridSide = gridSide
    }

    /// The S5 state this content renders.
    public var screenState: ScreenState {
        switch readout {
        case .computing: .causalComputing
        case .inactive: .causalInactive
        case .tailError: .causalTailError
        case .ready: mode == .frozen ? .causalFrozen : .causalLive
        }
    }

    public var controlTitle: String {
        switch control {
        case .matched: "Without a comparable feature"
        case .randomDirection: "Without a random direction"
        }
    }

    public static let inactiveText = "This feature is not active here. Point the camera at something like the examples."
    public static let tailErrorTitle = "The readout model could not run"
    /// Up to 4 example crops in `inactive` (01 S5).
    public static let inactiveCropLimit = 4
}

/// S5 bottom panel: the ablated feature with where it fires, then the three readout rows with before/after bars,
/// or the inactive / error message.
public struct CausalPanel: View {
    let content: CausalContent
    @Environment(\.colorScheme) private var scheme

    public init(content: CausalContent) {
        self.content = content
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.s) {
            featureHeader
            switch content.readout {
            case .computing:
                ReadoutRow(title: "Model sees", classes: [], values: [], before: nil, emphasis: .primary)
                // `before: []` draws the empty before-lines, so the rows are as tall as when the readout arrives.
                ReadoutRow(title: "Without \(content.featureName)", classes: [], values: [], before: [], emphasis: .primary)
                ReadoutRow(title: content.controlTitle, classes: [], values: [], before: [], emphasis: .quiet)
            case .ready(let classes, let rows):
                ReadoutRow(title: "Model sees", classes: classes, values: rows[0], before: nil, emphasis: .primary)
                ReadoutRow(title: "Without \(content.featureName)", classes: classes, values: rows[1], before: rows[0], emphasis: .primary)
                ReadoutRow(title: content.controlTitle, classes: classes, values: rows[2], before: rows[0], emphasis: .quiet)
            case .inactive(let crops):
                Text(CausalContent.inactiveText)
                    .font(Tokens.TypeScale.label).foreground(Palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: Tokens.Space.xs) {
                    ForEach(Array(crops.prefix(CausalContent.inactiveCropLimit).enumerated()), id: \.offset) { _, crop in
                        CatalogThumbnail(image: crop, side: 64)
                    }
                }
                .accessibilityLabel("\(min(crops.count, CausalContent.inactiveCropLimit)) example crops")
            case .tailError(let reason):
                VStack(alignment: .leading, spacing: Tokens.Space.xxs) {
                    Text(CausalContent.tailErrorTitle).font(Tokens.TypeScale.headline).foreground(Palette.primaryText)
                    Text(reason).font(Tokens.TypeScale.label).foreground(Palette.error).fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var featureHeader: some View {
        HStack(spacing: Tokens.Space.s) {
            if !content.firing.isEmpty {
                DotMiniMap(values: content.firing, side: content.gridSide, size: Tokens.Instrument.miniMapLarge, tint: Palette.accent.resolve(scheme))
            }
            VStack(alignment: .leading, spacing: 2) {
                SectionHeader(title: content.mode == .frozen ? "Ablation · frozen" : "Ablation · live")
                Text(content.featureName).font(Tokens.TypeScale.headline).foreground(Palette.primaryText).lineLimit(1)
                Text(controlText.uppercased())
                    .font(Tokens.TypeScale.numeric).tracking(Tokens.TypeScale.monoTracking).foreground(Palette.secondaryText)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("causalHeader")
    }

    private var controlText: String {
        switch content.control {
        case .matched(let control): "#\(content.feature) · control #\(control)"
        case .randomDirection: "#\(content.feature) · random control"
        }
    }
}

/// One readout row: a mono header with the top class's change (the accent on the feature's row), then the
/// original's top classes. Rows after the original draw the original as a thin "before" line over the new bar.
struct ReadoutRow: View {
    enum Emphasis { case primary, quiet }

    let title: String
    let classes: [String]
    let values: [Float]
    /// The original's probabilities; nil on the original row itself.
    let before: [Float]?
    let emphasis: Emphasis
    @Environment(\.colorScheme) private var scheme

    static let classCount = 3

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.xxs + 1) {
            HStack(alignment: .firstTextBaseline) {
                Text(title.uppercased())
                    .font(Tokens.TypeScale.groupHeader)
                    .tracking(Tokens.TypeScale.monoTracking)
                    .foreground(emphasis == .primary ? Palette.primaryText : Palette.secondaryText)
                    .lineLimit(2)
                Spacer(minLength: Tokens.Space.xs)
                if let baseline = before?.first, let top = values.first {
                    Text("Δ " + Self.changeText(top - baseline))
                        .font(Tokens.TypeScale.numeric)
                        .foreground(emphasis == .primary ? Palette.accent : Palette.secondaryText)
                        .accessibilityLabel("top class change \(Self.changeText(top - baseline))")
                }
            }
            ForEach(0..<Self.classCount, id: \.self) { index in
                // The class name has the full width (ImageNet names run to 30 characters), its value at the end
                // of the line, and the before/after bars under it.
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: Tokens.Space.xs) {
                        Text(index < classes.count ? classes[index] : " ")
                            .font(Tokens.TypeScale.caption)
                            .foreground(Palette.secondaryText)
                            .lineLimit(1)
                        Spacer(minLength: Tokens.Space.xs)
                        // A space while computing keeps the line's height, so the panel (and the image above it) does
                        // not jump when the readout arrives.
                        Text(index < values.count ? String(format: "%.2f", values[index]) : " ")
                            .font(Tokens.TypeScale.numeric)
                            .foreground(Palette.primaryText)
                    }
                    VStack(spacing: 2) {
                        if let before {
                            MeterLine(value: index < before.count ? Double(before[index]) : 0, fill: Palette.secondaryText.resolve(scheme).opacity(0.6), height: 1)
                        }
                        MeterLine(value: index < values.count ? Double(values[index]) : 0, fill: barColor, height: 3)
                    }
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("readoutRow")
    }

    private var barColor: Color {
        (emphasis == .primary ? Palette.primaryText : Palette.secondaryText).resolve(scheme)
    }

    /// The change at the shown precision; a change that rounds to zero reads "+0.00", never "−0.00".
    static func changeText(_ delta: Float) -> String {
        let shown = (delta * 100).rounded() / 100
        return String(format: "%@%.2f", shown < 0 ? "−" : "+", abs(shown))
    }
}

/// S5 top bar over the camera: back, the feature chip with Change, and Go live / Freeze, on dark glass.
struct CausalTopBar: View {
    let content: CausalContent
    var onBack: () -> Void
    var onChange: () -> Void
    var onToggleMode: () -> Void

    var body: some View {
        HStack(spacing: Tokens.Space.xs) {
            Button(action: onBack) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 15, weight: .regular))
                    .foregroundStyle(Palette.glassText)
                    .frame(width: Tokens.Control.minimumTapTarget, height: Tokens.Control.minimumTapTarget)
                    .glassPanel()
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Back")
            Button(action: onChange) {
                HStack(spacing: Tokens.Space.xs) {
                    Text(content.featureName).lineLimit(1).foregroundStyle(Palette.glassText)
                    Text("CHANGE").font(Tokens.TypeScale.groupHeader).tracking(Tokens.TypeScale.monoTracking)
                        .foregroundStyle(Palette.glassSecondaryText)
                }
                .font(Tokens.TypeScale.label)
                .padding(.horizontal, Tokens.Space.s)
                .frame(height: Tokens.Control.minimumTapTarget)
                .glassPanel()
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Feature \(content.featureName). Change feature")
            Spacer(minLength: 0)
            PrimaryButton(
                title: content.mode == .frozen ? "Go live" : "Freeze", systemImage: content.mode == .frozen ? "play.fill" : "pause.fill",
                action: onToggleMode)
        }
    }
}
