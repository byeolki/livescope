import CoreGraphics
import SwiftUI

/// S0 Intro (01 section 7): wordmark, one sentence, a still of the overlay, "Start microscope" and a quiet
/// "Try sample photos". No permission prompt before Start is pressed.
public struct IntroView: View {
    public static let sentence = "See the features a vision model uses, live, on your phone."

    let still: CGImage?
    var onStart: () -> Void = {}
    var onTrySamples: () -> Void = {}
    var insets = EdgeInsets()
    @Environment(\.colorScheme) private var scheme

    public init(still: CGImage?, onStart: @escaping () -> Void = {}, onTrySamples: @escaping () -> Void = {}, insets: EdgeInsets = EdgeInsets()) {
        self.still = still
        self.onStart = onStart
        self.onTrySamples = onTrySamples
        self.insets = insets
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.l) {
            Spacer(minLength: insets.top + Tokens.Space.l)
            Text("LiveScope")
                .font(.system(size: 34, weight: .bold))
                .foreground(Palette.primaryText)
                .accessibilityAddTraits(.isHeader)
            Text(Self.sentence)
                .font(.system(size: 20, weight: .regular))
                .foreground(Palette.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            Group {
                if let still {
                    Image(decorative: still, scale: 1).resizable().aspectRatio(1, contentMode: .fit)
                } else {
                    RoundedRectangle(cornerRadius: Tokens.Radius.sheet, style: .continuous).fill(Palette.raised.resolve(scheme))
                        .aspectRatio(1, contentMode: .fit)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: Tokens.Radius.sheet, style: .continuous))
            .accessibilityLabel("A photo with the feature overlay: coloured regions show where different features are active")
            Spacer(minLength: Tokens.Space.m)
            HStack(spacing: Tokens.Space.s) {
                Button("Try sample photos", action: onTrySamples)
                    .font(Tokens.TypeScale.headline)
                    .foreground(Palette.accent)
                    .frame(minHeight: Tokens.Control.minimumTapTarget)
                    .buttonStyle(.plain)
                Spacer(minLength: 0)
                Button(action: onStart) {
                    Text("Start microscope")
                        .font(Tokens.TypeScale.headline)
                        .lineLimit(1)
                        .fixedSize()
                        .foreground(Palette.onAccent)
                        .padding(.horizontal, Tokens.Space.l)
                        .frame(minHeight: Tokens.Control.minimumTapTarget)
                        .background(Capsule().fill(Palette.accent.resolve(scheme)))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
            .padding(.bottom, insets.bottom + Tokens.Space.m)
        }
        .padding(.horizontal, Tokens.Space.l)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Palette.page.resolve(scheme))
    }
}
