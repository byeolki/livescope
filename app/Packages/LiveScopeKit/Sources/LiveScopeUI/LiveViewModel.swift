import CoreGraphics
import Foundation
import LiveScopeCore
import LiveScopeEngine
import LiveScopeRender
import os

/// S1's state holder (05 section 3): loads the models, drives the camera or sample photos through the engine,
/// and keeps only the latest output.
@Observable
public final class LiveViewModel {
    public private(set) var content: LiveScreenContent
    public private(set) var frame: FrameSurface = .none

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
    private var presenter: RailPresenter?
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

    /// Chip tap: Spotlight that feature; tapping the Spotlight chip again returns to Map (01 F2).
    private func toggleSpotlight(_ feature: Int) {
        content.spotlightFeature = content.spotlightFeature == feature ? nil : feature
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
        guard let output = await engine.process(captured), var presenter else { return }
        let analysis = output.analysis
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
            }
        }
    }

    // MARK: Fixture states

    /// `-livescopeState`: shows a state with the recorded fixture frame and analysis, no models or camera.
    private func showFixture(_ state: ScreenState) {
        let fixture = FixtureContent.load(
            analysisURL: configuration.fixtureAnalysisURL, photoURL: configuration.samplePhotoURLs.first,
            catalogDirectory: configuration.modelURLs.catalogDirectory)
        content = FixtureContent.content(
            for: state, samplePhotos: content.samplePhotos, rail: fixture?.rail ?? content.rail, showsHUD: configuration.showsHUD)
        guard let fixture, state != .liveCameraDenied, state != .liveCameraUnavailable, state != .liveModelError else { return }
        renderer?.render(FrameContent(pixelBuffer: fixture.frame.pixelBuffer, map: state == .liveLoadingModel ? nil : fixture.map))
    }
}
