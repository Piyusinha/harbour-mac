import SwiftUI
import AppKit
import HarborCore
import HarborSDK
import HarborExtensionHost

/// Per-widget style pop-over: size, tone, accent, variant, the extension's
/// own settings (stored per instance), and Remove.
public struct WidgetStylePopover: View {
    @ObservedObject var store: DockStore
    @ObservedObject var registry: ExtensionRegistry
    let itemID: UUID

    public init(store: DockStore, registry: ExtensionRegistry, itemID: UUID) {
        self.store = store
        self.registry = registry
        self.itemID = itemID
    }

    @Environment(\.colorScheme) private var colorScheme

    private var item: DockItem? { store.activeSpace.layout.widgets.first { $0.id == itemID } }

    public var body: some View {
        Group {
            if let item, let widget = item.widget {
                content(widget)
            } else {
                Text("This widget was removed.").foregroundStyle(.secondary).padding()
            }
        }
        .frame(width: 330)
    }

    @ViewBuilder
    private func content(_ widget: WidgetInstance) -> some View {
        let contribution = registry.widgetCatalog.first { $0.extensionID == widget.extensionID && $0.contribution.kind == widget.kind }?.contribution
        let manifest = registry.records.first { $0.manifest.id == widget.extensionID }?.manifest
        // Built-ins: only the settings this widget reads (no pet name on a clock).
        let fields = WidgetConfigFields.fields(manifest?.settings ?? [], extensionID: widget.extensionID, kind: widget.kind)
        let extensionWide = store.extensionState(widget.extensionID).settings
        let sizes = (contribution?.sizes.isEmpty == false ? contribution!.sizes : WidgetSize.allCases).sorted()

        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(contribution?.name ?? BuiltinWidget(rawValue: widget.kind)?.displayName ?? widget.kind)
                    .font(.system(size: 15, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Text("Widget style").font(.caption).foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)

            row("Size") {
                Picker("Size", selection: sizeBinding(widget)) {
                    ForEach(sizes, id: \.self) { Text($0.rawValue).accessibilityLabel($0.displayName).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden().frame(width: 132)
            }

            row("Material") {
                Picker("Material", selection: styleBinding(widget, \.tone)) {
                    Text("Auto").tag(WidgetTone.automatic)
                    Text("Light").tag(WidgetTone.light)
                    Text("Dark").tag(WidgetTone.dark)
                    Text("Glass").tag(WidgetTone.glass)
                    Text("Colour").tag(WidgetTone.colorful)
                }
                .pickerStyle(.segmented).labelsHidden().frame(width: 220)
            }

            row("Accent") {
                HStack(spacing: 8) {
                    Button { setStyle(widget) { $0.accent = nil } } label: {
                        Image(systemName: "circle.slash")
                            .frame(width: 18, height: 18)
                            .foregroundStyle(widget.style.accent == nil ? Color.accentColor : .secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Default accent")
                    .accessibilityAddTraits(widget.style.accent == nil ? .isSelected : [])
                    .help("Default accent")
                    ColorSwatchRow(colors: SettingsSwatches.widgetAccents, selection: styleBinding(widget, \.accent), diameter: 18)
                }
            }

            if let variants = contribution?.variants, !variants.isEmpty {
                row("Style") {
                    Picker("Style", selection: Binding(get: { widget.style.variant ?? variants[0] },
                                                       set: { v in setStyle(widget) { $0.variant = v } })) {
                        ForEach(variants, id: \.self) { Text($0.capitalized).tag($0) }
                    }
                    .labelsHidden().frame(width: 160)
                }
            }

            if !fields.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("This widget").font(.caption).foregroundStyle(.secondary)
                        .accessibilityAddTraits(.isHeader)
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(fields, id: \.key) { field in
                            WidgetConfigFieldRow(field: field, value: configBinding(widget, key: field.key),
                                                 inherited: extensionWide[field.key] ?? field.defaultValue)
                                .frame(minHeight: 32)
                            if field.key != fields.last?.key { Divider() }
                        }
                    }
                    .padding(.horizontal, 12).padding(.vertical, 4)
                    .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            }

            let remove = StatusPillStyle.negative.colors(dark: colorScheme == .dark)
            Button(role: .destructive) { store.remove(itemID) } label: {
                Text("Remove from Dock")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color(rgba: remove.text))
                    .frame(maxWidth: .infinity, minHeight: 30)
                    .background(Color(rgba: remove.fill), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove from Dock")
        }
        .padding(16)
    }

    /// A labelled row; VoiceOver reads the control with the row's title
    /// (the visible text is hidden so it isn't read twice).
    private func row<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        HStack {
            Text(title).font(.system(size: 13)).accessibilityHidden(true)
            Spacer(minLength: 12)
            content()
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }

    // MARK: Bindings through DockStore/DockEditor

    private func sizeBinding(_ widget: WidgetInstance) -> Binding<WidgetSize> {
        Binding(get: { widget.size }, set: { s in store.edit { try $0.setWidgetSize(id: itemID, s) } })
    }

    private func setStyle(_ widget: WidgetInstance, _ body: (inout WidgetStyle) -> Void) {
        var style = widget.style
        body(&style)
        store.edit { try $0.setWidgetStyle(id: itemID, style) }
    }

    private func styleBinding<T>(_ widget: WidgetInstance, _ keyPath: WritableKeyPath<WidgetStyle, T>) -> Binding<T> {
        Binding(get: { widget.style[keyPath: keyPath] }, set: { v in setStyle(widget) { $0[keyPath: keyPath] = v } })
    }

    /// Reads/writes this instance's override (`WidgetInstance.configuration[key]`)
    /// through `DockEditor`; nil removes it, so the extension-wide value applies.
    private func configBinding(_ widget: WidgetInstance, key: String) -> Binding<JSONValue?> {
        Binding(
            get: { widget.configuration[key] },
            set: { newValue in
                guard newValue != widget.configuration[key] else { return }
                store.edit { try $0.setWidgetConfiguration(id: itemID, key: key, value: newValue) }
            }
        )
    }
}

/// Editor for one manifest `ConfigField`, writing a per-instance override. Shows
/// the inherited (extension-wide, else default) value until the widget has its
/// own, and offers a reset back to it.
struct WidgetConfigFieldRow: View {
    let field: ConfigField
    @Binding var value: JSONValue?
    /// The extension-wide setting, else the manifest default.
    var inherited: JSONValue? = nil

    /// Text is edited in a draft and written on Return or when the pop-over
    /// closes, not per keystroke (each write would re-resolve the widget, and a
    /// weather widget would geocode every prefix of the city).
    @State private var draft: String?

    private var effective: JSONValue? { value ?? inherited ?? field.defaultValue }
    private var isOverridden: Bool { value.map { !$0.isNull } ?? false }

    var body: some View {
        HStack(spacing: 6) {
            Text(field.label).font(.system(size: 13)).help(field.help ?? "")
            Spacer(minLength: 12)
            editor
            Button { draft = nil; value = nil } label: {
                Image(systemName: "arrow.uturn.backward.circle")
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .opacity(isOverridden ? 1 : 0)
            .disabled(!isOverridden)
            .accessibilityHidden(!isOverridden)
            .accessibilityLabel("Use the extension setting for \(field.label)")
            .help("Use the extension-wide setting")
        }
        .onDisappear { commitDraft() }
    }

    @ViewBuilder
    private var editor: some View {
        switch field.type {
        case .toggle:
            Toggle(field.label, isOn: Binding(get: { effective?.boolValue ?? false }, set: { value = .bool($0) }))
                .toggleStyle(.switch).labelsHidden().controlSize(.small)
        case .number:
            TextField(field.label, value: Binding(get: { effective?.doubleValue ?? 0 }, set: { value = .number($0) }), format: .number)
                .labelsHidden().frame(width: 90).multilineTextAlignment(.trailing)
        case .choice:
            Picker(field.label, selection: Binding(get: { effective?.stringValue ?? field.choices?.first ?? "" },
                                                   set: { value = .string($0) })) {
                ForEach(field.choices ?? [], id: \.self) { Text($0).tag($0) }
            }
            .labelsHidden().frame(width: 150)
        case .color:
            ColorPicker(field.label, selection: Binding(
                get: { Color(rgba: effective?.stringValue.flatMap(RGBAColor.init(hex:)) ?? .systemBlue) },
                set: { value = .string(SettingsColor.rgba(from: $0).hexString) }))
            .labelsHidden()
        case .secret:
            SecureField(field.label, text: stringBinding).labelsHidden().frame(width: 150)
                .onSubmit { commitDraft() }
        case .path:
            HStack(spacing: 4) {
                Text(effective?.stringValue ?? "None").lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary).frame(maxWidth: 110)
                Button("Choose…") { choosePath() }.controlSize(.small)
            }
        case .text:
            TextField(field.label, text: stringBinding).labelsHidden().frame(width: 150)
                .onSubmit { commitDraft() }
        }
    }

    private var stringBinding: Binding<String> {
        Binding(get: { draft ?? effective?.stringValue ?? "" }, set: { draft = $0 })
    }

    private func commitDraft() {
        guard let text = draft else { return }
        draft = nil
        if text != effective?.stringValue ?? "" { value = .string(text) }
    }

    private func choosePath() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url { value = .string(url.path) }
    }
}
