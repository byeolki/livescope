import LiveScopeUI
import SwiftUI

@main
struct LiveScopeMacApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
                .frame(minWidth: 430, minHeight: 900)
        }
        .windowResizability(.contentMinSize)
    }
}
