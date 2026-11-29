import LiveScopeCore
import SwiftUI

/// The 3-step Matryoshka level control (01 F4) in a capsule over the camera.
public struct LevelControl: View {
    let level: MatryoshkaLevel
    var onSelect: (MatryoshkaLevel) -> Void = { _ in }

    public init(level: MatryoshkaLevel, onSelect: @escaping (MatryoshkaLevel) -> Void = { _ in }) {
        self.level = level
        self.onSelect = onSelect
    }

    public var body: some View {
        HStack(spacing: 0) {
            ForEach(MatryoshkaLevel.allCases, id: \.self) { item in
                Button { onSelect(item) } label: {
                    Text(item.title)
                        .font(Tokens.TypeScale.label)
                        .foregroundStyle(item == level ? Color.black : Palette.overCameraText)
                        .padding(.horizontal, Tokens.Space.s)
                        .frame(minWidth: Tokens.Control.minimumTapTarget, minHeight: Tokens.Control.capsuleHeight - 6)
                        .background(Capsule().fill(item == level ? Color.white : .clear))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(item.title) level")
                .accessibilityAddTraits(item == level ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Capsule().fill(Palette.overCamera))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Feature level")
    }
}

/// Motion for level and mode changes (01 sections 4 F4 and 8).
public enum LevelMotion {
    /// Overlay cross-fade on a level or Spotlight/Map change.
    public static let overlayCrossFade = 0.2
    /// Every motion becomes an opacity fade of this length under Reduce Motion.
    public static let reducedMotionFade = 0.15
    /// Rail chip insert/remove: critically damped, no bounce (the change is not momentum-driven).
    public static let chipSpring = Animation.spring(duration: 0.25, bounce: 0)

    public static func overlayDuration(reduceMotion: Bool) -> Double {
        reduceMotion ? reducedMotionFade : overlayCrossFade
    }

    public static func chipAnimation(reduceMotion: Bool) -> Animation {
        reduceMotion ? .easeOut(duration: reducedMotionFade) : chipSpring
    }
}
