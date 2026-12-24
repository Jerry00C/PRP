// swift-tools-version:5.9
import PackageDescription

// PRP 一念 (Mind): the shapes the App shows. Rules and computed values live in the backend (backend/src/prp_backend/mind).
let package = Package(
    name: "PRPMind",
    platforms: [.iOS(.v16), .macOS(.v13)],
    products: [
        .library(name: "PRPMind", targets: ["MindModel"]),
    ],
    targets: [
        .target(name: "MindModel"),
    ]
)
