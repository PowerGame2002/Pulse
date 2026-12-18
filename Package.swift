// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Pulse",
    defaultLocalization: "en",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Pulse", targets: ["Pulse"]),
        .executable(name: "PulseFanHelper", targets: ["PulseFanHelper"]),
    ],
    targets: [
        .target(
            name: "CPulseSystem",
            linkerSettings: [.linkedFramework("IOKit"), .linkedFramework("CoreFoundation")]
        ),
        .target(
            name: "PulseCore",
            dependencies: ["CPulseSystem"],
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("SystemConfiguration"),
            ]
        ),
        .executableTarget(
            name: "Pulse",
            dependencies: ["PulseCore"]
        ),
        .executableTarget(
            name: "PulseFanHelper",
            dependencies: ["PulseCore", "CPulseSystem"],
            // A plain single-threaded daemon on the main queue.
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "PulseCoreTests",
            dependencies: ["PulseCore"]
        ),
    ]
)
