import AppKit

/// Process entry point. Harbor is an AppKit agent app (LSUIElement) that hosts
/// SwiftUI content in its own panels; there is no SwiftUI `App` scene.
@main
enum HarborMain {
    @MainActor private static var delegate: AppDelegate?

    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        Self.delegate = delegate
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}
