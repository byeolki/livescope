import CoreGraphics
import Foundation
import LiveScopeCore
import LiveScopeEngine
import LiveScopeRender

/// Fixture data for `-livescopeState` screens and snapshots: the stub frame and its recorded analysis.
public struct FixtureContent {
    public let frame: CapturedFrame
    public let analysis: RecordedAnalysis
    public let spotlight: SpotlightOverlay?
    public let spotlightName: String

    /// The catalog `scale` is not in the fixture, so the overlay is normalised by the column's own maximum.
    public static func load(analysisURL: URL?, photoURL: URL?) -> FixtureContent? {
        guard let analysisURL, let photoURL,
              let data = try? Data(contentsOf: analysisURL),
              let analysis = try? JSONDecoder().decode(RecordedAnalysis.self, from: data),
              let buffer = try? ImageBuffers.pixelBuffer(contentsOf: photoURL)
        else { return nil }
        let column = analysis.column(analysis.spotlightFeature)
        let spotlight = column.flatMap { column in
            column.maximum > 0 ? SpotlightOverlay(column: column, scale: column.maximum, side: analysis.grid.side) : nil
        }
        return FixtureContent(
            frame: CapturedFrame(pixelBuffer: buffer, timestamp: 0, isMirroredForDisplay: false), analysis: analysis,
            spotlight: spotlight, spotlightName: "Feature #\(analysis.spotlightFeature)")
    }

    /// Example HUD numbers for fixture screens (Mac proxy from the w1 benchmark).
    public static let sampleStatistics = EngineStatistics(framesPerSecond: 30, modelP50: 4.7, modelP95: 9.1, thermal: .nominal)

    /// Screen content for each w1 S1 state, with the exact copy of 01 section 7.
    public static func content(for state: ScreenState, samplePhotos: [CGImage], spotlightName: String?, showsHUD: Bool) -> LiveScreenContent {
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
            return LiveScreenContent(phase: .sampleMode, statistics: hud, spotlightName: spotlightName, samplePhotos: samplePhotos)
        default:
            return LiveScreenContent(phase: .live, statistics: hud, spotlightName: spotlightName)
        }
    }
}
