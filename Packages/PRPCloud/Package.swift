// swift-tools-version:5.9
import PackageDescription

// PRP 云端数据: Health and 一念 live in Supabase behind the PRP backend (backend/). CloudCore is the App's client for
// the backend (API) and the row transport; HealthCloud turns rows back into state.
let package = Package(
    name: "PRPCloud",
    platforms: [.iOS(.v16), .macOS(.v13)],
    products: [
        .library(name: "PRPCloud", targets: ["CloudCore", "HealthCloud"]),
    ],
    dependencies: [
        .package(path: "../PRPHealth"),
    ],
    targets: [
        .target(name: "CloudCore"),
        .target(name: "HealthCloud", dependencies: ["CloudCore", .product(name: "PRPHealth", package: "PRPHealth")]),
    ]
)
