import AppKit
import SwiftUI
import WebKit
import HarborCore
import HarborSDK

/// An HTML/CSS/JS widget rendered in a locked-down `WKWebView` (Übersicht-style,
/// independent implementation).
///
/// Security model:
/// - The entry page is loaded from the extension folder with read access to that folder only.
/// - Navigation away from the folder is cancelled (web links open in the browser).
/// - Network loads are blocked by a content rule list unless the manifest declares
///   (and the user granted) `network` for those hosts.
/// - The page talks to Harbor only through `window.harbor` (postMessage bridge).
@MainActor
final class WebExtension: HarborExtension {
    let manifest: ExtensionManifest
    let folder: URL
    let entryURL: URL
    private(set) var context: ExtensionContext?
    private var ruleList: WKContentRuleList?

    init(manifest: ExtensionManifest, folder: URL) throws {
        guard let url = ExtensionPaths.entryURL(folder: folder, entry: manifest.entry),
              FileManager.default.fileExists(atPath: url.path) else {
            throw ExtensionRegistryError.invalidExtension("page \"\(manifest.entry ?? "")\" not found in the extension folder")
        }
        self.manifest = manifest
        self.folder = folder
        self.entryURL = url
    }

    func activate(context: ExtensionContext) async throws {
        self.context = context
        let hosts = ExtensionPolicy.allowedHosts(manifest: manifest, granted: context.grantedPermissions)
        if let hosts { ruleList = await Self.compileRules(id: manifest.id, allowedHosts: hosts) }
    }

    func deactivate() { context = nil; ruleList = nil }

    func makeWidgetView(kind: String, context: WidgetContext) -> AnyView? {
        guard manifest.widget(kind: kind) != nil, let ctx = self.context else { return nil }
        let config = ExtensionPolicy.resolvedConfiguration(manifest: manifest, settings: ctx.settings, instance: context.instance.configuration)
        let storage = (ctx.storage as? FileKeyValueStore).map { store in
            Dictionary(uniqueKeysWithValues: store.allKeys.compactMap { k in store.value(forKey: k).map { (k, $0) } })
        } ?? [:]
        return AnyView(WebWidgetView(entryURL: entryURL, folder: folder, kind: kind, size: context.size, configuration: config,
                                     storage: storage, ruleList: ruleList, extensionContext: ctx))
    }

    /// Blocks all http(s)/ws(s) loads except the allowed hosts.
    static func compileRules(id: String, allowedHosts: [String]) async -> WKContentRuleList? {
        var rules: [[String: Any]] = [["trigger": ["url-filter": "^(https?|wss?)://"], "action": ["type": "block"]]]
        for host in allowedHosts {
            let wildcard = host.hasPrefix("*.")
            let bare = wildcard ? String(host.dropFirst(2)) : host
            let escaped = NSRegularExpression.escapedPattern(for: bare)
            let pattern = wildcard ? "^(https?|wss?)://([^/]*\\.)?\(escaped)([:/]|$)" : "^(https?|wss?)://\(escaped)([:/]|$)"
            rules.append(["trigger": ["url-filter": pattern], "action": ["type": "ignore-previous-rules"]])
        }
        guard let data = try? JSONSerialization.data(withJSONObject: rules), let json = String(data: data, encoding: .utf8) else { return nil }
        return await withCheckedContinuation { continuation in
            WKContentRuleListStore.default().compileContentRuleList(forIdentifier: "harbor.ext." + id, encodedContentRuleList: json) { list, _ in
                continuation.resume(returning: list)
            }
        }
    }
}

/// SwiftUI wrapper that turns bridge messages into widget phase and badge.
struct WebWidgetView: View {
    let entryURL: URL
    let folder: URL
    let kind: String
    let size: WidgetSize
    let configuration: [String: JSONValue]
    let storage: [String: JSONValue]
    let ruleList: WKContentRuleList?
    let extensionContext: ExtensionContext

    @Environment(\.harborWidget) private var render
    @State private var phase: WidgetPhase = .loading
    @State private var badge: String?

    var body: some View {
        WebWidgetRepresentable(entryURL: entryURL, folder: folder, info: bridgeInfo, ruleList: ruleList) { message in
            handle(message)
        }
        .widgetPhase(phase)
        .widgetBadge(badge)
        .widgetContentMarginsDisabled()
    }

    private var bridgeInfo: [String: JSONValue] {
        [
            "kind": .string(kind),
            "size": .string(size.rawValue),
            "tone": .string(render.tone.rawValue),
            "accent": .string(render.accent.hexString),
            "width": .number(render.metrics.width),
            "height": .number(render.metrics.height),
            "padding": .number(render.metrics.padding),
            "cornerRadius": .number(render.metrics.cornerRadius),
            "config": .object(configuration),
            "storage": .object(storage),
            "isEditing": .bool(render.isEditing),
        ]
    }

    private func handle(_ message: WebBridgeMessage) {
        switch message {
        case .setBadge(let value, let bundleID):
            if let bundleID { extensionContext.setBadge(value, forAppBundleID: bundleID) } else { badge = value }
        case .setProgress(let value, let bundleID):
            extensionContext.setProgress(value, forAppBundleID: bundleID)
        case .openURL(let s):
            if let url = URL(string: s) { extensionContext.open(url) }
        case .log(let m):
            extensionContext.logger.info(m, category: "web")
        case .phase(let p):
            switch p {
            case .ready: phase = .ready
            case .loading: phase = .loading
            case .empty(let m): phase = .empty(m)
            case .error(let m): phase = .error(m)
            }
        case .store(let key, let value):
            extensionContext.storage.set(value, forKey: key)
        }
    }
}

struct WebWidgetRepresentable: NSViewRepresentable {
    let entryURL: URL
    let folder: URL
    let info: [String: JSONValue]
    let ruleList: WKContentRuleList?
    let onMessage: (WebBridgeMessage) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(folder: folder, onMessage: onMessage) }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let controller = WKUserContentController()
        controller.add(WeakScriptMessageHandler(context.coordinator), name: "harbor")
        controller.addUserScript(WKUserScript(source: Self.bridgeScript(info: info), injectionTime: .atDocumentStart, forMainFrameOnly: true))
        if let ruleList { controller.add(ruleList) }
        config.userContentController = controller

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.setValue(false, forKey: "drawsBackground")   // transparent: the host draws the widget background
        webView.allowsMagnification = false
        webView.allowsBackForwardNavigationGestures = false
        context.coordinator.lastInfo = info
        webView.loadFileURL(entryURL, allowingReadAccessTo: folder)
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        context.coordinator.onMessage = onMessage
        guard context.coordinator.lastInfo != info else { return }
        context.coordinator.lastInfo = info
        webView.evaluateJavaScript("window.harbor && window.harbor._update(\(Self.json(info)));", completionHandler: nil)
    }

    static func dismantleNSView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "harbor")
        webView.stopLoading()
    }

    static func json(_ value: [String: JSONValue]) -> String {
        guard let data = try? JSONEncoder().encode(value), let s = String(data: data, encoding: .utf8) else { return "{}" }
        return s
    }

    /// `window.harbor` API for web widgets (documented in Docs/EXTENSIONS.md).
    static func bridgeScript(info: [String: JSONValue]) -> String {
        """
        (function () {
          const post = (m) => {
            if (m.type === 'phase') { window.__harborPhaseUsed = true; }
            try { window.webkit.messageHandlers.harbor.postMessage(m); } catch (e) {}
          };
          const listeners = [];
          const init = \(json(info));
          const applyData = (i) => {
            const d = document.documentElement;
            if (!d) return;
            d.dataset.size = i.size; d.dataset.tone = i.tone; d.dataset.kind = i.kind;
            d.style.setProperty('--harbor-accent', i.accent);
            d.style.setProperty('--harbor-padding', i.padding + 'px');
          };
          window.harbor = Object.assign({}, init, {
            setBadge(value, bundleID) { post({ type: 'setBadge', value: value == null ? null : String(value), bundleID: bundleID || null }); },
            setProgress(value, bundleID) { post({ type: 'setProgress', value: value, bundleID: bundleID }); },
            openURL(url) { post({ type: 'openURL', url: String(url) }); },
            log(message) { post({ type: 'log', message: String(message) }); },
            ready() { post({ type: 'phase', value: 'ready' }); },
            loading() { post({ type: 'phase', value: 'loading' }); },
            empty(message) { post({ type: 'phase', value: 'empty', message: message || '' }); },
            error(message) { post({ type: 'phase', value: 'error', message: message || '' }); },
            store: {
              get(key) { return window.harbor.storage[key]; },
              set(key, value) { window.harbor.storage[key] = value; post({ type: 'store', key: key, value: value === undefined ? null : value }); }
            },
            onUpdate(fn) { listeners.push(fn); },
            _update(info) { Object.assign(window.harbor, info); applyData(info); listeners.forEach((f) => { try { f(info); } catch (e) {} }); }
          });
          document.addEventListener('DOMContentLoaded', () => applyData(init));
        })();
        """
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        let folder: URL
        var onMessage: (WebBridgeMessage) -> Void
        var lastInfo: [String: JSONValue] = [:]

        init(folder: URL, onMessage: @escaping (WebBridgeMessage) -> Void) {
            self.folder = folder
            self.onMessage = onMessage
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let parsed = WebBridgeMessage.parse(message.body) else { return }
            DispatchQueue.main.async { self.onMessage(parsed) }
        }

        // The async form avoids closure-attribute mismatches (@MainActor @Sendable
        // decision handlers) between SDK versions; WebKit bridges it to the
        // completion-handler requirement.
        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
            guard let url = navigationAction.request.url else { return .cancel }
            if url.isFileURL, ExtensionPaths.isInside(url, folder: folder) { return .allow }
            if url.absoluteString == "about:blank" { return .allow }
            if navigationAction.navigationType == .linkActivated, let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http" {
                // Plain links open in the user's browser through the bridge.
                let message = WebBridgeMessage.openURL(url.absoluteString)
                DispatchQueue.main.async { self.onMessage(message) }
            }
            return .cancel
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            DispatchQueue.main.async { self.onMessage(.phase(.error(error.localizedDescription))) }
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            DispatchQueue.main.async { self.onMessage(.phase(.error(error.localizedDescription))) }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            // Pages that don't use the phase API are ready once loaded.
            webView.evaluateJavaScript("window.__harborPhaseUsed === true") { result, _ in
                if (result as? Bool) != true { DispatchQueue.main.async { self.onMessage(.phase(.ready)) } }
            }
        }
    }
}

/// Breaks the retain cycle WKUserContentController creates with its handlers.
final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?
    init(_ target: WKScriptMessageHandler) { self.target = target }
    func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(c, didReceive: message)
    }
}
