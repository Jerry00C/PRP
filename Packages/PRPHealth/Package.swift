// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "PRPHealth",
    platforms: [.iOS(.v16), .macOS(.v13)],
    products: [
        .library(name: "PRPHealth", targets: ["HealthModel", "HealthDomain", "HealthRuntime"]),
    ],
    targets: [
        .target(name: "HealthModel"),
        .target(name: "HealthDomain", dependencies: ["HealthModel"]),
        .target(name: "HealthRuntime", dependencies: ["HealthModel", "HealthDomain"]),
    ]
)
