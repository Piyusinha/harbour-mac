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
///   (and the user granted) `network` for those hosts. If the list can't be compiled the
///   extension doesn't start (fail closed). WebRTC is removed from the page (it would
///   bypass the rule list).
/// - The page talks to Harbor only through `window.harbor` (postMessage bridge); messages
///   from subframes are ignored, and messages are size-capped and rate-limited.
@MainActor
final class WebExtension: HarborExtension, MonitoredExtension {
    let manifest: ExtensionManifest
    let folder: URL
    let entryURL: URL
    private(set) var context: ExtensionContext?
    private var ruleList: WKContentRuleList?
    /// Console messages and content-process crashes go here (set by the registry).
    var monitor: ExtensionMonitor?
    /// Per widget instance: where host events (`harbor.onTap` / `harbor.onDrop`) are delivered.
    /// One small object per instance ever shown; dropped on deactivate.
    private var eventSinks: [UUID: WebEventSink] = [:]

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
        if let hosts {
            // Fail closed: without a rule list the page could reach any host.
            guard let list = await Self.compileRules(id: manifest.id, allowedHosts: hosts) else {
                throw ExtensionRegistryError.loadFailed("Couldn't set up network blocking for this page")
            }
            ruleList = list
        }
    }

    func deactivate() { context = nil; ruleList = nil; eventSinks.removeAll() }

    // MARK: Taps and drops → harbor.onTap / harbor.onDrop

    /// Keyboard/VoiceOver activation of the tile (mouse clicks reach the page directly).
    func handleTap(kind: String, context: InteractionContext) {
        eventSinks[context.itemID]?.send(.tap)
    }

    /// Delivered only when the manifest declares `"onDrop": true` (`acceptsDrop` default).
    func handleDrop(urls: [URL], kind: String, context: InteractionContext) -> Bool {
        let paths = urls.filter(\.isFileURL).map(\.path)
        guard !paths.isEmpty, let sink = eventSinks[context.itemID], sink.isAttached else { return false }
        sink.send(.drop(paths: paths))
        return true
    }

    func makeWidgetView(kind: String, context: WidgetContext) -> AnyView? {
        guard manifest.widget(kind: kind) != nil, let ctx = self.context else { return nil }
        let config = ExtensionPolicy.resolvedConfiguration(manifest: manifest, settings: ctx.settings, instance: context.instance.configuration)
        let storage = (ctx.storage as? FileKeyValueStore).map { store in
            Dictionary(uniqueKeysWithValues: store.allKeys.compactMap { k in store.value(forKey: k).map { (k, $0) } })
        } ?? [:]
        let sink = eventSinks[context.instanceID] ?? WebEventSink()
        eventSinks[context.instanceID] = sink
        return AnyView(WebWidgetView(entryURL: entryURL, folder: folder, kind: kind, size: context.size, configuration: config,
                                     storage: storage, ruleList: ruleList, extensionContext: ctx, monitor: monitor,
                                     events: sink, takesFileDrops: manifest.acceptsDrops))
    }

    /// Blocks all http(s)/ws(s) loads except the allowed hosts (`WebContentRules`, tested).
    /// nil if a host is invalid or WebKit rejects the list.
    static func compileRules(id: String, allowedHosts: [String]) async -> WKContentRuleList? {
        guard let json = WebContentRules.json(allowedHosts: allowedHosts) else { return nil }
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
    let monitor: ExtensionMonitor?
    var events: WebEventSink? = nil
    var takesFileDrops = false

    @Environment(\.harborWidget) private var render
    @State private var phase: WidgetPhase = .loading
    @State private var badge: String?
    /// `harbor.openURL` budget, so a page can't flood the browser with tabs.
    @State private var openURLBudget = TokenBucket(capacity: 3, perSecond: WebBridgeLimits.openURLsPerMinute / 60)

    var body: some View {
        WebWidgetRepresentable(entryURL: entryURL, folder: folder, info: bridgeInfo, ruleList: ruleList,
                               events: events, takesFileDrops: takesFileDrops, onMessage: { message in
            handle(message)
        }, onProcessTerminated: {
            // WebKit's content process died (crash, memory, hang). It counts towards
            // "Stopped responding 3×"; the coordinator reloads the page.
            phase = .error("The page stopped responding")
            monitor?.failure(.webContentTerminated, "The web content process was terminated")
        })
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
        case .setStatus(let status, let bundleID):
            extensionContext.setStatus(status, forAppBundleID: bundleID)
        case .openURL(let s):
            guard openURLBudget.take() else {
                monitor?.log(.warning, source: .console, "harbor.openURL ignored: too many requests")
                return
            }
            if let url = URL(string: s) { extensionContext.open(url) }
        case .log(let m):
            extensionContext.logger.info(m, category: "web")
        case .console(let level, let m):
            monitor?.log(level, source: .console, m)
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
    var events: WebEventSink? = nil
    /// The manifest declares `"onDrop": true`: the dock handles file drops (→ `harbor.onDrop`),
    /// so the web view must not take them itself.
    var takesFileDrops = false
    let onMessage: (WebBridgeMessage) -> Void
    var onProcessTerminated: () -> Void = {}

    func makeCoordinator() -> Coordinator { Coordinator(folder: folder, onMessage: onMessage) }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let controller = WKUserContentController()
        controller.add(WeakScriptMessageHandler(context.coordinator), name: "harbor")
        controller.addUserScript(WKUserScript(source: Self.bridgeScript(info: info), injectionTime: .atDocumentStart, forMainFrameOnly: true))
        controller.addUserScript(WKUserScript(source: Self.subframeScript, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        if let ruleList { controller.add(ruleList) }
        config.userContentController = controller

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.setValue(false, forKey: "drawsBackground")   // transparent: the host draws the widget background
        webView.allowsMagnification = false
        webView.allowsBackForwardNavigationGestures = false
        context.coordinator.lastInfo = info
        context.coordinator.onProcessTerminated = onProcessTerminated
        if takesFileDrops { webView.unregisterDraggedTypes() }
        events?.webView = webView
        webView.loadFileURL(entryURL, allowingReadAccessTo: folder)
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        events?.webView = webView
        context.coordinator.onMessage = onMessage
        context.coordinator.onProcessTerminated = onProcessTerminated
        guard context.coordinator.lastInfo != info else { return }
        context.coordinator.lastInfo = info
        webView.evaluateJavaScript("window.harbor && window.harbor._update(\(Self.json(info)));", completionHandler: nil)
    }

    static func dismantleNSView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "harbor")
        webView.stopLoading()
    }

    /// Same WebRTC removal for subframes (same-folder iframes).
    static let subframeScript = """
    ['RTCPeerConnection', 'webkitRTCPeerConnection', 'RTCDataChannel'].forEach(function (k) {
      try { Object.defineProperty(window, k, { value: undefined, writable: false, configurable: false }); } catch (e) {}
    });
    """

    /// Encodes values for the bridge script. JSON is a valid JS expression, so no
    /// untrusted text is ever evaluated as code.
    static func json(_ value: [String: JSONValue]) -> String {
        guard let data = try? JSONEncoder().encode(value), let s = String(data: data, encoding: .utf8) else { return "{}" }
        return s
    }

    /// `window.harbor` API for web widgets (documented in Docs/EXTENSIONS.md).
    static func bridgeScript(info: [String: JSONValue]) -> String {
        """
        (function () {
          // WebRTC would let the page reach any host, bypassing the network rule list.
          ['RTCPeerConnection', 'webkitRTCPeerConnection', 'RTCDataChannel'].forEach((k) => {
            try { Object.defineProperty(window, k, { value: undefined, writable: false, configurable: false }); } catch (e) {}
          });
          const post = (m) => {
            if (m.type === 'phase') { window.__harborPhaseUsed = true; }
            try { window.webkit.messageHandlers.harbor.postMessage(m); } catch (e) {}
          };
          const listeners = [];
          const tapListeners = [], dropListeners = [];
          // console.* / uncaught errors → the developer log panel (at most 100 lines a second).
          const fmt = (a) => {
            if (typeof a === 'string') return a;
            if (a instanceof Error) return a.stack || String(a);
            try { return JSON.stringify(a); } catch (e) { return String(a); }
          };
          let budget = 100, budgetStart = Date.now();
          const forward = (level, args) => {
            const now = Date.now();
            if (now - budgetStart > 1000) { budget = 100; budgetStart = now; }
            if (budget <= 0) return;
            budget -= 1;
            try { post({ type: 'console', level: level, message: Array.prototype.map.call(args, fmt).join(' ') }); } catch (e) {}
          };
          ['log', 'info', 'warn', 'error', 'debug'].forEach((m) => {
            const original = (console[m] || console.log || function () {}).bind(console);
            console[m] = function () { forward(m, arguments); original.apply(null, arguments); };
          });
          window.addEventListener('error', (e) => {
            const where = e.filename ? ' (' + String(e.filename).split('/').pop() + ':' + e.lineno + ')' : '';
            forward('error', [(e.message || 'Script error') + where]);
          });
          window.addEventListener('unhandledrejection', (e) => forward('error', ['Unhandled promise rejection: ' + fmt(e.reason)]));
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
            setStatus(status, bundleID) {
              const value = (status == null) ? null : (typeof status === 'object' ? status : String(status));
              post({ type: 'setStatus', value: value, bundleID: bundleID == null ? null : String(bundleID) });
            },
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
            // Taps: a click anywhere on the page, or Return/VoiceOver on the tile (sent by Harbor).
            onTap(fn) { if (typeof fn === 'function') tapListeners.push(fn); },
            // Drops: {paths, names} of files dropped on the tile (manifest "actions": {"onDrop": true}).
            onDrop(fn) { if (typeof fn === 'function') dropListeners.push(fn); },
            _event(e) {
              const list = e && e.type === 'tap' ? tapListeners : (e && e.type === 'drop' ? dropListeners : []);
              list.forEach((f) => { try { f(e); } catch (err) { forward('error', [err]); } });
            },
            _update(info) { Object.assign(window.harbor, info); applyData(info); listeners.forEach((f) => { try { f(info); } catch (e) {} }); }
          });
          document.addEventListener('DOMContentLoaded', () => applyData(init));
          document.addEventListener('click', (ev) => {
            if (ev.defaultPrevented || !tapListeners.length) return;
            window.harbor._event({ type: 'tap', source: 'click', x: ev.clientX, y: ev.clientY });
          });
        })();
        """
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        let folder: URL
        var onMessage: (WebBridgeMessage) -> Void
        var onProcessTerminated: () -> Void = {}
        var lastInfo: [String: JSONValue] = [:]
        /// Bridge messages per second (burst 200); excess is dropped.
        private var budget = TokenBucket(capacity: 200, perSecond: WebBridgeLimits.messagesPerSecond)

        init(folder: URL, onMessage: @escaping (WebBridgeMessage) -> Void) {
            self.folder = folder
            self.onMessage = onMessage
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            // Only the extension's own top-level page may talk to Harbor.
            guard message.frameInfo.isMainFrame, budget.take(),
                  let parsed = WebBridgeMessage.parse(message.body) else { return }
            DispatchQueue.main.async { self.onMessage(parsed) }
        }

        // The async form avoids closure-attribute mismatches (@MainActor @Sendable
        // decision handlers) between SDK versions; WebKit bridges it to the
        // completion-handler requirement.
        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
            guard let url = navigationAction.request.url else { return .cancel }
            // Files inside the extension folder only (symlinks resolved, so a link can't escape).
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

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            DispatchQueue.main.async {
                self.onProcessTerminated()
                // Try again; if it keeps dying the registry turns the extension off,
                // which replaces this view.
                webView.reload()
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            // Pages that don't use the phase API are ready once loaded.
            webView.evaluateJavaScript("window.__harborPhaseUsed === true") { result, _ in
                if (result as? Bool) != true { DispatchQueue.main.async { self.onMessage(.phase(.ready)) } }
            }
        }
    }
}

/// Delivers host events (`WebBridgeEvent`) to one widget instance's page. The payload is
/// JSON, a valid JS expression, so no untrusted text is evaluated as code.
@MainActor
final class WebEventSink {
    weak var webView: WKWebView?
    var isAttached: Bool { webView != nil }

    func send(_ event: WebBridgeEvent) {
        webView?.evaluateJavaScript("window.harbor && window.harbor._event(\(WebWidgetRepresentable.json(event.payload)));", completionHandler: nil)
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
