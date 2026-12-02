// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "macTweak",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "macTweak", targets: ["macTweak"]),
        .executable(name: "macTweakHelper", targets: ["macTweakHelper"])
    ],
    targets: [
        // Thin C shim over the AppleSMC user client (from Breeze).
        .target(
            name: "CSMC",
            linkerSettings: [
                .linkedFramework("IOKit")
            ]
        ),
        // Shared SMC access, thermal sensors, fan curves, and helper protocol.
        .target(
            name: "BreezeCore",
            dependencies: ["CSMC"],
            linkerSettings: [
                .linkedFramework("Security")
            ]
        ),
        // Privileged launchd daemon that performs SMC fan writes on behalf of macTweak.
        .executableTarget(
            name: "macTweakHelper",
            dependencies: ["BreezeCore"]
        ),
        // Main macTweak menu bar application.
        .executableTarget(
            name: "macTweak",
            dependencies: ["BreezeCore"],
            path: "Sources/macTweak",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("IOKit"),
                .linkedFramework("ServiceManagement")
            ]
        ),
        .testTarget(
            name: "BreezeCoreTests",
            dependencies: ["BreezeCore"]
        )
    ]
)
