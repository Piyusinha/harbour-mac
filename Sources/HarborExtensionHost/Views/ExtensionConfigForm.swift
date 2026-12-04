import AppKit
import SwiftUI
import HarborCore
import HarborSDK

/// A settings form generated from `manifest.settings` (`ConfigField`s).
struct ExtensionConfigForm: View {
    let fields: [ConfigField]
    @State private var values: [String: JSONValue]
    let onChange: ([String: JSONValue]) -> Void

    init(fields: [ConfigField], values: [String: JSONValue], onChange: @escaping ([String: JSONValue]) -> Void) {
        self.fields = fields
        self._values = State(initialValue: values)
        self.onChange = onChange
    }

    var body: some View {
        ForEach(fields, id: \.key) { field in
            VStack(alignment: .leading, spacing: 3) {
                control(for: field)
                if let help = field.help { Text(help).font(.caption).foregroundStyle(.secondary) }
            }
        }
    }

    private func value(_ f: ConfigField) -> JSONValue? { values[f.key] ?? f.defaultValue }

    private func set(_ f: ConfigField, _ v: JSONValue?) {
        values[f.key] = v
        onChange(values)
    }

    @ViewBuilder private func control(for f: ConfigField) -> some View {
        switch f.type {
        case .text:
            TextField(f.label, text: Binding(get: { value(f)?.stringValue ?? "" }, set: { set(f, .string($0)) }))
        case .secret:
            SecureField(f.label, text: Binding(get: { value(f)?.stringValue ?? "" }, set: { set(f, .string($0)) }))
        case .number:
            TextField(f.label, value: Binding(get: { value(f)?.doubleValue ?? 0 }, set: { set(f, .number($0)) }), format: .number)
        case .toggle:
            Toggle(f.label, isOn: Binding(get: { value(f)?.boolValue ?? false }, set: { set(f, .bool($0)) }))
        case .choice:
            Picker(f.label, selection: Binding(get: { value(f)?.stringValue ?? f.choices?.first ?? "" }, set: { set(f, .string($0)) })) {
                ForEach(f.choices ?? [], id: \.self) { Text($0).tag($0) }
            }
        case .color:
            ColorPicker(f.label, selection: Binding(
                get: { Color(rgba: value(f)?.stringValue.flatMap { RGBAColor(hex: $0) } ?? .systemBlue) },
                set: { set(f, .string(Self.hex(from: $0))) }), supportsOpacity: false)
        case .path:
            LabeledContent(f.label) {
                HStack {
                    Text(value(f)?.stringValue ?? "None").foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    Button("Choose…") {
                        let panel = NSOpenPanel()
                        panel.canChooseDirectories = true
                        panel.canChooseFiles = true
                        panel.allowsMultipleSelection = false
                        if panel.runModal() == .OK, let url = panel.url { set(f, .string(url.path)) }
                    }
                }
            }
        }
    }

    static func hex(from color: Color) -> String {
        guard let c = NSColor(color).usingColorSpace(.sRGB) else { return RGBAColor.systemBlue.hexString }
        return RGBAColor(red: Double(c.redComponent), green: Double(c.greenComponent), blue: Double(c.blueComponent)).hexString
    }
}
