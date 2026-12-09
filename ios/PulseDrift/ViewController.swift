import UIKit
import WebKit
import AVFoundation
import SafariServices

/// Full-screen WKWebView host for the bundled HTML5 game.
final class ViewController: UIViewController, WKNavigationDelegate {
    private var gameDirectory: URL?
    private var webView: WKWebView!
    private let ads = AdsService()
    private let premium = PremiumStore()
    private let premiumCard = PremiumCard(frame: .zero)
    private let adChrome = UIStackView()
    private let privacyChoices = UIButton(type: .system)
    private var gameplayBottom: NSLayoutConstraint!
    private var placementBottom: NSLayoutConstraint!
    private weak var currentBanner: UIView?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 7/255, green: 11/255, blue: 25/255, alpha: 1)

        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        // Allow the muted menu video to autoplay; retain the audio gesture requirement.
        config.mediaTypesRequiringUserActionForPlayback = .audio
        if let entry = Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "Game") {
            let controller = config.userContentController
            controller.add(AdsBridge(gameDirectory: entry.deletingLastPathComponent(), service: ads),
                           name: AdsBridge.name)
            controller.addUserScript(WKUserScript(source: AdsBridge.script,
                                                  injectionTime: .atDocumentStart, forMainFrameOnly: true))
            controller.add(GameMusicHandler(gameDirectory: entry.deletingLastPathComponent()), name: "gameMusic")
            controller.addScriptMessageHandler(BundledAudioHandler(gameDirectory: entry.deletingLastPathComponent()),
                                               contentWorld: .page, name: "bundledAudio")
            controller.addUserScript(WKUserScript(source: BundledAudioHandler.script,
                                                  injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }

        webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = self
        webView.backgroundColor = UIColor(red: 7/255, green: 11/255, blue: 25/255, alpha: 1)
        webView.isOpaque = false
        webView.scrollView.bounces = false
        webView.scrollView.isScrollEnabled = false
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(webView)
        adChrome.axis = .vertical
        adChrome.alignment = .center
        adChrome.translatesAutoresizingMaskIntoConstraints = false
        adChrome.isHidden = true
        adChrome.backgroundColor = view.backgroundColor
        view.addSubview(adChrome)
        let language = Locale.preferredLanguages.first ?? "en"
        privacyChoices.setTitle(language.hasPrefix("tr") ? "Gizlilik Seçenekleri" : "Privacy Choices", for: .normal)
        privacyChoices.tintColor = .white
        privacyChoices.addTarget(self, action: #selector(openPrivacyChoices), for: .touchUpInside)
        adChrome.addArrangedSubview(privacyChoices)
        privacyChoices.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        privacyChoices.isHidden = true
        premiumCard.isHidden = true
        adChrome.insertArrangedSubview(premiumCard, at: 0)
        NSLayoutConstraint.activate([
            premiumCard.widthAnchor.constraint(lessThanOrEqualToConstant: 520),
            premiumCard.widthAnchor.constraint(lessThanOrEqualTo: adChrome.widthAnchor, constant: -12)
        ])
        let preferredWidth = premiumCard.widthAnchor.constraint(equalTo: adChrome.widthAnchor, constant: -12)
        preferredWidth.priority = .defaultHigh
        preferredWidth.isActive = true
        premiumCard.onBuy = { [weak self] in Task { await self?.premium.purchase() } }
        premiumCard.onRestore = { [weak self] in Task { await self?.premium.restore() } }
        premiumCard.onTerms = { [weak self] in
            guard let url = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/") else { return }
            self?.present(SFSafariViewController(url: url), animated: true)
        }
        premiumCard.onPrivacy = { [weak self] in
            self?.showPremiumPrivacy()
        }
        gameplayBottom = webView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        placementBottom = webView.bottomAnchor.constraint(equalTo: adChrome.topAnchor)
        NSLayoutConstraint.activate([
            adChrome.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
            adChrome.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            adChrome.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            webView.topAnchor.constraint(equalTo: view.topAnchor),
            gameplayBottom,
            webView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])

        ads.host = self
        ads.chrome = { [weak self] banner, showOptions in self?.updateAdChrome(banner, showOptions: showOptions) }
        premium.onChange = { [weak self] in
            guard let self else { return }
            self.premiumCard.render(self.premium)
            self.ads.setSubscriptionAllowsAds(self.premium.storesAllowAds)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(refreshPremium),
            name: UIApplication.didBecomeActiveNotification, object: nil)
        premium.start()

        if let url = Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "Game") {
            gameDirectory = url.deletingLastPathComponent().standardizedFileURL.resolvingSymlinksInPath()
            webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        ads.screenReady()
    }

    private func showPremiumPrivacy() {
        guard let directory = gameDirectory else { return }
        let policy = UIViewController()
        let language = Locale.preferredLanguages.first ?? "en"
        policy.title = language.hasPrefix("tr") ? "Gizlilik Politikası" : "Privacy Policy"
        let reader = WKWebView()
        policy.view = reader
        policy.navigationItem.rightBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .done, target: self, action: #selector(closePremiumPrivacy))
        present(UINavigationController(rootViewController: policy), animated: true)
        reader.loadFileURL(directory.appendingPathComponent("privacy.html"), allowingReadAccessTo: directory)
    }

    @objc private func closePremiumPrivacy() { dismiss(animated: true) }

    @objc private func refreshPremium() { premium.refresh() }

    @objc private func openPrivacyChoices() { ads.openPrivacyChoices() }

    private func updateAdChrome(_ banner: UIView?, showOptions: Bool) {
        if currentBanner !== banner {
            if let old = currentBanner {
                adChrome.removeArrangedSubview(old)
                old.removeFromSuperview()
            }
            if let banner { adChrome.addArrangedSubview(banner) }
            currentBanner = banner
        }
        privacyChoices.isHidden = !showOptions
        premiumCard.isHidden = ads.surface != .menu
        let visible = banner != nil || showOptions || !premiumCard.isHidden
        guard visible == adChrome.isHidden else { return }
        adChrome.isHidden = !visible
        if visible {
            gameplayBottom.isActive = false
            placementBottom.isActive = true
        } else {
            placementBottom.isActive = false
            gameplayBottom.isActive = true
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
        let allow = navigationAction.targetFrame != nil && isAllowedGameURL(navigationAction.request.url)
        if allow && navigationAction.targetFrame?.isMainFrame == true {
            ads.pageChanging(enteringCarrier: navigationAction.request.url?.path.hasSuffix("/carrier-strike/realistic.html") == true)
        }
        decisionHandler(allow ? .allow : .cancel)
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        decisionHandler(isAllowedGameURL(navigationResponse.response.url) ? .allow : .cancel)
    }

    #if DEBUG
    // A deterministic placeholder uses the same native mounting callback as a
    // filled banner. It never loads Google ads and is absent in Release.
    var bannerTestGameView: WKWebView { webView }
    var bannerTestSurface: AdsService.Surface { ads.surface }
    func mountBannerFixture(_ fixture: UIView) {
        precondition(ads.surface == .menu)
        ads.chrome?(fixture, false)
        view.layoutIfNeeded()
    }
    #endif

    override var prefersStatusBarHidden: Bool { true }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .allButUpsideDown }
}

// A single prepared player belongs to the web view, not either HTML document.
// Only user-initiated start and Carrier Strike recovery begin playback.
// Level and navigation changes do not seek or create a second player.
private final class GameMusicHandler: NSObject, WKScriptMessageHandler {
    private let menuPage: String
    private let carrierPage: String
    private var player: AVAudioPlayer?
    private var started = false
    private var interrupted = false

    init(gameDirectory: URL) {
        menuPage = gameDirectory.appendingPathComponent("index.html").standardizedFileURL.resolvingSymlinksInPath().path
        carrierPage = gameDirectory.appendingPathComponent("carrier-strike/realistic.html").standardizedFileURL.resolvingSymlinksInPath().path
        super.init()
        let file = gameDirectory.appendingPathComponent("carrier-strike/audio/music-action.mp3")
        do {
            let music = try AVAudioPlayer(contentsOf: file)
            music.numberOfLoops = -1
            music.volume = 0
            player = music
            let prepared = music.prepareToPlay()
            print("Pulse Drift music ready:", prepared, music.duration)
        } catch {
            print("Pulse Drift music unavailable:", error.localizedDescription)
        }
        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(willResignActive(_:)), name: UIApplication.willResignActiveNotification, object: nil)
        nc.addObserver(self, selector: #selector(didBecomeActive(_:)), name: UIApplication.didBecomeActiveNotification, object: nil)
        nc.addObserver(self, selector: #selector(audioInterrupted(_:)), name: AVAudioSession.interruptionNotification, object: nil)
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame,
              let origin = message.frameInfo.request.url, origin.isFileURL,
              let payload = message.body as? [String: Any],
              let action = payload["action"] as? String,
              let number = payload["level"] as? NSNumber,
              number.doubleValue.isFinite,
              let player = player else { return }
        let path = origin.standardizedFileURL.resolvingSymlinksInPath().path
        guard path == menuPage || path == carrierPage else { return }
        let isRecoveryStart = action == "recovery"
        let isRecoveryEnd = action == "recovery-end"
        guard action == "start" || action == "level" ||
              (path == carrierPage && (isRecoveryStart || isRecoveryEnd)) else { return }
        let level = Float(min(1, max(0, number.doubleValue)))
        if isRecoveryStart {
            // A phase transition reuses the prepared player, with one seek.
            player.setVolume(0, fadeDuration: 0)
            player.currentTime = 0
        }
        if player.isPlaying {
            player.setVolume(level, fadeDuration: isRecoveryEnd ? 0.32 : 0.12)
        } else {
            player.volume = level
        }
        if action == "start" || isRecoveryStart {
            started = true
            print("Game music start:", path == menuPage ? "menu" : "carrier", "action:", action, "level:", level, "position:", player.currentTime)
            resumeIfNeeded()
        }
    }

    private func resumeIfNeeded() {
        guard started, !interrupted, UIApplication.shared.applicationState == .active,
              let player = player, !player.isPlaying else { return }
        if !player.play() { print("Pulse Drift music playback failed") }
        else { print("Pulse Drift music playing:", player.volume, player.currentTime) }
    }

    @objc private func willResignActive(_ note: Notification) { player?.pause() }
    @objc private func didBecomeActive(_ note: Notification) { resumeIfNeeded() }

    @objc private func audioInterrupted(_ note: Notification) {
        guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
        if type == .began {
            interrupted = true
            player?.pause()
        } else {
            interrupted = false
            let rawOptions = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            if AVAudioSession.InterruptionOptions(rawValue: rawOptions).contains(.shouldResume) {
                resumeIfNeeded()
            }
        }
    }
}

// WKWebView's file:// fetch can reject local media even when the Web Audio
// context is running. Supply only approved bundled MP3 bytes, keeping
// decoding, filtering, mixing, and playback in the existing Web Audio graph.
private final class BundledAudioHandler: NSObject, WKScriptMessageHandlerWithReply {
    private let page: URL
    private let menuPage: URL
    private let audioDirectory: URL

    init(gameDirectory: URL) {
        let carrier = gameDirectory.appendingPathComponent("carrier-strike", isDirectory: true)
        menuPage = gameDirectory.appendingPathComponent("index.html").standardizedFileURL.resolvingSymlinksInPath()
        page = carrier.appendingPathComponent("realistic.html").standardizedFileURL.resolvingSymlinksInPath()
        audioDirectory = carrier.appendingPathComponent("audio", isDirectory: true).standardizedFileURL.resolvingSymlinksInPath()
        super.init()
    }

    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage,
                               replyHandler: @escaping (Any?, String?) -> Void) {
        guard message.frameInfo.isMainFrame,
              let origin = message.frameInfo.request.url, origin.isFileURL,
              let name = message.body as? String,
              name.range(of: #"^(?:[a-zA-Z0-9_-]+/)*[a-zA-Z0-9_-]+\.mp3$"#, options: .regularExpression) != nil else {
            replyHandler(nil, "Invalid bundled audio request")
            return
        }
        let resolvedOrigin = origin.standardizedFileURL.resolvingSymlinksInPath()
        guard resolvedOrigin == page || (resolvedOrigin == menuPage && name == "music-action.mp3") else {
            replyHandler(nil, "Invalid bundled audio origin")
            return
        }
        let file = audioDirectory.appendingPathComponent(name).standardizedFileURL.resolvingSymlinksInPath()
        guard file.path.hasPrefix(audioDirectory.path + "/"), file.pathExtension.lowercased() == "mp3" else {
            replyHandler(nil, "Invalid bundled audio path")
            return
        }
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let data = try Data(contentsOf: file)
                let encoded = data.base64EncodedString()
                DispatchQueue.main.async { replyHandler(encoded, nil) }
            } catch {
                DispatchQueue.main.async { replyHandler(nil, "Bundled audio read failed: \(name)") }
            }
        }
    }

    static let script = #"""
    (() => {
        if (location.protocol !== 'file:') return;
        const carrier = location.pathname.endsWith('/carrier-strike/realistic.html');
        const menu = location.pathname.endsWith('/Game/index.html');
        if (!carrier && !menu) return;
        const bridge = window.webkit?.messageHandlers?.bundledAudio;
        if (!bridge) return;
        const originalFetch = window.fetch.bind(window);
        const prefix = new URL(carrier ? 'audio/' : 'carrier-strike/audio/', location.href).href;
        const valid = /^(?:[a-zA-Z0-9_-]+\/)*[a-zA-Z0-9_-]+\.mp3$/;
        window.fetch = async (input, init) => {
            let name = '';
            if (init == null && (typeof input === 'string' || input instanceof URL)) {
                const raw = String(input);
                const relative = carrier ? 'audio/' : 'carrier-strike/audio/';
                if (raw.startsWith(relative)) name = raw.slice(relative.length);
                else if (raw.startsWith(prefix)) name = raw.slice(prefix.length);
            }
            if (!valid.test(name) || (menu && !carrier && name !== 'music-action.mp3')) return originalFetch(input, init);
            try {
                const encoded = await bridge.postMessage(name);
                const binary = atob(encoded), bytes = new Uint8Array(binary.length);
                for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
                if (!bytes.length) throw new Error('Empty bundled audio');
                console.debug('[audio] Bundle read:', name, bytes.length);
                return new Response(bytes, {headers: {'Content-Type': 'audio/mpeg'}});
            } catch (error) {
                console.warn('[audio] Bundle read failed:', name, error);
                return originalFetch(input, init);
            }
        };
    })();
    """#
}
