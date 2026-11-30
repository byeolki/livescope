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
    /// S6 settings, persisted.
    public private(set) var settings: AppSettings
    /// S0's still: the sample photo or fixture frame with its Map overlay, rendered once.
    public private(set) var introStill: CGImage?
    private static let settingsKey = "livescope.settings"

    private static let logger = Logger(subsystem: "me.byeolki.livescope", category: "live")
    /// Performance lines (`-livescopeReplay`) and memory-warning releases, read by the QA scripts with `log stream`.
    private static let perfLogger = Logger(subsystem: "me.byeolki.livescope", category: "perf")
    private static let perfInterval = 5.0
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
    private var hasStarted = false
    private var replay: ReplaySource?
    /// Keeps App Nap from throttling a hidden Mac app's replay timer; a camera session keeps the app awake on its own.
    private var replayActivity: (any NSObjectProtocol)?
    private var tour: Task<Void, Never>?
    private var perfWindow: PerfWindow?
    private var deliveredAtWindowStart = 0
    private var memoryWarnings: MemoryWarnings?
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
    private var causalEngine: CausalEngine?
    private var causalDisplay = ReadoutDisplay()
    private var controlHold = ControlHold()
    /// Where S5 returns to: the frozen inspection it was opened from, or nil for live S1.
    private var causalReturn: Inspection?
    /// A debug capture scenario still to apply after the first analysed frame.
    private var pendingScenario: CaptureScenario?
    /// QA capture of S5 `computing`: the readout is never started.
    private var holdsCausalReadout = false
    /// The search text S3 opens with (QA captures); empty in normal use.
    public private(set) var browserInitialQuery = ""
    private var level: MatryoshkaLevel { content.level }
    private var wantsCamera = false

    public init(configuration: LaunchConfiguration) {
        self.configuration = configuration
        samples = SamplePhotoSource(photoURLs: configuration.samplePhotoURLs)
        content = LiveScreenContent(phase: .awaitingStart)
        if configuration.resetsSettings {
            UserDefaults.standard.removeObject(forKey: Self.settingsKey)
            UserDefaults.standard.removeObject(forKey: Self.firstLaunchKey)
        }
        var loaded = UserDefaults.standard.data(forKey: Self.settingsKey).flatMap { try? JSONDecoder().decode(AppSettings.self, from: $0) }
            ?? AppSettings(isDebugBuild: configuration.showsHUD)
        if configuration.isDemoFootage { loaded.showsHUD = false }
        settings = loaded
        do {
            renderer = try LiveFrameRenderer(colorMap: Tokens.spotlightColorMap, mapPalette: Tokens.mapPaletteRGB)
        } catch {
            Self.logger.error("Metal renderer unavailable: \(error.localizedDescription, privacy: .public)")
            renderer = nil
        }
        if let renderer { frame = .live(renderer) }
        memoryWarnings = MemoryWarnings { [weak self] in self?.releaseCaches() }
        content.samplePhotos = configuration.samplePhotoURLs.compactMap { ImageBuffers.thumbnail(contentsOf: $0, maxPixelSize: Self.sampleThumbnailPixels) }
    }

    // MARK: Lifecycle

    /// Starts model loading at launch (before Start is pressed) and the camera if access was already granted.
    public func start() {
        // A rebuilt view can run its `.task` again; the app starts once.
        guard !hasStarted else { return }
        hasStarted = true
        if let state = configuration.launchState {
            showFixture(state)
            return
        }
        loadModels()
        if let fps = configuration.replayFramesPerSecond {
            startReplay(framesPerSecond: fps)
            return
        }
        if let scenario = configuration.scenario {
            pendingScenario = scenario
            content.level = scenario.level
            browserInitialQuery = scenario.query ?? ""
            if applyLaunchOnlyState(scenario.state) { return }
            enterSampleMode()
            selectSample(scenario.sampleIndex)
            return
        }
        observeThermalState()
        switch LaunchFlow.initialScreen(hasSeenIntro: settings.hasSeenIntro, access: Self.cameraAccess) {
        case .intro: showIntro()
        case .live: startCamera()
        case .awaitingStart: content.phase = .awaitingStart
        case .cameraDenied: content.phase = .cameraDenied
        }
    }

    private static var cameraAccess: CameraAccess {
        switch CameraSource.authorizationStatus {
        case .authorized: .authorized
        case .notDetermined: .notDetermined
        default: .denied
        }
    }

    private func showIntro() {
        content.phase = .intro
        if introStill == nil { introStill = renderIntroStill() }
    }

    /// The fixture frame with its Map overlay; replaced by an owner photo once the sample set is final.
    private func renderIntroStill() -> CGImage? {
        guard let fixture = FixtureContent.load(
            analysisURL: configuration.fixtureAnalysisURL, photoURL: configuration.fixtureAnalysisURL?.deletingLastPathComponent().appending(path: "frame.jpg"),
            catalogDirectory: configuration.fixtureCatalogDirectory),
              let renderer = try? OffscreenFrameRenderer(
                pixelSize: CGSize(width: 720, height: 720), colorMap: Tokens.spotlightColorMap, mapPalette: Tokens.mapPaletteRGB)
        else { return nil }
        return try? renderer.makeImage(FrameContent(pixelBuffer: fixture.frame.pixelBuffer, map: fixture.map))
    }

    /// S6 changes apply at once and persist.
    public func updateSettings(_ next: AppSettings) {
        let previous = settings
        settings = next
        if let data = try? JSONEncoder().encode(next) { UserDefaults.standard.set(data, forKey: Self.settingsKey) }
        if !next.showsHUD { content.statistics = nil }
        if !next.showsStabilityCounters { content.counters = nil }
        if next.showsUnlabelled != previous.showsUnlabelled || next.isStabilisationOff != previous.isStabilisationOff, let models {
            presenter = makePresenter(models)
            if let inspection = content.inspection { inspect(inspection.patch) }
        }
        if next.overlayStrength != previous.overlayStrength { redrawOverlay(crossFade: false) }
    }

    /// "Show intro again" (S6).
    public func showIntroAgain() {
        sheet = nil
        var next = settings
        next.hasSeenIntro = false
        updateSettings(next)
        wantsCamera = false
        Task { await camera.stop() }
        showIntro()
    }

    private func makePresenter(_ models: ModelSet) -> RailPresenter {
        var presenter = RailPresenter(
            bundle: models.catalogBundle, layout: models.contract.layout, showUnlabelled: settings.showsUnlabelled,
            // Stabilising over time means nothing for a single still, so sample photos use the raw ranking.
            parameters: settings.isStabilisationOff || content.phase == .sampleMode ? .off : .tuned)
        presenter.setLevel(content.level, at: ProcessInfo.processInfo.systemUptime)
        return presenter
    }

    private func markIntroSeen() {
        guard !settings.hasSeenIntro else { return }
        var next = settings
        next.hasSeenIntro = true
        updateSettings(next)
    }

    /// Build facts for About.
    public var aboutInfo: AboutInfo? {
        guard let models else { return nil }
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "development"
        return AboutInfo(
            contract: expectedContractVersion, saeID: models.contract.saeID, layer: models.contract.layer, appVersion: version,
            photoCreditCount: models.catalogBundle.attributions.count)
    }

    public var attributions: [CatalogBundle.Attribution] { models?.catalogBundle.attributions ?? [] }

    public var samplePhotoCredits: [SamplePhotoCredit] { configuration.samplePhotoCredits }

    /// Debug-only settings (stabilisation Off) show in debug builds.
    public var isDebugBuild: Bool { configuration.showsDebugCounters }

    /// Scene went to the background: stop the session; it restarts on `resume()`.
    public func suspend() {
        guard configuration.launchState == nil else { return }
        Task { await camera.stop() }
    }

    public func resume() {
        // A replayed feed stands in for the camera: becoming active must not start it, or prompt for access on a Mac.
        guard configuration.launchState == nil, wantsCamera, replay == nil else { return }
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
        actions.openAppSettings = { [weak self] in self?.sheet = .settings }
        actions.openFeature = { [weak self] feature in self?.sheet = .detail(feature) }
        actions.ablate = { [weak self] feature in self?.openCausal(feature) }
        actions.closeCausal = { [weak self] in self?.closeCausal() }
        actions.changeCausalFeature = { [weak self] in self?.sheet = .causalPicker }
        actions.toggleCausalMode = { [weak self] in self?.toggleCausalMode() }
        return actions
    }

    /// "Start microscope" (S0, S1): the camera prompt appears only here (01 F1, house-style 11).
    public func startCamera() {
        markIntroSeen()
        wantsCamera = true
        if content.phase == .intro { content.phase = models == nil ? .loadingModel(step: .visionModel, isFirstLaunch: true) : .live }
        Task {
            switch LaunchFlow.start(access: Self.cameraAccess) {
            case .showDenied:
                content.phase = .cameraDenied
                return
            case .requestAccess:
                guard await CameraSource.requestAccess() else {
                    content.phase = .cameraDenied
                    return
                }
            case .startCamera:
                break
            }
            observeCameraStatus()
            startFrameLoop(source: camera)
            await camera.start()
        }
    }

    /// QA and performance runs: the sample photos as a live camera feed at `framesPerSecond`, with a perf log line
    /// every `perfInterval` seconds.
    private func startReplay(framesPerSecond: Double) {
        markIntroSeen()
        wantsCamera = true
        observeThermalState()
        if models != nil { content.phase = .live }
        let source = ReplaySource(photoURLs: configuration.samplePhotoURLs, framesPerSecond: framesPerSecond)
        replay = source
        replayActivity = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiated, .latencyCritical], reason: "replaying the sample photos as a live feed")
        perfWindow = PerfWindow(start: ProcessInfo.processInfo.systemUptime)
        startFrameLoop(source: source)
        Task { await source.start() }
        if let seconds = configuration.tourStepSeconds { startTour(stepSeconds: seconds) }
    }

    /// The tour's steps, in order: every screen and the transitions between them, then again.
    private enum TourStep: String, CaseIterable {
        case coarse, mid, fine, inspect, ablateFrozen, goLive, back, resume, browser, detail, close
    }

    /// Performance runs (`-livescopeTour`): walks every screen on the live feed, one step per `stepSeconds`, through
    /// the same actions a person uses, so a long run measures all of them without UI automation.
    private func startTour(stepSeconds: Double) {
        tour = Task { [weak self] in
            var index = 0
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .seconds(stepSeconds))
                } catch {
                    return // cancelled
                }
                guard let self else { return }
                let step = TourStep.allCases[index % TourStep.allCases.count]
                self.perform(step)
                index += 1
            }
        }
    }

    private func perform(_ step: TourStep) {
        guard let analysis = latestAnalysis, let catalog else { return }
        switch step {
        case .coarse: setLevel(.coarse)
        case .mid: setLevel(.mid)
        case .fine: setLevel(.fine)
        case .inspect: inspect(busiestPatch(in: analysis, catalog: catalog))
        case .ablateFrozen:
            if let feature = content.rail.compactMap({ $0 }).max(by: { $0.strength < $1.strength })?.feature { openCausal(feature) }
        case .goLive: if content.causal?.mode == .frozen { toggleCausalMode() }
        case .back: if content.causal != nil { closeCausal() }
        case .resume: if content.inspection != nil { resumeLive() }
        case .browser: sheet = .browser
        case .detail:
            let labelled = analysis.featureMax.indices.filter { catalog.features[$0].labelShown && analysis.featureMax[$0] > 0 }
            if let feature = labelled.max(by: { analysis.featureMax[$0] < analysis.featureMax[$1] }) { sheet = .detail(feature) }
        case .close: sheet = nil
        }
        Self.perfLogger.notice("TOUR \(step.rawValue, privacy: .public)")
    }

    /// Memory warning: drop what can be rebuilt (decoded crops, the intro still) and keep the frame and S5 state.
    private func releaseCaches() {
        let crops = presenter?.images.purge() ?? 0
        if content.phase != .intro { introStill = nil }
        Self.perfLogger.notice("MEMORY warning: released \(crops, privacy: .public) decoded crops; phase \(String(describing: self.content.phase), privacy: .public)")
    }

    /// Records one analysed frame's stages and logs a summary line when the window is full.
    private func recordPerf(_ timings: StageTimings, railMilliseconds: Double, frameMilliseconds: Double) {
        guard var window = perfWindow else { return }
        window.record("preprocess", milliseconds: timings.preprocess)
        window.record("encoder", milliseconds: timings.encoder)
        window.record("topk", milliseconds: timings.topk)
        window.record("decode", milliseconds: timings.decode)
        window.record("rail", milliseconds: railMilliseconds)
        window.record("frame", milliseconds: frameMilliseconds)
        window.frameAnalysed()
        let now = ProcessInfo.processInfo.systemUptime
        if now - window.start >= Self.perfInterval {
            let delivered = replay?.deliveredCount ?? 0
            Self.perfLogger.notice("PERF \(window.summary(at: now, delivered: delivered - self.deliveredAtWindowStart), privacy: .public)")
            deliveredAtWindowStart = delivered
            window = PerfWindow(start: now)
        }
        perfWindow = window
    }

    private func enterSampleMode() {
        markIntroSeen()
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
        let rows = InspectorRows.make(frame: analysis.frame, patch: patch, level: level, catalog: presenter.catalog, showUnlabelled: settings.showsUnlabelled)
        content.inspection = Inspection(
            patch: patch, gridSide: content.gridSide, level: level,
            rows: rows.map {
                Inspection.Row(
                    row: $0, crops: presenter.images.thumbnails(feature: $0.feature, limit: Inspection.cropsPerRow),
                    firing: firing(of: $0.feature) ?? [])
            },
            isSample: content.phase == .sampleMode)
    }

    private func resumeLive() {
        content.inspection = nil
        Task { await engine?.setFrozen(false) }
    }

    /// A light impact on freeze; the level scale's detent is the app's only other haptic (01 section 8).
    private static func freezeFeedback() {
        #if os(iOS)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        #endif
    }

    // MARK: Causal view (S5)

    /// The tail with the catalog's decoder directions; nil (S5 shows `tailError`) when `decoder.f16` cannot be read.
    private static func makeCausalEngine(_ models: ModelSet, catalogDirectory: URL) -> CausalEngine? {
        do {
            let decoder = try CatalogBundle.loadDecoder(
                from: catalogDirectory, featureCount: models.contract.layout.featureCount, width: models.residualWidth)
            return CausalEngine(tail: models.tail, decoder: decoder, classes: models.catalogBundle.classes)
        } catch {
            logger.error("causal engine unavailable: \(String(describing: error), privacy: .public)")
            return nil
        }
    }

    /// The frame's top features for S5 "Change": the rail first, then the strongest by `featureMax`.
    public var causalCandidates: [(feature: Int, name: String)] {
        guard let catalog, let analysis = latestAnalysis else { return [] }
        let rail = content.rail.compactMap { $0?.feature }
        let strongest = analysis.featureMax.indices
            .filter { catalog.isEligible($0, showUnlabelled: catalog.interim) && analysis.featureMax[$0] > 0 }
            .sorted { analysis.featureMax[$0] > analysis.featureMax[$1] }
        var seen = Set<Int>()
        return (rail + strongest).filter { seen.insert($0).inserted }.prefix(8).map { ($0, catalog.features[$0].displayName(isInterim: catalog.interim)) }
    }

    /// "Ablate" (01 F6): from S2 on the frozen frame (computed once), from S4 live.
    public func openCausal(_ feature: Int) {
        sheet = nil
        let isFrozen = content.inspection != nil || content.causal?.mode == .frozen
        if content.causal == nil { causalReturn = content.inspection }
        content.inspection = nil
        content.spotlightFeature = feature
        content.causal = CausalContent(
            feature: feature, featureName: catalog?.features[feature].displayName(isInterim: catalog?.interim ?? false) ?? "Feature #\(feature)",
            // The control is chosen now, so `computing` already names what the readout will compare against.
            mode: isFrozen ? .frozen : .live, control: latestAnalysis.map { pickControl(for: feature, in: $0) } ?? .randomDirection,
            readout: .computing,
            firing: firing(of: feature) ?? [], gridSide: content.gridSide)
        causalDisplay = ReadoutDisplay()
        redrawOverlay()
        if isFrozen { Task { await frozenReadout() } } else { Task { await engine?.setFrozen(false) } }
    }

    private func closeCausal() {
        content.causal = nil
        content.spotlightFeature = nil
        if let inspection = causalReturn {
            content.inspection = inspection
            Task { await engine?.setFrozen(true) }
        } else {
            Task { await engine?.setFrozen(false) }
        }
        causalReturn = nil
        redrawOverlay()
    }

    private func toggleCausalMode() {
        guard var causal = content.causal else { return }
        if causal.mode == .frozen {
            causal.mode = .live
            causalReturn = nil
            content.causal = causal
            causalDisplay = ReadoutDisplay()
            Task {
                await engine?.setFrozen(false)
                // A sample photo is a single frame: deliver it again so the live readout runs on it.
                if content.phase == .sampleMode { samples.select(content.selectedSample) }
            }
        } else {
            causal.mode = .frozen
            content.causal = causal
            Task {
                await engine?.setFrozen(true)
                await frozenReadout()
            }
        }
    }

    /// Frozen: one readout on the frame on screen; the numbers stay fixed (05 section 8).
    private func frozenReadout() async {
        guard !holdsCausalReadout, let analysis = latestAnalysis, let causal = content.causal else { return }
        let choice = pickControl(for: causal.feature, in: analysis)
        guard let request = causalRequest(causal.feature, control: choice, in: analysis) else { return }
        do {
            guard let readout = try await causalEngine?.readout(request) else {
                setCausalReadout(.tailError(reason: "The feature directions (decoder.f16) could not be loaded."), control: choice)
                return
            }
            let display = ReadoutDisplay.frozen(readout)
            setCausalReadout(.ready(classes: display.classes.map { causalEngine?.classes[$0] ?? "" }, rows: display.rows), control: choice)
        } catch {
            setCausalReadout(.tailError(reason: String(describing: error)), control: choice)
        }
    }

    /// Live: every output while S5 is visible, skipping when the tail is busy; rows pinned and smoothed.
    private func liveReadout(_ analysis: FrameAnalysis, at time: Double) async {
        guard let causal = content.causal, let causalEngine else { return }
        let choice = controlHold.choice(for: causal.feature, at: time) { pickControl(for: causal.feature, in: analysis) }
        guard let request = causalRequest(causal.feature, control: choice, in: analysis) else { return }
        do {
            let tailStart = ContinuousClock.now
            guard let readout = try await causalEngine.readoutIfIdle(request) else { return }
            if var window = perfWindow {
                window.record("tail", milliseconds: tailStart.duration(to: .now).milliseconds)
                perfWindow = window
            }
            causalDisplay.update(readout, at: time)
            setCausalReadout(.ready(classes: causalDisplay.classes.map { causalEngine.classes[$0] }, rows: causalDisplay.rows), control: choice)
        } catch {
            setCausalReadout(.tailError(reason: String(describing: error)), control: choice)
        }
    }

    private func pickControl(for feature: Int, in analysis: FrameAnalysis) -> ControlChoice {
        let catalog = self.catalog
        return ControlPicker.pick(
            for: feature, featureSum: analysis.featureSum, featureCount: analysis.featureCount,
            isDense: { catalog?.features[$0].dense ?? false })
    }

    /// Nil, with S5 `inactive`, when the feature does not fire in this frame.
    private func causalRequest(_ feature: Int, control: ControlChoice, in analysis: FrameAnalysis) -> CausalEngine.Request? {
        guard analysis.featureMax[feature] > 0 else {
            setCausalReadout(.inactive(crops: catalogImages?.thumbnails(feature: feature, limit: CausalContent.inactiveCropLimit) ?? []), control: control)
            return nil
        }
        let (residual, tokens, width) = analysis.residualValues()
        let controlColumn: FeatureColumn? = if case .matched(let g) = control { analysis.column(g) } else { nil }
        return CausalEngine.Request(
            residual: residual, tokens: tokens, width: width, column: analysis.column(feature), control: control, controlColumn: controlColumn)
    }

    private func setCausalReadout(_ readout: CausalContent.Readout, control: ControlChoice) {
        guard var causal = content.causal else { return }
        causal.readout = readout
        causal.control = control
        causal.firing = firing(of: causal.feature) ?? causal.firing
        if content.causal != causal { content.causal = causal }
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
        if content.phase == .sampleMode, let models, let analysis = latestAnalysis, let frame = latestFrame {
            presenter = makePresenter(models)
            _ = presenter.update(
                frame: analysis.frame, side: models.contract.grid.side, at: frame.timestamp,
                spotlightFeature: content.spotlightFeature, column: { analysis.column($0) })
        } else {
            presenter.setLevel(newLevel, at: ProcessInfo.processInfo.systemUptime)
        }
        content.rail = presenter.railItems()
        self.presenter = presenter
        if let inspection = content.inspection { inspect(inspection.patch) }
        redrawOverlay()
    }

    /// Redraws the frame on screen with the current rail and mode, cross-fading the overlay.
    private func redrawOverlay(crossFade: Bool = true) {
        guard let analysis = latestAnalysis, let frame = latestFrame, let presenter, let models else { return }
        let overlay = presenter.overlay(side: models.contract.grid.side, spotlightFeature: content.spotlightFeature, column: { analysis.column($0) })
        updateCallout(overlay.spotlight)
        let next = FrameContent(
            pixelBuffer: frame.pixelBuffer, isMirrored: frame.isMirroredForDisplay, spotlight: overlay.spotlight, map: overlay.map,
            overlayStrength: Float(settings.overlayStrength))
        if crossFade {
            renderer?.render(next, crossFadeDuration: LevelMotion.overlayDuration(reduceMotion: Self.isReduceMotionEnabled))
        } else {
            renderer?.render(next)
        }
    }

    /// Pins the Spotlight callout to the feature's strongest patch; the value is rounded to what it shows, so a
    /// live feed only redraws the screen when the callout visibly changes.
    private func updateCallout(_ spotlight: SpotlightOverlay?) {
        let label = spotlight.flatMap { catalog?.features[$0.feature].displayName(isInterim: catalog?.interim ?? false) } ?? ""
        let next = SpotlightCallout(spotlight: spotlight, label: label).map {
            SpotlightCallout(patch: $0.patch, label: $0.label, value: ($0.value * 100).rounded() / 100)
        }
        if content.callout != next { content.callout = next }
    }

    /// Where `feature` fires on the latest frame, per patch 0...1 of its catalog scale (the mini-maps of S2-S5).
    public func firing(of feature: Int) -> [Float]? {
        guard let analysis = latestAnalysis, let catalog, catalog.features.indices.contains(feature) else { return nil }
        let scale = Float(catalog.features[feature].scale)
        guard scale > 0 else { return nil }
        return analysis.frame.firing(of: feature, scale: scale)
    }

    /// The patch grid side of the loaded model.
    public var gridSide: Int { content.gridSide }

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
                try Task.checkCancellation()
                UserDefaults.standard.set(true, forKey: Self.firstLaunchKey)
                models = loaded
                engine = FeatureEngine(analyser: try ModelFrameAnalyser(models: loaded))
                presenter = makePresenter(loaded)
                causalEngine = configuration.fault == .decoderMissing ? nil : Self.makeCausalEngine(loaded, catalogDirectory: urls.catalogDirectory)
                content.gridSide = loaded.contract.grid.side
                content.isInterimCatalog = loaded.catalog.interim
                presenter?.setLevel(content.level, at: ProcessInfo.processInfo.systemUptime)
                // A photo delivered while the models were loading was only drawn, not analysed; deliver it again.
                if content.phase == .sampleMode { samples.select(content.selectedSample) }
                if case .loadingModel = content.phase { content.phase = wantsCamera ? .live : .awaitingStart }
                if case .modelError = content.phase { content.phase = wantsCamera ? .live : .awaitingStart }
            } catch is CancellationError {
                // A newer load replaced this one (Try again, or a QA capture); it is not a failure to show.
                return
            } catch {
                Self.logger.error("model load failed: \(String(describing: error), privacy: .public)")
                content.phase = .modelError(reason: ModelLoadFailure.reason(for: error, urls: urls))
                // QA capture of S3 `catalogMissing`: no frame is ever analysed, so open the browser here.
                if pendingScenario?.state == .browserCatalogMissing { sheet = .browser }
            }
        }
    }

    private func showLoading(step: ModelSet.Step, isFirstLaunch: Bool) {
        // Progress from a cancelled load (replaced by a newer one) is stale.
        guard loadTask?.isCancelled != true, models == nil, case .loadingModel = content.phase else { return }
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
        let handleStart = ContinuousClock.now
        guard let output = await engine.process(captured), content.inspection == nil else { return }
        // A sample photo is one still: rank it afresh, so the rail depends only on the photo and the level.
        if content.phase == .sampleMode {
            presenter = makePresenter(models)
            lastRailUpdate = 0
        }
        guard var presenter else { return }
        let analysis = output.analysis
        latestAnalysis = analysis
        latestFrame = output.frame
        content.isMirrored = output.frame.isMirroredForDisplay
        let railStart = ContinuousClock.now
        let overlay = presenter.update(
            frame: analysis.frame, side: models.contract.grid.side, at: output.frame.timestamp,
            spotlightFeature: content.spotlightFeature, column: { analysis.column($0) })
        let railMilliseconds = railStart.duration(to: .now).milliseconds
        updateCallout(overlay.spotlight)
        renderer?.render(FrameContent(
            pixelBuffer: output.frame.pixelBuffer, isMirrored: output.frame.isMirroredForDisplay,
            spotlight: overlay.spotlight, map: overlay.map, overlayStrength: Float(settings.overlayStrength)))
        if content.phase != .sampleMode, content.phase != .live { content.phase = .live }
        updateRail(&presenter)
        self.presenter = presenter
        updateHUD(output.statistics)
        if content.causal?.mode == .live { await liveReadout(analysis, at: output.frame.timestamp) }
        recordPerf(analysis.timings, railMilliseconds: railMilliseconds, frameMilliseconds: handleStart.duration(to: .now).milliseconds)
        if let scenario = pendingScenario {
            pendingScenario = nil
            applyScenario(scenario)
        }
    }

    /// Debug captures: open the scenario's screen on the frame just analysed.
    private func applyScenario(_ scenario: CaptureScenario) {
        guard let analysis = latestAnalysis, let catalog else { return }
        if let state = scenario.state {
            applyScenarioState(state, featureLabel: scenario.featureLabel, analysis: analysis, catalog: catalog)
            return
        }
        let strongestRailFeature = content.rail.compactMap { $0 }.max { $0.strength < $1.strength }?.feature
        switch scenario.then {
        case .inspect:
            inspect(busiestPatch(in: analysis, catalog: catalog))
        case .browser:
            sheet = .browser
        case .detail:
            let labelled = analysis.featureMax.indices
                .filter { catalog.features[$0].labelShown && !catalog.features[$0].dense && analysis.featureMax[$0] > 0 }
                .max { analysis.featureMax[$0] < analysis.featureMax[$1] }
            if let feature = labelled { sheet = .detail(feature) }
        case .ablate:
            inspect(busiestPatch(in: analysis, catalog: catalog))
            if let feature = strongestRailFeature { openCausal(feature) }
        case nil:
            break
        }
    }

    /// QA: states shown before any frame is analysed. Returns true when the launch should stop there.
    private func applyLaunchOnlyState(_ state: ScreenState?) -> Bool {
        switch state {
        case .introDefault:
            pendingScenario = nil
            showIntro()
            return true
        case .liveLoadingModel:
            // Hold the first-launch loading screen: models never finish loading for this capture.
            loadTask?.cancel()
            pendingScenario = nil
            content.phase = .loadingModel(step: .visionModel, isFirstLaunch: true)
            return true
        default:
            return false
        }
    }

    /// QA (`-livescopeScenario "state=<state>"`): opens `state` on the real analysis of the sample photo, through the
    /// same actions a person would use where they exist. States the simulator cannot reach (thermal, no camera
    /// access, a blank scene, a readout still computing) set only the one field that state differs by.
    private func applyScenarioState(_ state: ScreenState, featureLabel: String?, analysis: FrameAnalysis, catalog: FeatureCatalog) {
        let active = analysis.featureMax.indices.filter { analysis.featureMax[$0] > 0 }
        let named = featureLabel.flatMap { label in
            active.filter { catalog.features[$0].label == label }.max { analysis.featureMax[$0] < analysis.featureMax[$1] }
        }
        let strongestRail = content.rail.compactMap { $0 }.max { $0.strength < $1.strength }?.feature
        let causalFeature = named ?? strongestRail
        let freeze = { () -> Void in Task { await self.engine?.setFrozen(true) } }
        switch state {
        case .liveLive:
            content.phase = .live
            freeze()
        case .liveFrozen, .inspectorDefault:
            content.phase = .live
            inspect(busiestPatch(in: analysis, catalog: catalog))
        case .inspectorFrozenSample:
            inspect(busiestPatch(in: analysis, catalog: catalog))
        case .inspectorEmpty:
            let empty = (0..<analysis.frame.patchCount).first {
                InspectorRows.make(frame: analysis.frame, patch: $0, level: level, catalog: catalog, showUnlabelled: settings.showsUnlabelled).isEmpty
            }
            inspect(empty ?? 0)
        case .liveNoFeatures:
            content.phase = .live
            content.rail = Array(repeating: nil, count: FeatureStabilizer.railCount)
            content.isNothingStandingOut = true
            freeze()
            if let frame = latestFrame { renderer?.render(FrameContent(pixelBuffer: frame.pixelBuffer, isMirrored: frame.isMirroredForDisplay)) }
        case .liveCameraDenied:
            content.phase = .cameraDenied
            freeze()
        case .liveCameraUnavailable:
            content.phase = .cameraUnavailable(reason: "No camera was found on this device.")
            freeze()
        case .liveThermalReduced, .liveThermalPaused:
            content.phase = .live
            content.thermalNotice = state == .liveThermalReduced ? .reduced : .paused
            freeze()
        case .liveSampleMode, .liveModelError, .liveLoadingModel, .introDefault:
            break
        case .browserDefault, .browserNoResults, .browserCatalogMissing:
            sheet = .browser
        case .featureDetailDefault, .featureDetailUnlabelled, .featureDetailDense:
            let candidates = active.filter {
                let entry = catalog.features[$0]
                return switch state {
                case .featureDetailDense: entry.dense
                case .featureDetailUnlabelled: !entry.labelShown && !entry.dense
                default: entry.labelShown && !entry.dense
                }
            }
            let feature = named ?? candidates.max { analysis.featureMax[$0] < analysis.featureMax[$1] }
            if let feature { sheet = .detail(feature) }
        case .causalFrozen, .causalLive, .causalComputing, .causalTailError:
            inspect(busiestPatch(in: analysis, catalog: catalog))
            holdsCausalReadout = state == .causalComputing
            if let causalFeature { openCausal(causalFeature) }
            if state == .causalLive { toggleCausalMode() }
        case .causalInactive:
            let silent = catalog.features.indices.first { catalog.features[$0].labelShown && analysis.featureMax[$0] == 0 }
            inspect(busiestPatch(in: analysis, catalog: catalog))
            if let silent { openCausal(silent) }
        case .settingsDefault:
            sheet = .settings
        }
    }

    private func busiestPatch(in analysis: FrameAnalysis, catalog: FeatureCatalog) -> Int {
        let count = { (patch: Int) in
            InspectorRows.make(frame: analysis.frame, patch: patch, level: self.level, catalog: catalog, showUnlabelled: false).count
        }
        return (0..<analysis.frame.patchCount).max { count($0) < count($1) } ?? 0
    }

    private func updateRail(_ presenter: inout RailPresenter) {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastRailUpdate >= Self.railInterval else { return }
        lastRailUpdate = now
        let items = presenter.railItems()
        if content.rail != items { content.rail = items }
        updateNothingStandsOut(isRailEmpty: items.allSatisfy { $0 == nil }, at: now)
        if configuration.showsDebugCounters, settings.showsStabilityCounters {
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
        guard settings.showsHUD else { return }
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
        switch state {
        case .introDefault:
            showIntro()
            return
        case .settingsDefault:
            sheet = .settings
        default:
            break
        }
        // The recorded analysis belongs to the fixture frame, not to whichever sample photo is bundled first.
        let fixture = FixtureContent.load(
            analysisURL: configuration.fixtureAnalysisURL, photoURL: configuration.fixtureAnalysisURL?.deletingLastPathComponent().appending(path: "frame.jpg"),
            catalogDirectory: configuration.fixtureCatalogDirectory)
        content = fixture?.content(for: state, samplePhotos: content.samplePhotos, showsHUD: configuration.showsHUD)
            ?? FixtureContent.content(for: state, samplePhotos: content.samplePhotos, rail: content.rail, showsHUD: configuration.showsHUD)
        guard let fixture, state != .liveCameraDenied, state != .liveCameraUnavailable, state != .liveModelError else { return }
        let showsMap = state != .liveLoadingModel && state != .liveNoFeatures
        renderer?.render(FrameContent(pixelBuffer: fixture.frame.pixelBuffer, map: showsMap ? fixture.map : nil))
    }
}
