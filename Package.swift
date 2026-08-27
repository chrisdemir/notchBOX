// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "NotchBox",
    defaultLocalization: "en",
    platforms: [.macOS(.v26)],
    products: [.executable(name: "NotchBox", targets: ["NotchBox"])],
    targets: [
        .executableTarget(
            name: "NotchBox",
            path: "NotchBox",
            resources: [.process("Resources")],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("QuickLookUI"),
                .linkedFramework("ServiceManagement")
            ]
        ),
        .testTarget(name: "NotchBoxTests", dependencies: ["NotchBox"], path: "NotchBoxTests")
    ]
)
