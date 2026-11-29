import LiveScopeCore
import LiveScopeEngine
import LiveScopeRender
import SwiftUI

/// S1 Live view in direction A "Instrument": the full-bleed image with chrome on dark glass, and the instrument panel
/// below it. The capture screen is always dark; only sheets follow the system appearance.
public struct LiveScreen: View {
    let content: LiveScreenContent
    let frame: FrameSurface
    let actions: LiveScreenActions
    var insets = EdgeInsets()
    /// The panel's natural height, measured; the image square gives way when the panel would not fit under it.
    @State private var panelHeight: CGFloat = 0

    /// The square never shrinks below this, so the image stays usable on the smallest phone.
    private static let minimumSquare: CGFloat = 240

    public init(content: LiveScreenContent, frame: FrameSurface, actions: LiveScreenActions = LiveScreenActions(), insets: EdgeInsets = EdgeInsets()) {
        self.content = content
        self.frame = frame
        self.actions = actions
        self.insets = insets
    }

    public var body: some View {
        GeometryReader { proxy in
            // The image is exactly the analysed square, right under the status bar; the panel starts directly under
            // it and takes the rest, so no empty band separates them.
            let available = max(proxy.size.height - insets.top, 0)
            let side = min(proxy.size.width, max(available - panelHeight, min(Self.minimumSquare, available)))
            VStack(spacing: 0) {
                Palette.cameraBackground.frame(height: insets.top)
                cameraArea.frame(height: side)
                panel.frame(maxHeight: .infinity, alignment: .top)
            }
        }
        .background(Palette.page.dark)
        .overlayPreferenceValue(AnalysedSquareKey.self) { square in
            if content.causal == nil, let inspection = content.inspection, let square {
                GeometryReader { proxy in
                    let top = proxy[square].maxY + Tokens.Space.xs
                    InspectorPanel(inspection: inspection, onResume: actions.resume, onOpenFeature: actions.openFeature, onAblate: actions.ablate)
                        .frame(maxWidth: Tokens.Layout.panelMaxWidth + 2 * Tokens.Space.m)
                        .padding(.bottom, insets.bottom)
                        .frame(maxWidth: .infinity)
                        .frame(height: max(proxy.size.height - top, 0))
                        .offset(y: top)
                }
            }
        }
        .environment(\.colorScheme, .dark)
        // The instrument has fixed geometry (a square image and five 44 pt strips): text grows through the standard
        // sizes, and the accessibility sizes are capped here; sheets (S3, S4, S6) take every size.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private var grid: PatchGrid { PatchGrid(inputSize: content.gridSide * PatchGrid.patchSize) }

    // MARK: Camera area

    private var cameraArea: some View {
        ZStack(alignment: .topLeading) {
            Palette.cameraBackground
            // With no picture to show (no camera access, no camera, no model), the last frame and its overlay are
            // stale: show only the state's symbol.
            if cameraSymbol == nil {
                FrameSurfaceView(surface: frame)
            }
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
                if isInspectable || content.causal != nil {
                    AnalysedSquareMarks(square: square, caption: "\(grid.side) × \(grid.side)") {
                        // Debug only: one tiny line in the square's corner, opposite the grid tag.
                        if let statistics = content.statistics {
                            HUDView(statistics: statistics, isInterimCatalog: content.isInterimCatalog, counters: content.counters)
                        }
                    }
                }
                if content.inspection == nil, let callout = content.callout {
                    SpotlightCalloutView(
                        callout: callout, cell: grid.cellRect(ofPatch: callout.patch, in: square, isMirrored: content.isMirrored), square: square)
                }
                if content.causal == nil, let inspection = content.inspection {
                    PatchOutline(rect: grid.cellRect(ofPatch: inspection.patch, in: square, isMirrored: content.isMirrored))
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Camera image")
            .accessibilityIdentifier("cameraImage")
            .accessibilityHint(isInspectable ? "Double-tap to inspect the centre patch" : "")
            .accessibilityAction { if isInspectable { actions.inspect(grid.patchCount / 2 + grid.side / 2) } }
            if let symbol = cameraSymbol {
                Image(systemName: symbol)
                    .font(.system(size: 44, weight: .thin))
                    .foregroundStyle(Palette.glassSecondaryText)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: Tokens.Space.xs) {
                if let causal = content.causal {
                    CausalTopBar(content: causal, onBack: actions.closeCausal, onChange: actions.changeCausalFeature, onToggleMode: actions.toggleCausalMode)
                } else {
                    topBar
                }
                HStack(alignment: .top) {
                    // Shown whether or not the HUD is on (01 section 7, `thermalReduced`).
                    if let notice = content.thermalNotice, isInspectable {
                        Label(notice.text, systemImage: notice == .paused ? "pause.circle" : "thermometer.medium")
                            .font(Tokens.TypeScale.label)
                            .foregroundStyle(Palette.glassText)
                            .padding(.horizontal, Tokens.Space.s)
                            .padding(.vertical, Tokens.Space.xxs + 2)
                            .glassPanel()
                            .accessibilityAddTraits(.updatesFrequently)
                    }
                }
            }
            .padding(.horizontal, Tokens.Space.m)
            .padding(.top, Tokens.Space.xs)
            // Labels on glass over the image are instrument markings sized to the square; they stay at the default
            // size and the level scale offers the large content viewer instead.
            .dynamicTypeSize(...DynamicTypeSize.large)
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

    private func topBarButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .regular))
                .foregroundStyle(Palette.glassText)
                .frame(width: Tokens.Control.minimumTapTarget, height: Tokens.Control.minimumTapTarget)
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
        HStack(alignment: .top) {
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
                .glassPanel()
            }
        }
    }

    // MARK: Panel

    private var panel: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.s) {
            panelBody
        }
        .padding(.horizontal, Tokens.Space.m)
        .padding(.top, Tokens.Space.m)
        .padding(.bottom, insets.bottom + Tokens.Space.m)
        // Measured at its natural height, not squeezed by the space left under the image (SE, large text).
        .frame(maxWidth: Tokens.Layout.panelMaxWidth, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { panelHeight = $0 }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Palette.surface.dark)
        .overlay(alignment: .top) { Rectangle().fill(Palette.hairline.dark).frame(height: Tokens.Instrument.hairline) }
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
                    .frame(maxWidth: .infinity, minHeight: Tokens.Rail.chipHeight * CGFloat(Tokens.Rail.chipCount), alignment: .leading)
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
            HStack(alignment: .center, spacing: Tokens.Space.s) {
                sampleStrip
                Spacer(minLength: 0)
                ShutterButton(label: "Use camera", action: actions.useCamera)
            }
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

    /// Quiet action leading, the one filled primary trailing in the accent (house-style visual 4).
    private func buttons(quiet: (String, () -> Void)?, primary: (String, () -> Void)) -> some View {
        ActionRow {
            if let quiet {
                Button(quiet.0, action: quiet.1)
                    .font(Tokens.TypeScale.headline)
                    .foreground(Palette.primaryText)
                    .frame(minHeight: Tokens.Control.minimumTapTarget)
                    .buttonStyle(.plain)
            }
        } primary: {
            PrimaryButton(title: primary.0, action: primary.1)
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
    }

    private var rail: some View {
        RailView(slots: content.rail, spotlightFeature: content.spotlightFeature, onSelect: actions.toggleSpotlight, onOpenDetail: actions.openFeature)
    }

    /// The sample photos as a film strip: hairline frames, the selected frame in the accent with its index.
    private var sampleStrip: some View {
        HStack(spacing: Tokens.Space.xs) {
            ForEach(Array(content.samplePhotos.enumerated()), id: \.offset) { index, photo in
                let isSelected = index == content.selectedSample
                Button { actions.selectSample(index) } label: {
                    VStack(spacing: Tokens.Space.xxs) {
                        Image(decorative: photo, scale: 1)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: Tokens.Control.filmFrame, height: Tokens.Control.filmFrame)
                            .clipShape(Rectangle())
                            .padding(2)
                            .overlay(Rectangle().strokeBorder(isSelected ? Palette.accent.dark : Palette.thumbnailEdge, lineWidth: isSelected ? 1.5 : 1))
                        SlotIndex(slot: index, isSelected: isSelected)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Sample photo \(index + 1)")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
    }
}

/// Where the analysed square sits, so the inspector can start just below it.
struct AnalysedSquareKey: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) { value = value ?? nextValue() }
}
