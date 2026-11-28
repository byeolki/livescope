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
    }

    // MARK: Camera area

    private var cameraArea: some View {
        ZStack(alignment: .topLeading) {
            Palette.cameraBackground
            FrameSurfaceView(surface: frame)
            if let symbol = cameraSymbol {
                Image(systemName: symbol)
                    .font(.system(size: 44, weight: .regular))
                    .foregroundStyle(Palette.overCameraSecondaryText)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: Tokens.Space.xs) {
                topBar
                if let statistics = content.statistics {
                    HUDView(statistics: statistics, isInterimCatalog: content.isInterimCatalog)
                        .padding(.horizontal, Tokens.Space.xs)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Palette.overCamera))
                }
            }
            .padding(.horizontal, Tokens.Space.m)
            .padding(.top, insets.top + Tokens.Space.xs)
        }
        .clipped()
        .accessibilityElement(children: .contain)
    }

    /// One large symbol when there is no picture to show (house-style visual 12).
    private var cameraSymbol: String? {
        switch content.phase {
        case .cameraDenied: "video.slash"
        case .cameraUnavailable: "video.slash"
        case .modelError: "exclamationmark.triangle"
        case .awaitingStart, .loadingModel, .live, .sampleMode: nil
        }
    }

    private var topBar: some View {
        HStack {
            Spacer()
            if content.phase == .live {
                Button(action: actions.trySamplePhotos) {
                    Image(systemName: "photo.on.rectangle")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Palette.overCameraText)
                        .frame(width: Tokens.Control.minimumTapTarget, height: Tokens.Control.capsuleHeight)
                        .background(Capsule().fill(Palette.overCamera))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Sample photos")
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
        switch content.phase {
        case .awaitingStart:
            message(title: "See what a vision model sees", detail: "LiveScope runs a vision model on this phone and shows the features it uses, patch by patch.")
            buttons(quiet: ("Try sample photos", actions.trySamplePhotos), primary: ("Start microscope", actions.startCamera))
        case .loadingModel(let step, let isFirstLaunch):
            message(title: "Preparing the model for this phone…", detail: stepText(step) + (isFirstLaunch ? "\nThis happens once." : ""))
        case .live:
            spotlightRow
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
            spotlightRow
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

    private var spotlightRow: some View {
        HStack(spacing: Tokens.Space.s) {
            ColorMapLegend()
                .frame(width: 44, height: 8)
            VStack(alignment: .leading, spacing: 2) {
                Text(content.spotlightName.map { "Spotlight: \($0)" } ?? "Spotlight")
                    .font(Tokens.TypeScale.label).foreground(Palette.primaryText)
                Text("The strongest feature in this frame")
                    .font(Tokens.TypeScale.caption).foreground(Palette.secondaryText)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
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

/// The Spotlight colour map as a small legend bar.
struct ColorMapLegend: View {
    var body: some View {
        let colors = stride(from: Float(0), through: 1, by: 0.125).map { value -> Color in
            let rgb = Tokens.spotlightColorMap.color(at: value)
            return Color(red: Double(rgb.x), green: Double(rgb.y), blue: Double(rgb.z))
        }
        Capsule().fill(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing))
            .accessibilityHidden(true)
    }
}
