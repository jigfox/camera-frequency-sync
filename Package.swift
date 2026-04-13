// swift-tools-version: 6.3

import PackageDescription

let package = Package(
    name: "camera-sync",
    platforms: [.macOS(.v13)],
    targets: [
        .target(
            name: "CIOUSBKit",
            cSettings: [
                .headerSearchPath("include"),
            ]
        ),
        .executableTarget(
            name: "camera-sync",
            dependencies: ["CIOUSBKit"],
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("CoreFoundation"),
                .linkedFramework("AppKit"),
                .linkedFramework("ServiceManagement"),
            ]
        ),
    ],
    swiftLanguageModes: [.v6]
)
