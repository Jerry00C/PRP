// swift-tools-version:5.9
import PackageDescription

// PRP Finance (钱袋 + 家当). Reads Health only through its public types and date tools (PRPHealth is not modified).
let package = Package(
    name: "PRPFinance",
    platforms: [.iOS(.v16), .macOS(.v13)],
    products: [
        .library(name: "PRPFinance", targets: ["FinanceModel", "FinanceDomain", "FinanceStore"]),
    ],
    dependencies: [
        .package(path: "../PRPHealth"),
    ],
    targets: [
        .target(name: "FinanceModel"),
        .target(name: "FinanceDomain", dependencies: ["FinanceModel", .product(name: "PRPHealth", package: "PRPHealth")]),
        .target(name: "FinanceStore", dependencies: ["FinanceModel"]),
        .testTarget(name: "FinanceDomainTests", dependencies: ["FinanceModel", "FinanceDomain", .product(name: "PRPHealth", package: "PRPHealth")]),
        .testTarget(name: "FinanceStoreTests", dependencies: ["FinanceModel", "FinanceDomain", "FinanceStore"]),
    ]
)
