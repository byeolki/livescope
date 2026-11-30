import SwiftUI

/// Root of the phone layout shared by the iOS app and the Mac window.
public struct RootView: View {
    let model: LiveViewModel
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL

    /// - Parameter model: the app's one view model. The app owns it: SwiftUI may build this view more than once, and
    ///   a view model made here each time kept a second renderer and its observers alive (QA perf proxy).
    public init(model: LiveViewModel) {
        self.model = model
    }

    public var body: some View {
        GeometryReader { proxy in
            if model.content.phase == .intro {
                IntroView(
                    still: model.introStill, onStart: { model.startCamera() }, onTrySamples: { actions.trySamplePhotos() },
                    insets: proxy.safeAreaInsets)
                    .ignoresSafeArea()
            } else {
                LiveScreen(content: model.content, frame: model.frame, actions: actions, insets: proxy.safeAreaInsets)
                    .ignoresSafeArea()
            }
        }
        .sheet(item: Binding(get: { model.sheet }, set: { model.sheet = $0 })) { sheet in
            sheetContent(sheet)
                .presentationDetents([.large])
        }
        .task { model.start() }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background: model.suspend()
            case .active: model.resume()
            default: break
            }
        }
    }

    @ViewBuilder
    private func sheetContent(_ sheet: LiveSheet) -> some View {
        switch sheet {
        case .browser:
            BrowserSheet(model: model)
        case .detail(let feature):
            if let catalog = model.catalog, let images = model.catalogImages {
                FeatureDetailView(
                    detail: FeatureDetail(
                        feature: feature, catalog: catalog, images: images, firing: model.firing(of: feature) ?? [], gridSide: model.gridSide),
                    onFindInCamera: { model.findInCamera(feature) }, onAblate: { model.openCausal(feature) }, onClose: { model.sheet = nil })
            }
        case .settings:
            SettingsView(
                settings: model.settings, about: model.aboutInfo, samplePhotoCredits: model.samplePhotoCredits, isDebugBuild: model.isDebugBuild,
                onChange: { model.updateSettings($0) }, onShowIntro: { model.showIntroAgain() },
                onShowPhotoCredits: { model.sheet = .photoCredits }, onClose: { model.sheet = nil })
        case .photoCredits:
            PhotoCreditsView(attributions: model.attributions, onClose: { model.sheet = nil })
        case .causalPicker:
            CausalFeaturePicker(candidates: model.causalCandidates, onSelect: { model.openCausal($0) }, onClose: { model.sheet = nil })
                .presentationDetents([.medium])
        }
    }

    private var actions: LiveScreenActions {
        var actions = model.actions
        actions.openSettings = { if let url = Self.settingsURL { openURL(url) } }
        return actions
    }

    private static var settingsURL: URL? {
        #if os(iOS)
        URL(string: UIApplication.openSettingsURLString)
        #else
        URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera")
        #endif
    }
}

/// S3 in a navigation stack, so S4 pushes over it and Back returns to the same search.
private struct BrowserSheet: View {
    let model: LiveViewModel
    @State private var path: [Int] = []

    var body: some View {
        NavigationStack(path: $path) {
            FeatureBrowserView(
                catalog: model.catalog, images: model.catalogImages, missingReason: model.catalogMissingReason,
                initialQuery: model.browserInitialQuery, onOpen: { path.append($0) }, onClose: { model.sheet = nil })
                .toolbar(.hidden)
                .navigationDestination(for: Int.self) { feature in
                    if let catalog = model.catalog, let images = model.catalogImages {
                        FeatureDetailView(
                            detail: FeatureDetail(
                                feature: feature, catalog: catalog, images: images, firing: model.firing(of: feature) ?? [],
                                gridSide: model.gridSide),
                            onFindInCamera: { model.findInCamera(feature) }, onAblate: { model.openCausal(feature) },
                            onClose: { model.sheet = nil })
                    }
                }
        }
    }
}

/// S5 "Change": the current frame's top features.
private struct CausalFeaturePicker: View {
    let candidates: [(feature: Int, name: String)]
    var onSelect: (Int) -> Void
    var onClose: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Space.s) {
            HStack {
                Text("Ablate another feature").font(Tokens.TypeScale.title).foreground(Palette.primaryText)
                Spacer()
                CloseButton(action: onClose)
            }
            ForEach(candidates, id: \.feature) { candidate in
                Button { onSelect(candidate.feature) } label: {
                    HStack {
                        Text(candidate.name).font(Tokens.TypeScale.label).foreground(Palette.primaryText)
                        Spacer()
                        Image(systemName: "chevron.right").foreground(Palette.secondaryText)
                    }
                    .frame(minHeight: Tokens.Control.minimumTapTarget)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
        .padding(Tokens.Space.m)
        .background(Palette.surface.resolve(scheme))
    }
}
