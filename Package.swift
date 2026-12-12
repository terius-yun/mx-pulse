// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MXPulse",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "MXPulseModel", swiftSettings: [.swiftLanguageMode(.v5)]),
        .target(name: "MXPulseCore", dependencies: ["MXPulseModel"], swiftSettings: [.swiftLanguageMode(.v5)]),
        .executableTarget(name: "MXPulse", dependencies: ["MXPulseCore"], swiftSettings: [.swiftLanguageMode(.v5)]),
        // A command line tool for checking the real mouse and the real log by hand.
        .executableTarget(name: "MXPulseProbe", dependencies: ["MXPulseCore"], swiftSettings: [.swiftLanguageMode(.v5)]),
        .testTarget(
            name: "MXPulseCoreTests",
            dependencies: ["MXPulseCore", "MXPulseModel"],
            resources: [.copy("Fixtures")],
            swiftSettings: [.swiftLanguageMode(.v5)]),
    ]
)
