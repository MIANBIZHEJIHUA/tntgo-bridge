// swift-tools-version: 5.9
// SPDX-License-Identifier: GPL-3.0-only
import PackageDescription

let package = Package(
    name: "TNTGoDriver",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "TNTGoCore", targets: ["TNTGoCore"]),
        .executable(name: "TNTGoDriver", targets: ["TNTGoDriver"]),
    ],
    targets: [
        .target(name: "TNTGoCore"),
        .target(
            name: "TouchMyMacCore",
            path: "Vendor/TouchMyMacCore",
            publicHeadersPath: "include",
            cSettings: [.unsafeFlags(["-fobjc-arc"])]
        ),
        .target(
            name: "TNTGoAudio",
            path: "Sources/TNTGoAudio",
            publicHeadersPath: "include"
        ),
        .executableTarget(
            name: "TNTGoDriver",
            dependencies: ["TNTGoCore", "TouchMyMacCore", "TNTGoAudio"]
        ),
        .testTarget(
            name: "TNTGoCoreTests",
            dependencies: ["TNTGoCore"],
            resources: [.copy("Fixtures")]
        ),
    ],
    swiftLanguageVersions: [.v5]
)
