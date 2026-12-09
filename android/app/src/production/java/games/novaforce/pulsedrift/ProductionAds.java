package games.novaforce.pulsedrift;

import android.app.Activity;
import android.content.Context;
import android.content.SharedPreferences;
import android.os.SystemClock;
import android.view.Gravity;
import android.view.View;
import android.widget.Button;
import android.widget.FrameLayout;

import com.google.android.gms.ads.AdError;
import com.google.android.gms.ads.AdListener;
import com.google.android.gms.ads.AdRequest;
import com.google.android.gms.ads.AdSize;
import com.google.android.gms.ads.AdView;
import com.google.android.gms.ads.FullScreenContentCallback;
import com.google.android.gms.ads.LoadAdError;
import com.google.android.gms.ads.MobileAds;
import com.google.android.gms.ads.interstitial.InterstitialAd;
import com.google.android.gms.ads.interstitial.InterstitialAdLoadCallback;
import com.google.android.ump.ConsentForm;
import com.google.android.ump.ConsentInformation;
import com.google.android.ump.ConsentRequestParameters;
import com.google.android.ump.UserMessagingPlatform;

/** Native-only ads: no scores, credentials, or game events are sent to Google. */
final class ProductionAds {
    private final Activity activity;
    private final FrameLayout slot;
    private final Button privacy;
    private final SharedPreferences limits;
    private final ConsentInformation consent;
    private PremiumEntitlement premium = PremiumEntitlement.UNKNOWN;
    private AdScreen screen = AdScreen.OTHER;
    private boolean foreground;
    private boolean destroyed;
    private boolean requestedConsent;
    private boolean resolved;
    private boolean openingForm;
    private boolean initializing;
    private boolean initialized;
    private boolean loading;
    private boolean showing;
    private int generation;
    private long lastInterstitial = -1L;
    private long loadRetryAt;
    private long loadedAt;
    private AdView banner;
    private boolean bannerReady;
    private InterstitialAd interstitial;
    private ConsentForm initialForm;

    ProductionAds(Activity activity, FrameLayout slot, Button privacy) {
        this.activity = activity;
        this.slot = slot;
        this.privacy = privacy;
        limits = activity.getSharedPreferences("pulse_ad_limits", Context.MODE_PRIVATE);
        consent = UserMessagingPlatform.getConsentInformation(activity);
        privacy.setOnClickListener(view -> showPrivacyChoices());
        slot.addOnLayoutChangeListener((view, l, t, r, b, ol, ot, or, ob) -> {
            if (r - l != or - ol) refresh();
        });
    }

    private void requestConsent() {
        requestedConsent = true;
        consent.requestConsentInfoUpdate(activity, new ConsentRequestParameters.Builder().build(), () -> {
            if (destroyed) return;
            switch (consent.getConsentStatus()) {
                case ConsentInformation.ConsentStatus.NOT_REQUIRED:
                case ConsentInformation.ConsentStatus.OBTAINED:
                    finishConsent();
                    break;
                case ConsentInformation.ConsentStatus.REQUIRED:
                    // Load separately so it never appears over active gameplay if the network is slow.
                    UserMessagingPlatform.loadConsentForm(activity, form -> {
                        if (!destroyed) {
                            initialForm = form;
                            refresh();
                        }
                    }, error -> { if (!destroyed) refresh(); });
                    break;
                default:
                    refresh(); // Unknown, unavailable or offline: play normally, no ads.
            }
        }, error -> { if (!destroyed) refresh(); });
    }

    private void finishConsent() {
        resolved = consent.canRequestAds();
        refresh();
    }

    private void showPrivacyChoices() {
        if (!foreground || screen != AdScreen.MENU || openingForm
                || consent.getPrivacyOptionsRequirementStatus() !=
                ConsentInformation.PrivacyOptionsRequirementStatus.REQUIRED) return;
        openingForm = true;
        resolved = false;
        invalidateAds();
        refresh();
        UserMessagingPlatform.showPrivacyOptionsForm(activity, error -> {
            if (destroyed) return;
            openingForm = false;
            // On failure, stay ads-off for this run rather than falling back to cached consent.
            if (error == null) finishConsent();
            else refresh();
        });
    }

    private boolean mayLoad() {
        return premium.adsAllowed() && !destroyed && foreground && resolved && !openingForm && !showing && consent.canRequestAds();
    }

    void setPremium(PremiumEntitlement next) {
        if (destroyed || next == premium) return;
        // Destroy slots and discard preloads immediately. Older async results are ignored.
        if (!next.adsAllowed()) invalidateAds();
        premium = next;
        refresh();
    }

    void setScreen(AdScreen next) {
        if (destroyed) return;
        AdScreen previous = screen;
        screen = next;
        if (!next.bannerAllowed()) slot.setVisibility(View.GONE);
        if (AdScreen.resultTransition(previous, next)) showInterstitial();
        refresh();
    }

    void setForeground(boolean active) {
        foreground = active;
        refresh();
    }

    private void refresh() {
        if (destroyed) return;
        boolean safeMenu = foreground && screen == AdScreen.MENU && !openingForm && !showing;
        if (safeMenu && !requestedConsent) requestConsent();
        if (safeMenu && initialForm != null) {
            ConsentForm form = initialForm;
            initialForm = null;
            openingForm = true;
            form.show(activity, error -> {
                if (destroyed) return;
                openingForm = false;
                if (error == null) finishConsent();
                else refresh();
            });
            return;
        }
        privacy.setVisibility(safeMenu && consent.getPrivacyOptionsRequirementStatus()
                == ConsentInformation.PrivacyOptionsRequirementStatus.REQUIRED ? View.VISIBLE : View.GONE);
        boolean safeSlot = mayLoad() && screen.bannerAllowed();
        slot.setVisibility(safeSlot && bannerReady ? View.VISIBLE : View.GONE);
        if (banner != null) {
            if (safeSlot) banner.resume();
            else banner.pause();
        }
        if (!safeSlot) return;
        if (!initialized && !initializing) {
            initializing = true;
            MobileAds.initialize(activity, status -> activity.runOnUiThread(() -> {
                if (destroyed) return;
                initialized = true;
                initializing = false;
                refresh();
            }));
        }
        if (!initialized) return;
        if (banner == null && activity.getResources().getConfiguration().screenWidthDp >= 320) loadBanner();
        preloadInterstitial();
    }

    private void loadBanner() {
        int ticket = generation;
        AdView ad = new AdView(activity);
        banner = ad;
        ad.setAdSize(AdSize.BANNER);
        ad.setAdUnitId(BuildConfig.BANNER_UNIT_ID);
        ad.setAdListener(new AdListener() {
            @Override public void onAdLoaded() {
                if (destroyed || ticket != generation || ad != banner) return;
                bannerReady = true;
                slot.setVisibility(mayLoad() && screen.bannerAllowed() ? View.VISIBLE : View.GONE);
            }
            @Override public void onAdFailedToLoad(LoadAdError error) {
                if (destroyed || ticket != generation || ad != banner) return;
                bannerReady = false;
                slot.setVisibility(View.GONE); // No empty footer; SDK can retry on an enabled unit.
            }
        });
        slot.addView(ad, new FrameLayout.LayoutParams(-2, -2, Gravity.CENTER));
        ad.loadAd(new AdRequest.Builder().build()); // UMP supplies applicable privacy signals.
    }

    private void preloadInterstitial() {
        long now = SystemClock.elapsedRealtime();
        if (interstitial != null && now - loadedAt >= 3_000_000L) interstitial = null;
        if (interstitial != null || loading || now < loadRetryAt) return;
        loading = true;
        int ticket = generation;
        InterstitialAd.load(activity, BuildConfig.INTERSTITIAL_UNIT_ID, new AdRequest.Builder().build(),
                new InterstitialAdLoadCallback() {
                    @Override public void onAdLoaded(InterstitialAd ad) {
                        if (destroyed || ticket != generation) return;
                        loading = false;
                        interstitial = ad;
                        loadedAt = SystemClock.elapsedRealtime();
                        // Never auto-show after an asynchronous load; only a fresh break may show it.
                    }
                    @Override public void onAdFailedToLoad(LoadAdError error) {
                        if (destroyed || ticket != generation) return;
                        loading = false;
                        loadRetryAt = SystemClock.elapsedRealtime() + 30_000L;
                    }
                });
    }

    private void showInterstitial() {
        long now = SystemClock.elapsedRealtime();
        long wallClock = System.currentTimeMillis();
        if (!mayLoad() || !screen.bannerAllowed() || interstitial == null
                || now - loadedAt >= 3_000_000L
                || !AdScreen.cooldownElapsed(now, lastInterstitial)
                || !AdScreen.cooldownElapsed(wallClock, limits.getLong("last_interstitial_at", -1L))) return;
        InterstitialAd ad = interstitial;
        interstitial = null;
        // Reserve before showing, conservatively count failures, and preserve the cap after app restart.
        lastInterstitial = now;
        limits.edit().putLong("last_interstitial_at", wallClock).apply();
        showing = true;
        slot.setVisibility(View.GONE);
        ad.setFullScreenContentCallback(new FullScreenContentCallback() {
            @Override public void onAdDismissedFullScreenContent() { ended(); }
            @Override public void onAdFailedToShowFullScreenContent(AdError error) { ended(); }
            private void ended() {
                showing = false;
                refresh();
            }
        });
        ad.show(activity);
    }

    private void invalidateAds() {
        generation++;
        interstitial = null;
        loading = false;
        loadRetryAt = 0L;
        if (banner != null) {
            slot.removeView(banner);
            banner.destroy();
            banner = null;
        }
        bannerReady = false;
        slot.setVisibility(View.GONE);
    }

    void destroy() {
        destroyed = true;
        initialForm = null;
        invalidateAds();
    }
}
