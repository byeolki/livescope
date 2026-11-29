import LiveScopeCore
import LiveScopeEngine
import LiveScopeRender
import SwiftUI

/// S1 Live view in direction A: the camera area on top, a panel for the state's message and actions below.
public struct LiveScreen: View {
    let content: LiveScreenContent
    let frame: FrameSurface
    let actions: LiveScreenActions
    var insets = EdgeInsets()
    @Environment(\.colorScheme) private var scheme

    public init(content: LiveScreenContent, frame: FrameSurface, actions: LiveScreenActions = LiveScreenActions(), insets: EdgeInsets = EdgeInsets()) {
        self.content = content
        self.frame = frame
        self.actions = actions
        self.insets = insets
    }

    public var body: some View {
        VStack(spacing: 0) {
            cameraArea
            panel
        }
        .background(Palette.page.resolve(scheme))
        .overlayPreferenceValue(AnalysedSquareKey.self) { square in
            if content.causal == nil, let inspection = content.inspection, let square {
                GeometryReader { proxy in
                    let top = proxy[square].maxY + Tokens.Space.xs
                    InspectorPanel(inspection: inspection, onResume: actions.resume, onOpenFeature: actions.openFeature, onAblate: actions.ablate)
                        .padding(.bottom, insets.bottom)
                        .frame(height: max(proxy.size.height - top, 0))
                        .offset(y: top)
                }
            }
        }
    }

    private var grid: PatchGrid { PatchGrid(inputSize: content.gridSide * PatchGrid.patchSize) }

    // MARK: Camera area

    private var cameraArea: some View {
        ZStack(alignment: .topLeading) {
            Palette.cameraBackground
            FrameSurfaceView(surface: frame)
            GeometryReader { proxy in
                let square = PatchGrid.aspectFitSquare(in: CGRect(origin: .zero, size: proxy.size))
                Color.clear
                    .contentShape(Rectangle())
                    .gesture(SpatialTapGesture().onEnded { value in inspect(at: value.location, square: square) })
                Color.clear
                    .frame(width: square.width, height: square.height)
                    .offset(x: square.minX, y: square.minY)
                    .anchorPreference(key: AnalysedSquareKey.self, value: .bounds) { $0 }
                    .allowsHitTesting(false)
                if content.causal == nil, let inspection = content.inspection {
                    PatchOutline(rect: grid.cellRect(ofPatch: inspection.patch, in: square, isMirrored: content.isMirrored))
                }
            }
            .accessibilityElement()
            .accessibilityLabel("Camera image")
            .accessibilityHint(isInspectable ? "Double-tap to inspect the centre patch" : "")
            .accessibilityAction { if isInspectable { actions.inspect(grid.patchCount / 2 + grid.side / 2) } }
            if let symbol = cameraSymbol {
                Image(systemName: symbol)
                    .font(.system(size: 44, weight: .regular))
                    .foregroundStyle(Palette.overCameraSecondaryText)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: Tokens.Space.xs) {
                if let causal = content.causal {
                    CausalTopBar(content: causal, onBack: actions.closeCausal, onChange: actions.changeCausalFeature, onToggleMode: actions.toggleCausalMode)
                } else {
                    topBar
                }
                if let statistics = content.statistics {
                    HUDView(statistics: statistics, isInterimCatalog: content.isInterimCatalog, counters: content.counters)
                        .padding(.horizontal, Tokens.Space.xs)
                        .padding(.vertical, 2)
                        .background(hudBackground.fill(Palette.overCamera))
                }
                // Shown whether or not the HUD is on (01 section 7, `thermalReduced`).
                if let notice = content.thermalNotice, isInspectable {
                    Label(notice.text, systemImage: notice == .paused ? "pause.circle" : "thermometer.medium")
                        .font(Tokens.TypeScale.label)
                        .foregroundStyle(Palette.overCameraText)
                        .padding(.horizontal, Tokens.Space.s)
                        .padding(.vertical, Tokens.Space.xxs + 2)
                        .background(Capsule().fill(Palette.overCamera))
                        .accessibilityAddTraits(.updatesFrequently)
                }
            }
            .padding(.horizontal, Tokens.Space.m)
            .padding(.top, insets.top + Tokens.Space.xs)
        }
        .clipped()
        .accessibilityElement(children: .contain)
    }

    private var isInspectable: Bool { content.phase == .live || content.phase == .sampleMode }

    /// Tap on the image (01 F3): freezes and inspects the patch; outside the analysed square it is ignored.
    private func inspect(at location: CGPoint, square: CGRect) {
        guard isInspectable, let patch = grid.patchIndex(at: location, in: square, isMirrored: content.isMirrored) else { return }
        actions.inspect(patch)
    }

    /// A capsule for the one-line HUD; a rounded rectangle once the debug counters add a second line.
    private var hudBackground: AnyShape {
        content.counters == nil
            ? AnyShape(Capsule())
            : AnyShape(RoundedRectangle(cornerRadius: Tokens.Radius.control, style: .continuous))
    }

    private func topBarButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Palette.overCameraText)
                .frame(width: Tokens.Control.minimumTapTarget, height: Tokens.Control.capsuleHeight)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    /// One large symbol when there is no picture to show (house-style visual 12).
    private var cameraSymbol: String? {
        switch content.phase {
        case .cameraDenied: "video.slash"
        case .cameraUnavailable: "video.slash"
        case .modelError: "exclamationmark.triangle"
        case .intro, .awaitingStart, .loadingModel, .live, .sampleMode: nil
        }
    }

    private var topBar: some View {
        HStack {
            if isInspectable {
                LevelControl(level: content.level, onSelect: actions.setLevel)
            }
            Spacer()
            if isInspectable {
                // Browse and the photo source share one capsule (01 section 7, S1 layout).
                HStack(spacing: 0) {
                    topBarButton("square.grid.2x2", label: "Browse features", action: actions.openBrowser)
                    if content.phase == .live {
                        topBarButton("photo.on.rectangle", label: "Sample photos", action: actions.trySamplePhotos)
                    }
                    topBarButton("gearshape", label: "Settings", action: actions.openAppSettings)
                }
                .background(Capsule().fill(Palette.overCamera))
            }
        }
        .frame(height: Tokens.Control.capsuleHeight)
    }

    // MARK: Panel

    private var panel: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.s) {
            panelBody
        }
        .padding(.horizontal, Tokens.Space.m)
        .padding(.top, Tokens.Space.m)
        .padding(.bottom, insets.bottom + Tokens.Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.surface.resolve(scheme))
        .overlay(alignment: .top) { Rectangle().fill(Palette.hairline.resolve(scheme)).frame(height: 0.5) }
    }

    @ViewBuilder
    private var panelBody: some View {
        if let causal = content.causal {
            CausalPanel(content: causal)
        } else {
            phasePanelBody
        }
    }

    @ViewBuilder
    private var phasePanelBody: some View {
        switch content.phase {
        case .intro:
            EmptyView()
        case .awaitingStart:
            message(title: "See what a vision model sees", detail: "LiveScope runs a vision model on this phone and shows the features it uses, patch by patch.")
            buttons(quiet: ("Try sample photos", actions.trySamplePhotos), primary: ("Start microscope", actions.startCamera))
        case .loadingModel(let step, let isFirstLaunch):
            message(title: "Preparing the model for this phone…", detail: stepText(step) + (isFirstLaunch ? "\nThis happens once." : ""))
        case .live:
            if content.isNothingStandingOut {
                Text(NoFeaturesNotice.text)
                    .font(Tokens.TypeScale.label)
                    .foreground(Palette.secondaryText)
                    .frame(maxWidth: .infinity, minHeight: Tokens.Rail.chipHeight, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                rail
            }
        case .cameraDenied:
            message(title: "Camera access is off", detail: "LiveScope needs the camera to show what the model sees. Allow it in Settings, or try the sample photos.")
            buttons(quiet: ("Try sample photos", actions.trySamplePhotos), primary: ("Open Settings", actions.openSettings))
        case .cameraUnavailable(let reason):
            message(title: "The camera is not available right now.", detail: reason)
            buttons(quiet: nil, primary: ("Try sample photos", actions.trySamplePhotos))
        case .modelError(let reason):
            message(title: "The model could not be loaded", detail: reason, isError: true)
            buttons(quiet: nil, primary: ("Try again", actions.retry))
        case .sampleMode:
            rail
            sampleStrip
            buttons(quiet: nil, primary: ("Use camera", actions.useCamera))
        }
    }

    private func stepText(_ step: ModelSet.Step) -> String {
        let total = ModelSet.Step.allCases.count
        return switch step {
        case .visionModel: "1 of \(total): vision model"
        case .catalog: "2 of \(total): feature catalog"
        }
    }

    private func message(title: String, detail: String?, isError: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: Tokens.Space.xxs) {
            Text(title).font(Tokens.TypeScale.headline).foreground(Palette.primaryText)
            if let detail, !detail.isEmpty {
                Text(detail)
                    .font(Tokens.TypeScale.label)
                    .foreground(isError ? Palette.error : Palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// Quiet action leading, the one filled primary trailing (house-style visual 4).
    private func buttons(quiet: (String, () -> Void)?, primary: (String, () -> Void)) -> some View {
        HStack(spacing: Tokens.Space.s) {
            if let quiet {
                Button(quiet.0, action: quiet.1)
                    .font(Tokens.TypeScale.headline)
                    .foreground(Palette.accent)
                    .frame(minHeight: Tokens.Control.minimumTapTarget)
                    .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
            Button(action: primary.1) {
                Text(primary.0)
                    .font(Tokens.TypeScale.headline)
                    .foreground(Palette.onAccent)
                    .padding(.horizontal, Tokens.Space.l)
                    .frame(minHeight: Tokens.Control.minimumTapTarget)
                    .background(Capsule().fill(Palette.accent.resolve(scheme)))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
        }
    }

    private var rail: some View {
        RailView(slots: content.rail, spotlightFeature: content.spotlightFeature, onSelect: actions.toggleSpotlight, onOpenDetail: actions.openFeature)
    }

    private var sampleStrip: some View {
        HStack(spacing: Tokens.Space.xs) {
            ForEach(Array(content.samplePhotos.enumerated()), id: \.offset) { index, photo in
                Button { actions.selectSample(index) } label: {
                    Image(decorative: photo, scale: 1)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: 56, height: 56)
                        .clipShape(RoundedRectangle(cornerRadius: Tokens.Radius.control, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: Tokens.Radius.control, style: .continuous)
                                .strokeBorder(index == content.selectedSample ? Palette.accent.resolve(scheme) : .clear, lineWidth: 2))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Sample photo \(index + 1)")
                .accessibilityAddTraits(index == content.selectedSample ? .isSelected : [])
            }
        }
    }
}

/// Where the analysed square sits, so the inspector can start just below it.
struct AnalysedSquareKey: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) { value = value ?? nextValue() }
}
