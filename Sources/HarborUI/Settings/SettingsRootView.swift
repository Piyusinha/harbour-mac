import SwiftUI
import HarborCore
import HarborSDK
import HarborExtensionHost

/// Harbor's Settings window content, styled after macOS System Settings:
/// a searchable sidebar of panes and a grouped form on the right.
///
/// Hosted by the app in a regular titled window (see HarborApp). All changes go
/// straight through `DockStore`, so the dock updates live while you edit.
public struct SettingsRootView: View {
    @ObservedObject var store: DockStore
    @ObservedObject var registry: ExtensionRegistry
    @State private var selection: SettingsPane? = .appearance
    @State private var query = ""
    private let index = SettingsSearchIndex()

    public init(store: DockStore, registry: ExtensionRegistry) {
        self.store = store
        self.registry = registry
    }

    public var body: some View {
        NavigationSplitView {
            sidebar
                .navigationSplitViewColumnWidth(min: 210, ideal: 230, max: 280)
        } detail: {
            detail
                .frame(minWidth: 520, minHeight: 480)
        }
        .searchable(text: $query, placement: .sidebar, prompt: "Search")
        .frame(minWidth: 780, minHeight: 540)
        .alert("Harbor", isPresented: errorBinding, actions: {
            Button("OK") { store.clearError() }
        }, message: { Text(store.lastError ?? "") })
    }

    private var errorBinding: Binding<Bool> {
        Binding(get: { store.lastError != nil }, set: { if !$0 { store.clearError() } })
    }

    private var visiblePanes: [SettingsPane] {
        query.trimmingCharacters(in: .whitespaces).isEmpty ? SettingsPane.allCases : index.matchingPanes(query)
    }

    @ViewBuilder
    private var sidebar: some View {
        List(selection: $selection) {
            Section {
                SettingsAppHeader()
            }
            if !query.isEmpty {
                let results = index.search(query, limit: 8)
                if results.isEmpty {
                    Text("No Results").foregroundStyle(.secondary)
                } else {
                    Section("Settings") {
                        ForEach(results, id: \.entry.id) { r in
                            Button {
                                selection = r.entry.pane
                            } label: {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(r.entry.title)
                                    Text("\(r.entry.pane.title) › \(r.entry.section)").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            Section {
                ForEach(visiblePanes) { pane in
                    Label {
                        Text(pane.title)
                    } icon: {
                        SettingsIconChip(symbolName: pane.symbolName, color: pane.chipColor)
                    }
                    .tag(pane)
                }
            }
        }
        .listStyle(.sidebar)
    }

    @ViewBuilder
    private var detail: some View {
        switch selection ?? .appearance {
        case .appearance: AppearanceSettingsPane(store: store)
        case .layout: LayoutSettingsPane(store: store)
        case .behaviour: BehaviourSettingsPane(store: store)
        case .spaces: SpacesSettingsPane(store: store)
        case .presets: PresetsSettingsPane(store: store)
        case .extensions: ExtensionsSettingsView(registry: registry).navigationTitle("Extensions")
        case .permissions: PermissionsSettingsPane(store: store)
        case .accessibility: AccessibilitySettingsPane(store: store)
        case .about: AboutSettingsPane(store: store, registry: registry)
        }
    }
}

/// The "Harbor · Version" card at the top of the sidebar.
private struct SettingsAppHeader: View {
    var body: some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(LinearGradient(colors: [Color(red: 0.36, green: 0.84, blue: 1.0), Color(red: 0.17, green: 0.36, blue: 1.0),
                                              Color(red: 0.48, green: 0.24, blue: 1.0)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 36, height: 36)
                .overlay(alignment: .bottom) {
                    RoundedRectangle(cornerRadius: 3, style: .continuous).fill(.white.opacity(0.9))
                        .frame(height: 8).padding(.horizontal, 6).padding(.bottom, 6)
                }
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text("Harbor").font(.headline)
                Text("Version \(AppVersion.short)").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

/// Version strings from the main bundle (fall back for `swift run`).
enum AppVersion {
    static var short: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1" }
    static var build: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "dev" }
    static var harborVersion: String { "Harbor \(short) (\(build))" }
}
