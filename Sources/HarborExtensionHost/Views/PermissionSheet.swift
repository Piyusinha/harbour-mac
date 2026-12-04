import SwiftUI
import HarborCore
import HarborSDK
import HarborDesign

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
                        .accessibilityAddTraits(.isHeader)
                    Text(subtitle).font(.caption).foregroundStyle(.secondary)
                }
            }

            Text("It asks for:").font(.subheadline.weight(.semibold))
            VStack(spacing: 0) {
                if sorted.isEmpty {
                    PermissionRow(title: "Nothing extra", detail: "Runs entirely offline.", symbol: "checkmark",
                                  tint: Color(rgba: ExtensionPermission.nothingExtraTint), riskLabel: nil)
                }
                ForEach(Array(sorted.enumerated()), id: \.element) { index, p in
                    PermissionRow(title: p.title, detail: p.explanation, symbol: p.symbolName,
                                  tint: Color(rgba: p.tint), riskLabel: p.risk.label, riskStyle: p.risk.pillStyle)
                    if index < sorted.count - 1 { Divider() }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.primary.opacity(0.05)))

            Text("Declared in the extension’s manifest. Harbor blocks anything it didn’t declare, and you can revoke each one later in Settings › Extensions.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)

            HStack {
                Spacer()
                Button("Don’t Allow") { onDecision(false) }
                    .keyboardShortcut(.cancelAction)
                Button(isInstall ? "Allow and Install" : "Allow") { onDecision(true) }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
            }
            .controlSize(.large)
        }
        .padding(22)
        .frame(width: 460)
    }

    private var subtitle: String {
        var parts: [String] = []
        if let a = manifest.author { parts.append(a) }
        parts.append("version \(manifest.version)")
        parts.append(manifest.galleryKind.displayName)
        return parts.joined(separator: " · ")
    }
}

/// One line of the permission sheet: coloured icon tile, title and why.
/// Rows are listed most powerful first; the risk is read out to VoiceOver.
struct PermissionRow: View {
    let title: String
    let detail: String
    let symbol: String
    let tint: Color
    let riskLabel: String?
    /// The risk is also written out (a pill), not only told by the chip's colour.
    var riskStyle: StatusPillStyle = .neutral

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(tint)
                .frame(width: 28, height: 28)
                .overlay(Image(systemName: symbol).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(title).font(.system(size: 13.5, weight: .medium))
                    if let riskLabel { HarborStatusPill(riskLabel, style: riskStyle, font: .system(size: 10.5, weight: .semibold)) }
                }
                Text(detail)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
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
