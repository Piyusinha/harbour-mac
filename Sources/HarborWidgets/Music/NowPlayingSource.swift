import AppKit
import HarborCore

/// Opens where the music is playing: the player app, and for a browser the tab
/// with the track (matched by title through the browser's AppleScript; asks
/// for Automation permission once per browser).
enum NowPlayingSource {
    static let chromiumBrowsers: Set<String> = [
        "com.google.Chrome", "com.google.Chrome.beta", "com.google.Chrome.canary", "com.brave.Browser",
        "com.microsoft.edgemac", "company.thebrowser.Browser", "com.vivaldi.Vivaldi", "com.operasoftware.Opera",
    ]

    static func open(_ info: NowPlayingInfo) {
        let bundleID = info.bundleIdentifier ?? (info.source == .spotify ? "com.spotify.client" : info.source == .appleMusic ? "com.apple.Music" : nil)
        guard let bundleID else { return }
        let url = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first?.bundleURL
            ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        guard let url else { return }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        // LaunchServices brings the running app forward even though Harbor isn't active.
        NSWorkspace.shared.openApplication(at: url, configuration: config) { _, _ in
            guard let script = tabScript(bundleID: bundleID, title: info.title) else { return }
            DispatchQueue.global(qos: .userInitiated).async {
                var error: NSDictionary?
                NSAppleScript(source: script)?.executeAndReturnError(&error)
            }
        }
    }

    /// AppleScript that brings the tab whose title contains the track forward.
    static func tabScript(bundleID: String, title: String) -> String? {
        let needle = String(title.prefix(60)).replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        guard !needle.isEmpty else { return nil }
        if chromiumBrowsers.contains(bundleID) {
            return """
            tell application id "\(bundleID)"
                repeat with w in windows
                    set i to 0
                    repeat with t in tabs of w
                        set i to i + 1
                        if title of t contains "\(needle)" then
                            set active tab index of w to i
                            set index of w to 1
                            return
                        end if
                    end repeat
                end repeat
            end tell
            """
        }
        if bundleID == "com.apple.Safari" || bundleID == "com.apple.SafariTechnologyPreview" {
            return """
            tell application id "\(bundleID)"
                repeat with w in windows
                    repeat with t in tabs of w
                        if name of t contains "\(needle)" then
                            set current tab of w to t
                            set index of w to 1
                            return
                        end if
                    end repeat
                end repeat
            end tell
            """
        }
        return nil
    }
}
