// swift-tools-version: 6.2
import PackageDescription

// ADR-0005: every target enables the same upcoming features, in Swift 6 mode.
let swiftSettings: [SwiftSetting] = [
    .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
    .enableUpcomingFeature("InferIsolatedConformances"),
    .enableUpcomingFeature("MemberImportVisibility"),
]

// ADR-0005: BikeComponentsUI and its tests are main-actor by default.
let mainActorSwiftSettings = swiftSettings + [.defaultIsolation(MainActor.self)]

let package = Package(
    name: "BikeComponentsKit",
    // ADR-0018: English is the source language of BikeComponentsUI's string catalog.
    defaultLocalization: "en",
    // ADR-0002: the latest iOS release only, written as a string for the point release.
    platforms: [.iOS("27.2")],
    products: [
        // ADR-0004: the one product the app links; it lists every library target.
        .library(name: "BikeComponentsKit", targets: ["BikeComponentsCore", "BikeComponentsUI"]),
    ],
    targets: [
        .target(name: "BikeComponentsCore", swiftSettings: swiftSettings),
        .target(
            name: "BikeComponentsUI",
            dependencies: ["BikeComponentsCore"],
            swiftSettings: mainActorSwiftSettings,
        ),
        // ADR-0012: shared fakes and builders for test targets. Not in the product.
        .target(
            name: "BikeComponentsTestSupport",
            dependencies: ["BikeComponentsCore"],
            swiftSettings: swiftSettings,
        ),
        .testTarget(
            name: "BikeComponentsCoreTests",
            dependencies: ["BikeComponentsCore", "BikeComponentsTestSupport"],
            swiftSettings: swiftSettings,
        ),
        .testTarget(
            name: "BikeComponentsUITests",
            dependencies: ["BikeComponentsUI"],
            swiftSettings: mainActorSwiftSettings,
        ),
    ],
)
