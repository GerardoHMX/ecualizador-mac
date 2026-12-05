// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Ecualizador",
    platforms: [.macOS("14.2")],
    targets: [
        .target(
            name: "CEQSupport",
            path: "Sources/CEQSupport",
            cSettings: [.unsafeFlags(["-O3"])]
        ),
        .executableTarget(
            name: "Ecualizador",
            dependencies: ["CEQSupport"],
            path: "Sources/Ecualizador",
            linkerSettings: [
                .linkedFramework("CoreAudio"),
                .linkedFramework("AudioToolbox"),
                .linkedFramework("Accelerate"),
                .linkedFramework("AppKit"),
            ]
        ),
    ],
    swiftLanguageVersions: [.v5]
)
