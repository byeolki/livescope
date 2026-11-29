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
    /// Rail and Map at Fine; `railAndMap(at:)` recomputes them for another level.
    public let rail: [RailItem?]
    public let map: MapOverlay?
    public let featureFrame: FeatureFrame
    public let catalog: FeatureCatalog
    let images: CatalogImages
    let catalogDirectory: URL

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
            rail: presenter.railItems(), map: overlay.map, featureFrame: featureFrame, catalog: bundle.catalog, images: presenter.images,
            catalogDirectory: catalogDirectory)
    }

    /// Rail and Map of the fixture frame at `level`, from the real presenter with the Off preset.
    public func railAndMap(at level: MatryoshkaLevel) -> (rail: [RailItem?], map: MapOverlay?) {
        guard let bundle = try? CatalogBundle.load(from: catalogDirectory) else { return (rail, map) }
        var presenter = RailPresenter(bundle: bundle, layout: featureFrame.layout, parameters: .off)
        presenter.setLevel(level, at: 0)
        let overlay = presenter.update(frame: featureFrame, side: analysis.grid.side, at: 0, spotlightFeature: nil, column: analysis.column)
        return (presenter.railItems(), overlay.map)
    }

    /// The inspector for `patch` at `level`, as S2 shows it.
    public func inspection(patch: Int, level: MatryoshkaLevel, isSample: Bool) -> Inspection {
        let rows = InspectorRows.make(frame: featureFrame, patch: patch, level: level, catalog: catalog, showUnlabelled: false)
        return Inspection(
            patch: patch, gridSide: analysis.grid.side, level: level,
            rows: rows.map {
                Inspection.Row(row: $0, crops: images.thumbnails(feature: $0.feature, limit: Inspection.cropsPerRow), firing: firing(of: $0.feature))
            },
            isSample: isSample)
    }

    private func rowCount(_ patch: Int, level: MatryoshkaLevel) -> Int {
        InspectorRows.make(frame: featureFrame, patch: patch, level: level, catalog: catalog, showUnlabelled: false).count
    }

    /// The patch with the most rows at Fine: the S2 `default` fixture.
    public var busiestPatch: Int {
        (0..<featureFrame.patchCount).max { rowCount($0, level: .fine) < rowCount($1, level: .fine) } ?? 0
    }

    /// A patch with no rows at Mid (the "Try Fine." copy), else any patch with no rows at Fine: the S2 `empty` fixture.
    public var emptyPatch: (patch: Int, level: MatryoshkaLevel)? {
        if let patch = (0..<featureFrame.patchCount).first(where: { rowCount($0, level: .mid) == 0 }) { return (patch, .mid) }
        return (0..<featureFrame.patchCount).first(where: { rowCount($0, level: .fine) == 0 }).map { ($0, .fine) }
    }

    /// Screen content for any state this fixture can show: the S1 states with the exact copy of 01 section 7,
    /// and S1 `frozen` / S2 states with the inspector open.
    public func content(for state: ScreenState, samplePhotos: [CGImage], showsHUD: Bool, level: MatryoshkaLevel = .fine) -> LiveScreenContent {
        let levelRail = level == .fine ? rail : railAndMap(at: level).rail
        var content = Self.content(for: state, samplePhotos: samplePhotos, rail: levelRail, showsHUD: showsHUD)
        content.gridSide = analysis.grid.side
        content.level = level
        switch state {
        case .liveFrozen, .inspectorDefault:
            content.inspection = inspection(patch: busiestPatch, level: .fine, isSample: false)
        case .inspectorFrozenSample:
            content.phase = .sampleMode
            content.samplePhotos = samplePhotos
            content.inspection = inspection(patch: busiestPatch, level: .fine, isSample: true)
        case .inspectorEmpty:
            if let empty = emptyPatch { content.inspection = inspection(patch: empty.patch, level: empty.level, isSample: false) }
        case .liveNoFeatures:
            content.rail = Array(repeating: nil, count: FeatureStabilizer.railCount)
            content.isNothingStandingOut = true
        case .liveThermalReduced:
            content.thermalNotice = .reduced
            content.statistics = content.statistics.map { EngineStatistics(framesPerSecond: 15, modelP50: $0.modelP50, modelP95: $0.modelP95, thermal: .serious) }
        case .liveThermalPaused:
            content.thermalNotice = .paused
            content.statistics = content.statistics.map { EngineStatistics(framesPerSecond: 0, modelP50: $0.modelP50, modelP95: $0.modelP95, thermal: .critical) }
        default:
            break
        }
        return content
    }

    /// The fixture frame's real readout from the layer-11 models (T1 acceptance run, 2026-11-29), for S5 screens.
    public static let sampleReadout = (
        classes: ["digital clock", "envelope", "cash machine"],
        rows: [[Float(0.279), 0.129, 0.067], [0.287, 0.123, 0.074], [0.253, 0.143, 0.066]])

    /// S5 content for the fixture's strongest labelled feature in each S5 state.
    public func causalContent(for state: ScreenState) -> CausalContent? {
        guard let feature = catalog.features.first(where: { $0.labelShown && analysis.column($0.id) != nil })?.id else { return nil }
        let name = catalog.features[feature].displayName(isInterim: catalog.interim)
        let readout: CausalContent.Readout = switch state {
        case .causalComputing: .computing
        case .causalInactive: .inactive(crops: images.thumbnails(feature: feature, limit: CausalContent.inactiveCropLimit))
        case .causalTailError: .tailError(reason: CausalEngine.Failure.noLogits.description)
        default: .ready(classes: Self.sampleReadout.classes, rows: Self.sampleReadout.rows)
        }
        return CausalContent(
            feature: feature, featureName: name, mode: state == .causalLive ? .live : .frozen, control: .matched(1648), readout: readout,
            firing: state == .causalInactive ? [] : firing(of: feature), gridSide: analysis.grid.side)
    }

    /// Where `feature` fires on the fixture frame, per patch 0...1 of its catalog scale.
    public func firing(of feature: Int) -> [Float] {
        featureFrame.firing(of: feature, scale: Float(catalog.features[feature].scale))
    }

    /// The Spotlight callout of `feature` on the fixture frame.
    public func callout(for feature: Int) -> SpotlightCallout? {
        SpotlightCallout(spotlight: spotlight(for: feature), label: catalog.features[feature].displayName(isInterim: catalog.interim))
    }

    /// The exact Spotlight of `feature` on the fixture frame.
    public func spotlight(for feature: Int) -> SpotlightOverlay? {
        analysis.column(feature).map { SpotlightOverlay(column: $0, scale: Float(catalog.features[feature].scale), side: analysis.grid.side) }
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
