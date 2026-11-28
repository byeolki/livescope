import CoreML
import Foundation
import LiveScopeCore
import LiveScopeEngine
import Testing

/// Locates `app/Artifacts/` (filled by `scripts/fetch-artifacts.sh`) from this file's build-time path, so host-less
/// tests on macOS and on the iOS Simulator read the same set without a bundle.
enum TestArtifacts {
    static let skipReason: Comment = "run scripts/fetch-artifacts.sh --stub first"

    static let appDirectory = URL(filePath: #filePath)
        .deletingLastPathComponent() // Support
        .deletingLastPathComponent() // LiveScopeKitTests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent() // LiveScopeKit
        .deletingLastPathComponent() // Packages

    static let root: URL = {
        if let override = ProcessInfo.processInfo.environment["LIVESCOPE_ARTIFACTS"] { return URL(filePath: override) }
        return appDirectory.appending(path: "Artifacts")
    }()

    static let fixturesDirectory = appDirectory.appending(path: "Fixtures")

    static func package(_ role: ModelRole) -> URL {
        let name = switch role {
        case .encoder: "LiveScopeEncoder"
        case .topk: "LiveScopeTopK"
        case .tail: "LiveScopeTail"
        }
        return root.appending(path: "\(name).mlpackage")
    }

    static var isPresent: Bool {
        ModelRole.allCases.allSatisfy { FileManager.default.fileExists(atPath: package($0).path) }
            && FileManager.default.fileExists(atPath: root.appending(path: "FeatureCatalog/catalog.json").path)
    }

    static var hasFixtureFrame: Bool {
        FileManager.default.fileExists(atPath: root.appending(path: "fixtures/frame.jpg").path)
            && FileManager.default.fileExists(atPath: root.appending(path: "fixtures/frame-residual.npy").path)
    }

    /// Compiles the three packages once per test process and loads them as a validated `ModelSet`.
    static func modelSet() async throws -> ModelSet {
        try await CompiledStub.shared.modelSet()
    }
}

private actor CompiledStub {
    static let shared = CompiledStub()
    private var cached: Task<ModelSet, any Error>?

    func modelSet() async throws -> ModelSet {
        if let cached { return try await cached.value }
        let task = Task {
            let directory = FileManager.default.temporaryDirectory.appending(path: "livescope-tests-\(ProcessInfo.processInfo.processIdentifier)")
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            var compiled: [ModelRole: URL] = [:]
            for role in ModelRole.allCases {
                let temporary = try await MLModel.compileModel(at: TestArtifacts.package(role))
                let destination = directory.appending(path: temporary.lastPathComponent)
                try? FileManager.default.removeItem(at: destination)
                try FileManager.default.moveItem(at: temporary, to: destination)
                compiled[role] = destination
            }
            let urls = ModelURLs(
                encoder: compiled[.encoder]!, topk: compiled[.topk]!, tail: compiled[.tail]!,
                catalogDirectory: TestArtifacts.root.appending(path: "FeatureCatalog"))
            return try await ModelSet.load(from: urls)
        }
        cached = task
        return try await task.value
    }
}
