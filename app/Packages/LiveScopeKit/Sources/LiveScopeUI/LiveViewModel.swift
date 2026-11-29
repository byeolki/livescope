import CoreGraphics
import Foundation
import LiveScopeCore
import LiveScopeEngine
import LiveScopeRender
import os
#if os(iOS)
import UIKit
#else
import AppKit
#endif

/// S1's state holder (05 section 3): loads the models, drives the camera or sample photos through the engine,
/// and keeps only the latest output.
@Observable
public final class LiveViewModel {
    public private(set) var content: LiveScreenContent
    public private(set) var frame: FrameSurface = .none
    /// The sheet over S1: the browser (S3, which pushes S4) or S4 on its own.
    public var sheet: LiveSheet?

    private static let logger = Logger(subsystem: "me.byeolki.livescope", category: "live")
    private static let hudInterval: Double = 0.5
    /// SwiftUI-visible rail updates at most 10 Hz (05 section 3); the renderer gets every output.
    private static let railInterval: Double = 0.1
    private static let firstLaunchKey = "livescope.modelsPreparedOnce"
    private static let sampleThumbnailPixels = 168

    private let configuration: LaunchConfiguration
    private let renderer: LiveFrameRenderer?
    private let camera = CameraSource()
    private let samples: SamplePhotoSource
    private var models: ModelSet?
    private var engine: FeatureEngine<ModelFrameAnalyser>?
    private var frameLoop: Task<Void, Never>?
    private var statusLoop: Task<Void, Never>?
    private var thermalLoop: Task<Void, Never>?
    private var loadTask: Task<Void, Never>?
    private var lastHUDUpdate: Double = 0
    private var lastRailUpdate: Double = 0
    private var railEmptySince: Double?
    private var presenter: RailPresenter?
    /// The newest analysed frame and its camera buffer; while frozen, the frame under inspection (its `z` stays alive).
    private var latestAnalysis: FrameAnalysis?
    private var latestFrame: CapturedFrame?
    private var level: MatryoshkaLevel { content.level }
    private var wantsCamera = false

    public init(configuration: LaunchConfiguration) {
        self.configuration = configuration
        samples = SamplePhotoSource(photoURLs: configuration.samplePhotoURLs)
        content = LiveScreenContent(phase: .awaitingStart)
        do {
            renderer = try LiveFrameRenderer(colorMap: Tokens.spotlightColorMap, mapPalette: Tokens.mapPaletteRGB)
        } catch {
            Self.logger.error("Metal renderer unavailable: \(error.localizedDescription, privacy: .public)")
            renderer = nil
        }
        if let renderer { frame = .live(renderer) }
        content.samplePhotos = configuration.samplePhotoURLs.compactMap { ImageBuffers.thumbnail(contentsOf: $0, maxPixelSize: Self.sampleThumbnailPixels) }
    }

    // MARK: Lifecycle

    /// Starts model loading at launch (before Start is pressed) and the camera if access was already granted.
    public func start() {
        if let state = configuration.launchState {
            showFixture(state)
            return
        }
        loadModels()
        observeThermalState()
        if CameraSource.authorizationStatus == .authorized { startCamera() }
    }

    /// Scene went to the background: stop the session; it restarts on `resume()`.
    public func suspend() {
        guard configuration.launchState == nil else { return }
        Task { await camera.stop() }
    }

    public func resume() {
        guard configuration.launchState == nil, wantsCamera else { return }
        Task { await camera.start() }
    }

    // MARK: Actions

    public var actions: LiveScreenActions {
        var actions = LiveScreenActions()
        actions.startCamera = { [weak self] in self?.startCamera() }
        actions.trySamplePhotos = { [weak self] in self?.enterSampleMode() }
        actions.useCamera = { [weak self] in self?.startCamera() }
        actions.retry = { [weak self] in self?.loadModels() }
        actions.selectSample = { [weak self] index in self?.selectSample(index) }
        actions.toggleSpotlight = { [weak self] feature in self?.toggleSpotlight(feature) }
        actions.inspect = { [weak self] patch in self?.inspect(patch) }
        actions.resume = { [weak self] in self?.resumeLive() }
        actions.setLevel = { [weak self] level in self?.setLevel(level) }
        actions.openBrowser = { [weak self] in self?.sheet = .browser }
        actions.openFeature = { [weak self] feature in self?.sheet = .detail(feature) }
        return actions
    }

    public func startCamera() {
        wantsCamera = true
        Task {
            if CameraSource.authorizationStatus == .notDetermined {
                guard await CameraSource.requestAccess() else {
                    content.phase = .cameraDenied
                    return
                }
            }
            observeCameraStatus()
            startFrameLoop(source: camera)
            await camera.start()
        }
    }

    private func enterSampleMode() {
        wantsCamera = false
        Task { await camera.stop() }
        content.phase = .sampleMode
        startFrameLoop(source: samples)
        Task { await samples.start() }
    }

    /// Tap on the image (01 F3): the first tap freezes the frame; later taps move the selection on the same frame.
    private func inspect(_ patch: Int) {
        guard let analysis = latestAnalysis, let presenter else { return }
        if content.inspection == nil {
            Task { await engine?.setFrozen(true) }
            Self.freezeFeedback()
        }
        let rows = InspectorRows.make(frame: analysis.frame, patch: patch, level: level, catalog: presenter.catalog, showUnlabelled: false)
        content.inspection = Inspection(
            patch: patch, gridSide: content.gridSide, level: level,
            rows: rows.map { Inspection.Row(row: $0, crops: presenter.images.thumbnails(feature: $0.feature, limit: Inspection.cropsPerRow)) },
            isSample: content.phase == .sampleMode)
    }

    private func resumeLive() {
        content.inspection = nil
        Task { await engine?.setFrozen(false) }
    }

    /// A light impact on freeze is the only haptic in the app (01 section 8).
    private static func freezeFeedback() {
        #if os(iOS)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        #endif
    }

    // MARK: Browser and detail

    /// The loaded catalog for S3/S4; nil while loading or after a load error.
    public var catalog: FeatureCatalog? { presenter?.catalog }
    public var catalogImages: CatalogImages? { presenter?.images }

    /// Why S3 has no catalog (`catalogMissing` uses the S1 `modelError` reason).
    public var catalogMissingReason: String? {
        if case .modelError(let reason) = content.phase { return reason }
        return presenter == nil ? "The feature catalog is still loading." : nil
    }

    /// S4 "Find in camera" (01 F5): close the sheets and Spotlight the feature from its exact column, whether or
    /// not it is in the rail; a frozen frame resumes so the camera shows where it is now.
    public func findInCamera(_ feature: Int) {
        sheet = nil
        content.spotlightFeature = feature
        if content.inspection != nil { resumeLive() } else { redrawOverlay() }
    }

    /// Chip tap: Spotlight that feature; tapping the Spotlight chip again returns to Map (01 F2).
    private func toggleSpotlight(_ feature: Int) {
        content.spotlightFeature = content.spotlightFeature == feature ? nil : feature
        redrawOverlay()
    }

    /// Level control (01 F4): the rail re-fills its reserved slots at once, the inspector re-filters, and the
    /// overlay cross-fades to the new rail.
    private func setLevel(_ newLevel: MatryoshkaLevel) {
        guard newLevel != content.level, var presenter else {
            content.level = newLevel
            return
        }
        content.level = newLevel
        presenter.setLevel(newLevel, at: ProcessInfo.processInfo.systemUptime)
        content.rail = presenter.railItems()
        self.presenter = presenter
        if let inspection = content.inspection { inspect(inspection.patch) }
        redrawOverlay()
    }

    /// Redraws the frame on screen with the current rail and mode, cross-fading the overlay.
    private func redrawOverlay() {
        guard let analysis = latestAnalysis, let frame = latestFrame, let presenter, let models else { return }
        let overlay = presenter.overlay(side: models.contract.grid.side, spotlightFeature: content.spotlightFeature, column: { analysis.column($0) })
        renderer?.render(
            FrameContent(pixelBuffer: frame.pixelBuffer, isMirrored: frame.isMirroredForDisplay, spotlight: overlay.spotlight, map: overlay.map),
            crossFadeDuration: LevelMotion.overlayDuration(reduceMotion: Self.isReduceMotionEnabled))
    }

    private static var isReduceMotionEnabled: Bool {
        #if os(iOS)
        UIAccessibility.isReduceMotionEnabled
        #else
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        #endif
    }

    private func selectSample(_ index: Int) {
        content.selectedSample = index
        samples.select(index)
    }

    // MARK: Models

    private func loadModels() {
        loadTask?.cancel()
        let isFirstLaunch = !UserDefaults.standard.bool(forKey: Self.firstLaunchKey)
        if models == nil { content.phase = .loadingModel(step: .visionModel, isFirstLaunch: isFirstLaunch) }
        let urls = configuration.modelURLs
        loadTask = Task {
            do {
                let loaded = try await ModelSet.load(from: urls) { step in
                    Task { @MainActor in self.showLoading(step: step, isFirstLaunch: isFirstLaunch) }
                }
                UserDefaults.standard.set(true, forKey: Self.firstLaunchKey)
                models = loaded
                engine = FeatureEngine(analyser: try ModelFrameAnalyser(models: loaded))
                presenter = RailPresenter(bundle: loaded.catalogBundle, layout: loaded.contract.layout)
                content.gridSide = loaded.contract.grid.side
                content.isInterimCatalog = loaded.catalog.interim
                if case .loadingModel = content.phase { content.phase = wantsCamera ? .live : .awaitingStart }
                if case .modelError = content.phase { content.phase = wantsCamera ? .live : .awaitingStart }
            } catch {
                Self.logger.error("model load failed: \(String(describing: error), privacy: .public)")
                content.phase = .modelError(reason: String(describing: error))
            }
        }
    }

    private func showLoading(step: ModelSet.Step, isFirstLaunch: Bool) {
        guard models == nil, case .loadingModel = content.phase else { return }
        content.phase = .loadingModel(step: step, isFirstLaunch: isFirstLaunch)
    }

    // MARK: Frames

    private func startFrameLoop(source: some CaptureSource) {
        frameLoop?.cancel()
        let frames = source.frames
        frameLoop = Task { [weak self] in
            for await frame in frames {
                guard let self, !Task.isCancelled else { break }
                await self.handle(frame)
            }
        }
    }

    private func handle(_ captured: CapturedFrame) async {
        guard let engine, let models else {
            renderer?.render(FrameContent(pixelBuffer: captured.pixelBuffer, isMirrored: captured.isMirroredForDisplay))
            return
        }
        guard let output = await engine.process(captured), var presenter, content.inspection == nil else { return }
        let analysis = output.analysis
        latestAnalysis = analysis
        latestFrame = output.frame
        content.isMirrored = output.frame.isMirroredForDisplay
        let overlay = presenter.update(
            frame: analysis.frame, side: models.contract.grid.side, at: output.frame.timestamp,
            spotlightFeature: content.spotlightFeature, column: { analysis.column($0) })
        renderer?.render(FrameContent(
            pixelBuffer: output.frame.pixelBuffer, isMirrored: output.frame.isMirroredForDisplay,
            spotlight: overlay.spotlight, map: overlay.map))
        if content.phase != .sampleMode, content.phase != .live { content.phase = .live }
        updateRail(&presenter)
        self.presenter = presenter
        updateHUD(output.statistics)
    }

    private func updateRail(_ presenter: inout RailPresenter) {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastRailUpdate >= Self.railInterval else { return }
        lastRailUpdate = now
        let items = presenter.railItems()
        if content.rail != items { content.rail = items }
        updateNothingStandsOut(isRailEmpty: items.allSatisfy { $0 == nil }, at: now)
        if configuration.showsDebugCounters {
            content.counters = StabilityCounters(
                meanRawJaccard: presenter.stabilizer.meanRawJaccard, recentRailChanges: presenter.stabilizer.recentRailChanges)
        }
    }

    /// S1 `noFeatures`: the line appears once the rail has been empty for over a second.
    private func updateNothingStandsOut(isRailEmpty: Bool, at now: Double) {
        guard isRailEmpty else {
            railEmptySince = nil
            if content.isNothingStandingOut { content.isNothingStandingOut = false }
            return
        }
        let since = railEmptySince ?? now
        railEmptySince = since
        let isShown = now - since > NoFeaturesNotice.delay
        if content.isNothingStandingOut != isShown { content.isNothingStandingOut = isShown }
    }

    private func updateHUD(_ statistics: EngineStatistics) {
        guard configuration.showsHUD else { return }
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastHUDUpdate >= Self.hudInterval || content.statistics == nil else { return }
        lastHUDUpdate = now
        content.statistics = statistics
    }

    // MARK: Status

    private func observeCameraStatus() {
        guard statusLoop == nil else { return }
        let updates = camera.statusUpdates
        statusLoop = Task { [weak self] in
            for await status in updates {
                guard let self else { break }
                self.apply(status)
            }
        }
    }

    private func apply(_ status: CaptureStatus) {
        guard content.phase != .sampleMode else { return }
        switch status {
        case .denied: content.phase = .cameraDenied
        case .unavailable(let reason): content.phase = .cameraUnavailable(reason: reason)
        case .running: if models != nil { content.phase = .live }
        case .idle: break
        }
    }

    private func observeThermalState() {
        thermalLoop = Task { [weak self] in
            for await level in ThermalMonitor.levels() {
                guard let self else { break }
                await self.engine?.setThermal(level)
                self.content.thermalNotice = switch ThermalPolicy.rate(for: level) {
                case .everyFrame: nil
                case .everySecondFrame: .reduced
                case .paused: .paused
                }
            }
        }
    }

    // MARK: Fixture states

    /// `-livescopeState`: shows a state with the recorded fixture frame and analysis, no models or camera.
    private func showFixture(_ state: ScreenState) {
        let fixture = FixtureContent.load(
            analysisURL: configuration.fixtureAnalysisURL, photoURL: configuration.samplePhotoURLs.first,
            catalogDirectory: configuration.fixtureCatalogDirectory)
        content = fixture?.content(for: state, samplePhotos: content.samplePhotos, showsHUD: configuration.showsHUD)
            ?? FixtureContent.content(for: state, samplePhotos: content.samplePhotos, rail: content.rail, showsHUD: configuration.showsHUD)
        guard let fixture, state != .liveCameraDenied, state != .liveCameraUnavailable, state != .liveModelError else { return }
        let showsMap = state != .liveLoadingModel && state != .liveNoFeatures
        renderer?.render(FrameContent(pixelBuffer: fixture.frame.pixelBuffer, map: showsMap ? fixture.map : nil))
    }
}
