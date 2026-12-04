import SwiftUI
import AppKit
import HarborCore
import HarborSDK

/// Live status of every macOS privacy permission Harbor can use. All optional.
struct PermissionsSettingsPane: View {
    @ObservedObject var store: DockStore
    @StateObject private var model = PermissionsModel()

    var body: some View {
        Form {
            Section {
                SettingsPaneHeader(pane: .permissions, subtitle: "Everything is optional. Features that need a permission ask when you first use them.")
            }
            Section {
                ForEach(SystemPermission.allCases, id: \.self) { permission in
                    PermissionRow(permission: permission, state: model.states[permission] ?? .unknown,
                                  onRequest: { model.request(permission, using: store.services.permissions) },
                                  onOpenSettings: { store.services.permissions.openSystemSettings(for: permission) })
                }
            } footer: {
                Text("macOS remembers your choice. If you said no before, use Open System Settings to change it.")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Permissions")
        .onAppear { model.refresh(using: store.services.permissions) }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.refresh(using: store.services.permissions)
        }
    }
}

/// Holds permission states so the pane refreshes when the user returns from System Settings.
@MainActor
final class PermissionsModel: ObservableObject {
    @Published var states: [SystemPermission: PermissionState] = [:]

    func refresh(using provider: PermissionsProviding) {
        var next: [SystemPermission: PermissionState] = [:]
        for p in SystemPermission.allCases { next[p] = provider.state(of: p) }
        states = next
    }

    func request(_ p: SystemPermission, using provider: PermissionsProviding) {
        Task { @MainActor in
            let result = await provider.request(p)
            states[p] = result
        }
    }
}

/// One permission: icon, why it's needed, status and the right action.
struct PermissionRow: View {
    var permission: SystemPermission
    var state: PermissionState
    var onRequest: () -> Void
    var onOpenSettings: () -> Void

    var body: some View {
        let info = PermissionExplainer.info(for: permission)
        HStack(alignment: .top, spacing: 12) {
            SettingsIconChip(symbolName: info.symbolName, color: info.color, size: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(info.title).fontWeight(.semibold)
                Text(info.reason).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Text("Used by: \(info.features)").font(.caption2).foregroundStyle(.tertiary)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 6) {
                StatusPill(text: PermissionExplainer.statusLabel(state), style: pillStyle)
                switch state {
                case .granted:
                    EmptyView()
                case .notDetermined:
                    Button("Allow…", action: onRequest).controlSize(.small)
                        .accessibilityLabel("Allow \(info.title)")
                case .denied, .unknown:
                    Button("Open System Settings", action: onOpenSettings).controlSize(.small)
                        .accessibilityLabel("Open System Settings for \(info.title)")
                }
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(info.title), \(PermissionExplainer.statusLabel(state))")
    }

    private var pillStyle: StatusPillStyle {
        switch state {
        case .granted: return .positive
        case .denied: return .negative
        case .notDetermined: return .warning
        case .unknown: return .neutral
        }
    }
}
