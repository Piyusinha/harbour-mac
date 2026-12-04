import SwiftUI
import AppKit
import HarborCore
import HarborSDK
import HarborDesign

/// First-run flow (Board 9): welcome + preset, look, permissions, system Dock.
/// Every step is skippable and every choice can be changed later in Settings.
public struct OnboardingView: View {
    @ObservedObject var store: DockStore
    let onFinish: () -> Void

    @State private var step: Step = .welcome
    @State private var presetID: String = PresetCatalog.everyday.id
    @State private var useCurrentDockApps = true
    @State private var hideSystemDock = true
    @StateObject private var permissions = PermissionsModel()
    private let importedApps: [AppReference]

    enum Step: Int, CaseIterable {
        case welcome, look, permissions, systemDock
        var title: String {
            switch self {
            case .welcome: return "Welcome to Harbor"
            case .look: return "Choose a look"
            case .permissions: return "What Harbor needs"
            case .systemDock: return "Hide the system Dock"
            }
        }
    }

    public init(store: DockStore, onFinish: @escaping () -> Void) {
        self.store = store
        self.onFinish = onFinish
        self.importedApps = OnboardingView.readSystemDockApps()
        _hideSystemDock = State(initialValue: store.behaviour.hideSystemDock)
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("STEP \(step.rawValue + 1) OF \(Step.allCases.count)")
                .font(.system(size: 12, weight: .bold)).kerning(0.5)
                .foregroundStyle(Color.accentColor)
                .accessibilityLabel("Step \(step.rawValue + 1) of \(Step.allCases.count)")
            Text(step.title).font(.system(size: 26, weight: .bold)).accessibilityAddTraits(.isHeader)

            Group {
                switch step {
                case .welcome: welcome
                case .look: look
                case .permissions: permissionsStep
                case .systemDock: systemDock
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            HStack {
                if step != .welcome {
                    Button("Back") { go(-1) }.keyboardShortcut(.cancelAction)
                }
                Spacer()
                pageDots
                Spacer()
                if step == .systemDock {
                    Button("Start using Harbor", action: finish)
                        .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                } else {
                    Button("Continue") { go(1) }
                        .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(28)
        .frame(width: 640, height: 580)
        .onAppear { permissions.refresh(using: store.services.permissions) }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            permissions.refresh(using: store.services.permissions)
        }
    }

    // MARK: Steps

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(importedApps.isEmpty
                 ? "Pick a starting dock. You can change everything later."
                 : "We found the apps in your current Dock. Pick a starting look; you can change everything later.")
                .foregroundStyle(.secondary)

            if !importedApps.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(importedApps, id: \.key) { app in
                                Image(nsImage: IconProviderBridge.icon(for: app))
                                    .resizable().frame(width: 32, height: 32)
                                    .help(app.displayName)
                                    .accessibilityLabel(app.displayName)
                            }
                        }
                        .padding(8)
                    }
                    .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    Toggle("Use the apps from my current Dock", isOn: $useCurrentDockApps)
                }
            }

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 12)], spacing: 12) {
                ForEach(Array(PresetCatalog.all.enumerated()), id: \.element.id) { index, preset in
                    Button { presetID = preset.id } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            ZStack {
                                WallpaperGradient(style: index)
                                MiniDockPreview(appearance: preset.appearance, layout: preset.makeLayout(), scale: 0.17)
                            }
                            .frame(height: 64)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(presetID == preset.id ? Color.accentColor : .clear, lineWidth: 2.5))
                            Text(preset.name).font(.system(size: 12.5, weight: .semibold))
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(preset.name): \(preset.summary)")
                    .accessibilityAddTraits(presetID == preset.id ? [.isSelected] : [])
                }
            }
        }
    }

    private var look: some View {
        VStack(alignment: .leading, spacing: 16) {
            ZStack {
                WallpaperGradient(style: 0)
                MiniDockPreview(appearance: store.appearance, layout: store.activeSpace.layout, scale: 0.36)
            }
            .frame(height: 170)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

            Picker("Material", selection: store.bindAppearance(\.material)) {
                ForEach(DockMaterial.allCases, id: \.self) { Text($0.displayName).tag($0) }
            }
            .pickerStyle(.segmented)

            HStack {
                Text("Tint")
                Spacer()
                ColorSwatchRow(colors: RGBAColor.tintSwatches, selection: Binding(
                    get: { store.appearance.tint },
                    set: { c in if let c { store.updateAppearance { $0.tint = c; $0.material = .tinted } } }))
            }
            Picker("Rows", selection: store.bindRowMode) {
                Text("One row").tag(RowMode.one)
                Text("Two rows: apps above, widgets below").tag(RowMode.two)
            }
            .pickerStyle(.radioGroup)
        }
    }

    private var permissionsStep: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Only Accessibility is asked now. Other permissions wait until a widget needs them, and all of them are optional.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            ScrollView {
                VStack(spacing: 0) {
                    ForEach([SystemPermission.accessibility, .screenRecording, .automationMusic, .calendar, .location], id: \.self) { p in
                        PermissionRow(permission: p, state: permissions.states[p] ?? .unknown,
                                      onRequest: { permissions.request(p, using: store.services.permissions) },
                                      onOpenSettings: { store.services.permissions.openSystemSettings(for: p) })
                            .padding(.vertical, 8)
                        Divider()
                    }
                }
            }
            Text("Harbor never asks twice in a row. A denied permission becomes a clear tile state with an Allow button, not a nag.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var systemDock: some View {
        VStack(alignment: .leading, spacing: 16) {
            ZStack(alignment: .bottom) {
                WallpaperGradient(style: 0)
                VStack(spacing: 10) {
                    Text("system Dock, hidden")
                        .font(.system(size: 11, weight: .semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 14).padding(.vertical, 4)
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [4])).foregroundStyle(.white.opacity(0.8)))
                        .opacity(hideSystemDock ? 1 : 0.35)
                    MiniDockPreview(appearance: store.appearance, layout: store.activeSpace.layout, scale: 0.25)
                }
                .padding(.bottom, 12)
            }
            .frame(height: 150)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .accessibilityHidden(true)

            Toggle(isOn: $hideSystemDock) {
                Text("Hide the system Dock").fontWeight(.semibold)
                Text("Your old Dock settings are saved first")
            }
            .toggleStyle(.switch)

            Label {
                Text("Restore it any time: choose Quit Harbor from the menu bar, or turn this off in Settings › Behaviour. If Harbor ever quits unexpectedly, the system Dock comes back the next time Harbor starts.")
                    .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "lifepreserver").foregroundStyle(Color.accentColor)
            }
            .font(.callout)
            .foregroundStyle(.secondary)
        }
    }

    private var pageDots: some View {
        HStack(spacing: 6) {
            ForEach(Step.allCases, id: \.self) { s in
                Circle().fill(s == step ? Color.accentColor : Color.primary.opacity(0.2)).frame(width: 7, height: 7)
            }
        }
        .accessibilityHidden(true)
    }

    // MARK: Flow

    private func go(_ delta: Int) {
        if step == .welcome && delta > 0 { applyWelcomeChoices() }
        guard let next = Step(rawValue: step.rawValue + delta) else { return }
        withAnimation(store.behaviour.reduceMotion ? nil : .easeInOut(duration: 0.2)) { step = next }
    }

    private func applyWelcomeChoices() {
        guard let preset = PresetCatalog.preset(id: presetID) else { return }
        store.applyPreset(preset)
        if useCurrentDockApps && !importedApps.isEmpty {
            store.edit { editor in
                editor.replace(with: SystemDockImporter.layout(editor.layout, replacingAppsWith: importedApps))
            }
        }
    }

    private func finish() {
        if step == .welcome { applyWelcomeChoices() }
        if store.behaviour.hideSystemDock != hideSystemDock {
            store.updateBehaviour { $0.hideSystemDock = hideSystemDock }
        }
        store.completeOnboarding()
        onFinish()
    }

    /// Reads `persistent-apps` from the system Dock's preferences.
    static func readSystemDockApps() -> [AppReference] {
        guard let raw = CFPreferencesCopyAppValue("persistent-apps" as CFString, "com.apple.dock" as CFString) as? [Any] else { return [] }
        return SystemDockImporter.apps(fromPersistentApps: raw)
    }
}
