// swift-tools-version: 6.1

import PackageDescription

let package = Package(
    name: "slap-relief",
    defaultLocalization: "zh-Hans",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .executable(
            name: "slap-relief",
            targets: ["SlapReliefApp"]
        ),
    ],
    targets: [
        .executableTarget(
            name: "SlapReliefApp",
            path: "Sources/SlapReliefApp",
            resources: [
                .process("Resources"),
            ],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("AVFAudio"),
                .linkedFramework("SceneKit"),
                .linkedFramework("SwiftUI"),
            ]
        ),
        .testTarget(
            name: "SlapReliefAppTests",
            dependencies: ["SlapReliefApp"],
            path: "Tests/SlapReliefAppTests"
        ),
    ]
)
