// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Verso",
    platforms: [.macOS("26.4")],
    dependencies: [
        // Sparkle updates, the language picker, the Help window and window behavior, shared by my Mac apps. Brings Sparkle.
        .package(url: "https://github.com/matguitarist/AppShellKit", from: "0.5.0"),
        // The app's own log and its viewer.
        .package(url: "https://github.com/matguitarist/LogKit", from: "0.8.0"),
        // The self-test's and snapshots' plumbing.
        .package(url: "https://github.com/matguitarist/AppTestKit", from: "0.4.0"),
        // The list of projects in one JSON file.
        .package(url: "https://github.com/matguitarist/FileKit", from: "0.5.0"),
        // The verso command and its MCP server, over a socket only this user can open.
        .package(url: "https://github.com/matguitarist/AgentKit", from: "0.3.0"),
    ],
    targets: [
        // Reads and writes text catalogs, remembers translations, checks French. No SwiftUI.
        .target(name: "TextCatalogKit"),
        .executableTarget(
            name: "Verso",
            dependencies: ["TextCatalogKit",
                           .product(name: "AppShellDesign", package: "AppShellKit"),
                           .product(name: "AppShellUpdates", package: "AppShellKit"),
                           .product(name: "LogKitUI", package: "LogKit"),
                           .product(name: "AppTestKit", package: "AppTestKit"),
                           .product(name: "FileKit", package: "FileKit"),
                           .product(name: "AgentKit", package: "AgentKit")],
            // App code runs on the main thread unless you say otherwise.
            swiftSettings: [.defaultIsolation(MainActor.self)],
            // Sparkle.framework sits in Contents/Frameworks (build.sh copies it).
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
        .testTarget(name: "TextCatalogKitTests", dependencies: ["TextCatalogKit"]),
    ]
)
