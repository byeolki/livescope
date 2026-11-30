import Foundation
import notify
#if os(iOS)
import UIKit
#endif

/// Calls `handler` on the main actor when memory runs low: UIKit's memory warning on iOS, the kernel's memory-pressure
/// warning on macOS, and the system low-memory notification (`com.apple.system.lowmemory`, which
/// `simctl spawn <udid> notifyutil -p` can post to a simulator). macOS delivers that one only when root posts it, so
/// performance runs on a Mac post `qaNotificationName` instead (`notifyutil -p me.byeolki.livescope.qa.memorywarning`).
final class MemoryWarnings {
    static let qaNotificationName = "me.byeolki.livescope.qa.memorywarning"

    private var tokens: [Int32] = []
    private var observer: (any NSObjectProtocol)?
    private var pressure: (any DispatchSourceMemoryPressure)?

    init(handler: @escaping @MainActor () -> Void) {
        #if os(iOS)
        observer = NotificationCenter.default.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { handler() }
        }
        #else
        let source = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)
        source.setEventHandler { MainActor.assumeIsolated { handler() } }
        source.activate()
        pressure = source
        #endif
        for name in ["com.apple.system.lowmemory", Self.qaNotificationName] {
            var token: Int32 = NOTIFY_TOKEN_INVALID
            notify_register_dispatch(name, &token, .main) { _ in
                MainActor.assumeIsolated { handler() }
            }
            if token != NOTIFY_TOKEN_INVALID { tokens.append(token) }
        }
    }

    isolated deinit {
        tokens.forEach { notify_cancel($0) }
        pressure?.cancel()
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }
}
