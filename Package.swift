// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Pulsebar",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "PulsebarCore", linkerSettings: [.linkedLibrary("IOReport"), .linkedFramework("IOKit")]),
        .executableTarget(name: "Pulsebar", dependencies: ["PulsebarCore"], swiftSettings: [.defaultIsolation(MainActor.self)]),
        // A plain executable: XCTest and Swift Testing both need full Xcode.
        .executableTarget(name: "PulsebarChecks", dependencies: ["PulsebarCore"], swiftSettings: [.defaultIsolation(MainActor.self)]),
    ]
)
