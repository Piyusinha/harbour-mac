import SwiftUI
import HarborCore
import HarborSDK

/// "Install “Name”?" / "Allow “Name”?" sheet listing the permissions an
/// extension declares, most powerful first. Nothing undeclared is ever granted.
public struct PermissionSheet: View {
    let manifest: ExtensionManifest
    let permissions: [ExtensionPermission]
    let isInstall: Bool
    let onDecision: (Bool) -> Void

    /// For an installed extension: asks for its missing permissions.
    public init(record: ExtensionRecord, onDecision: @escaping (Bool) -> Void) {
        self.manifest = record.manifest
        self.permissions = record.missingPermissions.isEmpty ? record.manifest.permissions : record.missingPermissions
        self.isInstall = false
        self.onDecision = onDecision
    }

    /// For an extension about to be installed (Discover tab, Install from Folder).
    public init(manifest: ExtensionManifest, isInstall: Bool = true, onDecision: @escaping (Bool) -> Void) {
        self.manifest = manifest
        self.permissions = manifest.permissions
        self.isInstall = isInstall
        self.onDecision = onDecision
    }

    private var sorted: [ExtensionPermission] { permissions.sorted { $0.risk > $1.risk } }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                ExtensionIcon(manifest: manifest, size: 56)
                VStack(alignment: .leading, spacing: 3) {
                    Text(isInstall ? "Install “\(manifest.name)”?" : "Allow “\(manifest.name)”?")
                        .font(.headline)
                    Text(subtitle).font(.caption).foregroundStyle(.secondary)
                }
            }

            if sorted.isEmpty {
                Text("This extension doesn't ask for any permissions.")
                    .font(.callout).foregroundStyle(.secondary)
            } else {
                Text("It asks for:").font(.subheadline.weight(.semibold))
                VStack(spacing: 0) {
                    ForEach(Array(sorted.enumerated()), id: \.element) { index, p in
                        HStack(alignment: .top, spacing: 12) {
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(p.risk.color)
                                .frame(width: 28, height: 28)
                                .overlay(Image(systemName: p.symbolName).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white))
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(p.title).font(.system(size: 13.5, weight: .medium))
                                Text(p.explanation).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 0)
                            Text(p.risk.label).font(.caption2.weight(.semibold)).foregroundStyle(p.risk.color)
                        }
                        .padding(.vertical, 10)
                        .accessibilityElement(children: .combine)
                        if index < sorted.count - 1 { Divider() }
                    }
                }
                .padding(.horizontal, 14)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.primary.opacity(0.05)))
            }

            Text("Declared in the extension's manifest. Harbor blocks anything it didn't declare, and you can revoke each one later in Settings › Extensions.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)

            HStack {
                Spacer()
                Button("Don't Allow") { onDecision(false) }
                    .keyboardShortcut(.cancelAction)
                Button(isInstall ? "Allow and Install" : "Allow") { onDecision(true) }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(22)
        .frame(width: 460)
    }

    private var subtitle: String {
        var parts: [String] = []
        if let a = manifest.author { parts.append(a) }
        parts.append("version \(manifest.version)")
        parts.append(manifest.runtime.displayName)
        return parts.joined(separator: " · ")
    }
}

extension ExtensionRuntime {
    var displayName: String {
        switch self {
        case .builtin: return "Built-in"
        case .native: return "Native"
        case .script: return "Script"
        case .web: return "Web"
        }
    }
}
