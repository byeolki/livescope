import CoreGraphics
import SwiftUI

/// S0 Intro (01 section 7): wordmark, one sentence, a still of the overlay, "Start microscope" and a quiet
/// "Try sample photos". No permission prompt before Start is pressed. Always dark, like the capture screen.
public struct IntroView: View {
    public static let sentence = "See the features a vision model uses, live, on your phone."

    let still: CGImage?
    var onStart: () -> Void = {}
    var onTrySamples: () -> Void = {}
    var insets = EdgeInsets()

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
                    Rectangle().fill(Palette.raised.dark).aspectRatio(1, contentMode: .fit)
                }
            }
            .overlay {
                CornerBrackets(inset: Tokens.Instrument.bracketInset, length: Tokens.Instrument.bracketLength)
                    .stroke(Palette.instrumentMark, style: StrokeStyle(lineWidth: Tokens.Instrument.bracketWidth, lineCap: .square))
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("A photo with the feature overlay: coloured dots show where different features are active")
            Spacer(minLength: Tokens.Space.m)
            ActionRow {
                QuietButton(title: "Try sample photos", action: onTrySamples)
            } primary: {
                PrimaryButton(title: "Start microscope", action: onStart)
            }
            .padding(.bottom, insets.bottom + Tokens.Space.m)
        }
        .padding(.horizontal, Tokens.Space.l)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Palette.page.dark)
        // S0 opens onto the always-dark capture screen, so it shares its appearance.
        .environment(\.colorScheme, .dark)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }
}
