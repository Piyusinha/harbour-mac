import AppKit
import SwiftUI
import HarborCore
import HarborSDK

/// Settings › Extensions, in the style of macOS System Settings:
/// Installed / Discover / Updates, a detail page per extension, permission
/// review, generated settings forms and developer tools.
public struct ExtensionsSettingsView: View {
    @ObservedObject var registry: ExtensionRegistry

    @State private var tab: Tab = .installed
    @State private var search = ""
    @State private var selectedID: String?
    @State private var permissionRequest: PermissionRequest?
    @State private var alertMessage: String?

    enum Tab: String, CaseIterable, Identifiable { case installed = "Installed", discover = "Discover", updates = "Updates"; var id: String { rawValue } }

    /// What the permission sheet is currently asking about.
    struct PermissionRequest: Identifiable {
        enum Kind { case enable(ExtensionRecord), install(DiscoveredExtension) }
        let kind: Kind
        var id: String {
            switch kind { case .enable(let r): return "enable:" + r.id; case .install(let d): return "install:" + d.folder.path }
        }
    }

    public init(registry: ExtensionRegistry) { self.registry = registry }

    public var body: some View {
        Group {
            if let id = selectedID, let record = registry.record(id) {
                ExtensionDetailView(registry: registry, record: record,
                                    onBack: { selectedID = nil },
                                    onRequestPermissions: { permissionRequest = .init(kind: .enable($0)) })
            } else {
                list
            }
        }
        .sheet(item: $permissionRequest) { request in sheet(for: request) }
        .alert("Extensions", isPresented: Binding(get: { alertMessage != nil }, set: { if !$0 { alertMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(alertMessage ?? "") }
    }

    // MARK: List

    private var list: some View {
        Form {
            Section {
                HStack {
                    Picker("View", selection: $tab) {
                        ForEach(Tab.allCases) { t in Text(t == .updates && updateCount > 0 ? "Updates (\(updateCount))" : t.rawValue).tag(t) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(maxWidth: 320)
                    Spacer()
                    TextField("Search extensions", text: $search)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 220)
                }
            }
            switch tab {
            case .installed: installedSections
            case .discover: discoverSections
            case .updates: updatesSection
            }
        }
        .formStyle(.grouped)
    }

    private var updateCount: Int {
        registry.records.filter { if case .updateAvailable = $0.status { return true }; return false }.count
    }

    private func matches(_ m: ExtensionManifest) -> Bool {
        let q = search.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return true }
        return [m.name, m.summary ?? "", m.author ?? "", m.id].contains { $0.localizedCaseInsensitiveContains(q) }
    }

    @ViewBuilder private var installedSections: some View {
        let builtins = registry.records.filter { $0.source.isBuiltin && matches($0.manifest) }
        let installed = registry.records.filter { !$0.source.isBuiltin && matches($0.manifest) }
        Section("Built in") {
            ForEach(builtins) { row($0) }
        }
        Section {
            if installed.isEmpty {
                Text("No extensions installed yet. Try one from Discover, or make your own.")
                    .foregroundStyle(.secondary)
            }
            ForEach(installed) { row($0) }
            ForEach(registry.brokenExtensions, id: \.folder) { broken in
                HStack(spacing: 12) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).frame(width: 36)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(broken.folder.lastPathComponent).font(.system(size: 13, weight: .semibold))
                        Text(broken.loadError ?? "Invalid extension").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Show") { NSWorkspace.shared.activateFileViewerSelecting([broken.folder]) }
                }
            }
        } header: {
            Text("Installed")
        } footer: {
            HStack {
                Button("Install from Folder…", action: installFromFolder)
                Button("Open Extensions Folder") { registry.revealInFinder() }
                Button("Rescan") { Task { await registry.discover() } }
                Spacer()
            }
            .padding(.top, 4)
        }
        Section("Developer") {
            Toggle(isOn: Binding(get: { registry.developerMode }, set: { registry.developerMode = $0; registry.objectWillChange.send() })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Reload extensions when their files change")
                    Text("Edit an extension in its folder and see it update in the dock. Native bundles need a restart.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func row(_ r: ExtensionRecord) -> some View {
        HStack(spacing: 12) {
            ExtensionIcon(manifest: r.manifest)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(r.manifest.name).font(.system(size: 13.5, weight: .semibold))
                    StatusPill(status: r.status)
                }
                Text(note(for: r)).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 8)
            if case .needsPermission = r.status, r.isEnabled {
                Button("Review…") { permissionRequest = .init(kind: .enable(r)) }
            } else {
                Toggle("Enabled", isOn: Binding(get: { r.isEnabled }, set: { toggle(r, $0) }))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
            }
            Button { selectedID = r.id } label: { Image(systemName: "chevron.right") }
                .buttonStyle(.borderless)
                .accessibilityLabel(Text("Details for \(r.manifest.name)"))
        }
        .opacity(r.isEnabled ? 1 : 0.6)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { selectedID = r.id }
        .accessibilityElement(children: .contain)
    }

    private func note(for r: ExtensionRecord) -> String {
        if let e = r.lastError { return e }
        switch r.status {
        case .needsPermission(let p): return "Needs " + p.map(\.title).joined(separator: ", ").lowercased()
        case .error(let m), .incompatible(let m): return m
        case .updateAvailable(let v): return "Version \(v) is available."
        default:
            let widgets = r.manifest.widgets.count
            let base = r.manifest.summary ?? "\(widgets) widget\(widgets == 1 ? "" : "s")"
            return base + " · " + r.manifest.runtime.displayName + " · v\(r.manifest.version)"
        }
    }

    private func toggle(_ r: ExtensionRecord, _ on: Bool) {
        if on && !r.missingPermissions.isEmpty {
            permissionRequest = .init(kind: .enable(r))
        } else {
            Task { await registry.setEnabled(r.id, on) }
        }
    }

    // MARK: Discover

    @ViewBuilder private var discoverSections: some View {
        Section {
            VStack(alignment: .leading, spacing: 6) {
                Text("MAKE YOUR OWN").font(.caption.weight(.bold)).opacity(0.85)
                Text("A folder, a manifest and a script, web page or SwiftUI view").font(.title3.weight(.bold))
                Text("Drop it in the Extensions folder and turn on developer mode to see changes live.").font(.callout).opacity(0.9)
                HStack {
                    Button("Open Extensions Folder") { registry.revealInFinder() }
                    Button("Read the SDK Guide") {
                        if let url = URL(string: "https://github.com/Piyusinha/harbour-mac/blob/main/Docs/EXTENSIONS.md") { NSWorkspace.shared.open(url) }
                    }
                }
                .padding(.top, 4)
            }
            .foregroundStyle(.white)
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                LinearGradient(colors: [Color(red: 0.14, green: 0.31, blue: 1), Color(red: 0.42, green: 0.18, blue: 0.85), Color(red: 0.77, green: 0.23, blue: 0.71)],
                               startPoint: .topLeading, endPoint: .bottomTrailing),
                in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .listRowInsets(EdgeInsets())
        }
        Section("Examples") {
            let examples = registry.examples.filter { $0.manifest.map(matches) ?? false }
            if examples.isEmpty {
                Text("No bundled examples found.").foregroundStyle(.secondary)
            }
            ForEach(examples, id: \.folder) { ex in
                if let m = ex.manifest {
                    HStack(spacing: 12) {
                        ExtensionIcon(manifest: m, size: 40)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(m.name).font(.system(size: 13.5, weight: .semibold))
                            Text(m.summary ?? "").font(.caption).foregroundStyle(.secondary).lineLimit(2)
                            Text("\(m.runtime.displayName) · \(m.widgets.count) widget\(m.widgets.count == 1 ? "" : "s")")
                                .font(.caption2).foregroundStyle(.tertiary)
                        }
                        Spacer()
                        if let installed = registry.record(m.id), installed.manifest.version >= m.version {
                            Text("Installed").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        } else {
                            Button(registry.record(m.id) == nil ? "Get" : "Update") { permissionRequest = .init(kind: .install(ex)) }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                                .disabled(!ex.isLoadable)
                        }
                    }
                }
            }
        }
    }

    // MARK: Updates

    @ViewBuilder private var updatesSection: some View {
        let updates = registry.records.filter { if case .updateAvailable = $0.status { return true }; return false }
        Section("Updates") {
            if updates.isEmpty { Text("Everything is up to date.").foregroundStyle(.secondary) }
            ForEach(updates) { row($0) }
        }
    }

    // MARK: Actions

    @ViewBuilder private func sheet(for request: PermissionRequest) -> some View {
        switch request.kind {
        case .enable(let record):
            PermissionSheet(record: record) { allowed in
                permissionRequest = nil
                Task {
                    if allowed {
                        await registry.grant(record.id, permissions: record.missingPermissions)
                        await registry.setEnabled(record.id, true)
                    } else {
                        await registry.revoke(record.id, permissions: record.missingPermissions)
                        await registry.setEnabled(record.id, false)
                    }
                }
            }
        case .install(let discovered):
            if let manifest = discovered.manifest {
                PermissionSheet(manifest: manifest) { allowed in
                    permissionRequest = nil
                    guard allowed else { return }
                    install(discovered.folder, granting: manifest.permissions)
                }
            }
        }
    }

    private func installFromFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Install"
        panel.message = "Choose an extension folder (it contains manifest.json)."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let inspected = ExtensionScanner(validator: ManifestValidator(hostVersion: registry.hostVersion)).inspect(folder: url)
        guard inspected.manifest != nil else {
            alertMessage = inspected.loadError ?? "That folder has no manifest.json."
            return
        }
        permissionRequest = .init(kind: .install(inspected))
    }

    private func install(_ folder: URL, granting permissions: [ExtensionPermission]) {
        do {
            let manifest = try registry.install(from: folder)
            Task {
                await registry.discover()
                await registry.grant(manifest.id, permissions: permissions)
                await registry.setEnabled(manifest.id, true)
            }
        } catch {
            alertMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }
}

/// The page for one extension.
struct ExtensionDetailView: View {
    @ObservedObject var registry: ExtensionRegistry
    let record: ExtensionRecord
    let onBack: () -> Void
    let onRequestPermissions: (ExtensionRecord) -> Void
    @State private var confirmUninstall = false

    var body: some View {
        Form {
            Section {
                HStack(spacing: 14) {
                    Button(action: onBack) { Image(systemName: "chevron.left") }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(Text("Back to Extensions"))
                    ExtensionIcon(manifest: record.manifest, size: 52)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 8) {
                            Text(record.manifest.name).font(.title3.weight(.semibold))
                            StatusPill(status: record.status)
                        }
                        Text([record.manifest.author, "v\(record.manifest.version)", record.manifest.runtime.displayName].compactMap { $0 }.joined(separator: " · "))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("Enabled", isOn: Binding(get: { record.isEnabled }, set: { on in
                        if on && !record.missingPermissions.isEmpty { onRequestPermissions(record) }
                        else { Task { await registry.setEnabled(record.id, on) } }
                    }))
                    .labelsHidden().toggleStyle(.switch)
                }
                if let summary = record.manifest.summary { Text(summary).foregroundStyle(.secondary) }
                if let err = record.lastError {
                    Label(err, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
                }
                ForEach(record.issues, id: \.self) { issue in
                    Label(issue.description, systemImage: "exclamationmark.circle").font(.caption).foregroundStyle(.orange)
                }
            }

            Section("Permissions") {
                if record.manifest.permissions.isEmpty {
                    Text("No permissions needed.").foregroundStyle(.secondary)
                }
                ForEach(record.manifest.permissions, id: \.self) { p in
                    let granted = record.userState.grantedPermissions.contains(p.key)
                    HStack(spacing: 10) {
                        Image(systemName: p.symbolName).foregroundStyle(p.risk.color).frame(width: 20)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(p.title)
                            Text(p.explanation).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if granted {
                            if record.isTrustedBuiltin {
                                Text("Allowed").foregroundStyle(.secondary)
                            } else {
                                Button("Revoke") { Task { await registry.revoke(record.id, permissions: [p]) } }
                            }
                        } else {
                            Button("Allow…") { onRequestPermissions(record) }
                        }
                    }
                }
            }

            if !record.manifest.widgets.isEmpty {
                Section("Widgets") {
                    ForEach(record.manifest.widgets, id: \.kind) { w in
                        LabeledContent {
                            Text(w.sizes.map(\.rawValue).joined(separator: " · ")).foregroundStyle(.secondary)
                        } label: {
                            Label(w.name, systemImage: w.symbolName ?? "square.grid.2x2")
                        }
                    }
                }
            }

            if let custom = registry.settingsView(for: record.id) {
                Section("Settings") { custom }
            } else if !record.manifest.settings.isEmpty {
                Section("Settings") {
                    ExtensionConfigForm(fields: record.manifest.settings, values: record.userState.settings) { values in
                        registry.updateSettings(record.id, values)
                    }
                }
            }

            Section {
                LabeledContent("Identifier", value: record.id)
                if let folder = record.source.folderURL {
                    LabeledContent("Location") { Text(folder.path).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary) }
                }
                HStack {
                    Button("Reload") { Task { await registry.reload(record.id) } }
                    if record.source.folderURL != nil {
                        Button("Show in Finder") { registry.revealInFinder(record.id) }
                        Spacer()
                        Button("Uninstall…", role: .destructive) { confirmUninstall = true }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("Uninstall “\(record.manifest.name)”?", isPresented: $confirmUninstall) {
            Button("Move to Trash", role: .destructive) {
                try? registry.uninstall(record.id)
                onBack()
            }
        } message: {
            Text("Its widgets disappear from the dock. Its saved data is kept in case you reinstall it.")
        }
    }
}
