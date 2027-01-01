// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Vela",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Vela", targets: ["Vela"]),
        .executable(name: "vela-hook", targets: ["VelaHook"]),
    ],
    targets: [
        // Langage commun à l'app et au programme que lancent les agents IA.
        .target(name: "AgentBridge", path: "Sources/AgentBridge"),
        .executableTarget(name: "VelaHook", dependencies: ["AgentBridge"], path: "Sources/VelaHook"),
        .executableTarget(
            name: "Vela",
            dependencies: ["AgentBridge"],
            path: "Sources/Vela"
        ),
        .testTarget(
            name: "VelaTests",
            dependencies: ["Vela", "AgentBridge"],
            path: "Tests/VelaTests"
        )
    ]
)
