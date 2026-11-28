import LiveScopeUI
import SwiftUI

@main
struct LiveScopeApp: App {
    private let configuration = LaunchConfiguration.bundle(.main, arguments: ProcessInfo.processInfo.arguments, showsHUD: AppBuild.showsHUD)

    var body: some Scene {
        WindowGroup {
            RootView(configuration: configuration)
        }
    }
}

enum AppBuild {
    /// The HUD is on by default in debug builds and off in release (01 S1); Settings toggles it from w2.
    #if DEBUG
    static let showsHUD = true
    #else
    static let showsHUD = false
    #endif
}
