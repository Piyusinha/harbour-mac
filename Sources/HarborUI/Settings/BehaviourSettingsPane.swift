import SwiftUI
import HarborCore
import HarborDesign

/// Behaviour: system Dock replacement, auto-hide, clicks, previews, login, displays.
struct BehaviourSettingsPane: View {
    @ObservedObject var store: DockStore
    @State private var restoreMessage: String?

    var body: some View {
        Form {
            Section {
                SettingsPaneHeader(pane: .behaviour, subtitle: "How Harbor replaces the system Dock and reacts to you.")
            }

            Section {
                Toggle(isOn: store.bindBehaviour(\.hideSystemDock)) {
                    Text("Hide the system Dock")
                    Text("Harbor sets the system Dock to auto-hide with a very long delay, so it never appears. Turning this off restores your previous Dock settings.")
                }
                HStack {
                    Button("Restore Original Dock Settings") { restoreSystemDock() }
                    if let restoreMessage {
                        Text(restoreMessage).font(.caption).foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("System Dock")
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Quitting Harbor from the menu bar always brings the system Dock back. If Harbor quits unexpectedly, a small watchdog brings it back straight away.")
                    Text("Under the hood: defaults write com.apple.dock autohide -bool true, then autohide-delay, then killall Dock.")
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                }
            }

            Section("Harbor") {
                Picker("Automatically hide and show Harbor", selection: store.bindBehaviour(\.autoHide)) {
                    Text("Never").tag(AutoHideMode.never)
                    Text("Always").tag(AutoHideMode.always)
                    Text("When a window overlaps").tag(AutoHideMode.whenOverlapped)
                    Text("Only in full screen").tag(AutoHideMode.fullScreenOnly)
                }
                if store.behaviour.autoHide != .never {
                    delaySlider("Reveal delay", \.revealDelay, range: 0...1.5)
                    delaySlider("Hide delay", \.hideDelay, range: 0...3)
                }
                Picker("Clicking an open app", selection: store.bindBehaviour(\.clickAction)) {
                    Text("Brings it forward").tag(ClickAction.activate)
                    Text("Hides it if it's in front").tag(ClickAction.activateOrHide)
                    Text("Minimises it if it's in front").tag(ClickAction.activateOrMinimize)
                    Text("Shows its windows").tag(ClickAction.showPreviews)
                }
                Toggle(isOn: store.bindBehaviour(\.minimizeIntoIcon)) {
                    Text("Minimise windows into their app icon")
                    Text(store.behaviour.minimizeIntoIcon
                         ? "Clicking an app whose windows are all minimised brings one back."
                         : "Minimised windows appear as small cards before the Trash; click one to bring it back.")
                }
                Toggle("Bounce when apps open", isOn: store.bindBehaviour(\.bounceOnLaunch))
                Toggle("Bounce when apps need attention", isOn: store.bindBehaviour(\.bounceOnAttention))
                Toggle("Open Harbor at login", isOn: store.bindBehaviour(\.launchAtLogin))
                Toggle(isOn: store.bindBehaviour(\.showMenuBarIcon)) {
                    Text("Show Harbor in the menu bar")
                    Text("Without it, right-click the dock for Settings and Quit, or open Harbor again to show Settings.")
                }
                Toggle("Show on all desktops", isOn: store.bindBehaviour(\.showInAllSpaces))
                Toggle("Stay visible over full-screen apps", isOn: store.bindBehaviour(\.keepAboveFullScreen))
            }

            Section {
                Toggle("Window previews on hover", isOn: store.bindBehaviour(\.windowPreviewsOnHover))
                if store.behaviour.windowPreviewsOnHover {
                    delaySlider("Hover delay", \.previewHoverDelay, range: 0.1...1.5)
                }
                Toggle(isOn: store.bindBehaviour(\.captureWindowImages)) {
                    Text("Capture window images")
                    Text("Off: Harbor never records your screen, and macOS stops showing it as sharing your screen. Previews show window titles and app icons instead of pictures.")
                }
            } header: {
                Text("Windows")
            } footer: {
                Text("Window pictures need Screen Recording access; previews need Accessibility (see Permissions).")
            }

            Section {
                Toggle("Keyboard shortcuts", isOn: store.bindBehaviour(\.globalHotKeys))
                ForEach(HarborHotKeyAction.allCases, id: \.self) { action in
                    LabeledContent(action.title) {
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(action.defaultCombo.displayString)
                                .font(.body.monospaced())
                                .foregroundStyle(store.behaviour.globalHotKeys ? .primary : .secondary)
                            if let problem = store.hotKeyProblems[action] {
                                HarborStatusLabel(problem)
                            }
                        }
                    }
                }
            } header: {
                Text("Keyboard")
            } footer: {
                Text("Work in any app. ⌥⌘D is also the macOS shortcut for Dock hiding; if it doesn't reach Harbor, turn that one off in System Settings › Keyboard › Keyboard Shortcuts › Launchpad & Dock.")
            }

            Section("Displays") {
                Picker("Docks", selection: store.bindBehaviour(\.multiDisplay)) {
                    ForEach(MultiDisplayMode.allCases, id: \.self) { mode in
                        Text(DisplayAssignmentResolver.label(for: mode).title).tag(mode)
                    }
                }
                Text(DisplayAssignmentResolver.label(for: store.behaviour.multiDisplay).detail)
                    .font(.caption).foregroundStyle(.secondary)
                if store.behaviour.multiDisplay == .perDisplay {
                    Text("Choose which Space each display shows in Spaces › Switching.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Behaviour")
    }

    private func delaySlider(_ title: String, _ keyPath: WritableKeyPath<DockBehaviour, Double>, range: ClosedRange<Double>) -> some View {
        LabeledContent(title) {
            HStack {
                Slider(value: store.bindBehaviour(keyPath), in: range, step: 0.05) { Text(title) }
                    .frame(maxWidth: 220)
                Text(String(format: "%.2f s", store.behaviour[keyPath: keyPath]))
                    .monospacedDigit().foregroundStyle(.secondary).frame(width: 56, alignment: .trailing)
            }
        }
    }

    private func restoreSystemDock() {
        do {
            try store.services.systemDock.restoreOriginalState()
            if store.behaviour.hideSystemDock { store.updateBehaviour { $0.hideSystemDock = false } }
            restoreMessage = "Restored."
        } catch {
            restoreMessage = "Couldn't restore: \(error.localizedDescription)"
        }
    }
}

/// Per-display Space pickers for "Separate dock on each display".
struct DisplayAssignmentList: View {
    @ObservedObject var store: DockStore

    var body: some View {
        let rows = DisplayAssignmentResolver.rows(displays: store.displays, settings: store.settings)
        if rows.isEmpty {
            Text("No displays found.").foregroundStyle(.secondary)
        }
        ForEach(rows, id: \.display.id) { row in
            Picker(selection: binding(for: row)) {
                Text("Current Space (\(store.activeSpace.name))").tag(UUID?.none)
                ForEach(store.settings.spaces) { space in
                    Label(space.name, systemImage: space.symbolName).tag(UUID?.some(space.id))
                }
            } label: {
                Label(row.display.name + (row.display.isMain ? " (main)" : ""), systemImage: row.display.isMain ? "display" : "display.2")
            }
        }
    }

    private func binding(for row: DisplayAssignmentResolver.Row) -> Binding<UUID?> {
        Binding(
            get: { row.isExplicit ? row.spaceID : nil },
            set: { store.assign(space: $0, toDisplay: row.display.id) }
        )
    }
}
