// STUB (Linux type-check only) for Apple's WebKit (WKWebView family), macOS 14+ SDK shape.
// WKWebView and the delegate protocols are main-actor isolated in the real SDK.
@_exported import Foundation
@_exported import AppKit

public enum WKNavigationActionPolicy: Int, Sendable { case cancel = 0, allow = 1, download = 2 }
public enum WKNavigationResponsePolicy: Int, Sendable { case cancel = 0, allow = 1, download = 2 }
public enum WKNavigationType: Int, Sendable { case linkActivated = 0, formSubmitted, backForward, reload, formResubmitted, other = -1 }
public enum WKUserScriptInjectionTime: Int, Sendable { case atDocumentStart = 0, atDocumentEnd = 1 }

@MainActor @preconcurrency open class WKFrameInfo: NSObject {
    open var isMainFrame: Bool { true }
    open var request: URLRequest { fatalError() }
}
@MainActor @preconcurrency open class WKNavigation: NSObject {}
@MainActor @preconcurrency open class WKNavigationAction: NSObject {
    open var sourceFrame: WKFrameInfo { fatalError() }
    open var targetFrame: WKFrameInfo? { nil }
    open var navigationType: WKNavigationType { .other }
    open var request: URLRequest { fatalError() }
    open var shouldPerformDownload: Bool { false }
    open var modifierFlags: NSEvent.ModifierFlags { [] }
    open var buttonNumber: Int { 0 }
}
@MainActor @preconcurrency open class WKNavigationResponse: NSObject {
    open var isForMainFrame: Bool { true }
    open var response: URLResponse { fatalError() }
}
@MainActor @preconcurrency open class WKScriptMessage: NSObject {
    open var body: Any { 0 }
    open weak var webView: WKWebView? { nil }
    open var frameInfo: WKFrameInfo { fatalError() }
    open var name: String { "" }
}
@MainActor @preconcurrency open class WKUserScript: NSObject, NSCopying {
    public init(source: String, injectionTime: WKUserScriptInjectionTime, forMainFrameOnly: Bool) {}
    nonisolated open func copy(with zone: NSZone? = nil) -> Any { self }
    open var source: String { "" }
    open var injectionTime: WKUserScriptInjectionTime { .atDocumentEnd }
    open var isForMainFrameOnly: Bool { true }
}
@MainActor @preconcurrency open class WKContentRuleList: NSObject {
    open var identifier: String { "" }
}
@MainActor @preconcurrency open class WKContentRuleListStore: NSObject {
    open class func `default`() -> WKContentRuleListStore! { WKContentRuleListStore() }
    public convenience init!(url: URL!) { self.init() }
    open func compileContentRuleList(forIdentifier identifier: String!, encodedContentRuleList: String!, completionHandler: @escaping @MainActor @Sendable (WKContentRuleList?, Error?) -> Void) {}
    open func lookUpContentRuleList(forIdentifier identifier: String!, completionHandler: @escaping @MainActor @Sendable (WKContentRuleList?, Error?) -> Void) {}
    open func removeContentRuleList(forIdentifier identifier: String!, completionHandler: @escaping @MainActor @Sendable (Error?) -> Void) {}
    open func compileContentRuleList(forIdentifier identifier: String!, encodedContentRuleList: String!) async throws -> WKContentRuleList? { nil }
}
@MainActor @preconcurrency open class WKUserContentController: NSObject {
    public override init() {}
    open var userScripts: [WKUserScript] { [] }
    open func addUserScript(_ userScript: WKUserScript) {}
    open func removeAllUserScripts() {}
    open func add(_ scriptMessageHandler: WKScriptMessageHandler, name: String) {}
    open func removeScriptMessageHandler(forName name: String) {}
    open func removeAllScriptMessageHandlers() {}
    open func add(_ contentRuleList: WKContentRuleList) {}
    open func remove(_ contentRuleList: WKContentRuleList) {}
    open func removeAllContentRuleLists() {}
}
@MainActor @preconcurrency open class WKWebsiteDataStore: NSObject {
    open class func `default`() -> WKWebsiteDataStore { WKWebsiteDataStore() }
    open class func nonPersistent() -> WKWebsiteDataStore { WKWebsiteDataStore() }
    open var isPersistent: Bool { true }
}
@MainActor @preconcurrency open class WKPreferences: NSObject {
    open var javaScriptCanOpenWindowsAutomatically: Bool = false
    open var isFraudulentWebsiteWarningEnabled: Bool = true
    open var isElementFullscreenEnabled: Bool = false
}
@MainActor @preconcurrency open class WKWebpagePreferences: NSObject {
    open var allowsContentJavaScript: Bool = true
}
@MainActor @preconcurrency open class WKWebViewConfiguration: NSObject, NSCopying {
    public override init() {}
    nonisolated open func copy(with zone: NSZone? = nil) -> Any { self }
    open var userContentController: WKUserContentController = WKUserContentController()
    open var websiteDataStore: WKWebsiteDataStore = WKWebsiteDataStore()
    open var preferences: WKPreferences = WKPreferences()
    open var defaultWebpagePreferences: WKWebpagePreferences! = WKWebpagePreferences()
    open var suppressesIncrementalRendering: Bool = false
    open var applicationNameForUserAgent: String? = nil
    open var limitsNavigationsToAppBoundDomains: Bool = false
}

@MainActor @preconcurrency
public protocol WKScriptMessageHandler: NSObjectProtocol {
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage)
}

/// All methods are `@optional` in Objective-C; modelled with default implementations.
@MainActor @preconcurrency
public protocol WKNavigationDelegate: NSObjectProtocol {
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void)
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy
    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse, decisionHandler: @escaping @MainActor @Sendable (WKNavigationResponsePolicy) -> Void)
    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!)
    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!)
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!)
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error)
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error)
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView)
}
extension WKNavigationDelegate {
    public func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {}
    public func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy { .allow }
    public func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse, decisionHandler: @escaping @MainActor @Sendable (WKNavigationResponsePolicy) -> Void) {}
    public func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {}
    public func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {}
    public func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {}
    public func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {}
    public func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {}
    public func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {}
}
@MainActor @preconcurrency public protocol WKUIDelegate: NSObjectProtocol {}

@MainActor @preconcurrency
open class WKWebView: NSView {
    public init(frame: CGRect, configuration: WKWebViewConfiguration) { super.init(frame: frame) }
    public required init?(coder: NSCoder) { super.init(frame: .zero) }
    open var configuration: WKWebViewConfiguration { WKWebViewConfiguration() }
    weak open var navigationDelegate: WKNavigationDelegate?
    weak open var uiDelegate: WKUIDelegate?
    open var url: URL? { nil }
    open var title: String? { nil }
    open var isLoading: Bool { false }
    open var estimatedProgress: Double { 0 }
    open var allowsMagnification: Bool = false
    open var allowsBackForwardNavigationGestures: Bool = false
    open var customUserAgent: String? = nil
    open var underPageBackgroundColor: NSColor! = nil
    open var isInspectable: Bool = false
    @discardableResult open func load(_ request: URLRequest) -> WKNavigation? { nil }
    @discardableResult open func loadFileURL(_ URL: URL, allowingReadAccessTo readAccessURL: URL) -> WKNavigation? { nil }
    @discardableResult open func loadHTMLString(_ string: String, baseURL: URL?) -> WKNavigation? { nil }
    @discardableResult open func reload() -> WKNavigation? { nil }
    open func stopLoading() {}
    open func evaluateJavaScript(_ javaScriptString: String, completionHandler: (@MainActor @Sendable (Any?, Error?) -> Void)? = nil) {}
    open func evaluateJavaScript(_ javaScriptString: String) async throws -> Any { 0 }
    open func callAsyncJavaScript(_ functionBody: String, arguments: [String: Any] = [:], in frame: WKFrameInfo?, contentWorld: WKContentWorld) async throws -> Any? { nil }
}
@MainActor @preconcurrency open class WKContentWorld: NSObject {
    open class var page: WKContentWorld { WKContentWorld() }
    open class var defaultClient: WKContentWorld { WKContentWorld() }
}
