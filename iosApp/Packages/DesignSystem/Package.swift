// swift-tools-version: 5.9
import PackageDescription

// No dependency: the Live Activity widget extension links this package, and its process must not load SharedKit.
let package = Package(
    name: "DesignSystem",
    defaultLocalization: "en",
    platforms: [.iOS("26.5")],
    products: [
        .library(name: "DesignSystem", targets: ["DesignSystem"])
    ],
    targets: [
        .target(
            name: "DesignSystem",
            resources: [.process("Localizable.xcstrings"), .process("Colors.xcassets")]
        ),
        .testTarget(
            name: "DesignSystemTests",
            dependencies: ["DesignSystem"]
        )
    ]
)
