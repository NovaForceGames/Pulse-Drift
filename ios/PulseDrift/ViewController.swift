import UIKit
import WebKit

/// Full-screen WKWebView host for the bundled HTML5 game.
final class ViewController: UIViewController, WKNavigationDelegate {
    private var gameDirectory: URL?
    private var webView: WKWebView!
    private let adsBridge = AdsBridge()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 7/255, green: 11/255, blue: 25/255, alpha: 1)

        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = .all
        if let entry = Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "Game") {
            let controller = config.userContentController
            controller.addScriptMessageHandler(BundledRadioHandler(gameDirectory: entry.deletingLastPathComponent()),
                                               contentWorld: .page, name: "bundledRadio")
            controller.addUserScript(WKUserScript(source: BundledRadioHandler.script,
                                                  injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }
        // No real iOS rewarded-ad SDK is bundled yet. Do not inject the Android-style
        // JavaScript shim: the game then correctly shows its labeled FREE TEST CONTINUE.
        // Re-enable the bridge only when AdsService is backed by actual rewarded ads.

        webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = self
        webView.backgroundColor = UIColor(red: 7/255, green: 11/255, blue: 25/255, alpha: 1)
        webView.isOpaque = false
        webView.scrollView.bounces = false
        webView.scrollView.isScrollEnabled = false
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.translatesAutoresizingMaskIntoConstraints = false
        // Intentionally omit adsBridge.attach until the native ads SDK is integrated.
        view.addSubview(webView)
        NSLayoutConstraint.activate([
            webView.topAnchor.constraint(equalTo: view.topAnchor),
            webView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            webView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])

        if let url = Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "Game") {
            gameDirectory = url.deletingLastPathComponent().standardizedFileURL.resolvingSymlinksInPath()
            webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        }
    }

    // Keep navigation inside the bundled game, including its local privacy page.
    private func isAllowedGameURL(_ url: URL?) -> Bool {
        guard let url = url, url.isFileURL, let directory = gameDirectory else { return false }
        let resolved = url.standardizedFileURL.resolvingSymlinksInPath()
        return resolved.path.hasPrefix(directory.path + "/")
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        decisionHandler(navigationAction.targetFrame != nil && isAllowedGameURL(navigationAction.request.url) ? .allow : .cancel)
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        decisionHandler(isAllowedGameURL(navigationResponse.response.url) ? .allow : .cancel)
    }

    override var prefersStatusBarHidden: Bool { true }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .allButUpsideDown }
}

// WKWebView's file:// fetch can reject local media even when the Web Audio
// context is running. Supply only the bundled pilot/tower MP3 bytes, keeping
// decoding, filtering, mixing, and playback in the existing Web Audio graph.
private final class BundledRadioHandler: NSObject, WKScriptMessageHandlerWithReply {
    private let page: URL
    private let audioDirectory: URL

    init(gameDirectory: URL) {
        let carrier = gameDirectory.appendingPathComponent("carrier-strike", isDirectory: true)
        page = carrier.appendingPathComponent("realistic.html").standardizedFileURL.resolvingSymlinksInPath()
        audioDirectory = carrier.appendingPathComponent("audio", isDirectory: true).standardizedFileURL.resolvingSymlinksInPath()
        super.init()
    }

    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage,
                               replyHandler: @escaping (Any?, String?) -> Void) {
        guard message.frameInfo.isMainFrame,
              let origin = message.frameInfo.request.url, origin.isFileURL,
              origin.standardizedFileURL.resolvingSymlinksInPath() == page,
              let name = message.body as? String,
              name.range(of: #"^(pilot|tower)-[a-z0-9-]+\.mp3$"#, options: .regularExpression) != nil else {
            replyHandler(nil, "Invalid bundled radio request")
            return
        }
        let file = audioDirectory.appendingPathComponent(name).standardizedFileURL.resolvingSymlinksInPath()
        guard file.deletingLastPathComponent() == audioDirectory else {
            replyHandler(nil, "Invalid bundled radio path")
            return
        }
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let data = try Data(contentsOf: file)
                let encoded = data.base64EncodedString()
                DispatchQueue.main.async { replyHandler(encoded, nil) }
            } catch {
                DispatchQueue.main.async { replyHandler(nil, "Bundled radio read failed: \(name)") }
            }
        }
    }

    static let script = #"""
    (() => {
        if (location.protocol !== 'file:' || !location.pathname.endsWith('/carrier-strike/realistic.html')) return;
        const bridge = window.webkit?.messageHandlers?.bundledRadio;
        if (!bridge) return;
        const originalFetch = window.fetch.bind(window);
        window.fetch = async (input, init) => {
            const match = typeof input === 'string' && init == null && /^audio\/((?:pilot|tower)-[a-z0-9-]+\.mp3)$/.exec(input);
            if (!match) return originalFetch(input, init);
            try {
                const encoded = await bridge.postMessage(match[1]);
                const bytes = Uint8Array.from(atob(encoded), c => c.charCodeAt(0));
                if (!bytes.length) throw new Error('Empty bundled radio clip');
                console.debug('[radio] Bundle read:', match[1], bytes.length);
                return new Response(bytes, {headers: {'Content-Type': 'audio/mpeg'}});
            } catch (error) {
                console.warn('[radio] Bundle read failed:', match[1], error);
                return originalFetch(input, init);
            }
        };
    })();
    """#
}
