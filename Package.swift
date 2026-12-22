// swift-tools-version: 6.2
import PackageDescription

let mode: [SwiftSetting] = [.swiftLanguageMode(.v5)]
var products: [Product] = []
var targets: [Target] = [
    // Pure mixing logic: no Apple frameworks, so it is testable anywhere.
    .target(name: "EbbCore", swiftSettings: mode),
    .testTarget(name: "EbbCoreTests", dependencies: ["EbbCore"], swiftSettings: mode),
]
#if os(macOS)
products.append(.executable(name: "Ebb", targets: ["Ebb"]))
targets.append(.executableTarget(name: "Ebb", dependencies: ["EbbCore"], swiftSettings: mode))
#endif

let package = Package(name: "Ebb", platforms: [.macOS(.v26)], products: products, targets: targets)
