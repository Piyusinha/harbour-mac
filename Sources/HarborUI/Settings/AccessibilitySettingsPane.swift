import SwiftUI
import AppKit
import HarborCore

/// Accessibility: motion, contrast and a summary of what macOS already asks for.
struct AccessibilitySettingsPane: View {
    @ObservedObject var store: DockStore

    private var workspace: NSWorkspace { NSWorkspace.shared }

    var body: some View {
        Form {
            Section {
                SettingsPaneHeader(pane: .accessibility, subtitle: "Harbor follows your macOS accessibility settings and lets you go further.")
            }
            Section {
                Toggle(isOn: store.bindBehaviour(\.reduceMotion)) {
                    Text("Reduce motion")
                    Text("Turns off magnification, bouncing and wiggle; pop-ups fade instead of sliding.")
                }
                Toggle(isOn: store.bindAppearance(\.reduceTransparency)) {
                    Text("Increase contrast")
                    Text("Uses solid glass with stronger borders so icons and text stand out.")
                }
                Toggle("Show names on hover", isOn: store.bindAppearance(\.showLabelsOnHover))
            } header: {
                Text("Harbor")
            }
            Section {
                LabeledContent("Reduce motion", value: workspace.accessibilityDisplayShouldReduceMotion ? "On" : "Off")
                LabeledContent("Reduce transparency", value: workspace.accessibilityDisplayShouldReduceTransparency ? "On" : "Off")
                LabeledContent("Increase contrast", value: workspace.accessibilityDisplayShouldIncreaseContrast ? "On" : "Off")
                Button("Open Accessibility Settings…") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.universalaccess") {
                        NSWorkspace.shared.open(url)
                    }
                }
            } header: {
                Text("macOS settings")
            } footer: {
                Text("When these are on in macOS, Harbor applies them too, even if the switches above are off. VoiceOver can reach every dock item; use the VoiceOver rotor's Actions for Remove, Show in Finder and Quit.")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Accessibility")
    }
}
