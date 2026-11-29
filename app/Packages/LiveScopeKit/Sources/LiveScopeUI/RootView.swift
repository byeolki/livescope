import SwiftUI

/// Root of the phone layout shared by the iOS app and the Mac window.
public struct RootView: View {
    @State private var model: LiveViewModel
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL

    public init(configuration: LaunchConfiguration) {
        _model = State(initialValue: LiveViewModel(configuration: configuration))
    }

    public var body: some View {
        GeometryReader { proxy in
            LiveScreen(content: model.content, frame: model.frame, actions: actions, insets: proxy.safeAreaInsets)
                .ignoresSafeArea()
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
                    detail: FeatureDetail(feature: feature, catalog: catalog, images: images),
                    onFindInCamera: { model.findInCamera(feature) }, onClose: { model.sheet = nil })
            }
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
                onOpen: { path.append($0) }, onClose: { model.sheet = nil })
                .toolbar(.hidden)
                .navigationDestination(for: Int.self) { feature in
                    if let catalog = model.catalog, let images = model.catalogImages {
                        FeatureDetailView(
                            detail: FeatureDetail(feature: feature, catalog: catalog, images: images),
                            onFindInCamera: { model.findInCamera(feature) }, onClose: { model.sheet = nil })
                    }
                }
        }
    }
}
