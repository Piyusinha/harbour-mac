import AppKit
import SwiftUI
import HarborCore
import HarborSDK
import HarborDesign

/// Settings › Extensions, in the style of macOS System Settings:
/// Installed / Discover / Updates, a detail page per extension, permission
/// review, generated settings forms and developer tools.
public struct ExtensionsSettingsView: View {
    @ObservedObject var registry: ExtensionRegistry

    @State private var tab: Tab = .discover
    @State private var search = ""
    @State private var selectedID: String?
    @State private var permissionRequest: PermissionRequest?
    @State private var alertMessage: String?

    /// Order and default (Discover) follow the design canvas.
    enum Tab: String, CaseIterable, Identifiable { case discover = "Discover", installed = "Installed", updates = "Updates"; var id: String { rawValue } }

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
            if let reason = registry.safeModeReason {
                Section {
                    SafeModeBanner(reason: reason) { Task { await registry.exitSafeMode() } }
                }
            }
            Section {
                HStack {
                    ExtensionsTabBar(selection: $tab, updateCount: updateCount)
                    Spacer()
                    TextField("Search extensions", text: $search)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 220)
                        .accessibilityLabel("Search extensions")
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
        // Opt-in built-ins (Agents, Dictation) appear here only once you've added them from Discover.
        let builtins = registry.records.filter { $0.source.isBuiltin && (!$0.isOptionalBuiltin || $0.isEnabled) && matches($0.manifest) }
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
                        .accessibilityLabel("Error")
                    VStack(alignment: .leading, spacing: 2) {
                        Text(broken.folder.lastPathComponent).font(.system(size: 13, weight: .semibold))
                        Text(broken.loadError ?? "Invalid extension").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Show") { NSWorkspace.shared.activateFileViewerSelecting([broken.folder]) }
                        .accessibilityLabel("Show \(broken.folder.lastPathComponent) in Finder")
                }
                .accessibilityElement(children: .contain)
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
            Toggle(isOn: Binding(get: { registry.developerMode }, set: { registry.objectWillChange.send(); registry.developerMode = $0 })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Reload extensions when files change")
                    Text("Edit an extension in its folder and see it update in the dock. Native bundles need a restart.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func row(_ r: ExtensionRecord) -> some View {
        let action = r.status.rowAction(isBuiltin: r.source.isBuiltin, isEnabled: r.isEnabled,
                                        stoppedResponding: r.stoppedResponding, pausedBySafeMode: r.isPausedBySafeMode)
        return HStack(spacing: 12) {
            // Only the icon dims for a disabled extension: dimming the row
            // pulled its secondary text under 4.5:1 (the pill says Disabled).
            ExtensionIcon(manifest: r.manifest)
                .opacity(r.status.pillTone == .disabled ? 0.55 : 1)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(r.manifest.name).font(.system(size: 14, weight: .semibold))
                    StatusPill(status: r.status)
                }
                Text(r.isPausedBySafeMode ? ExtensionRowNote.pausedBySafeMode
                     : ExtensionRowNote.text(manifest: r.manifest, status: r.status, isBuiltin: r.source.isBuiltin, lastError: r.lastError))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 8)
            if let action {
                Button(action.title) { perform(action, on: r) }
                    .buttonStyle(CapsuleActionButtonStyle(tone: buttonTone(for: action)))
                    .accessibilityLabel(Text("\(action.title) \(r.manifest.name)"))
            }
            // Keyboard (Tab) and VoiceOver reach the detail page through a real
            // button; clicking anywhere on the row still opens it too.
            Button { selectedID = r.id } label: {
                Image(systemName: "chevron.right").foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(Text("Show details for \(r.manifest.name)"))
            .help("Details")
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .onTapGesture { selectedID = r.id }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(r.manifest.name))
        .accessibilityAction(named: Text("Show Details")) { selectedID = r.id }
    }

    private func buttonTone(for action: ExtensionRowAction) -> CapsuleActionButtonStyle.Tone {
        switch action {
        case .update: return .prominent
        case .retry: return .destructive
        case .enable, .review, .open, .reenable: return .plain
        }
    }

    private func perform(_ action: ExtensionRowAction, on r: ExtensionRecord) {
        switch action {
        case .open: selectedID = r.id
        case .enable: toggle(r, true)
        case .review: permissionRequest = .init(kind: .enable(r))
        case .retry: Task { await registry.reload(r.id) }
        case .reenable: Task { await registry.reenable(r.id) }
        case .update:
            let newer = registry.examples.first { ex in
                guard let m = ex.manifest else { return false }
                return m.id == r.id && m.version > r.manifest.version
            }
            if let newer { permissionRequest = .init(kind: .install(newer)) } else { selectedID = r.id }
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
            MakeYourOwnBanner {
                if let url = URL(string: "https://github.com/Piyusinha/harbour-mac/blob/main/Docs/EXTENSIONS.md") { NSWorkspace.shared.open(url) }
            }
            .listRowInsets(EdgeInsets())
        }
        let fromHarbor = registry.records.filter { $0.isOptionalBuiltin && !$0.isEnabled && matches($0.manifest) }
        if !fromHarbor.isEmpty {
            Section {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 14)], spacing: 14) {
                    ForEach(fromHarbor) { r in
                        GalleryCard(manifest: r.manifest, buttonTitle: "Get", isProminent: true, isEnabled: true) { add(r) }
                    }
                }
                .padding(.vertical, 4)
            } header: {
                Text("From Harbor")
            } footer: {
                Text("Made by Harbor and ready to use, nothing to download. Added extensions appear under Installed.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        Section("Popular") {
            let examples = registry.examples.filter { $0.manifest.map(matches) ?? false }
            if examples.isEmpty {
                Text("No bundled examples found.").foregroundStyle(.secondary)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 14)], spacing: 14) {
                    ForEach(examples, id: \.folder) { ex in
                        if let m = ex.manifest { galleryCard(ex, manifest: m) }
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    /// Adds an opt-in built-in: asks for its permissions first if it needs any.
    private func add(_ r: ExtensionRecord) {
        if r.missingPermissions.isEmpty { Task { await registry.setEnabled(r.id, true) } }
        else { permissionRequest = .init(kind: .enable(r)) }
    }

    private func galleryCard(_ ex: DiscoveredExtension, manifest m: ExtensionManifest) -> some View {
        let installed = registry.record(m.id)
        let isCurrent = installed.map { $0.manifest.version >= m.version } ?? false
        // A native example whose bundle hasn't been built yet can't be installed: say why.
        let title = isCurrent ? "Open" : !ex.isLoadable ? "Needs Build" : (installed == nil ? "Get" : "Update")
        return GalleryCard(manifest: m, buttonTitle: title, isProminent: !isCurrent, isEnabled: isCurrent || ex.isLoadable) {
            if isCurrent { selectedID = m.id } else { permissionRequest = .init(kind: .install(ex)) }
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
    @State private var confirmAllowDownloaded = false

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
                                .accessibilityAddTraits(.isHeader)
                            StatusPill(status: record.status)
                        }
                        Text([record.manifest.author, "v\(record.manifest.version)", record.manifest.runtime.displayName].compactMap { $0 }.joined(separator: " · "))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("Enable \(record.manifest.name)", isOn: Binding(get: { record.isEnabled }, set: { on in
                        if on && !record.missingPermissions.isEmpty { onRequestPermissions(record) }
                        else { Task { await registry.setEnabled(record.id, on) } }
                    }))
                    .labelsHidden().toggleStyle(.switch)
                }
                if let summary = record.manifest.summary { Text(summary).foregroundStyle(.secondary) }
                if record.stoppedResponding {
                    HStack {
                        HarborStatusLabel(ExtensionFailurePolicy.standard.stoppedNote, style: .negative, font: .body)
                        Spacer()
                        Button(ExtensionRowAction.reenable.title) { Task { await registry.reenable(record.id) } }
                    }
                } else if record.isPausedBySafeMode {
                    HarborStatusLabel(ExtensionRowNote.pausedBySafeMode, style: .warning, symbolName: "pause.circle.fill", font: .body)
                }
                if let err = record.lastError, !record.stoppedResponding {
                    HarborStatusLabel(err, style: .negative, symbolName: "exclamationmark.triangle.fill", font: .body)
                }
                if record.lastError != nil, registry.needsDownloadApproval(record.id) {
                    Button("Allow Downloaded Bundle…") { confirmAllowDownloaded = true }
                        .confirmationDialog("Allow “\(record.manifest.name)” to run?", isPresented: $confirmAllowDownloaded) {
                            Button("Allow and Load") {
                                Task { try? await registry.allowDownloadedBundle(record.id) }
                            }
                        } message: {
                            Text("It was downloaded from the internet. Native extensions run inside Harbor with full access to your Mac and files. Allow it only if you trust its author.")
                        }
                }
                ForEach(record.issues, id: \.self) { issue in
                    HarborStatusLabel(issue.description)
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
                            .accessibilityLabel(p.risk.label)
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
                                    .accessibilityLabel("Revoke \(p.title)")
                            }
                        } else {
                            Button("Allow…") { onRequestPermissions(record) }
                                .accessibilityLabel("Allow \(p.title)")
                        }
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel(Text("\(p.title), \(granted ? "allowed" : "not allowed")"))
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

            if registry.developerMode || !registry.diagnostics.log(record.id).isEmpty {
                Section {
                    ExtensionLogPanel(diagnostics: registry.diagnostics, extensionID: record.id)
                } header: {
                    Text("Log")
                } footer: {
                    Text("Messages from the extension's logger, script stderr and web console.").font(.caption).foregroundStyle(.secondary)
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
                    } else if record.isOptionalBuiltin && record.isEnabled {
                        Spacer()
                        // Opt-in built-ins can't be deleted, only removed back to Discover.
                        Button("Remove", role: .destructive) {
                            Task { await registry.setEnabled(record.id, false) }
                            onBack()
                        }
                        .help("Turns it off and moves it back to Discover. Its settings are kept.")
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

// MARK: - Pieces from the design canvas

/// Discover · Installed · Updates, with a red count badge on Updates.
struct ExtensionsTabBar: View {
    @Binding var selection: ExtensionsSettingsView.Tab
    let updateCount: Int

    var body: some View {
        HStack(spacing: 2) {
            ForEach(ExtensionsSettingsView.Tab.allCases) { t in
                segment(t)
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.primary.opacity(0.06)))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Extension lists")
    }

    private func segment(_ t: ExtensionsSettingsView.Tab) -> some View {
        let selected = selection == t
        return Button { selection = t } label: {
            HStack(spacing: 6) {
                Text(t.rawValue).font(.system(size: 13, weight: .medium))
                if t == .updates && updateCount > 0 {
                    Text("\(updateCount)")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(minWidth: 16, minHeight: 16)
                        .background(Capsule().fill(Color(rgba: ContrastMath.legibleFill(RGBAColor(red: 1, green: 0.23, blue: 0.19)))))
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 26)
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color(nsColor: .controlBackgroundColor))
                        .shadow(color: .black.opacity(0.14), radius: 1.5, y: 1)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityLabel(Text(t == .updates && updateCount > 0 ? "Updates, \(updateCount) available" : t.rawValue))
    }
}

/// "MAKE YOUR OWN" banner at the top of Discover.
struct MakeYourOwnBanner: View {
    let onReadSDK: () -> Void

    private var gradient: LinearGradient {
        LinearGradient(colors: [Color(red: 0.14, green: 0.31, blue: 1), Color(red: 0.42, green: 0.18, blue: 0.85), Color(red: 0.77, green: 0.23, blue: 0.71)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    private var highlight: RadialGradient {
        RadialGradient(colors: [Color(red: 1, green: 0.82, blue: 0.48), Color(red: 1, green: 0.82, blue: 0.48).opacity(0)],
                       center: UnitPoint(x: 0.85, y: 0.2), startRadius: 0, endRadius: 220)
    }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            VStack(alignment: .leading, spacing: 6) {
                Text("MAKE YOUR OWN").font(.system(size: 12, weight: .bold)).tracking(0.7).opacity(0.85)
                Text("A folder, a manifest and one SwiftUI view").font(.system(size: 24, weight: .bold))
                    .accessibilityAddTraits(.isHeader)
                Text("Drop it in the Extensions folder and Harbor reloads it live.").font(.system(size: 14)).opacity(0.9)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            Button("Read the SDK", action: onReadSDK)
                .buttonStyle(.plain)
                .font(.system(size: 13, weight: .semibold))
                .padding(.horizontal, 16)
                .frame(height: 32)
                // Dark glass, not white: the button sits on the warm highlight,
                // where white text on a white tint was about 1.5:1 (now >= 4.5:1).
                .background(Capsule().fill(Color.black.opacity(0.4)))
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.35), lineWidth: 0.5))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 28).padding(.vertical, 22)
        .frame(maxWidth: .infinity)
        .frame(height: 150)
        .background(highlight)
        .background(gradient)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

/// A card in the Discover grid: icon, name, description, kind and Get/Open.
struct GalleryCard: View {
    let manifest: ExtensionManifest
    let buttonTitle: String
    let isProminent: Bool
    let isEnabled: Bool
    let action: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ExtensionIcon(manifest: manifest, size: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text(manifest.name).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                Text(manifest.summary ?? "")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
                    .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                HStack {
                    Text(manifest.galleryKind.displayName).font(.system(size: 11)).foregroundStyle(.secondary)
                    Spacer()
                    Button(buttonTitle, action: action)
                        .buttonStyle(CapsuleActionButtonStyle(tone: isProminent ? .prominent : .link))
                        .disabled(!isEnabled)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 104, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.primary.opacity(0.04)))
        .accessibilityElement(children: .contain)
    }
}

/// 26 pt capsule buttons used on cards and installed rows.
struct CapsuleActionButtonStyle: ButtonStyle {
    enum Tone { case prominent, plain, link, destructive }
    let tone: Tone
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorScheme) private var colorScheme

    /// #0A84FF darkened for white 12 pt text (3.6:1 → 4.5:1).
    private static let prominentBlue = Color(rgba: ContrastMath.legibleFill(.systemBlue))

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .bold))
            .lineLimit(1)
            .padding(.horizontal, 13)
            .frame(height: 26)
            .background(Capsule().fill(background))
            .foregroundStyle(foreground)
            .opacity(configuration.isPressed ? 0.7 : (isEnabled ? 1 : 0.45))
    }

    private var dark: Bool { colorScheme == .dark }

    private var background: Color {
        switch tone {
        case .prominent: return Self.prominentBlue
        case .plain, .link: return Color.primary.opacity(0.07)
        case .destructive: return Color(rgba: StatusPillStyle.negative.colors(dark: dark).fill)
        }
    }

    /// Link and destructive text in their hue, legible in light and dark.
    private var foreground: Color {
        switch tone {
        case .prominent: return .white
        case .plain: return .primary
        case .link: return Color(rgba: StatusPillStyle.informational.colors(dark: dark).text)
        case .destructive: return Color(rgba: StatusPillStyle.negative.colors(dark: dark).text)
        }
    }
}
