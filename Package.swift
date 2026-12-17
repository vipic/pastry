// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "Pastry",
    platforms: [
        .macOS("26.0")
    ],
    products: [
        .executable(
            name: "Pastry",
            targets: ["Pastry"]
        ),
        .executable(
            name: "PastryReleaseSmoke",
            targets: ["PastryReleaseSmoke"]
        ),
    ],
    dependencies: [],
    targets: [
        .executableTarget(
            name: "Pastry",
            path: "Sources/Pastry",
            resources: [.process("Resources")],
            linkerSettings: [
                .linkedLibrary("sqlite3"),
                .linkedFramework("Security"),
                .linkedFramework("EventKit"),
            ]
        ),
        .testTarget(
            name: "PastryTests",
            dependencies: ["Pastry"],
            path: "Tests/PastryTests"
        ),
        .executableTarget(
            name: "PastryReleaseSmoke",
            path: "Sources/PastryReleaseSmoke",
            linkerSettings: [.linkedFramework("AppKit")]
        ),
    ],
    swiftLanguageModes: [.v6]
)
