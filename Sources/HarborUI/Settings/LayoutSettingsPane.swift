import SwiftUI
import HarborCore

/// Layout: rows, position, edge distance, which sections show.
struct LayoutSettingsPane: View {
    @ObservedObject var store: DockStore

    var body: some View {
        Form {
            Section {
                SettingsPaneHeader(pane: .layout, subtitle: "Arrange apps and widgets in one row or two, on any edge.")
            }
            Section("Arrangement") {
                Picker("Rows", selection: store.bindRowMode) {
                    Text("One row").tag(RowMode.one)
                    Text("Two rows").tag(RowMode.two)
                }
                .pickerStyle(.segmented)
                Picker("Position on screen", selection: store.bindBehaviour(\.position)) {
                    Text("Left").tag(DockPosition.left)
                    Text("Bottom").tag(DockPosition.bottom)
                    Text("Right").tag(DockPosition.right)
                }
                .pickerStyle(.segmented)
                LabeledContent("Distance from screen edge") {
                    HStack {
                        Slider(value: store.bindBehaviour(\.edgeOffset), in: 0...40, step: 1) { Text("Distance from screen edge") }
                            .frame(maxWidth: 220)
                        Text("\(Int(store.behaviour.edgeOffset)) pt").monospacedDigit().foregroundStyle(.secondary).frame(width: 44, alignment: .trailing)
                    }
                }
            }
            Section {
                Toggle("Show open apps that aren't in the dock", isOn: store.bindLayout(\.showRunningApps))
                Toggle("Show recent apps", isOn: store.bindLayout(\.showRecentApps))
                Toggle("Show dividers between sections", isOn: store.bindAppearance(\.showDividers))
            } header: {
                Text("Details")
            } footer: {
                Text("Rows and sections belong to the current Space, \u{201C}\(store.activeSpace.name)\u{201D}.")
            }
            Section {
                Button("Edit Dock…") { store.isEditing = true }
            } footer: {
                Text("Add, remove and reorder apps and widgets right in the dock.")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Layout")
    }
}
