import Foundation
import LiveScopeCore
import LiveScopeEngine

/// What the app target hands the shared UI: model URLs from its bundle, sample photos, fixtures and debug options.
public struct LaunchConfiguration: Sendable {
    public var modelURLs: ModelURLs
    public var samplePhotoURLs: [URL]
    /// Credits of the bundled sample photos (About); empty when none are bundled.
    public var samplePhotoCredits: [SamplePhotoCredit] = []
    /// The recorded fixture analysis that `-livescopeState` screens show.
    public var fixtureAnalysisURL: URL?
    /// The catalog the fixture analysis was recorded with (the stub's), bundled apart from the app's catalog.
    public var fixtureCatalogDirectory: URL?
    public var showsHUD: Bool
    /// Debug builds: SC7/SC8 counters under the HUD (05 section 5.5).
    public var showsDebugCounters = false
    /// From `-livescopeState <state>`: open this state directly with fixture data (05 section 4).
    public var launchState: ScreenState?
    /// From `-livescopeScenario <steps>` (debug captures): drive real models on a sample photo to a screen.
    public var scenario: CaptureScenario?
    /// From `-livescopeFault <name>` (debug QA): a missing resource, so error screens run for real.
    public var fault: LaunchFault?
    /// From `-livescopeResetSettings` (UI tests): start as a first launch, with default settings and the intro.
    public var resetsSettings = false
    /// From `-livescopeDemo` (demo footage): default settings with the debug HUD off.
    public var isDemoFootage = false
    /// From `-livescopeReplay <fps>` (QA and performance runs): the sample photos replayed as a live camera feed.
    public var replayFramesPerSecond: Double?
    /// From `-livescopeTour <seconds>` (performance runs): the app walks itself through every screen, one step per
    /// interval, so a run covers levels, inspector, S5 frozen and live, browser and detail without UI automation.
    public var tourStepSeconds: Double?

    public init(
        modelURLs: ModelURLs, samplePhotoURLs: [URL], fixtureAnalysisURL: URL?, fixtureCatalogDirectory: URL?, showsHUD: Bool,
        launchState: ScreenState?, scenario: CaptureScenario? = nil
    ) {
        self.scenario = scenario
        self.modelURLs = modelURLs
        self.samplePhotoURLs = samplePhotoURLs
        self.fixtureAnalysisURL = fixtureAnalysisURL
        self.fixtureCatalogDirectory = fixtureCatalogDirectory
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
        var configuration = LaunchConfiguration(
            modelURLs: ModelURLs(bundleResources: resources), samplePhotoURLs: photos.isEmpty ? [fixtureFrame] : photos,
            fixtureAnalysisURL: resources.appending(path: "frame-analysis.json"),
            fixtureCatalogDirectory: resources.appending(path: "StubCatalog"), showsHUD: showsHUD,
            launchState: launchState(from: arguments), scenario: CaptureScenario(arguments: arguments))
        if !photos.isEmpty { configuration.samplePhotoCredits = SamplePhotoCredit.load(from: resources.appending(path: "SamplePhotos")) }
        configuration.fault = LaunchFault(arguments: arguments)
        configuration.isDemoFootage = arguments.contains("-livescopeDemo")
        if let index = arguments.firstIndex(of: "-livescopeReplay"), arguments.indices.contains(index + 1),
           let fps = Double(arguments[index + 1]), fps > 0 {
            configuration.replayFramesPerSecond = fps
        }
        if let index = arguments.firstIndex(of: "-livescopeTour"), arguments.indices.contains(index + 1),
           let seconds = Double(arguments[index + 1]), seconds > 0 {
            configuration.tourStepSeconds = seconds
        }
        configuration.resetsSettings = arguments.contains("-livescopeResetSettings") || configuration.isDemoFootage
        let missing = resources.appending(path: "missing-for-qa")
        switch configuration.fault {
        case .modelMissing: configuration.modelURLs.encoder = missing
        case .catalogMissing: configuration.modelURLs.catalogDirectory = missing
        case .decoderMissing, nil: break
        }
        return configuration
    }
}

/// The S1 `modelError` reason in words.
enum ModelLoadFailure {
    /// Names what the bundle lacks when a model or the catalog is missing (the raw Core ML error is a long file
    /// path); otherwise the error's own description, such as a contract mismatch.
    static func reason(for error: any Error, urls: ModelURLs) -> String {
        let parts = [("vision model", urls.encoder), ("feature model", urls.topk), ("readout model", urls.tail), ("feature catalog", urls.catalogDirectory)]
        let missing = parts.filter { !FileManager.default.fileExists(atPath: $0.1.path) }.map(\.0)
        if !missing.isEmpty {
            return "This build of LiveScope is missing its \(missing.joined(separator: " and ")). Reinstall the app."
        }
        return (error as? LocalizedError)?.errorDescription ?? String(describing: error)
    }
}
