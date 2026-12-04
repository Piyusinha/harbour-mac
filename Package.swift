// swift-tools-version:5.10
// Harbor — a custom, extensible Dock for macOS.
//
// Module graph (lower layers never import higher ones):
//
//   HarborApp (executable, composition root)
//     └─ HarborUI ─┬─ HarborWidgets ───────┐
//                  ├─ HarborExtensionHost ─┼─ HarborDesign ── HarborSDK ── HarborCore
//                  ├─ ClaudeStatusPlugin ──┘
//                  └─ HarborPlatform ── HarborCore
//   ClaudeStatusPlugin ── HarborSDK
//
// HarborCore is Foundation-only and is built and unit-tested on Linux in CI-less
// environments too (see scripts/linux-check.sh).
import PackageDescription

let package = Package(
    name: "Harbor",
    defaultLocalization: "en",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Harbor", targets: ["HarborApp"]),
        // Native extension bundles compile against this product but link with
        // `-undefined dynamic_lookup`, resolving SDK symbols from the running
        // Harbor executable (which is linked with `-export_dynamic`). See Docs/EXTENSIONS.md.
        .library(name: "HarborSDK", targets: ["HarborSDK"]),
        // Every module, for the XcodeGen app target (project.yml) that compiles HarborApp itself.
        .library(name: "HarborKit", targets: ["HarborCore", "HarborSDK", "HarborPlatform", "HarborDesign", "HarborWidgets",
                                              "HarborExtensionHost", "ClaudeStatusPlugin", "HarborUI"]),
    ],
    targets: [
        .target(name: "HarborCore"),
        .target(name: "HarborSDK", dependencies: ["HarborCore"]),
        .target(
            name: "HarborPlatform",
            dependencies: ["HarborCore"],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("EventKit"),
                .linkedFramework("CoreLocation"),
                .linkedFramework("IOKit"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("Carbon"),
            ]
        ),
        .target(name: "HarborDesign", dependencies: ["HarborCore", "HarborSDK"]),
        .target(name: "HarborWidgets", dependencies: ["HarborCore", "HarborSDK", "HarborPlatform", "HarborDesign"]),
        .target(
            name: "HarborExtensionHost",
            dependencies: ["HarborCore", "HarborSDK", "HarborDesign"],
            linkerSettings: [.linkedFramework("WebKit")]
        ),
        .target(name: "ClaudeStatusPlugin", dependencies: ["HarborCore", "HarborSDK", "HarborDesign"]),
        .target(
            name: "HarborUI",
            dependencies: ["HarborCore", "HarborSDK", "HarborPlatform", "HarborDesign", "HarborWidgets", "HarborExtensionHost", "ClaudeStatusPlugin"]
        ),
        .executableTarget(
            name: "HarborApp",
            dependencies: ["HarborCore", "HarborSDK", "HarborPlatform", "HarborDesign", "HarborWidgets", "HarborExtensionHost", "HarborUI", "ClaudeStatusPlugin"],
            exclude: ["Info.plist", "Harbor.entitlements"],
            linkerSettings: [.unsafeFlags(["-Xlinker", "-export_dynamic"])]
        ),
        .testTarget(name: "HarborCoreTests", dependencies: ["HarborCore"]),
    ]
)
