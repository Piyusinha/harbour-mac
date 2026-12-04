import SwiftUI
import AppKit
import HarborCore
import HarborSDK
import HarborDesign
import HarborExtensionHost

/// Apple-style widget gallery: search, a sidebar of widgets grouped by source,
/// and live light/dark previews at the chosen size with an Add button.
/// Previews can also be dragged onto the dock (`WidgetDragPayload`).
public struct WidgetGallerySheet: View {
    @ObservedObject var store: DockStore
    @ObservedObject var registry: ExtensionRegistry
    @Binding var isPresented: Bool

    @State private var query = ""
    @State private var selectedKey: String?
    @State private var size: WidgetSize = .small
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion

    private let previewUnit: Double = 96
    private let previewGap: Double = 10

    public init(store: DockStore, registry: ExtensionRegistry, isPresented: Binding<Bool>) {
        self.store = store
        self.registry = registry
        self._isPresented = isPresented
    }

    private var sections: [WidgetGallerySection] { WidgetGalleryModel.sections(from: registry.widgetCatalog, query: query) }

    private var selected: WidgetCatalogEntry? {
        let all = sections.flatMap(\.entries)
        return all.first { WidgetGalleryModel.key($0) == selectedKey } ?? all.first
    }

    public var body: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(width: 230)
            Divider()
            detail
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: 800, height: 540)
        .onAppear { syncSize() }
        .onChange(of: selectedKey) { _, _ in syncSize() }
        .onExitCommand { isPresented = false }
    }

    // MARK: Sidebar

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                TextField("Search widgets", text: $query)
                    .textFieldStyle(.plain)
                    .accessibilityLabel("Search widgets")
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("Clear search")
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .padding([.horizontal, .top], 12)

            List(selection: Binding(get: { selected.map(WidgetGalleryModel.key) }, set: { selectedKey = $0 })) {
                ForEach(sections) { section in
                    if section.isBuiltin {
                        Section {
                            ForEach(section.entries, id: \.extensionID_kind) { entry in
                                galleryRow(entry)
                            }
                        }
                    } else {
                        Section(section.title.uppercased()) {
                            ForEach(section.entries, id: \.extensionID_kind) { entry in
                                galleryRow(entry)
                            }
                        }
                    }
                }
                if sections.isEmpty {
                    Text("No widgets match \u{201C}\(query)\u{201D}").foregroundStyle(.secondary)
                }
            }
            .listStyle(.sidebar)
        }
    }

    /// One sidebar row: a coloured chip with the widget's symbol, then its name.
    private func galleryRow(_ entry: WidgetCatalogEntry) -> some View {
        let color = WidgetChipPalette.color(extensionID: entry.extensionID, kind: entry.contribution.kind)
        return Label {
            Text(entry.contribution.name)
        } icon: {
            SettingsIconChip(symbolName: WidgetGalleryModel.symbol(for: entry), color: color, size: 24)
        }
        .tag(WidgetGalleryModel.key(entry))
        .help(entry.extensionID == BuiltinWidget.extensionID ? entry.contribution.name : "From \(entry.extensionName)")
    }

    // MARK: Detail

    @ViewBuilder
    private var detail: some View {
        if let entry = selected {
            let supported = entry.contribution.sizes.isEmpty ? WidgetSize.allCases : entry.contribution.sizes.sorted()
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(entry.contribution.name).font(.system(size: 22, weight: .bold))
                            .accessibilityAddTraits(.isHeader)
                        if let summary = entry.contribution.summary ?? BuiltinWidget(rawValue: entry.contribution.kind)?.summary {
                            Text(summary).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                        if entry.extensionID != BuiltinWidget.extensionID {
                            Text("From \(entry.extensionName)").font(.caption).foregroundStyle(.tertiary)
                        }
                    }
                    Spacer(minLength: 0)
                    Picker("Widget size", selection: $size) {
                        ForEach(supported, id: \.self) { s in
                            Text(s.rawValue).accessibilityLabel(s.displayName).tag(s)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 150)
                }

                ZStack {
                    WallpaperGradient(style: 1)
                    VStack(spacing: 18) {
                        preview(entry, tone: .light)
                        preview(entry, tone: .dark)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))

                HStack(spacing: 12) {
                    Button("Add to Dock") { add(entry) }
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.defaultAction)
                    Text(EditModeCopy.dragHint(rowMode: store.activeSpace.layout.rowMode)).font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("Close") { isPresented = false }.keyboardShortcut(.cancelAction)
                }
            }
            .padding(22)
        } else {
            VStack(spacing: 8) {
                Image(systemName: "square.grid.2x2").font(.largeTitle).foregroundStyle(.secondary).accessibilityHidden(true)
                Text("No widgets available").font(.headline).accessibilityAddTraits(.isHeader)
                Text("Enable extensions in Settings to add more widgets.").foregroundStyle(.secondary)
                Button("Close") { isPresented = false }.keyboardShortcut(.cancelAction)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func preview(_ entry: WidgetCatalogEntry, tone: WidgetTone) -> some View {
        let metrics = WidgetMetrics(unit: previewUnit, size: size, gap: previewGap)
        let render = WidgetRenderInfo(size: size, metrics: metrics, tone: tone, accent: store.appearance.tint,
                                      isEditing: false, isPlaceholder: false,
                                      reduceMotion: store.behaviour.reduceMotion || systemReduceMotion)
        let item = WidgetGalleryModel.sampleItem(for: entry, size: size, tone: tone)
        let payload = WidgetDragPayload(extensionID: entry.extensionID, kind: entry.contribution.kind, size: size)
        return registry.widgetView(for: item, render: render)
            .frame(width: CGFloat(metrics.width), height: CGFloat(metrics.height))
            .allowsHitTesting(false)
            .overlay(
                Color.clear
                    .contentShape(Rectangle())
                    .onDrag { NSItemProvider(object: payload.stringValue as NSString) }
            )
            .accessibilityElement()
            .accessibilityLabel("\(entry.contribution.name) preview, \(size.displayName), \(tone == .dark ? "dark" : "light")")
            .accessibilityAction(named: "Add to Dock") { add(entry) }
    }

    // MARK: Actions

    private func syncSize() {
        guard let entry = selected else { return }
        let supported = entry.contribution.sizes
        if !supported.isEmpty && !supported.contains(size) { size = entry.contribution.defaultSize }
        if supported.isEmpty { size = entry.contribution.defaultSize }
    }

    private func add(_ entry: WidgetCatalogEntry) {
        store.add(DockItem(content: .widget(WidgetInstance(extensionID: entry.extensionID, kind: entry.contribution.kind, size: size))))
        isPresented = false
    }
}

extension WidgetCatalogEntry {
    /// Stable identity for lists, independent of how the registry defines `id`.
    var extensionID_kind: String { WidgetGalleryModel.key(self) }
}
