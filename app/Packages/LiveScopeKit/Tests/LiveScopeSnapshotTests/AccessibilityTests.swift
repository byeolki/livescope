import LiveScopeCore
@testable import LiveScopeUI
import Testing

/// w3-app T5: the VoiceOver strings 01 section 8 fixes.
@MainActor
struct AccessibilityTests {
    @Test func `rail chips read as feature, label and strength`() {
        let item = RailItem(feature: 7, name: "dog nose", strength: 0.426, thumbnail: nil)
        #expect(RailChip.accessibilityText(for: item) == "Feature, dog nose, strength 43 percent")
    }

    @Test func `the full label is read even when the chip truncates it`() {
        let item = RailItem(feature: 7, name: "striped fabric on a sofa cushion", strength: 1, thumbnail: nil)
        #expect(RailChip.accessibilityText(for: item).contains("striped fabric on a sofa cushion"))
        #expect(RailView.displayedLabel(item.name).hasSuffix("…"))
    }
}
