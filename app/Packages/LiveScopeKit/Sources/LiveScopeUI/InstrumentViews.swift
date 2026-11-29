import LiveScopeCore
import LiveScopeRender
import SwiftUI

/// The Spotlight callout: the focused feature's name and value, pinned to its strongest patch.
public struct SpotlightCallout: Equatable {
    public let patch: Int
    public let label: String
    /// Strength at the peak, 0...1 of the feature's catalog scale.
    public let value: Float

    public init(patch: Int, label: String, value: Float) {
        self.patch = patch
        self.label = label
        self.value = value
    }

    /// The callout for `spotlight`, or nil when the feature is not active anywhere.
    public init?(spotlight: SpotlightOverlay?, label: String) {
        guard let peak = spotlight?.peak else { return nil }
        self.init(patch: peak.patch, label: label, value: peak.value)
    }

    var valueText: String { String(format: "%.2f", value) }
}

/// Corner brackets framing the analysed square, a mono grid tag in its lower-left corner and an optional tag
/// (the debug HUD) in its lower-right.
struct AnalysedSquareMarks<Trailing: View>: View {
    let square: CGRect
    let caption: String
    @ViewBuilder var trailing: Trailing

    private static var inset: CGFloat { Tokens.Instrument.bracketInset + Tokens.Space.xxs + 2 }

    var body: some View {
        ZStack(alignment: .topLeading) {
            CornerBrackets(inset: Tokens.Instrument.bracketInset, length: Tokens.Instrument.bracketLength)
                .stroke(Palette.instrumentMark, style: StrokeStyle(lineWidth: Tokens.Instrument.bracketWidth, lineCap: .square))
                .shadow(color: .black.opacity(0.5), radius: 1)
                .frame(width: square.width, height: square.height)
                .offset(x: square.minX, y: square.minY)
            // A narrow square (small phone, large text) keeps the trailing tag and drops the grid tag, never overlaps them.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .bottom) {
                    gridTag
                    Spacer(minLength: Tokens.Space.xs)
                    trailing
                }
                HStack(alignment: .bottom) {
                    Spacer(minLength: 0)
                    trailing
                }
            }
            .frame(width: max(square.width - 2 * Self.inset, 0), height: max(square.height - 2 * Self.inset, 0), alignment: .bottom)
            .dynamicTypeSize(...DynamicTypeSize.large)
            .offset(x: square.minX + Self.inset, y: square.minY + Self.inset)
        }
        .allowsHitTesting(false)
    }

    private var gridTag: some View {
        Text(caption.uppercased())
            .font(Tokens.TypeScale.numeric)
            .tracking(Tokens.TypeScale.monoTracking)
            .foregroundStyle(Palette.glassSecondaryText)
            .padding(.horizontal, Tokens.Space.xxs + 2)
            .padding(.vertical, 2)
            .glassPanel(cornerRadius: 4)
            .fixedSize()
            .accessibilityHidden(true)
    }
}

/// Four L-shaped marks inset from the corners of the rect.
nonisolated struct CornerBrackets: Shape {
    let inset: CGFloat
    let length: CGFloat

    func path(in rect: CGRect) -> Path {
        let box = rect.insetBy(dx: inset, dy: inset)
        var path = Path()
        for (corner, dx, dy) in [
            (CGPoint(x: box.minX, y: box.minY), 1.0, 1.0), (CGPoint(x: box.maxX, y: box.minY), -1.0, 1.0),
            (CGPoint(x: box.minX, y: box.maxY), 1.0, -1.0), (CGPoint(x: box.maxX, y: box.maxY), -1.0, -1.0),
        ] {
            path.move(to: CGPoint(x: corner.x + dx * length, y: corner.y))
            path.addLine(to: corner)
            path.addLine(to: CGPoint(x: corner.x, y: corner.y + dy * length))
        }
        return path
    }
}

/// The callout over the image: a hairline leader from the peak patch to a small glass label with the feature's
/// name and its value in mono. It sits above the peak, or below it when the peak is in the square's top third.
struct SpotlightCalloutView: View {
    let callout: SpotlightCallout
    /// The peak patch in the view's coordinates.
    let cell: CGRect
    let square: CGRect

    private static let leader: CGFloat = 36
    private static let labelHeight: CGFloat = 24

    var body: some View {
        let anchor = CGPoint(x: cell.midX, y: cell.midY)
        let isBelow = anchor.y < square.minY + square.height / 3
        let end = CGPoint(x: anchor.x, y: anchor.y + (isBelow ? Self.leader : -Self.leader))
        let labelCentreY = end.y + (isBelow ? Self.labelHeight / 2 : -Self.labelHeight / 2)
        ZStack(alignment: .topLeading) {
            Path { path in
                path.move(to: anchor)
                path.addLine(to: end)
            }
            .stroke(Palette.instrumentMark, lineWidth: Tokens.Instrument.hairline)
            Circle()
                .strokeBorder(Palette.accent.dark, lineWidth: Tokens.Instrument.bracketWidth)
                .frame(width: 9, height: 9)
                .position(anchor)
            label
                .position(x: clampedX(anchor.x), y: labelCentreY)
        }
        .allowsHitTesting(false)
        .dynamicTypeSize(...DynamicTypeSize.large)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Strongest at patch \(callout.patch + 1): \(callout.label), \(callout.valueText)")
    }

    private var label: some View {
        HStack(spacing: Tokens.Space.xs) {
            Text(callout.label).font(Tokens.TypeScale.caption).foregroundStyle(Palette.glassText).lineLimit(1)
            Text(callout.valueText).font(Tokens.TypeScale.numeric).foregroundStyle(Palette.accent.dark)
        }
        .padding(.horizontal, Tokens.Space.xs)
        .frame(height: Self.labelHeight)
        .glassPanel(cornerRadius: 6)
        .fixedSize()
    }

    /// Keeps the label's centre far enough from the square's edges that a typical label stays inside it.
    private func clampedX(_ x: CGFloat) -> CGFloat {
        let margin: CGFloat = 80
        return min(max(x, square.minX + margin), square.maxX - margin)
    }
}

/// Where a feature fires on the 16 x 16 grid: one dot per patch, radius by strength, in `tint`.
struct DotMiniMap: View {
    let values: [Float]
    let side: Int
    var size: CGFloat = Tokens.Instrument.miniMap
    var tint: Color

    var body: some View {
        Canvas { context, canvas in
            let cell = canvas.width / CGFloat(side)
            for patch in 0..<min(values.count, side * side) {
                let value = CGFloat(values[patch])
                let centre = CGPoint(x: (CGFloat(patch % side) + 0.5) * cell, y: (CGFloat(patch / side) + 0.5) * cell)
                let radius = value > 0 ? cell * (0.28 + 0.22 * value) : cell * 0.14
                let rect = CGRect(x: centre.x - radius, y: centre.y - radius, width: radius * 2, height: radius * 2)
                context.fill(Path(ellipseIn: rect), with: .color(value > 0 ? tint : tint.opacity(0.3)))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// A thin meter line: track in hairline, value in `fill`.
struct MeterLine: View {
    let value: Double
    let fill: Color
    var height: CGFloat = Tokens.Rail.strengthBar
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Rectangle().fill(Palette.hairline.resolve(scheme))
                Rectangle().fill(fill).frame(width: proxy.size.width * min(max(value, 0), 1))
            }
        }
        .frame(height: height)
    }
}

/// The circular shutter-style camera toggle: a ring around a disc, like a camera's release.
struct ShutterButton: View {
    let label: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle().strokeBorder(Palette.glassText, lineWidth: 2)
                Circle().fill(Palette.glassText).padding(6)
                Image(systemName: "camera.fill")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(Palette.cameraBackground)
            }
            .frame(width: Tokens.Control.shutter, height: Tokens.Control.shutter)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// The one filled action of a screen: the amber accent with near-black text in both appearances, at the
/// standard 44 pt control height.
struct PrimaryButton: View {
    let title: String
    var systemImage: String?
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Tokens.Space.xs) {
                if let systemImage { Image(systemName: systemImage) }
                Text(title).fixedSize(horizontal: false, vertical: true)
            }
            .font(Tokens.TypeScale.headline)
            .foregroundStyle(Palette.onPrimaryFill)
            // Two lines at the largest sizes rather than a button wider than the screen.
            .lineLimit(2)
            .multilineTextAlignment(.center)
            .padding(.horizontal, Tokens.Space.m)
            .padding(.vertical, Tokens.Space.xxs)
            .frame(minHeight: Tokens.Control.minimumTapTarget)
            .background(RoundedRectangle(cornerRadius: Tokens.Radius.control, style: .continuous).fill(Palette.primaryFill))
            .contentShape(RoundedRectangle(cornerRadius: Tokens.Radius.control, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

/// "Ablate" as a control, not bare text (house-style 17): mono small caps in a hairline capsule, the same in S2
/// rows and S4; the tap target stays 44 pt.
struct AblateButton: View {
    /// The feature it removes, for VoiceOver ("Ablate dog nose").
    let featureName: String
    var action: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Button(action: action) {
            Text("ABLATE")
                .font(Tokens.TypeScale.groupHeader)
                .tracking(Tokens.TypeScale.monoTracking)
                .foreground(Palette.primaryText)
                .padding(.horizontal, Tokens.Space.s)
                .frame(height: Tokens.Control.compactCapsule)
                .overlay(Capsule().strokeBorder(Palette.secondaryText.resolve(scheme), lineWidth: Tokens.Instrument.hairline))
                .fixedSize()
                .frame(minWidth: Tokens.Control.minimumTapTarget, minHeight: Tokens.Control.minimumTapTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Ablate \(featureName)")
    }
}

/// A quiet text action: primary text, no fill, so the accent stays on the one primary action.
struct QuietButton: View {
    let title: String
    var action: () -> Void

    var body: some View {
        Button(title, action: action)
            .font(Tokens.TypeScale.label)
            .foreground(Palette.primaryText)
            .frame(minWidth: Tokens.Control.minimumTapTarget, minHeight: Tokens.Control.minimumTapTarget)
            .buttonStyle(.plain)
    }
}

/// The phone layout laid out at its design size and scaled uniformly to fill a larger window (the Mac app's
/// fixed-aspect window), so a bigger window enlarges the instrument instead of leaving its chrome small and the
/// panel empty.
public struct PhoneScaledLayout<Content: View>: View {
    let designSize: CGSize
    let content: Content

    public init(designSize: CGSize, @ViewBuilder content: () -> Content) {
        self.designSize = designSize
        self.content = content()
    }

    public var body: some View {
        GeometryReader { proxy in
            let scale = max(min(proxy.size.width / designSize.width, proxy.size.height / designSize.height), 1)
            content
                .frame(width: designSize.width, height: designSize.height)
                .scaleEffect(scale, anchor: .topLeading)
                .frame(width: designSize.width * scale, height: designSize.height * scale, alignment: .topLeading)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// A quiet action and the primary one in a row, stacked (primary first) when large text no longer fits the row,
/// so neither label is cut.
struct ActionRow<Quiet: View, Primary: View>: View {
    @ViewBuilder let quiet: Quiet
    @ViewBuilder let primary: Primary

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Tokens.Space.s) {
                quiet
                Spacer(minLength: Tokens.Space.s)
                primary
            }
            VStack(alignment: .leading, spacing: Tokens.Space.xs) {
                primary
                quiet
            }
        }
    }
}
