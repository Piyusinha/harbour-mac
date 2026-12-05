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
//   HarborDictationPlugin ── HarborSDK (registered by HarborApp only)
//   HarborCLI (executable `harbor-cli`, the extension developer tool) ── HarborCore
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
        // The extension developer CLI (`harbor new/validate/run-script/install/reload/dev`).
        // Not called `harbor`: on a case-insensitive disk it would overwrite the `Harbor`
        // executable in .build. Install it as `harbor` (see Docs/EXTENSIONS.md, Quick start).
        .executable(name: "harbor-cli", targets: ["HarborCLI"]),
        // Native extension bundles compile against this product but link with
        // `-undefined dynamic_lookup`, resolving SDK symbols from the running
        // Harbor executable (which is linked with `-export_dynamic`). See Docs/EXTENSIONS.md.
        .library(name: "HarborSDK", targets: ["HarborSDK"]),
        // Every module, for the XcodeGen app target (project.yml) that compiles HarborApp itself.
        .library(name: "HarborKit", targets: ["HarborCore", "HarborSDK", "HarborPlatform", "HarborDesign", "HarborWidgets",
                                              "HarborExtensionHost", "ClaudeStatusPlugin", "HarborDictationPlugin", "HarborUI"]),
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
        .target(name: "HarborWidgets", dependencies: ["HarborCore", "HarborSDK", "HarborDesign"]),
        .target(
            name: "HarborExtensionHost",
            dependencies: ["HarborCore", "HarborSDK", "HarborDesign"],
            linkerSettings: [.linkedFramework("WebKit")]
        ),
        .target(name: "ClaudeStatusPlugin", dependencies: ["HarborCore", "HarborSDK", "HarborDesign"]),
        // Opt-in Dictation extension. Its recorder, shortcut and paste code is adapted
        // from Speak (AGPL-3.0); see THIRD_PARTY_NOTICES.md.
        .target(
            name: "HarborDictationPlugin",
            dependencies: ["HarborCore", "HarborSDK"],
            linkerSettings: [
                .linkedFramework("AVFoundation"),
                .linkedFramework("AudioToolbox"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("Speech"),
                .linkedFramework("ApplicationServices"),
            ]
        ),
        .target(
            name: "HarborUI",
            dependencies: ["HarborCore", "HarborSDK", "HarborPlatform", "HarborDesign", "HarborWidgets", "HarborExtensionHost", "ClaudeStatusPlugin"]
        ),
        .executableTarget(
            name: "HarborApp",
            dependencies: ["HarborCore", "HarborSDK", "HarborPlatform", "HarborDesign", "HarborWidgets", "HarborExtensionHost", "HarborUI", "ClaudeStatusPlugin", "HarborDictationPlugin"],
            exclude: ["Info.plist", "Harbor.entitlements"],
            linkerSettings: [.unsafeFlags(["-Xlinker", "-export_dynamic"])]
        ),
        // Foundation + HarborCore only, so it builds and runs on Linux too (scripts/linux-check.sh).
        .executableTarget(name: "HarborCLI", dependencies: ["HarborCore"]),
        .testTarget(name: "HarborCoreTests", dependencies: ["HarborCore"]),
    ]
)
