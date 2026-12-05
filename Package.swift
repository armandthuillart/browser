// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Fast",
    platforms: [.macOS("15.4")],
    targets: [
        .target(name: "ArcCoreClient", path: "ArcCore/Client/Sources/ArcCoreClient",
                swiftSettings: [.swiftLanguageMode(.v5)]),
        // The design system: colors, corners, motion, icons, the one
        // button and the keys drawn on it. Nothing in it knows the app;
        // Fast re-exports it (Design.swift), so every file sees it.
        .target(
            name: "ArcDesign",
            path: "Sources/ArcDesign",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        // Where the app keeps its things (Store: the folder, the settings, a
        // test run's own of both), one SQLite connection type and the
        // keychain asked without its window. The app and the mail engine
        // both use it.
        .target(
            name: "ArcStore",
            path: "Sources/ArcStore",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .target(
            name: "NativeTextInput",
            path: "Sources/NativeTextInput",
            publicHeadersPath: "include",
            linkerSettings: [.linkedFramework("AppKit")]
        ),
        .executableTarget(
            name: "Fast",
            dependencies: ["ArcDesign", "ArcStore", "ArcCoreClient", "NativeTextInput"],
            path: "Sources/Fast",
            // Same reasoning as the canvas app next door: the whole interface is
            // main-thread by nature, and Swift 6's strict isolation buys nothing
            // here but ceremony.
            swiftSettings: [.swiftLanguageMode(.v5)],
            // SwiftPM stamps the binary as built against the deployment
            // target's SDK, and AppKit takes that at its word: every control
            // is drawn the way macOS 15 drew it. Stamped with the SDK it is
            // actually built with, the settings window, menus and alerts get
            // the current look.
            linkerSettings: [.unsafeFlags(["-Xlinker", "-platform_version", "-Xlinker", "macos", "-Xlinker", "15.4", "-Xlinker", "26.0"])]
        ),
    ]
)
