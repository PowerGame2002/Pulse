// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Pulse",
    defaultLocalization: "en",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Pulse", targets: ["Pulse"]),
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
        .testTarget(
            name: "PulseCoreTests",
            dependencies: ["PulseCore"]
        ),
    ]
)
