import LiveScopeUI
import SwiftUI

@main
struct LiveScopeMacApp: App {
    private let configuration = LaunchConfiguration.bundle(.main, arguments: ProcessInfo.processInfo.arguments, showsHUD: AppBuild.showsHUD)

    var body: some Scene {
        WindowGroup {
            RootView(configuration: configuration)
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
    #else
    static let showsHUD = false
    #endif
}
