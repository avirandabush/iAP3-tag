// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "AP3TagDomain",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "AP3TagDomain", targets: ["AP3TagDomain"]),
        .library(name: "AP3TagAdapters", targets: ["AP3TagAdapters"])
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
            path: "AP3Tag/Domain"
        ),
        .target(
            name: "AP3TagAdapters",
            dependencies: [
                "AP3TagDomain",
                .product(name: "AudioMarker", package: "swift-audio-marker")
            ],
            path: "Packages/AP3TagAdapters/Sources"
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
        )
    ]
)
