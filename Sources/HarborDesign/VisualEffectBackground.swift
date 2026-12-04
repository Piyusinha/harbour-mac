import SwiftUI
import AppKit

/// NSVisualEffectView bridge used as the pre-Tahoe glass fallback.
public struct VisualEffectBackground: NSViewRepresentable {
    public var material: NSVisualEffectView.Material
    public var blendingMode: NSVisualEffectView.BlendingMode
    public var appearanceName: NSAppearance.Name?

    public init(material: NSVisualEffectView.Material = .hudWindow, blendingMode: NSVisualEffectView.BlendingMode = .behindWindow, appearanceName: NSAppearance.Name? = nil) {
        self.material = material; self.blendingMode = blendingMode; self.appearanceName = appearanceName
    }

    public func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.state = .active
        v.isEmphasized = false
        configure(v)
        return v
    }

    public func updateNSView(_ v: NSVisualEffectView, context: Context) { configure(v) }

    private func configure(_ v: NSVisualEffectView) {
        v.material = material
        v.blendingMode = blendingMode
        v.appearance = appearanceName.flatMap { NSAppearance(named: $0) }
    }
}
