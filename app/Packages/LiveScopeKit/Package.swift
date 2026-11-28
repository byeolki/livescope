// swift-tools-version: 6.2
import PackageDescription

let strictSettings: [SwiftSetting] = [
    .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
    .enableUpcomingFeature("InferIsolatedConformances"),
]

let package = Package(
    name: "LiveScopeKit",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "LiveScopeKit", targets: ["LiveScopeCore", "LiveScopeEngine", "LiveScopeRender", "LiveScopeUI"]),
    ],
    targets: [
        .target(name: "LiveScopeCore", swiftSettings: strictSettings),
        .target(name: "LiveScopeEngine", dependencies: ["LiveScopeCore"], swiftSettings: strictSettings),
        .target(name: "LiveScopeRender", dependencies: ["LiveScopeCore"], swiftSettings: strictSettings),
        .target(
            name: "LiveScopeUI",
            dependencies: ["LiveScopeCore", "LiveScopeEngine", "LiveScopeRender"],
            swiftSettings: strictSettings + [.defaultIsolation(MainActor.self)]
        ),
        .testTarget(
            name: "LiveScopeKitTests",
            dependencies: ["LiveScopeCore", "LiveScopeEngine", "LiveScopeRender"],
            swiftSettings: strictSettings
        ),
        .testTarget(
            name: "LiveScopeSnapshotTests",
            dependencies: ["LiveScopeCore", "LiveScopeEngine", "LiveScopeRender", "LiveScopeUI"],
            swiftSettings: strictSettings + [.defaultIsolation(MainActor.self)]
        ),
    ],
    swiftLanguageModes: [.v6]
)
