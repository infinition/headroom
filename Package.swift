// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Headroom",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "HeadroomCore", targets: ["HeadroomCore"]),
        .executable(name: "Headroom", targets: ["Headroom"])
    ],
    targets: [
        .target(
            name: "HeadroomCore",
            path: "Sources/HeadroomCore",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("Metal"),
                .linkedFramework("IOKit"),
                .linkedFramework("ServiceManagement")
            ]
        ),
        .executableTarget(
            name: "Headroom",
            dependencies: ["HeadroomCore"],
            path: "Sources/HeadroomApp"
        ),
        .testTarget(
            name: "HeadroomTests",
            dependencies: ["HeadroomCore"],
            path: "Tests/HeadroomTests"
        )
    ]
)
