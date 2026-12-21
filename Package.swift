// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "AP3TagDomain",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "AP3TagDomain", targets: ["AP3TagDomain"]),
        .library(name: "AP3TagAdapters", targets: ["AP3TagAdapters"]),
        .library(name: "AP3TagLibrary", targets: ["AP3TagLibrary"]),
        .library(name: "AP3TagApplication", targets: ["AP3TagApplication"])
    ],
    dependencies: [
        .package(
            url: "https://github.com/atelier-socle/swift-audio-marker",
            exact: "0.1.1"
        )
    ],
    targets: [
        .target(
            name: "AP3TagDomain",
            path: "Packages/AP3TagDomain/Sources"
        ),
        .target(
            name: "AP3TagAdapters",
            dependencies: [
                "AP3TagDomain",
                .product(name: "AudioMarker", package: "swift-audio-marker")
            ],
            path: "Packages/AP3TagAdapters/Sources"
        ),
        .target(
            name: "AP3TagLibrary",
            path: "Packages/AP3TagLibrary/Sources"
        ),
        .target(
            name: "AP3TagApplication",
            dependencies: [
                "AP3TagDomain",
                "AP3TagAdapters",
                "AP3TagLibrary"
            ],
            path: "Packages/AP3TagApplication/Sources"
        ),
        .testTarget(
            name: "AP3TagDomainTests",
            dependencies: ["AP3TagDomain"],
            path: "Tests/AP3TagDomainTests"
        ),
        .testTarget(
            name: "AP3TagAdapterTests",
            dependencies: [
                "AP3TagAdapters",
                .product(name: "AudioMarker", package: "swift-audio-marker")
            ],
            path: "Packages/AP3TagAdapters/Tests"
        ),
        .testTarget(
            name: "AP3TagLibraryTests",
            dependencies: ["AP3TagLibrary"],
            path: "Packages/AP3TagLibrary/Tests"
        ),
        .testTarget(
            name: "AP3TagApplicationTests",
            dependencies: [
                "AP3TagApplication",
                "AP3TagDomain",
                "AP3TagAdapters",
                "AP3TagLibrary"
            ],
            path: "Packages/AP3TagApplication/Tests"
        )
    ]
)
