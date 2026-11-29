import CoreML
import Foundation
import LiveScopeCore
import LiveScopeEngine
import Testing

/// Locates `app/Artifacts/` (filled by `scripts/fetch-artifacts.sh`) from this file's build-time path, so host-less
/// tests on macOS and on the iOS Simulator read the same set without a bundle.
enum TestArtifacts {
    static var skipReason: Comment {
        if let contract = installedContract, contract != expectedContractVersion {
            return "app/Artifacts holds a contract-\(contract) set; fetch a contract-\(expectedContractVersion) set with scripts/fetch-artifacts.sh"
        }
        return "run scripts/fetch-artifacts.sh --stub first"
    }

    /// The installed catalog's contract version, read without decoding the whole catalog.
    static var installedContract: Int? {
        guard let data = try? Data(contentsOf: root.appending(path: "FeatureCatalog/catalog.json")),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return json["contract"] as? Int
    }

    /// `app/`, five levels above `Tests/LiveScopeKitTests/Support/`.
    static let appDirectory = URL(filePath: #filePath)
        .deletingLastPathComponent()
        .appending(path: "../../../../..")
        .standardizedFileURL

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

    /// A complete set of the contract this build expects is installed.
    static var isPresent: Bool {
        ModelRole.allCases.allSatisfy { FileManager.default.fileExists(atPath: package($0).path) }
            && installedContract == expectedContractVersion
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
