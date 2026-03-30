// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "patchd",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "patchd", targets: ["Daemon"]),
        .executable(name: "patchctl", targets: ["CLI"]),
        .library(name: "PatchdCore", targets: ["Core"]),
    ],
    dependencies: [],
    targets: [
        // MARK: Core library — domain types, protocols, orchestration
        .target(
            name: "Core",
            dependencies: [],
            path: "Sources/Core",
            swiftSettings: [
                .enableUpcomingFeature("StrictConcurrency")
            ]
        ),

        // MARK: Reasoning engine implementations
        .target(
            name: "ReasoningEngines",
            dependencies: ["Core"],
            path: "Sources/ReasoningEngines",
            swiftSettings: [
                .enableUpcomingFeature("StrictConcurrency")
            ]
        ),

        // MARK: Reporting sinks
        .target(
            name: "Reporting",
            dependencies: ["Core"],
            path: "Sources/Reporting"
        ),

        // MARK: Daemon entry point
        .executableTarget(
            name: "Daemon",
            dependencies: ["Core", "ReasoningEngines", "Reporting"],
            path: "Sources/Daemon"
        ),

        // MARK: CLI tool (patchctl)
        .executableTarget(
            name: "CLI",
            dependencies: ["Core", "ReasoningEngines", "Reporting"],
            path: "Sources/CLI"
        ),

        // MARK: Tests
        .testTarget(
            name: "CoreTests",
            dependencies: ["Core"],
            path: "Tests/CoreTests"
        ),
        .testTarget(
            name: "InventoryTests",
            dependencies: ["Core"],
            path: "Tests/InventoryTests"
        ),
        .testTarget(
            name: "ExecutorTests",
            dependencies: ["Core"],
            path: "Tests/ExecutorTests"
        ),
        .testTarget(
            name: "ReasoningEngineTests",
            dependencies: ["Core", "ReasoningEngines"],
            path: "Tests/ReasoningEngineTests"
        ),
    ]
)
