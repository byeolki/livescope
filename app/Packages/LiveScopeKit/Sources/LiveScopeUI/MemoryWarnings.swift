import Foundation
import notify
#if os(iOS)
import UIKit
#endif

/// Calls `handler` on the main actor for UIKit's memory warning and for the system low-memory notification
/// (`com.apple.system.lowmemory`, which `simctl spawn <udid> notifyutil -p` can post to a simulator).
final class MemoryWarnings {
    private var token: Int32 = NOTIFY_TOKEN_INVALID
    private var observer: (any NSObjectProtocol)?

    init(handler: @escaping @MainActor () -> Void) {
        #if os(iOS)
        observer = NotificationCenter.default.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { handler() }
        }
        #endif
        notify_register_dispatch("com.apple.system.lowmemory", &token, .main) { _ in
            MainActor.assumeIsolated { handler() }
        }
    }

    isolated deinit {
        if token != NOTIFY_TOKEN_INVALID { notify_cancel(token) }
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }
}
