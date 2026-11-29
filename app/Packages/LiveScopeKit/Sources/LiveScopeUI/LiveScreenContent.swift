import CoreGraphics
import LiveScopeCore
import LiveScopeEngine
import LiveScopeRender

/// The S1 phases built in w1 (01 section 7), plus the pre-start bridge until S0 arrives in w2.
public enum LivePhase: Equatable, Sendable {
    /// S0 Intro: first launch, or "Show intro again" (no prompt before "Start microscope").
    case intro
    /// Intro seen but the camera never asked (the person chose sample photos first): S1 waits for Start.
    case awaitingStart
    case loadingModel(step: ModelSet.Step, isFirstLaunch: Bool)
    case live
    case cameraDenied
    case cameraUnavailable(reason: String?)
    case modelError(reason: String)
    case sampleMode

    /// The snapshot state this phase renders, if it is one of the enumerated states.
    public var screenState: ScreenState? {
        switch self {
        case .intro: .introDefault
        case .awaitingStart: nil
        case .loadingModel: .liveLoadingModel
        case .live: .liveLive
        case .cameraDenied: .liveCameraDenied
        case .cameraUnavailable: .liveCameraUnavailable
        case .modelError: .liveModelError
        case .sampleMode: .liveSampleMode
        }
    }
}

/// What the camera area shows.
public enum FrameSurface {
    case none
    case live(LiveFrameRenderer)
    case still(CGImage)
    /// Rendered offscreen at the laid-out size in points (snapshots and screenshots, ADR-031).
    case rendered((CGSize) -> CGImage?)
}

/// Everything S1 draws apart from the frame itself; a plain value so snapshots and the app share one view.
public struct LiveScreenContent {
    public var phase: LivePhase
    public var statistics: EngineStatistics?
    public var isInterimCatalog = false
    /// The rail, one entry per slot (nil = empty slot).
    public var rail: [RailItem?]
    /// The feature drawn in Spotlight mode; nil draws the Map (01 F2).
    public var spotlightFeature: Int?
    /// The Spotlight feature's name and value pinned to its strongest patch.
    public var callout: SpotlightCallout?
    public var samplePhotos: [CGImage] = []
    public var selectedSample = 0
    /// Set while the frame is frozen on a tapped patch (S1 `frozen` with S2 open).
    public var inspection: Inspection?
    /// Set while S5 Causal view is open over the camera.
    public var causal: CausalContent?
    /// Patch grid side of the loaded model (from `livescope.input_size`).
    public var gridSide = PatchGrid(inputSize: 224).side
    /// The Matryoshka level shown by the level control.
    public var level: MatryoshkaLevel = .fine
    /// Debug builds with the counters setting on: SC7/SC8 counters as the HUD's second line.
    public var counters: StabilityCounters?
    /// S1 `thermalReduced` / `thermalPaused` line over the camera.
    public var thermalNotice: ThermalNotice?
    /// S1 `noFeatures`: the rail has been empty for over a second.
    public var isNothingStandingOut = false
    /// Display mirroring (Mac webcam); hit testing un-mirrors taps.
    public var isMirrored = false

    public init(phase: LivePhase, statistics: EngineStatistics? = nil, isInterimCatalog: Bool = false,
                rail: [RailItem?] = Array(repeating: nil, count: FeatureStabilizer.railCount), spotlightFeature: Int? = nil,
                samplePhotos: [CGImage] = [], selectedSample: Int = 0) {
        self.phase = phase
        self.statistics = statistics
        self.isInterimCatalog = isInterimCatalog
        self.rail = rail
        self.spotlightFeature = spotlightFeature
        self.samplePhotos = samplePhotos
        self.selectedSample = selectedSample
    }
}

/// The actions S1 offers; each state shows only its own (house-style 13: one control per action).
public struct LiveScreenActions {
    public var startCamera: () -> Void = {}
    public var openSettings: () -> Void = {}
    public var trySamplePhotos: () -> Void = {}
    public var useCamera: () -> Void = {}
    public var retry: () -> Void = {}
    public var selectSample: (Int) -> Void = { _ in }
    /// Chip tap: Spotlight this feature, or back to Map when it already is.
    public var toggleSpotlight: (Int) -> Void = { _ in }
    /// Chip long-press or inspector row: open S4 for this feature (w2 T6).
    public var openFeature: (Int) -> Void = { _ in }
    /// Tap on the image: freeze (if live) and inspect this patch.
    public var inspect: (Int) -> Void = { _ in }
    /// S2's Resume: close the inspector and resume live inference.
    public var resume: () -> Void = {}
    /// The level control.
    public var setLevel: (MatryoshkaLevel) -> Void = { _ in }
    /// The browse button: open S3.
    public var openBrowser: () -> Void = {}
    /// The gear button: open S6 (not the system Settings app, which `openSettings` opens for camera access).
    public var openAppSettings: () -> Void = {}
    /// "Ablate" on an S2 row (frozen) or in S4 (live): open S5 for this feature.
    public var ablate: (Int) -> Void = { _ in }
    /// S5 back: return to where S5 was opened from.
    public var closeCausal: () -> Void = {}
    /// S5 feature chip: pick another of the frame's top features.
    public var changeCausalFeature: () -> Void = {}
    /// S5 "Go live" / "Freeze".
    public var toggleCausalMode: () -> Void = {}

    public init() {}
}
