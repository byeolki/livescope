import Foundation
import LiveScopeCore
import LiveScopeEngine

/// What the app target hands the shared UI: model URLs from its bundle, sample photos, fixtures and debug options.
public struct LaunchConfiguration: Sendable {
    public var modelURLs: ModelURLs
    public var samplePhotoURLs: [URL]
    /// The recorded fixture analysis that `-livescopeState` screens show.
    public var fixtureAnalysisURL: URL?
    public var showsHUD: Bool
    /// From `-livescopeState <state>`: open this state directly with fixture data (05 section 4).
    public var launchState: ScreenState?

    public init(modelURLs: ModelURLs, samplePhotoURLs: [URL], fixtureAnalysisURL: URL?, showsHUD: Bool, launchState: ScreenState?) {
        self.modelURLs = modelURLs
        self.samplePhotoURLs = samplePhotoURLs
        self.fixtureAnalysisURL = fixtureAnalysisURL
        self.showsHUD = showsHUD
        self.launchState = launchState
    }

    /// Reads `-livescopeState <value>` from process arguments.
    public static func launchState(from arguments: [String]) -> ScreenState? {
        guard let index = arguments.firstIndex(of: "-livescopeState"), arguments.indices.contains(index + 1) else { return nil }
        return ScreenState(launchArgument: arguments[index + 1])
    }

    /// The standard app-bundle layout: compiled models and `FeatureCatalog/` in resources, the fixture frame and
    /// its analysis beside them, and the owner's photos in `SamplePhotos/` once they exist (until then the
    /// fixture frame is the only sample photo).
    public static func bundle(_ bundle: Bundle, arguments: [String], showsHUD: Bool) -> LaunchConfiguration {
        let resources = bundle.resourceURL ?? bundle.bundleURL
        let fixtureFrame = resources.appending(path: "frame.jpg")
        let photos = (try? FileManager.default.contentsOfDirectory(at: resources.appending(path: "SamplePhotos"), includingPropertiesForKeys: nil))?
            .filter { ["jpg", "jpeg", "png", "heic"].contains($0.pathExtension.lowercased()) }
            .sorted { $0.lastPathComponent < $1.lastPathComponent } ?? []
        return LaunchConfiguration(
            modelURLs: ModelURLs(bundleResources: resources), samplePhotoURLs: photos.isEmpty ? [fixtureFrame] : photos,
            fixtureAnalysisURL: resources.appending(path: "frame-analysis.json"), showsHUD: showsHUD,
            launchState: launchState(from: arguments))
    }
}
