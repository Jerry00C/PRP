// swift-tools-version:5.9
import PackageDescription

// PRP home-screen widget (icons/icon_pkg/README.md). `WidgetModel` has no dependencies and is all the widget
// extension links: the shared JSON, the mood themes, the display text and the deep links. `WidgetBuilder` builds
// that JSON in the App from Health + Finance (read only). `WidgetUI` is the SwiftUI layout of the large widget
// (boards/Widget.html), kept out of the extension so tests can render it.
let package = Package(
    name: "PRPWidget",
    platforms: [.iOS(.v16), .macOS(.v13)],
    products: [
        .library(name: "PRPWidgetModel", targets: ["WidgetModel"]),
        .library(name: "PRPWidgetBuilder", targets: ["WidgetBuilder"]),
        .library(name: "PRPWidgetUI", targets: ["WidgetModel", "WidgetUI"]),
    ],
    dependencies: [
        .package(path: "../PRPHealth"),
        .package(path: "../PRPFinance"),
    ],
    targets: [
        .target(name: "WidgetModel"),
        .target(name: "WidgetUI", dependencies: ["WidgetModel"]),
        .target(name: "WidgetBuilder", dependencies: ["WidgetModel", .product(name: "PRPHealth", package: "PRPHealth"),
                                                      .product(name: "PRPFinance", package: "PRPFinance")]),
        .testTarget(name: "WidgetModelTests", dependencies: ["WidgetModel"]),
        .testTarget(name: "WidgetUITests", dependencies: ["WidgetModel", "WidgetUI"]),
        .testTarget(name: "WidgetBuilderTests", dependencies: ["WidgetModel", "WidgetBuilder",
                                                               .product(name: "PRPFinance", package: "PRPFinance")]),
    ]
)
