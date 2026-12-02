// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "macTweak",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "macTweak", targets: ["macTweak"])
    ],
    targets: [
        .executableTarget(
            name: "macTweak",
            path: "Sources/macTweak",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("ServiceManagement")
            ]
        )
    ]
)
