import SwiftUI
import AppKit
import HarborCore
import HarborSDK

// Bindings that route Settings controls through DockStore's mutation methods,
// so every change is persisted, undo-aware (layout) and side-effect correct
// (e.g. toggling "Hide the system Dock" actually restarts the Dock).
@MainActor
extension DockStore {
    /// Binding to a field of the effective appearance (the active Space's own
    /// look if it has one, otherwise the global look).
    func bindAppearance<T>(_ keyPath: WritableKeyPath<DockAppearance, T>) -> Binding<T> {
        Binding(
            get: { self.appearance[keyPath: keyPath] },
            set: { value in self.updateAppearance { $0[keyPath: keyPath] = value } }
        )
    }

    func bindBehaviour<T>(_ keyPath: WritableKeyPath<DockBehaviour, T>) -> Binding<T> {
        Binding(
            get: { self.behaviour[keyPath: keyPath] },
            set: { value in self.updateBehaviour { $0[keyPath: keyPath] = value } }
        )
    }

    /// Binding to a field of the active Space's layout (goes through DockEditor).
    func bindLayout<T>(_ keyPath: WritableKeyPath<DockLayout, T>) -> Binding<T> {
        Binding(
            get: { self.activeSpace.layout[keyPath: keyPath] },
            set: { value in
                self.edit { editor in
                    var layout = editor.layout
                    layout[keyPath: keyPath] = value
                    editor.replace(with: layout)
                }
            }
        )
    }

    var bindRowMode: Binding<RowMode> {
        Binding(get: { self.activeSpace.layout.rowMode }, set: { self.setRowMode($0) })
    }
}

/// Conversions between SwiftUI `Color` and the platform-neutral `RGBAColor`.
enum SettingsColor {
    static func rgba(from color: Color) -> RGBAColor {
        let ns = NSColor(color).usingColorSpace(.sRGB) ?? NSColor.systemBlue
        return RGBAColor(red: Double(ns.redComponent), green: Double(ns.greenComponent),
                         blue: Double(ns.blueComponent), alpha: Double(ns.alphaComponent))
    }

    static func binding(_ source: Binding<RGBAColor>) -> Binding<Color> {
        Binding(get: { Color(rgba: source.wrappedValue) }, set: { source.wrappedValue = rgba(from: $0) })
    }

    /// Display name for a swatch, used for VoiceOver.
    static func name(for c: RGBAColor) -> String {
        switch c {
        case .systemBlue: return "Blue"
        case .systemPink: return "Pink"
        case .systemGreen: return "Green"
        case .systemPurple: return "Purple"
        case .systemOrange: return "Orange"
        case .systemTeal: return "Teal"
        case .systemYellow: return "Yellow"
        case .systemIndigo: return "Indigo"
        case .systemRed: return "Red"
        default: return c.hexString
        }
    }
}
