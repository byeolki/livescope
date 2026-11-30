import LiveScopeUI
import SwiftUI

@main
struct LiveScopeMacApp: App {
    /// One view model for the process (the App is built once; views may be rebuilt).
    @State private var model = LiveViewModel(configuration: Self.configuration)

    private static let configuration: LaunchConfiguration = {
        var configuration = LaunchConfiguration.bundle(.main, arguments: ProcessInfo.processInfo.arguments, showsHUD: AppBuild.showsHUD)
        configuration.showsDebugCounters = AppBuild.isDebug
        return configuration
    }()

    var body: some Scene {
        WindowGroup {
            PhoneScaledLayout(designSize: PhoneWindow.minimumSize) { RootView(model: model) }
                .frame(minWidth: PhoneWindow.minimumSize.width, minHeight: PhoneWindow.minimumSize.height)
                .aspectRatio(PhoneWindow.minimumSize, contentMode: .fit)
        }
        .windowResizability(.contentMinSize)
        .defaultSize(PhoneWindow.minimumSize)
    }
}

/// The phone layout in a fixed-aspect window (05 section 10).
enum PhoneWindow {
    static let minimumSize = CGSize(width: 430, height: 900)
}

enum AppBuild {
    #if DEBUG
    static let showsHUD = true
    static let isDebug = true
    #else
    static let showsHUD = false
    static let isDebug = false
    #endif
}
