import CoreGraphics
import Foundation
import LiveScopeCore
import LiveScopeEngine
import LiveScopeRender

/// Fixture data for `-livescopeState` screens and snapshots: the stub frame, its recorded analysis, and the rail
/// and Map the real presenter derives from them.
public struct FixtureContent {
    public let frame: CapturedFrame
    public let analysis: RecordedAnalysis
    public let rail: [RailItem?]
    public let map: MapOverlay?

    /// - Parameter catalogDirectory: a catalog whose `saeId` matches the recorded analysis.
    public static func load(analysisURL: URL?, photoURL: URL?, catalogDirectory: URL?) -> FixtureContent? {
        guard let analysisURL, let photoURL, let catalogDirectory,
              let data = try? Data(contentsOf: analysisURL),
              let analysis = try? JSONDecoder().decode(RecordedAnalysis.self, from: data),
              let bundle = try? CatalogBundle.load(from: catalogDirectory),
              bundle.catalog.saeID == analysis.saeID,
              let buffer = try? ImageBuffers.pixelBuffer(contentsOf: photoURL),
              let featureFrame = try? analysis.featureFrame()
        else { return nil }
        // Off: the rail is the raw ranking of this one frame, exactly what a still shows.
        var presenter = RailPresenter(bundle: bundle, layout: featureFrame.layout, parameters: .off)
        let overlay = presenter.update(frame: featureFrame, side: analysis.grid.side, at: 0, spotlightFeature: nil, column: analysis.column)
        return FixtureContent(
            frame: CapturedFrame(pixelBuffer: buffer, timestamp: 0, isMirroredForDisplay: false), analysis: analysis,
            rail: presenter.railItems(), map: overlay.map)
    }

    /// Example HUD numbers for fixture screens (Mac proxy from the w1 benchmark).
    public static let sampleStatistics = EngineStatistics(framesPerSecond: 30, modelP50: 4.7, modelP95: 9.1, thermal: .nominal)

    /// Screen content for each w1 S1 state, with the exact copy of 01 section 7.
    public static func content(for state: ScreenState, samplePhotos: [CGImage], rail: [RailItem?], showsHUD: Bool) -> LiveScreenContent {
        let hud = showsHUD ? sampleStatistics : nil
        switch state {
        case .liveLoadingModel:
            return LiveScreenContent(phase: .loadingModel(step: .visionModel, isFirstLaunch: true))
        case .liveCameraDenied:
            return LiveScreenContent(phase: .cameraDenied)
        case .liveCameraUnavailable:
            return LiveScreenContent(phase: .cameraUnavailable(reason: "Another app is using the camera."))
        case .liveModelError:
            return LiveScreenContent(phase: .modelError(reason: ContractError.catalogMismatch(catalog: "3f2a77d01b9c", model: "4d22b7d5c7b5").description))
        case .liveSampleMode:
            return LiveScreenContent(phase: .sampleMode, statistics: hud, rail: rail, samplePhotos: samplePhotos)
        default:
            return LiveScreenContent(phase: .live, statistics: hud, rail: rail)
        }
    }
}
