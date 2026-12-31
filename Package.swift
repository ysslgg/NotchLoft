// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "NotchLoft",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "NotchLoft", targets: ["NotchLoft"]),
        .executable(name: "notchloft-hook", targets: ["NotchLoftHook"]),
    ],
    targets: [
        // Langage commun à l'app et au programme que lancent les agents IA.
        .target(name: "AgentBridge", path: "Sources/AgentBridge"),
        .executableTarget(name: "NotchLoftHook", dependencies: ["AgentBridge"], path: "Sources/NotchLoftHook"),
        .executableTarget(
            name: "NotchLoft",
            dependencies: ["AgentBridge"],
            path: "Sources/NotchLoft"
        ),
        .testTarget(
            name: "NotchLoftTests",
            dependencies: ["NotchLoft", "AgentBridge"],
            path: "Tests/NotchLoftTests"
        )
    ]
)
