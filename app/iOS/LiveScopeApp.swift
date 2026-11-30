import LiveScopeUI
import SwiftUI

@main
struct LiveScopeApp: App {
    /// One view model for the process (the App is built once; views may be rebuilt).
    @State private var model = LiveViewModel(configuration: Self.configuration)

    private static let configuration: LaunchConfiguration = {
        var configuration = LaunchConfiguration.bundle(.main, arguments: ProcessInfo.processInfo.arguments, showsHUD: AppBuild.showsHUD)
        configuration.showsDebugCounters = AppBuild.isDebug
        return configuration
    }()

    var body: some Scene {
        WindowGroup {
            RootView(model: model)
        }
    }
}

enum AppBuild {
    /// The HUD is on by default in debug builds and off in release (01 S1); Settings toggles it from w2.
    #if DEBUG
    static let showsHUD = true
    static let isDebug = true
    #else
    static let showsHUD = false
    static let isDebug = false
    #endif
}
