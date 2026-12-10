// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "CalBar",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "CalBarCore", targets: ["CalBarCore"]),
        .executable(name: "CalBar", targets: ["CalBar"])
    ],
    targets: [
        .target(
            name: "CalBarCore",
            path: "Sources/CalBarCore",
            linkerSettings: [
                .linkedFramework("EventKit"),
                .linkedFramework("UserNotifications"),
                .linkedFramework("AppKit")
            ]
        ),
        .executableTarget(
            name: "CalBar",
            dependencies: ["CalBarCore"],
            path: "Sources/CalBar",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("EventKit"),
                .linkedFramework("UserNotifications"),
                .linkedFramework("ServiceManagement")
            ]
        ),
        .testTarget(
            name: "CalBarTests",
            dependencies: ["CalBarCore"],
            path: "Tests/CalBarTests"
        )
    ]
)
