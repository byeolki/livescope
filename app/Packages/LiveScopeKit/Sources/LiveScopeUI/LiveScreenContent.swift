import CoreGraphics
import LiveScopeCore
import LiveScopeEngine
import LiveScopeRender

/// The S1 phases built in w1 (01 section 7), plus the pre-start bridge until S0 arrives in w2.
public enum LivePhase: Equatable, Sendable {
    /// Camera permission not asked yet; replaced by S0 Intro in w2 (no prompt before "Start microscope").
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
    /// Display name of the Spotlight feature, when one is shown.
    public var spotlightName: String?
    public var samplePhotos: [CGImage] = []
    public var selectedSample = 0

    public init(phase: LivePhase, statistics: EngineStatistics? = nil, isInterimCatalog: Bool = false, spotlightName: String? = nil,
                samplePhotos: [CGImage] = [], selectedSample: Int = 0) {
        self.phase = phase
        self.statistics = statistics
        self.isInterimCatalog = isInterimCatalog
        self.spotlightName = spotlightName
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

    public init() {}
}
