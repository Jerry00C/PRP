// swift-tools-version:5.9
import PackageDescription

// PRP 账号 (docs/mocks/PRP_UI_Mock_v8_Auth.html, 2026-12-18): Supabase Auth login / register with an invite code /
// logout / delete account. Calls the Supabase REST endpoints directly (no SDK). Independent of Health, Finance, Mind.
let package = Package(
    name: "PRPAccount",
    platforms: [.iOS(.v16), .macOS(.v13)],
    products: [
        .library(name: "PRPAccount", targets: ["AccountDomain", "AccountClient"]),
    ],
    targets: [
        .target(name: "AccountDomain"),
        .target(name: "AccountClient", dependencies: ["AccountDomain"]),
        .testTarget(name: "AccountDomainTests", dependencies: ["AccountDomain"]),
        .testTarget(name: "AccountClientTests", dependencies: ["AccountDomain", "AccountClient"]),
    ]
)
