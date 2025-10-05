// swift-tools-version:6.2
import PackageDescription

let package = Package(
    name: "TaskHarbor",
    platforms: [
        .macOS(.v26)
    ],
//    products: [
//        .library(name: "TaskHarborCore", targets: ["TaskHarborCore"])
//    ],
    dependencies: [
        // 💧 A server-side Swift web framework.
        .package(url: "https://github.com/vapor/vapor.git", from: "4.117.0"),
        // 🗄 An ORM for SQL and NoSQL databases.
        .package(url: "https://github.com/vapor/fluent.git", from: "4.13.0"),
        // 🪶 Fluent driver for SQLite.
        .package(url: "https://github.com/vapor/fluent-sqlite-driver.git", from: "4.8.1"),
        // 🍃 An expressive, performant, and extensible templating language built for Swift.
        .package(url: "https://github.com/vapor/leaf.git", from: "4.5.1"),
        // 🔵 Non-blocking, event-driven networking for Swift. Used for custom executors
        .package(url: "https://github.com/apple/swift-nio.git", from: "2.86.2"),
        .package(url: "https://github.com/swiftlang/swift-testing.git", branch: "main"),
        // yaml
        .package(url: "https://github.com/jpsim/Yams.git", from: "6.1.0"),
        // subprocess
        .package(url: "https://github.com/swiftlang/swift-subprocess.git", branch: "main"),
    ],
    targets: [
        .target(
            name: "TaskHarborCore",
            dependencies: [
                .product(name: "Fluent", package: "fluent"),
                .product(name: "Vapor", package: "vapor"),
                .product(name: "Yams", package: "yams"),
                .product(name: "Subprocess", package: "swift-subprocess")
            ],
            swiftSettings: swiftSettings
        ),
        .executableTarget(
            name: "TaskHarbor",
            dependencies: [
                "TaskHarborCore",
                .product(name: "Fluent", package: "fluent"),
                .product(name: "FluentSQLiteDriver", package: "fluent-sqlite-driver"),
                .product(name: "Leaf", package: "leaf"),
                .product(name: "Vapor", package: "vapor"),
                .product(name: "NIOCore", package: "swift-nio"),
                .product(name: "NIOPosix", package: "swift-nio"),
                .product(name: "Testing", package: "swift-testing")
            ],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "TaskHarborTests",
            dependencies: [
                .target(name: "TaskHarbor"),
                .product(name: "VaporTesting", package: "vapor"),
            ],
            swiftSettings: swiftSettings
        )
    ]
)

var swiftSettings: [SwiftSetting] { [
    .enableUpcomingFeature("ExistentialAny"),
] }
