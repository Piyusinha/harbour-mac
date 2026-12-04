// swift-tools-version:5.10
// Template for a native Harbor extension. Build it with ./build.sh, not
// `swift build`: the bundle must NOT contain its own copy of HarborSDK, it
// links against the running Harbor with `-undefined dynamic_lookup`.
// This Package.swift exists so Xcode can index and autocomplete the sources.
import PackageDescription

let package = Package(
    name: "HelloWidget",
    platforms: [.macOS(.v14)],
    // `name:` lets `.product(package: "Harbor")` resolve whatever the clone folder is called.
    dependencies: [.package(name: "Harbor", path: "../..")],   // the Harbor repository
    targets: [
        .target(name: "HelloWidget", dependencies: [.product(name: "HarborSDK", package: "Harbor")]),
    ]
)
