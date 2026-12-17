// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "FocusRide",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "FocusRide", targets: ["FocusRide"])],
    targets: [
        .target(name: "RideCore", resources: [.process("Resources")]),
        .executableTarget(name: "FocusRide", dependencies: ["RideCore"]),
        .testTarget(name: "RideCoreTests", dependencies: ["RideCore"])
    ]
)
