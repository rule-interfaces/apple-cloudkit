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
        .library(name: "Apple CloudKit Sync", targets: ["Apple CloudKit Sync"]),
        .library(name: "Apple CloudKit Sync UIKit", targets: ["Apple CloudKit Sync UIKit"]),
        .library(name: "Apple CloudKit Sync Test Support", targets: ["Apple CloudKit Sync Test Support"]),
    ],
    traits: [
        .trait(name: "Sync", description: "Apple CloudKit Sync: CKSyncEngine over a local store of sync"),
        .trait(name: "SQLite", description: "With Sync: the tests of Apple CloudKit Sync over the SQLite store of sync"),
    ],
    dependencies: [
        .package(url: "https://github.com/rule-codes/apple-publications", branch: "main"),
        .package(url: "https://github.com/rule-codes/byte", branch: "main"),
        .package(url: "https://github.com/rule-codes/cardinal", branch: "main"),
        .package(url: "https://github.com/rule-codes/clock", branch: "main"),
        .package(url: "https://github.com/rule-codes/interface", branch: "main"),
        .package(url: "https://github.com/rule-codes/iso-9075-2", branch: "main"),
        .package(url: "https://github.com/rule-codes/iso-9075-3", branch: "main", traits: ["Interface"]),
        .package(url: "https://github.com/rule-codes/nist-fips-180", branch: "main"),
        .package(url: "https://github.com/rule-codes/path", branch: "main"),
        .package(url: "https://github.com/rule-codes/sql", branch: "main"),
        .package(url: "https://github.com/rule-codes/sqlite", branch: "main", traits: ["SQL"]),
        .package(
            url: "https://github.com/rule-codes/sync",
            branch: "main",
            traits: [.trait(name: "SQLite", condition: .when(traits: ["SQLite"]))]
        ),
        .package(url: "https://github.com/rule-codes/throttle", branch: "main"),
        .package(url: "https://github.com/rule-codes/time", branch: "main"),
    ],
    targets: [
        .target(
            name: "Apple CloudKit",
            dependencies: [
                .product(name: "Apple", package: "apple-publications"),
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
        .target(
            name: "Apple CloudKit Sync",
            dependencies: [
                .target(name: "Apple CloudKit"),
                .product(name: "Cardinal", package: "cardinal", condition: .when(traits: ["Sync"])),
                .product(name: "Clock Concurrency", package: "clock", condition: .when(traits: ["Sync"])),
                .product(name: "NIST FIPS 180", package: "nist-fips-180", condition: .when(traits: ["Sync"])),
                .product(name: "Sync", package: "sync", condition: .when(traits: ["Sync"])),
                .product(name: "Throttle", package: "throttle", condition: .when(traits: ["Sync"])),
                .product(name: "Time Foundation Integration", package: "time", condition: .when(traits: ["Sync"])),
            ]
        ),
        .target(
            name: "Apple CloudKit Sync UIKit",
            dependencies: [
                .target(name: "Apple CloudKit Sync")
            ]
        ),
        .target(
            name: "Apple CloudKit Sync Test Support",
            dependencies: [
                .target(name: "Apple CloudKit Sync"),
                .target(name: "Apple CloudKit Test Support"),
            ]
        ),
        .testTarget(
            name: "Apple CloudKit Sync Tests",
            dependencies: [
                .target(name: "Apple CloudKit Sync"),
                .target(name: "Apple CloudKit Sync Test Support"),
                .product(name: "Byte", package: "byte", condition: .when(traits: ["SQLite"])),
                .product(name: "Clock Concurrency", package: "clock", condition: .when(traits: ["SQLite"])),
                .product(name: "ISO 9075-2", package: "iso-9075-2", condition: .when(traits: ["SQLite"])),
                .product(name: "ISO 9075-3", package: "iso-9075-3", condition: .when(traits: ["SQLite"])),
                .product(name: "Path", package: "path", condition: .when(traits: ["SQLite"])),
                .product(name: "SQL", package: "sql", condition: .when(traits: ["SQLite"])),
                .product(name: "SQL Macros", package: "sql", condition: .when(traits: ["SQLite"])),
                .product(name: "SQLite", package: "sqlite", condition: .when(traits: ["SQLite"])),
                .product(name: "SQLite SQL", package: "sqlite", condition: .when(traits: ["SQLite"])),
                .product(name: "Sync SQLite", package: "sync", condition: .when(traits: ["SQLite"])),
                .product(name: "Throttle", package: "throttle", condition: .when(traits: ["SQLite"])),
                .product(name: "Time", package: "time", condition: .when(traits: ["SQLite"])),
            ],
            resources: [.copy("Fixtures")]
        ),
        .testTarget(
            name: "Apple CloudKit Tests",
            dependencies: [
                .target(name: "Apple CloudKit"),
                .target(name: "Apple CloudKit Test Support"),
                .product(name: "Clock Concurrency", package: "clock"),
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
