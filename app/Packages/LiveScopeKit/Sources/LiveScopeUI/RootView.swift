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
        .task { model.start() }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background: model.suspend()
            case .active: model.resume()
            default: break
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
