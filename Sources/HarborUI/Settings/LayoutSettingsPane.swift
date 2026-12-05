import SwiftUI
import HarborCore

/// Layout: rows, position, edge distance, icon size and magnification, which sections show.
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
                Picker("Widget row height", selection: widgetRowHeight) {
                    ForEach(WidgetRowHeightControl.options, id: \.self) { Text(WidgetRowHeightControl.label($0)).tag($0) }
                }
                .disabled(store.activeSpace.layout.rowMode == .one)
                .help("In two-row docks, how tall the widget row is compared with the icons. One-row docks use the icon size.")
                LabeledContent("Distance from screen edge") {
                    HStack {
                        Slider(value: store.bindBehaviour(\.edgeOffset), in: 0...40, step: 1) { Text("Distance from screen edge") }
                            .frame(maxWidth: 220)
                        Text("\(Int(store.behaviour.edgeOffset)) pt").monospacedDigit().foregroundStyle(.secondary).frame(width: 44, alignment: .trailing)
                    }
                }
            }
            Section("Size") {
                LabeledContent("Icon size") {
                    Slider(value: store.bindAppearance(\.iconSize), in: DockAppearance.iconSizeRange, step: 2) {
                        Text("Icon size")
                    } minimumValueLabel: { Text("Small").font(.caption) } maximumValueLabel: { Text("Large").font(.caption) }
                    .frame(maxWidth: 260)
                    .accessibilityValue("\(Int(store.appearance.iconSize)) points")
                }
                Toggle("Magnification", isOn: magnificationOn)
                LabeledContent("Magnification amount") {
                    Slider(value: magnificationAmount, in: 0...1, step: 0.5) {
                        Text("Magnification amount")
                    } minimumValueLabel: { Text("Min").font(.caption) } maximumValueLabel: { Text("Max").font(.caption) }
                    .frame(maxWidth: 260)
                    .accessibilityValue(store.appearance.magnification.rawValue.capitalized)
                }
                .disabled(!MagnificationControl.isOn(store.appearance.magnification))
            }
            Section("Apps and widgets") {
                Toggle("Suggest the apps I use most", isOn: Binding(get: { store.appRules.smartApps }, set: { store.setSmartApps($0) }))
                Stepper("Suggested apps: \(store.appRules.suggestedAppCount)",
                        value: Binding(get: { store.appRules.suggestedAppCount }, set: { store.setSuggestedAppCount($0) }), in: 0...20)
                    .disabled(!store.appRules.smartApps)
                Stepper("Open apps with their own icon: \(store.appRules.maxRunningApps)",
                        value: Binding(get: { store.appRules.maxRunningApps }, set: { store.setMaxRunningApps($0) }), in: 0...20)
                Toggle("Open widgets on hover (they rest at icon size)", isOn: store.bindBehaviour(\.compactWidgets))
                Toggle("Two rows: show the widget row on hover", isOn: store.bindBehaviour(\.widgetRowOnHover))
            }
            Section {
                Toggle("Show dividers between sections", isOn: store.bindAppearance(\.showDividers))
                Toggle("Show indicators for open apps", isOn: indicatorsOn)
                if IndicatorControl.isShown(store.appearance.runningIndicator) {
                    Picker("Indicator style", selection: store.bindAppearance(\.runningIndicator)) {
                        Text("Dot").tag(RunningIndicatorStyle.dot)
                        Text("Line").tag(RunningIndicatorStyle.line)
                        Text("Glow").tag(RunningIndicatorStyle.glow)
                    }
                }
                Toggle("Show open apps that aren't in the dock", isOn: store.bindLayout(\.showRunningApps))
                Toggle("Show recent apps", isOn: store.bindLayout(\.showRecentApps))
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

    private var magnificationOn: Binding<Bool> {
        Binding(
            get: { MagnificationControl.isOn(store.appearance.magnification) },
            set: { on in store.updateAppearance { $0.magnification = MagnificationControl.toggled(on, current: $0.magnification) } }
        )
    }

    private var magnificationAmount: Binding<Double> {
        Binding(
            get: { MagnificationControl.amount(for: store.appearance.magnification) },
            set: { value in store.updateAppearance { $0.magnification = MagnificationControl.level(forAmount: value) } }
        )
    }

    private var widgetRowHeight: Binding<Double> {
        Binding(
            get: { WidgetRowHeightControl.nearestOption(store.appearance.widgetRowHeight) },
            set: { value in store.updateAppearance { $0.widgetRowHeight = value } }
        )
    }

    private var indicatorsOn: Binding<Bool> {
        Binding(
            get: { IndicatorControl.isShown(store.appearance.runningIndicator) },
            set: { on in store.updateAppearance { $0.runningIndicator = IndicatorControl.toggled(on, current: $0.runningIndicator) } }
        )
    }
}
