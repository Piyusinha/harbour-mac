import Foundation
import HarborCore
import HarborSDK
import HarborExtensionHost

/// Groups and filters the registry's widget catalog for the gallery.
struct WidgetGallerySection: Identifiable {
    var id: String { extensionID }
    var extensionID: String
    var title: String
    var isBuiltin: Bool
    var entries: [WidgetCatalogEntry]
}

enum WidgetGalleryModel {
    static func key(_ e: WidgetCatalogEntry) -> String { "\(e.extensionID)/\(e.contribution.kind)" }

    /// Built-in widgets first (in `BuiltinWidget` order, no header), then every
    /// extension widget in one "From Extensions" section, by extension then name.
    static func sections(from catalog: [WidgetCatalogEntry], query: String) -> [WidgetGallerySection] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        let filtered = q.isEmpty ? catalog : catalog.filter { e in
            e.contribution.name.lowercased().contains(q)
                || (e.contribution.summary ?? "").lowercased().contains(q)
                || e.extensionName.lowercased().contains(q)
                || e.contribution.kind.lowercased().contains(q)
        }
        let builtinOrder = BuiltinWidget.allCases.map(\.kind)
        let builtins = filtered.filter { $0.extensionID == BuiltinWidget.extensionID }.sorted {
            (builtinOrder.firstIndex(of: $0.contribution.kind) ?? .max) < (builtinOrder.firstIndex(of: $1.contribution.kind) ?? .max)
        }
        let others = filtered.filter { $0.extensionID != BuiltinWidget.extensionID }.sorted(by: extensionOrder)
        var sections: [WidgetGallerySection] = []
        if !builtins.isEmpty {
            sections.append(WidgetGallerySection(extensionID: BuiltinWidget.extensionID, title: "", isBuiltin: true, entries: builtins))
        }
        if !others.isEmpty {
            sections.append(WidgetGallerySection(extensionID: "extensions", title: "From Extensions", isBuiltin: false, entries: others))
        }
        return sections
    }

    private static func extensionOrder(_ a: WidgetCatalogEntry, _ b: WidgetCatalogEntry) -> Bool {
        let byExtension = a.extensionName.localizedCaseInsensitiveCompare(b.extensionName)
        if byExtension != .orderedSame { return byExtension == .orderedAscending }
        return a.contribution.name.localizedCaseInsensitiveCompare(b.contribution.name) == .orderedAscending
    }

    /// A stable sample dock item used to render previews.
    static func sampleItem(for e: WidgetCatalogEntry, size: WidgetSize, tone: WidgetTone) -> DockItem {
        DockItem(id: UUID.deterministic(from: "gallery:\(key(e)):\(size.rawValue):\(tone.rawValue)"),
                 content: .widget(WidgetInstance(extensionID: e.extensionID, kind: e.contribution.kind, size: size,
                                                 style: WidgetStyle(tone: tone))))
    }

    static func symbol(for e: WidgetCatalogEntry) -> String {
        if let s = e.contribution.symbolName { return s }
        if let b = BuiltinWidget(rawValue: e.contribution.kind), e.extensionID == BuiltinWidget.extensionID { return b.symbolName }
        return "puzzlepiece.extension"
    }
}
