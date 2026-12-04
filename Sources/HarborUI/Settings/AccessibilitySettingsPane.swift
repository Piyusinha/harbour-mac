import SwiftUI
import AppKit
import HarborCore
import HarborDesign

/// Accessibility: motion, contrast and a summary of what macOS already asks for.
struct AccessibilitySettingsPane: View {
    @ObservedObject var store: DockStore
    /// Live: the rows below change when the macOS switches do.
    @ObservedObject private var system = SystemAccessibilitySettings.shared

    var body: some View {
        Form {
            Section {
                SettingsPaneHeader(pane: .accessibility, subtitle: "Harbor follows the system settings automatically; nothing extra to turn on.")
            }
            Section {
                Toggle(isOn: store.bindBehaviour(\.reduceMotion)) {
                    Text("Reduce motion")
                    Text("Turns off magnification, bouncing and wiggle; pop-ups fade instead of sliding.")
                }
                Toggle(isOn: store.bindAppearance(\.reduceTransparency)) {
                    Text("Reduce transparency")
                    Text("Glass becomes a solid surface. It still follows Light, Dark or your tint.")
                }
                Toggle(isOn: store.bindAppearance(\.increaseContrast)) {
                    Text("Increase contrast")
                    Text("Darker outlines, stronger dividers and running indicators, and full-strength glass.")
                }
                Toggle("Show names on hover", isOn: store.bindAppearance(\.showLabelsOnHover))
            } header: {
                Text("Harbor")
            } footer: {
                Text("Use these to go further than your macOS settings, for Harbor only.")
            }
            Section {
                LabeledContent("Reduce motion", value: system.reduceMotion ? "On" : "Off")
                LabeledContent("Reduce transparency", value: system.reduceTransparency ? "On" : "Off")
                LabeledContent("Increase contrast", value: system.increaseContrast ? "On" : "Off")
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
            Section {
                LabeledContent("Focus the dock", value: "⌃F3")
                LabeledContent("Move between items", value: "Arrow keys")
                LabeledContent("Open or show pop-up", value: "Return or Space")
                LabeledContent("Reorder (edit mode)", value: "⌥ + Arrow keys")
                LabeledContent("Remove (edit mode)", value: "Delete")
                LabeledContent("Close pop-up, leave edit mode, give keyboard back", value: "Escape")
            } header: {
                Text("Keyboard")
            } footer: {
                Text("⌃F3 works while another app is in front; that app stays active. It is one of the keyboard shortcuts in Settings › Behaviour, and turning those off turns it off too.")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Accessibility")
    }
}
