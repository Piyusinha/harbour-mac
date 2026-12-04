import SwiftUI
import HarborCore
import HarborSDK

/// Appearance: glass material, tint, opacity and widget look (sizes live in Layout, as in the design).
struct AppearanceSettingsPane: View {
    @ObservedObject var store: DockStore

    var body: some View {
        let appearance = store.appearance
        let preview = store.effectiveAppearance
        Form {
            Section {
                SettingsPaneHeader(pane: .appearance, subtitle: "Choose the glass, colour and size of your dock.")
                ZStack {
                    WallpaperGradient(style: 0)
                    MiniDockPreview(appearance: preview, layout: store.activeSpace.layout, scale: 0.42)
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

            Section {
                Picker("Material", selection: store.bindAppearance(\.material)) {
                    ForEach(DockMaterial.allCases, id: \.self) { Text($0.displayName).tag($0) }
                }
                .pickerStyle(.segmented)

                LabeledContent {
                    HStack(spacing: 12) {
                        ColorSwatchRow(colors: SettingsSwatches.dockTints, selection: tintSelection)
                        ColorPicker("Custom tint", selection: SettingsColor.binding(store.bindAppearance(\.tint)), supportsOpacity: false)
                            .labelsHidden()
                    }
                } label: {
                    Text("Tint colour")
                    Text("Used by the Tinted material").font(.caption).foregroundStyle(.secondary)
                }

                Toggle(isOn: matchWallpaperBinding) {
                    Text("Match wallpaper colour")
                    Text("Tinted glass takes its colour from the desktop picture on each display").font(.caption)
                }
                if appearance.matchWallpaperTint {
                    wallpaperTintStatus(appearance)
                }

                LabeledContent("Glass opacity") {
                    Slider(value: store.bindAppearance(\.glassOpacity), in: 0.2...1) {
                        Text("Glass opacity")
                    } minimumValueLabel: { Text("Clear").font(.caption) } maximumValueLabel: { Text("Solid").font(.caption) }
                    .frame(maxWidth: 260)
                }

                Toggle(isOn: store.bindAppearance(\.followSystemAppearance)) {
                    Text(FollowSystemAppearanceCopy.title)
                    Text(FollowSystemAppearanceCopy.subtitle)
                }
                if let note = FollowSystemAppearanceCopy.note(followSystem: appearance.followSystemAppearance, material: appearance.material) {
                    Text(note).font(.caption).foregroundStyle(.secondary)
                }
            } header: {
                Text("Dock")
            } footer: {
                Text("For solid glass, turn on Reduce transparency in Accessibility.")
            }

            Section("Icons and widgets") {
                Picker("Icon style", selection: store.bindAppearance(\.iconStyle)) {
                    ForEach(DockIconStyle.allCases, id: \.self) { Text($0.displayName).tag($0) }
                }
                .pickerStyle(.segmented)
                Toggle("Widgets match the dock material", isOn: widgetMatchBinding)
                if !WidgetMaterialMatch.matchesDock(appearance.widgetTone) {
                    Picker("Widget style", selection: store.bindAppearance(\.widgetTone)) {
                        Text("Light").tag(WidgetTone.light)
                        Text("Dark").tag(WidgetTone.dark)
                        Text("Glass").tag(WidgetTone.glass)
                        Text("Colourful").tag(WidgetTone.colorful)
                    }
                }
                Picker("Corner style", selection: store.bindAppearance(\.cornerStyle)) {
                    ForEach(DockCornerStyle.allCases, id: \.self) { Text($0.displayName).tag($0) }
                }
                Toggle("Show names on hover", isOn: store.bindAppearance(\.showLabelsOnHover))
                Toggle("Show badges", isOn: store.bindAppearance(\.showBadges))
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Appearance")
    }

    private var widgetMatchBinding: Binding<Bool> {
        Binding(
            get: { WidgetMaterialMatch.matchesDock(store.appearance.widgetTone) },
            set: { on in
                store.updateAppearance {
                    $0.widgetTone = WidgetMaterialMatch.tone(matching: on, current: $0.widgetTone, material: $0.material)
                }
            }
        )
    }

    /// Turning "Match wallpaper colour" on also switches the material to Tinted
    /// (like picking a swatch); turning it off leaves the material alone.
    private var matchWallpaperBinding: Binding<Bool> {
        Binding(
            get: { store.appearance.matchWallpaperTint },
            set: { on in
                store.updateAppearance {
                    $0.matchWallpaperTint = on
                    if on { $0.material = .tinted }
                }
            }
        )
    }

    /// What the wallpaper tint is doing right now.
    @ViewBuilder private func wallpaperTintStatus(_ appearance: DockAppearance) -> some View {
        if appearance.material != .tinted {
            Text("Only applies to the Tinted material.").font(.caption).foregroundStyle(.secondary)
        } else if let color = store.wallpaperTint(forScreen: nil) {
            HStack(spacing: 8) {
                Circle().fill(Color(rgba: color)).frame(width: 14, height: 14)
                    .overlay(Circle().strokeBorder(.primary.opacity(0.15)))
                Text("Using \(color.hexString) from your wallpaper. Your tint colour is used when it can't be read.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        } else {
            Text("Reading your wallpaper… If it's a dynamic or video wallpaper Harbor can't read, your tint colour is used.")
                .font(.caption).foregroundStyle(.secondary)
        }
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
