import AppTrackingTransparency
import GoogleMobileAds
import UIKit
import UserMessagingPlatform

/// All placement and privacy decisions are native and scoped to the current screen.
@MainActor
final class AdsService: NSObject, BannerViewDelegate, FullScreenContentDelegate {
    enum Surface: String { case menu, debrief, active }

    weak var host: UIViewController?
    var chrome: ((UIView?, Bool) -> Void)?
    private(set) var surface: Surface = .active
    private var privacyStarted = false
    private var privacyBusy = false
    private var privacyResolved = false
    private var initialFormFinished = false
    private var subscriptionAllowsAds = false
    private var trackingChoiceResolved = false
    private var adsReady = false
    private var initializing = false
    private var banner: BannerView?
    private var bannerLoaded = false
    private var interstitial: InterstitialAd?
    private var fullscreen: InterstitialAd?
    private var loadingInterstitial = false
    private var generation = 0
    private var menuTransition = false
    private var wasInSession = false
    private var interstitialShownInSession = false
    private let cooldown: TimeInterval = 180
    private let cooldownKey = "pulse-drift-last-interstitial"
    private let bannerID = Bundle.main.object(forInfoDictionaryKey: "PulseDriftAdMobBannerUnitID") as? String ?? ""
    private let interstitialID = Bundle.main.object(forInfoDictionaryKey: "PulseDriftAdMobInterstitialUnitID") as? String ?? ""

    override init() {
        super.init()
        NotificationCenter.default.addObserver(self, selector: #selector(screenReady),
            name: UIApplication.didBecomeActiveNotification, object: nil)
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    func setSubscriptionAllowsAds(_ enabled: Bool) {
        guard enabled != subscriptionAllowsAds else { return }
        subscriptionAllowsAds = enabled
        if !enabled {
            // In-flight SDK callbacks may arrive later; do not reuse any of them.
            generation += 1
            interstitial = nil
            loadingInterstitial = false
            resetBanner()
        }
        updateChrome()
        screenReady()
    }

    func enter(_ current: Surface) {
        guard current != surface else { return }
        let old = surface
        surface = current
        if current == .active && (old == .menu || old == .debrief) {
            wasInSession = true
            interstitialShownInSession = false
        }
        if current == .menu {
            menuTransition = wasInSession && (old == .active || old == .debrief)
            wasInSession = false
        } else {
            menuTransition = false
        }
        if current == .active {
            resetBanner()
            // screenReady() deliberately returns for flight/pause. Publish the
            // removal here so UIKit releases the mounted banner and its inset.
            updateChrome()
        }
        screenReady()
        if (current == .debrief && old == .active && wasInSession) || menuTransition {
            presentInterstitialIfReady()
        }
        menuTransition = false
    }

    // A provisional document is not a menu or result. Keep the session marker so
    // a return between the two bundled pages is still one eligible transition.
    func pageChanging(enteringCarrier: Bool) {
        if enteringCarrier {
            wasInSession = true
            interstitialShownInSession = false
        }
        surface = .active
        menuTransition = false
        resetBanner()
        updateChrome()
    }

    @objc func screenReady() {
        guard surface != .active, let host, host.viewIfLoaded?.window != nil,
              UIApplication.shared.applicationState == .active else { return }
        if !privacyStarted && host.presentedViewController == nil {
            privacyStarted = true
            privacyBusy = true
            ConsentInformation.shared.requestConsentInfoUpdate(with: RequestParameters()) { [weak self] error in
                DispatchQueue.main.async {
                    guard let self else { return }
                    if error != nil {
                        self.finishPrivacyFlow(success: false)
                    } else {
                        self.privacyBusy = false
                        self.advancePrivacyWhenSafe()
                    }
                }
            }
        } else if privacyStarted && !privacyBusy && !initialFormFinished {
            advancePrivacyWhenSafe()
        } else if initialFormFinished && !privacyBusy {
            completeTrackingChoiceWhenSafe()
        }
        updateChrome()
        startSDKIfAllowed()
        refreshPlacements()
    }

    private func advancePrivacyWhenSafe() {
        guard !privacyBusy, !initialFormFinished, surface != .active, let host,
              UIApplication.shared.applicationState == .active, host.presentedViewController == nil else { return }
        privacyBusy = true
        ConsentForm.loadAndPresentIfRequired(from: host) { [weak self] error in
            DispatchQueue.main.async { self?.finishPrivacyFlow(success: error == nil) }
        }
    }

    private func finishPrivacyFlow(success: Bool) {
        privacyResolved = success
        initialFormFinished = true
        privacyBusy = false
        completeTrackingChoiceWhenSafe()
        updateChrome()
    }

    private func completeTrackingChoiceWhenSafe() {
        guard !privacyBusy, !trackingChoiceResolved, privacyResolved, ConsentInformation.shared.canRequestAds,
              let host, host.viewIfLoaded?.window != nil, host.presentedViewController == nil,
              UIApplication.shared.applicationState == .active, surface != .active else { return }
        if ATTrackingManager.trackingAuthorizationStatus == .notDetermined {
            privacyBusy = true
            ATTrackingManager.requestTrackingAuthorization { [weak self] _ in
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.privacyBusy = false
                    self.trackingChoiceResolved = true
                    self.screenReady()
                }
            }
        } else { trackingChoiceResolved = true }
        startSDKIfAllowed()
    }

    private func startSDKIfAllowed() {
        guard subscriptionAllowsAds, trackingChoiceResolved, privacyResolved, !privacyBusy,
              ConsentInformation.shared.canRequestAds, !initializing, !adsReady else { return }
        initializing = true
        MobileAds.shared.requestConfiguration.setPublisherFirstPartyIDEnabled(false)
        // Keep fullscreen ad playback from taking over the game's audio session.
        MobileAds.shared.audioVideoManager.isAudioSessionApplicationManaged = true
        MobileAds.shared.start(completionHandler: { [weak self] _ in
            DispatchQueue.main.async {
                guard let self else { return }
                self.initializing = false
                self.adsReady = true
                self.refreshPlacements()
            }
        })
    }

    func openPrivacyChoices() {
        guard !privacyBusy, surface != .active, let host, host.presentedViewController == nil,
              ConsentInformation.shared.privacyOptionsRequirementStatus == .required else { return }
        privacyBusy = true
        generation += 1
        interstitial = nil
        loadingInterstitial = false
        resetBanner()
        updateChrome()
        ConsentForm.presentPrivacyOptionsForm(from: host) { [weak self] error in
            DispatchQueue.main.async {
                guard let self else { return }
                self.privacyBusy = false
                self.privacyResolved = error == nil
                self.screenReady()
            }
        }
    }

    private var allowed: Bool {
        subscriptionAllowsAds && adsReady && !privacyBusy && privacyResolved && ConsentInformation.shared.canRequestAds
    }

    private func request() -> Request {
        let request = Request()
        if ATTrackingManager.trackingAuthorizationStatus != .authorized {
            let extras = Extras()
            extras.additionalParameters = ["npa": "1"]
            request.register(extras)
        }
        return request
    }

    private func refreshPlacements() {
        guard allowed, surface != .active, fullscreen == nil, let host,
              UIApplication.shared.applicationState == .active else { return }
        if banner == nil {
            let view = BannerView(adSize: AdSizeBanner)
            view.adUnitID = bannerID
            view.rootViewController = host
            view.delegate = self
            banner = view
            view.load(request())
        }
        if interstitial == nil && !loadingInterstitial {
            loadingInterstitial = true
            let requestGeneration = generation
            InterstitialAd.load(with: interstitialID, request: request()) { [weak self] ad, _ in
                DispatchQueue.main.async {
                    guard let self, self.generation == requestGeneration else { return }
                    self.loadingInterstitial = false
                    guard self.allowed else { return }
                    self.interstitial = ad
                }
            }
        }
    }

    private func resetBanner() {
        banner?.delegate = nil
        banner = nil
        bannerLoaded = false
    }

    func bannerViewDidReceiveAd(_ bannerView: BannerView) {
        guard bannerView === banner else { return }
        bannerLoaded = true
        updateChrome()
    }

    func bannerView(_ bannerView: BannerView, didFailToReceiveAdWithError error: Error) {
        guard bannerView === banner else { return }
        bannerLoaded = false
        updateChrome()
    }

    private func updateChrome() {
        let safe = surface != .active && fullscreen == nil
        let options = safe && initialFormFinished && !privacyBusy &&
            ConsentInformation.shared.privacyOptionsRequirementStatus == .required
        chrome?(safe && allowed && bannerLoaded ? banner : nil, options)
    }

    private func presentInterstitialIfReady() {
        guard allowed, surface != .active, !interstitialShownInSession, fullscreen == nil,
              let ad = interstitial, let host, host.viewIfLoaded?.window != nil,
              host.presentedViewController == nil, UIApplication.shared.applicationState == .active else { return }
        let now = Date().timeIntervalSince1970
        guard now - UserDefaults.standard.double(forKey: cooldownKey) >= cooldown else { return }
        do { try ad.canPresent(from: host) } catch { interstitial = nil; return }
        // Reserve before presentation; a relaunch or second transition cannot double-show.
        UserDefaults.standard.set(now, forKey: cooldownKey)
        interstitialShownInSession = true
        interstitial = nil
        fullscreen = ad
        ad.fullScreenContentDelegate = self
        updateChrome()
        ad.present(from: host)
    }

    func adDidDismissFullScreenContent(_ ad: FullScreenPresentingAd) {
        fullscreen = nil
        screenReady()
    }

    func ad(_ ad: FullScreenPresentingAd, didFailToPresentFullScreenContentWithError error: Error) {
        fullscreen = nil
        screenReady()
    }
}
