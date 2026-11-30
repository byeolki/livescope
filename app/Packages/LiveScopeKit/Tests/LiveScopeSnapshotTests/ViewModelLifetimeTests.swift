import Foundation
import LiveScopeEngine
@testable import LiveScopeUI
import Testing

/// SwiftUI may build `RootView` (and so a `LiveViewModel`) more than once and keep only the first; the others must
/// be freed, not live on holding a Metal renderer and observers.
struct ViewModelLifetimeTests {
    @Test func `a view model that is never started is freed when dropped`() {
        let missing = FileManager.default.temporaryDirectory.appending(path: "no-models")
        let configuration = LaunchConfiguration(
            modelURLs: ModelURLs(bundleResources: missing), samplePhotoURLs: [], fixtureAnalysisURL: nil, fixtureCatalogDirectory: nil,
            showsHUD: false, launchState: nil)
        weak var weakModel: LiveViewModel?
        do {
            let model = LiveViewModel(configuration: configuration)
            weakModel = model
        }
        #expect(weakModel == nil)
    }
}
