// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "FitTrack",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        // The main app (xtool.yml `product`).
        .library(
            name: "FitTrack",
            targets: ["FitTrack"]
        ),
        // The Home Screen / Lock Screen widget extension (xtool.yml `extensions`).
        .library(
            name: "FitTrackWidget",
            targets: ["FitTrackWidget"]
        ),
    ],
    targets: [
        .target(
            name: "FitTrack",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .target(
            name: "FitTrackWidget",
            swiftSettings: [.swiftLanguageMode(.v5)],
            linkerSettings: [
                // Leave room in the Mach-O header so the extension can be code-signed.
                .unsafeFlags(["-Xlinker", "-headerpad_max_install_names"]),
                // The extension's entry point is Foundation's _NSExtensionMain, which hands over to
                // the WidgetBundle's `main`. Keep and export `main` so dead-stripping can't remove the widget.
                .unsafeFlags(["-Xlinker", "-u", "-Xlinker", "_main", "-Xlinker", "-export_dynamic"]),
            ]
        ),
    ]
)
