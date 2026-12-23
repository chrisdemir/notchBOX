// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Nooksi",
    defaultLocalization: "en",
    platforms: [.macOS(.v26)],
    products: [.executable(name: "Nooksi", targets: ["Nooksi"])],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.9.6")
    ],
    targets: [
        .executableTarget(
            name: "Nooksi",
            dependencies: [.product(name: "Sparkle", package: "Sparkle")],
            path: "Nooksi",
            exclude: ["Info.plist", "Nooksi.entitlements", "Assets.xcassets"],
            resources: [.process("Resources")],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("EventKit"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("QuickLookUI"),
                .linkedFramework("ServiceManagement")
            ]
        ),
        .testTarget(name: "NooksiTests", dependencies: ["Nooksi"], path: "NooksiTests")
    ]
)
