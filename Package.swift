// swift-tools-version: 6.4

import PackageDescription

let package = Package(
    name: "apple-cloudkit",
    platforms: [
        .macOS(.v27),
        .iOS(.v27),
        .tvOS(.v27),
        .watchOS(.v27),
        .visionOS(.v27),
    ],
    products: [
        .library(name: "Apple CloudKit", targets: ["Apple CloudKit"]),
        .library(name: "Apple CloudKit Test Support", targets: ["Apple CloudKit Test Support"]),
    ],
    dependencies: [
        .package(url: "https://github.com/rule-codes/apple", branch: "main"),
        .package(url: "https://github.com/rule-codes/cardinal", branch: "main"),
        .package(url: "https://github.com/rule-codes/clock", branch: "main"),
        .package(url: "https://github.com/rule-codes/interface", branch: "main"),
        .package(url: "https://github.com/rule-codes/throttle", branch: "main"),
    ],
    targets: [
        .target(
            name: "Apple CloudKit",
            dependencies: [
                .product(name: "Apple", package: "apple"),
                .product(name: "Cardinal", package: "cardinal"),
                .product(name: "Clock Concurrency", package: "clock"),
                .product(name: "Interface", package: "interface"),
                .product(name: "Throttle", package: "throttle"),
            ]
        ),
        .target(
            name: "Apple CloudKit Test Support",
            dependencies: [
                .target(name: "Apple CloudKit")
            ]
        ),
        .testTarget(
            name: "Apple CloudKit Tests",
            dependencies: [
                .target(name: "Apple CloudKit"),
                .target(name: "Apple CloudKit Test Support"),
                .product(name: "Clock Concurrency", package: "clock"),
                .product(name: "Interface", package: "interface"),
                .product(name: "Throttle", package: "throttle"),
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
