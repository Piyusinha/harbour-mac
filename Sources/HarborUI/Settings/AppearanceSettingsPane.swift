import SwiftUI
import HarborCore
import HarborSDK

/// Appearance: glass material, tint, opacity, icon size, magnification, widget look.
struct AppearanceSettingsPane: View {
    @ObservedObject var store: DockStore

    var body: some View {
        let appearance = store.appearance
        Form {
            Section {
                SettingsPaneHeader(pane: .appearance, subtitle: "Choose the glass, colour and size of your dock.")
                ZStack {
                    WallpaperGradient(style: 0)
                    MiniDockPreview(appearance: appearance, layout: store.activeSpace.layout, scale: 0.42)
                        .padding(12)
                }
                .frame(height: 150)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }

            if store.activeSpace.appearanceOverride != nil {
                Section {
                    Label("You're editing the look of the \u{201C}\(store.activeSpace.name)\u{201D} Space only.", systemImage: "square.stack.3d.up")
                        .font(.callout)
                    Button("Use the shared look instead") { store.setSpaceUsesOwnAppearance(false) }
                }
            }

            Section("Dock") {
                Picker("Material", selection: store.bindAppearance(\.material)) {
                    ForEach(DockMaterial.allCases, id: \.self) { Text($0.displayName).tag($0) }
                }
                .pickerStyle(.segmented)

                LabeledContent {
                    HStack(spacing: 12) {
                        ColorSwatchRow(colors: RGBAColor.tintSwatches, selection: tintSelection)
                        ColorPicker("Custom tint", selection: SettingsColor.binding(store.bindAppearance(\.tint)), supportsOpacity: false)
                            .labelsHidden()
                    }
                } label: {
                    Text("Tint colour")
                    Text("Used by the Tinted material").font(.caption).foregroundStyle(.secondary)
                }

                LabeledContent("Glass opacity") {
                    Slider(value: store.bindAppearance(\.glassOpacity), in: 0.2...1) {
                        Text("Glass opacity")
                    } minimumValueLabel: { Text("Clear").font(.caption) } maximumValueLabel: { Text("Solid").font(.caption) }
                    .frame(maxWidth: 260)
                }

                Toggle("Reduce transparency", isOn: store.bindAppearance(\.reduceTransparency))
            }

            Section("Size") {
                LabeledContent("Icon size") {
                    Slider(value: store.bindAppearance(\.iconSize), in: DockAppearance.iconSizeRange, step: 2) {
                        Text("Icon size")
                    } minimumValueLabel: { Text("Small").font(.caption) } maximumValueLabel: { Text("Large").font(.caption) }
                    .frame(maxWidth: 260)
                    .accessibilityValue("\(Int(appearance.iconSize)) points")
                }
                Picker("Magnification", selection: store.bindAppearance(\.magnification)) {
                    Text("Off").tag(MagnificationLevel.off)
                    Text("Small").tag(MagnificationLevel.small)
                    Text("Medium").tag(MagnificationLevel.medium)
                    Text("Large").tag(MagnificationLevel.large)
                }
                .pickerStyle(.segmented)
            }

            Section("Icons and widgets") {
                Picker("Widget style", selection: store.bindAppearance(\.widgetTone)) {
                    Text("Match dock").tag(WidgetTone.automatic)
                    Text("Light").tag(WidgetTone.light)
                    Text("Dark").tag(WidgetTone.dark)
                    Text("Glass").tag(WidgetTone.glass)
                    Text("Colourful").tag(WidgetTone.colorful)
                }
                Picker("Open app indicator", selection: store.bindAppearance(\.runningIndicator)) {
                    Text("Dot").tag(RunningIndicatorStyle.dot)
                    Text("Line").tag(RunningIndicatorStyle.line)
                    Text("Glow").tag(RunningIndicatorStyle.glow)
                    Text("None").tag(RunningIndicatorStyle.none)
                }
                Toggle("Show names on hover", isOn: store.bindAppearance(\.showLabelsOnHover))
                Toggle("Show badges", isOn: store.bindAppearance(\.showBadges))
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Appearance")
    }

    /// Selecting a swatch also switches the material to Tinted, as in the design.
    private var tintSelection: Binding<RGBAColor?> {
        Binding(
            get: { store.appearance.tint },
            set: { newValue in
                guard let c = newValue else { return }
                store.updateAppearance {
                    $0.tint = c
                    $0.material = .tinted
                }
            }
        )
    }
}
