import CoreGraphics
import LiveScopeCore
import LiveScopeUI
import SwiftUI
import Testing

/// w2-app T3 acceptance: the rail with 0, 3 and 5 features and long labels, light and dark.
@MainActor
struct RailSnapshotTests {
    static let size = CGSize(width: 402, height: Tokens.Rail.chipHeight * CGFloat(Tokens.Rail.chipCount) + 2 * Tokens.Space.s)

    enum Case: String, CaseIterable {
        case empty = "Rail-0"
        case three = "Rail-3"
        case five = "Rail-5-longLabels"
    }

    static func slots(_ railCase: Case, scene: FixtureScene) -> [RailItem?] {
        let labelled = scene.catalog.features.filter(\.labelShown).map(\.id)
        let thumbnail = { (id: Int) in scene.catalog.features[id].thumbs.first.flatMap(scene.thumbnail) }
        switch railCase {
        case .empty:
            return Array(repeating: nil, count: 5)
        case .three:
            return [
                RailItem(feature: labelled[0], name: "dog fur", strength: 1, thumbnail: thumbnail(labelled[0])),
                nil,
                RailItem(feature: labelled[1], name: "Feature #1312", strength: 0.55, thumbnail: thumbnail(labelled[1])),
                RailItem(feature: 4021, name: "Feature #4021", strength: 0.2, thumbnail: nil),
                nil,
            ]
        case .five:
            let names = [
                "striped fabric on a sofa cushion", "wet asphalt reflections", "a", "dog ear fur with backlit edges", "grass",
            ]
            return names.enumerated().map { index, name in
                RailItem(feature: labelled[index], name: name, strength: 1 - Double(index) * 0.2, thumbnail: thumbnail(labelled[index]))
            }
        }
    }

    @Test(arguments: Case.allCases)
    func `rail matches its reference in light and dark`(railCase: Case) throws {
        let scene = try FixtureScene()
        let slots = Self.slots(railCase, scene: scene)
        let spotlight = railCase == .three ? slots[2]?.feature : nil
        for scheme in [ColorScheme.light, .dark] {
            let view = RailView(slots: slots, spotlightFeature: spotlight)
                .padding(Tokens.Space.s)
                .background(Palette.surface.resolve(scheme))
            let image = try Snapshot.render(view, size: Self.size, scheme: scheme, scale: 2)
            #if os(iOS)
            try Snapshot.assertMatches(image, named: "\(railCase.rawValue)-\(scheme == .dark ? "dark" : "light").png")
            #else
            #expect(image.width == Int(Self.size.width * 2))
            #endif
        }
    }

    @Test func `labels longer than 28 characters are cut with an ellipsis`() {
        let long = "striped fabric on a sofa cushion"
        #expect(long.count > Tokens.Rail.maxLabelCharacters)
        let shown = RailView.displayedLabel(long)
        #expect(shown.count == Tokens.Rail.maxLabelCharacters && shown.hasSuffix("…"))
        #expect(RailView.displayedLabel("grass") == "grass")
    }
}
