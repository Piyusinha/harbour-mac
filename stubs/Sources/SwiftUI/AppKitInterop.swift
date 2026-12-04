// STUB (Linux type-check only): SwiftUI <-> AppKit bridging.
import Foundation
import AppKit

@MainActor @preconcurrency
public protocol NSViewRepresentable: View where Self.Body == Never {
    associatedtype NSViewType: NSView
    associatedtype Coordinator = Void
    typealias Context = NSViewRepresentableContext<Self>
    func makeNSView(context: Self.Context) -> Self.NSViewType
    func updateNSView(_ nsView: Self.NSViewType, context: Self.Context)
    static func dismantleNSView(_ nsView: Self.NSViewType, coordinator: Self.Coordinator)
    func makeCoordinator() -> Self.Coordinator
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: Self.NSViewType, context: Self.Context) -> CGSize?
}
extension NSViewRepresentable {
    public static func dismantleNSView(_ nsView: Self.NSViewType, coordinator: Self.Coordinator) {}
    public func sizeThatFits(_ proposal: ProposedViewSize, nsView: Self.NSViewType, context: Self.Context) -> CGSize? { nil }
    public var body: Never { fatalError() }
}
extension NSViewRepresentable where Self.Coordinator == Void { public func makeCoordinator() -> Self.Coordinator { return () } }
@MainActor @preconcurrency
public struct NSViewRepresentableContext<Representable: NSViewRepresentable> {
    public let coordinator: Representable.Coordinator
    public var transaction: Transaction { Transaction() }
    public var environment: EnvironmentValues { EnvironmentValues() }
}

@MainActor @preconcurrency
public protocol NSViewControllerRepresentable: View where Self.Body == Never {
    associatedtype NSViewControllerType: NSViewController
    associatedtype Coordinator = Void
    typealias Context = NSViewControllerRepresentableContext<Self>
    func makeNSViewController(context: Self.Context) -> Self.NSViewControllerType
    func updateNSViewController(_ nsViewController: Self.NSViewControllerType, context: Self.Context)
    func makeCoordinator() -> Self.Coordinator
}
extension NSViewControllerRepresentable { public var body: Never { fatalError() } }
extension NSViewControllerRepresentable where Self.Coordinator == Void { public func makeCoordinator() -> Self.Coordinator { return () } }
@MainActor @preconcurrency
public struct NSViewControllerRepresentableContext<Representable: NSViewControllerRepresentable> {
    public let coordinator: Representable.Coordinator
    public var environment: EnvironmentValues { EnvironmentValues() }
}

public struct NSHostingSizingOptions: OptionSet, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static let minSize = NSHostingSizingOptions(rawValue: 1), intrinsicContentSize = NSHostingSizingOptions(rawValue: 2), maxSize = NSHostingSizingOptions(rawValue: 4)
    public static let preferredContentSize = NSHostingSizingOptions(rawValue: 8), standardBounds: NSHostingSizingOptions = [.minSize, .intrinsicContentSize, .maxSize]
}
public struct NSHostingSceneBridgingOptions: OptionSet, Sendable { public let rawValue: Int; public init(rawValue: Int) { self.rawValue = rawValue }; public static let title = Self(rawValue: 1), toolbars = Self(rawValue: 2), all = Self(rawValue: 3) }

@MainActor @preconcurrency
open class NSHostingView<Content: View>: NSView {
    public required init(rootView: Content) { super.init(frame: .zero) }
    public required init?(coder: NSCoder) { super.init(frame: .zero) }
    public var rootView: Content { get { fatalError() } set {} }
    public var sizingOptions: NSHostingSizingOptions { get { .standardBounds } set {} }
    public var sceneBridgingOptions: NSHostingSceneBridgingOptions { get { [] } set {} }
    public func sizeThatFits(in size: CGSize) -> CGSize { .zero }
}
@MainActor @preconcurrency
open class NSHostingController<Content: View>: NSViewController {
    public init(rootView: Content) { super.init() }
    public required init?(coder: NSCoder) { super.init() }
    public var rootView: Content { get { fatalError() } set {} }
    public var sizingOptions: NSHostingSizingOptions { get { [] } set {} }
    public func sizeThatFits(in size: CGSize) -> CGSize { .zero }
}

@MainActor @preconcurrency
public final class ImageRenderer<Content: View>: ObservableObject {
    public init(content view: Content) {}
    public var content: Content { get { fatalError() } set {} }
    public var scale: CGFloat = 1
    public var isOpaque: Bool = false
    public var proposedSize: ProposedViewSize = .unspecified
    public var cgImage: CGImage? { nil }
    public var nsImage: NSImage? { nil }
}
