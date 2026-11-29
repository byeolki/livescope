import LiveScopeCore
import SwiftUI

/// The 3-step Matryoshka level control (01 F4) as an instrument scale over the camera: ticks, the level names
/// in mono small caps, each level's dictionary size under it, and an accent index line on the selected stop.
/// Tapping or dragging snaps to the nearest stop; VoiceOver adjusts it like a slider.
public struct LevelControl: View {
    let level: MatryoshkaLevel
    var onSelect: (MatryoshkaLevel) -> Void = { _ in }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(level: MatryoshkaLevel, onSelect: @escaping (MatryoshkaLevel) -> Void = { _ in }) {
        self.level = level
        self.onSelect = onSelect
    }

    private static let levels = MatryoshkaLevel.allCases
    private static let stop = Tokens.Instrument.scaleStop
    private static var width: CGFloat { stop * CGFloat(levels.count) }

    public var body: some View {
        VStack(spacing: 3) {
            ticks
            HStack(spacing: 0) {
                ForEach(Self.levels, id: \.self) { item in
                    VStack(spacing: 1) {
                        Text(item.title.uppercased())
                            .font(Tokens.TypeScale.groupHeader)
                            .tracking(Tokens.TypeScale.monoTracking)
                        Text(item.dictionarySize)
                            .font(Tokens.TypeScale.numeric)
                    }
                    .foregroundStyle(item == level ? Palette.accent.dark : Palette.glassSecondaryText)
                    .frame(width: Self.stop)
                }
            }
        }
        .frame(width: Self.width)
        .padding(.horizontal, Tokens.Space.xxs)
        .padding(.vertical, Tokens.Space.xxs + 1)
        .frame(minHeight: Tokens.Control.minimumTapTarget)
        .glassPanel()
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0).onEnded { value in snap(to: value.location.x - Tokens.Space.xxs) })
        #if os(iOS)
        .sensoryFeedback(.selection, trigger: level)
        #endif
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Feature level")
        .accessibilityIdentifier("levelControl")
        .accessibilityShowsLargeContentViewer {
            Text("\(level.title) · \(level.dictionarySize)")
        }
        .accessibilityValue("\(level.title), \(level.dictionaryCount) features")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: step(by: 1)
            case .decrement: step(by: -1)
            @unknown default: break
            }
        }
    }

    /// Minor ticks every quarter stop, a taller tick at each stop, and the accent index line on the selected one.
    private var ticks: some View {
        let index = Self.levels.firstIndex(of: level) ?? 0
        return ZStack(alignment: .topLeading) {
            Canvas { context, size in
                let minorCount = Self.levels.count * 4
                for tick in 0...minorCount {
                    let x = CGFloat(tick) * size.width / CGFloat(minorCount)
                    let isMajor = (tick - 2) % 4 == 0
                    let height = isMajor ? Tokens.Instrument.majorTick : Tokens.Instrument.minorTick
                    context.fill(Path(CGRect(x: x - 0.5, y: size.height - height, width: 1, height: height)),
                                 with: .color(isMajor ? Palette.glassText : Palette.glassSecondaryText.opacity(0.6)))
                }
            }
            Rectangle()
                .fill(Palette.accent.dark)
                .frame(width: Tokens.Instrument.bracketWidth, height: Tokens.Instrument.majorTick + 4)
                .offset(x: Self.stop * (CGFloat(index) + 0.5) - Tokens.Instrument.bracketWidth / 2)
                .animation(reduceMotion ? nil : LevelMotion.chipSpring, value: level)
        }
        .frame(width: Self.width, height: Tokens.Instrument.majorTick + 4)
    }

    private func snap(to x: CGFloat) {
        let index = min(max(Int(x / Self.stop), 0), Self.levels.count - 1)
        if Self.levels[index] != level { onSelect(Self.levels[index]) }
    }

    private func step(by offset: Int) {
        let index = (Self.levels.firstIndex(of: level) ?? 0) + offset
        guard Self.levels.indices.contains(index) else { return }
        onSelect(Self.levels[index])
    }
}

extension MatryoshkaLevel {
    /// The level's dictionary size as the scale prints it: contract 2's nested groups end at 512, 2,048 and
    /// 8,192 features.
    var dictionaryCount: Int {
        switch self {
        case .coarse: 512
        case .mid: 2048
        case .fine: 8192
        }
    }

    var dictionarySize: String { dictionaryCount < 1024 ? "\(dictionaryCount)" : "\(dictionaryCount / 1024)K" }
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
