// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Orbital",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "OrbitalCore", path: "Sources/OrbitalCore"),
        .executableTarget(name: "Orbital", dependencies: ["OrbitalCore"], path: "Sources/Orbital"),
        .executableTarget(name: "OrbitalWatchdog", path: "Sources/OrbitalWatchdog"),
        .testTarget(name: "OrbitalTests", dependencies: ["OrbitalCore"], path: "Tests/OrbitalTests"),
    ]
)
