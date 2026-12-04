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

    /// Built-in widgets first (in `BuiltinWidget` order), then each extension alphabetically.
    static func sections(from catalog: [WidgetCatalogEntry], query: String) -> [WidgetGallerySection] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        let filtered = q.isEmpty ? catalog : catalog.filter { e in
            e.contribution.name.lowercased().contains(q)
                || (e.contribution.summary ?? "").lowercased().contains(q)
                || e.extensionName.lowercased().contains(q)
                || e.contribution.kind.lowercased().contains(q)
        }
        let grouped = Dictionary(grouping: filtered, by: \.extensionID)
        let builtinOrder = BuiltinWidget.allCases.map(\.kind)
        var sections: [WidgetGallerySection] = []
        if let builtins = grouped[BuiltinWidget.extensionID] {
            let sorted = builtins.sorted {
                (builtinOrder.firstIndex(of: $0.contribution.kind) ?? .max) < (builtinOrder.firstIndex(of: $1.contribution.kind) ?? .max)
            }
            sections.append(WidgetGallerySection(extensionID: BuiltinWidget.extensionID, title: "Built In", isBuiltin: true, entries: sorted))
        }
        for (id, entries) in grouped where id != BuiltinWidget.extensionID {
            let title = entries.first?.extensionName ?? id
            sections.append(WidgetGallerySection(extensionID: id, title: title, isBuiltin: false,
                                                 entries: entries.sorted { $0.contribution.name < $1.contribution.name }))
        }
        let builtinSection = sections.filter(\.isBuiltin)
        let others = sections.filter { !$0.isBuiltin }.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        return builtinSection + others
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
