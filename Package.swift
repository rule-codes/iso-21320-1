// swift-tools-version: 6.4

import PackageDescription

let package = Package(
    name: "iso-21320-1",
    platforms: [
        .macOS(.v27),
        .iOS(.v27),
        .tvOS(.v27),
        .watchOS(.v27),
        .visionOS(.v27),
    ],
    products: [
        .library(name: "ISO 21320-1", targets: ["ISO 21320-1"]),
        .library(name: "ISO 21320-1 File System", targets: ["ISO 21320-1 File System"]),
    ],
    traits: [
        .trait(
            name: "FileSystem",
            description: "ISO 21320-1 File System: a directory becomes a ZIP file, and a ZIP file a directory"
        )
    ],
    dependencies: [
        .package(
            url: "https://github.com/rule-codes/iso-21320",
            branch: "main",
            traits: [.trait(name: "FileSystem", condition: .when(traits: ["FileSystem"]))]
        )
    ],
    targets: [
        .target(
            name: "ISO 21320-1",
            dependencies: [
                .product(name: "ISO 21320", package: "iso-21320")
            ]
        ),
        .target(
            name: "ISO 21320-1 File System",
            dependencies: [
                .target(name: "ISO 21320-1"),
                .product(name: "ISO 21320 File System", package: "iso-21320", condition: .when(traits: ["FileSystem"])),
            ]
        ),
        .testTarget(
            name: "ISO 21320-1 Tests",
            dependencies: [
                .target(name: "ISO 21320-1")
            ]
        ),
    ],
    swiftLanguageModes: [.v6]
)

for target in package.targets where ![.system, .binary, .plugin, .macro].contains(target.type) {
    target.swiftSettings =
        (target.swiftSettings ?? []) + [
            .strictMemorySafety(),
            .enableUpcomingFeature("ExistentialAny"),
            .enableUpcomingFeature("InternalImportsByDefault"),
            .enableUpcomingFeature("MemberImportVisibility"),
            .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
            .enableUpcomingFeature("InferIsolatedConformances"),
            .enableExperimentalFeature("Lifetimes"),
            .treatAllWarnings(as: .error),
        ]
}
