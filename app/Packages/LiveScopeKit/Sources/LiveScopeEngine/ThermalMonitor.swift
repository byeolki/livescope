import Foundation
import LiveScopeCore

/// Publishes the device thermal state from `ProcessInfo.thermalStateDidChangeNotification`.
public enum ThermalMonitor {
    public static var current: ThermalLevel { level(ProcessInfo.processInfo.thermalState) }

    /// Yields the current level, then every change.
    public static func levels() -> AsyncStream<ThermalLevel> {
        AsyncStream { continuation in
            continuation.yield(current)
            let task = Task {
                for await _ in NotificationCenter.default.notifications(named: ProcessInfo.thermalStateDidChangeNotification) {
                    continuation.yield(current)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    static func level(_ state: ProcessInfo.ThermalState) -> ThermalLevel {
        switch state {
        case .nominal: .nominal
        case .fair: .fair
        case .serious: .serious
        case .critical: .critical
        @unknown default: .serious
        }
    }
}
