package games.novaforce.pulsedrift;

import android.annotation.SuppressLint;
import android.app.Activity;
import android.content.res.AssetFileDescriptor;
import android.graphics.Color;
import android.media.AudioAttributes;
import android.media.AudioFocusRequest;
import android.media.AudioManager;
import android.media.MediaPlayer;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.view.Gravity;
import android.view.View;
import android.widget.Button;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.webkit.WebResourceRequest;
import android.webkit.WebResourceResponse;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.window.OnBackInvokedCallback;
import android.window.OnBackInvokedDispatcher;

import androidx.webkit.WebMessageCompat;
import androidx.webkit.WebViewAssetLoader;
import androidx.webkit.WebViewCompat;
import androidx.webkit.WebViewFeature;

import org.json.JSONException;
import org.json.JSONObject;

import java.io.ByteArrayInputStream;
import java.io.FilterInputStream;
import java.io.IOException;
import java.io.InputStream;
import java.util.Collections;
import java.util.HashMap;
import java.util.Locale;
import java.util.Map;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/** Production-only host; game assets remain isolated from the native ad SDK. */
public final class ProductionActivity extends Activity {
    private static final String HOST = "appassets.androidplatform.net";
    private static final String ORIGIN = "https://" + HOST;
    private static final String GAME_PREFIX = "/game/";
    private static final String MENU_PAGE = "/game/index.html";
    private static final String CARRIER_PAGE = "/game/carrier-strike/realistic.html";
    private static final String PRIVACY_PAGE = "/game/privacy.html";
    private static final String AD_BRIDGE = "NovaForceAndroidAdScreen";
    private static final String AUDIO_BRIDGE = "NovaForceAndroidAudio";
    private static final String MUSIC_FILE = "carrier-strike/audio/music-action.mp3";
    private static final Pattern ASSET_PATH = Pattern.compile(
            "/game/(?:[A-Za-z0-9_-]+/)*[A-Za-z0-9_.-]+\\.(?:html|js|css|svg|jpg|jpeg|png|webp|mp3|ogg|wav|mp4|webm)(?:\\z)");
    private static final Pattern RANGE = Pattern.compile("bytes=([0-9]{0,19})-([0-9]{0,19})");
    private static final String HTML_CSP = "default-src 'self'; script-src 'self' 'unsafe-inline'; "
            + "style-src 'self' 'unsafe-inline'; img-src 'self' data: blob:; "
            + "media-src 'self' blob:; connect-src 'self'; object-src 'none'; frame-src 'none'; "
            + "frame-ancestors 'none'; form-action 'none'; base-uri 'none'";
    private static final int BACKGROUND = Color.rgb(7, 11, 25);

    private WebView webView;
    private ProductionAds ads;
    private PremiumBilling billing;
    private PremiumCard premiumCard;
    private String adPagePath;
    private OnBackInvokedCallback backCallback;
    private AudioManager audioManager;
    private AudioFocusRequest focusRequest;
    private boolean hasFocus;
    private boolean focusInterrupted;
    private boolean foreground;
    private boolean musicRequested;
    private boolean bridgeInstalled;
    private boolean musicBroken;
    private boolean musicReady;
    private float musicLevel;
    private MediaPlayer music;

    @Override
    @SuppressLint("SetJavaScriptEnabled")
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        getWindow().setStatusBarColor(BACKGROUND);
        getWindow().setNavigationBarColor(BACKGROUND);
        audioManager = getSystemService(AudioManager.class);
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            focusRequest = new AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
                    .setAudioAttributes(gameAudioAttributes())
                    .setWillPauseWhenDucked(true)
                    .setOnAudioFocusChangeListener(focusListener)
                    .build();
        }
        WebViewAssetLoader assetLoader = new WebViewAssetLoader.Builder()
                .setDomain(HOST)
                .addPathHandler(GAME_PREFIX, new WebViewAssetLoader.AssetsPathHandler(this))
                .build();
        webView = new WebView(this);
        webView.setBackgroundColor(BACKGROUND);
        WebSettings settings = webView.getSettings();
        settings.setJavaScriptEnabled(true);
        settings.setDomStorageEnabled(true);
        settings.setAllowFileAccess(false);
        settings.setAllowContentAccess(false);
        settings.setAllowFileAccessFromFileURLs(false);
        settings.setAllowUniversalAccessFromFileURLs(false);
        settings.setMixedContentMode(WebSettings.MIXED_CONTENT_NEVER_ALLOW);
        settings.setMediaPlaybackRequiresUserGesture(true);
        settings.setJavaScriptCanOpenWindowsAutomatically(false);
        settings.setSupportMultipleWindows(false);

        webView.setWebViewClient(new WebViewClient() {
            @Override
            public WebResourceResponse shouldInterceptRequest(WebView view, WebResourceRequest request) {
                Uri uri = request.getUrl();
                if (!allowedAsset(uri) || !("GET".equals(request.getMethod()) || "HEAD".equals(request.getMethod()))) {
                    return response(403, "Forbidden", Collections.emptyMap());
                }
                String path = uri.getEncodedPath();
                if (request.isForMainFrame() && !isPagePath(path)) {
                    return response(403, "Forbidden", Collections.emptyMap());
                }
                if (path.endsWith(".mp4")) {
                    String range = findHeader(request.getRequestHeaders(), "Range");
                    if (range != null) {
                        WebResourceResponse partial = videoRange(path.substring(GAME_PREFIX.length()), range,
                                "HEAD".equals(request.getMethod()));
                        if (partial != null) return partial;
                    }
                }
                WebResourceResponse local = assetLoader.shouldInterceptRequest(uri);
                if (local == null || local.getData() == null) {
                    return response(404, "Not Found", Collections.emptyMap());
                }
                if (path.endsWith(".html")) {
                    Map<String, String> headers = new HashMap<>();
                    if (local.getResponseHeaders() != null) headers.putAll(local.getResponseHeaders());
                    headers.put("Content-Security-Policy", HTML_CSP);
                    headers.put("X-Content-Type-Options", "nosniff");
                    headers.put("Referrer-Policy", "no-referrer");
                    local.setResponseHeaders(headers);
                }
                if ("HEAD".equals(request.getMethod())) {
                    try { local.getData().close(); } catch (IOException ignored) {}
                    local.setData(new ByteArrayInputStream(new byte[0]));
                }
                return local;
            }

            @Override
            public boolean shouldOverrideUrlLoading(WebView view, WebResourceRequest request) {
                // Only the three packaged documents can become a top-level page. No external
                // window, bookmark, intent URL, redirect or embedded remote document can acquire a bridge.
                return !request.isForMainFrame() || !allowedPage(request.getUrl());
            }

            @Override
            public void onPageStarted(WebView view, String url, android.graphics.Bitmap favicon) {
                Uri opening = Uri.parse(url);
                adPagePath = allowedPage(opening) ? opening.getEncodedPath() : null;
                setAdScreen(AdScreen.OTHER);
                // Level 2 runs the shared Web Audio path; do not overlap the Level 1 native bed.
                if (!isAudioPage(Uri.parse(url))) suspendMusic();
            }

            @Override
            public void onPageFinished(WebView view, String url) {
                if (!allowedPage(Uri.parse(url))) return;
                sendVisibility(foreground);
                view.evaluateJavascript("window.dispatchEvent(new Event('novaforce-ad-screen-sync'))", null);
                if (isAudioPage(Uri.parse(url))) resumeMusicIfNeeded();
            }
        });

        if (WebViewFeature.isFeatureSupported(WebViewFeature.WEB_MESSAGE_LISTENER)) {
            bridgeInstalled = true;
            WebViewCompat.addWebMessageListener(webView, AD_BRIDGE, Collections.singleton(ORIGIN),
                    (view, message, sourceOrigin, isMainFrame, replyProxy) -> {
                        if (view != webView || !isMainFrame || !isLocalOrigin(sourceOrigin)
                                || view.getUrl() == null || message.getType() != WebMessageCompat.TYPE_STRING) return;
                        Uri current = Uri.parse(view.getUrl());
                        if (adPagePath == null || !allowedPage(current)
                                || !adPagePath.equals(current.getEncodedPath())) return;
                        setAdScreen(AdScreen.decode(adPagePath, message.getData()));
                    });
            WebViewCompat.addWebMessageListener(webView, AUDIO_BRIDGE, Collections.singleton(ORIGIN),
                    (view, message, sourceOrigin, isMainFrame, replyProxy) -> {
                        if (view != webView || !isMainFrame || !isLocalOrigin(sourceOrigin)
                                || !foreground || view.getUrl() == null
                                || !isAudioPage(Uri.parse(view.getUrl()))
                                || message.getType() != WebMessageCompat.TYPE_STRING) return;
                        receiveMusicMessage(message.getData());
                    });
        }
        LinearLayout layout = new LinearLayout(this);
        layout.setBackgroundColor(BACKGROUND);
        layout.setOrientation(LinearLayout.VERTICAL);
        layout.addView(webView, new LinearLayout.LayoutParams(-1, 0, 1f));
        Button privacy = new Button(this);
        privacy.setText("tr".equals(deviceGameLanguage()) ? "Gizlilik seçenekleri" : "Privacy choices");
        privacy.setVisibility(View.GONE);
        LinearLayout.LayoutParams privacyParams = new LinearLayout.LayoutParams(-2, -2);
        privacyParams.gravity = Gravity.CENTER_HORIZONTAL;
        layout.addView(privacy, privacyParams);
        Button premium = new Button(this);
        premium.setAllCaps(false);
        premium.setTextColor(Color.rgb(255, 223, 164));
        premium.setVisibility(View.GONE);
        LinearLayout.LayoutParams premiumParams = new LinearLayout.LayoutParams(-2, -2);
        premiumParams.gravity = Gravity.CENTER_HORIZONTAL;
        layout.addView(premium, premiumParams);
        FrameLayout bannerSlot = new FrameLayout(this);
        bannerSlot.setVisibility(View.GONE);
        layout.addView(bannerSlot, new LinearLayout.LayoutParams(-1, -2));
        ads = new ProductionAds(this, bannerSlot, privacy);
        billing = new PremiumBilling(this, (membership, price, canBuy, notice) -> {
            ads.setPremium(membership);
            premiumCard.update(membership, price, canBuy, notice);
        });
        premiumCard = new PremiumCard(this, premium, "tr".equals(deviceGameLanguage()),
                () -> webView.loadUrl(ORIGIN + PRIVACY_PAGE), billing);
        setContentView(layout);
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            backCallback = () -> { if (!navigateBack()) finish(); };
            getOnBackInvokedDispatcher().registerOnBackInvokedCallback(OnBackInvokedDispatcher.PRIORITY_DEFAULT,
                    backCallback);
        }
        webView.loadUrl(ORIGIN + MENU_PAGE + "?lang=" + deviceGameLanguage());
    }

    private void setAdScreen(AdScreen screen) {
        ads.setScreen(screen);
        premiumCard.setMenu(screen == AdScreen.MENU);
    }

    private String deviceGameLanguage() {
        Locale locale = getResources().getConfiguration().getLocales().get(0);
        return locale != null && "tr".equalsIgnoreCase(locale.getLanguage()) ? "tr" : "en";
    }

    private static boolean isLocalOrigin(Uri uri) {
        return uri != null && "https".equals(uri.getScheme()) && HOST.equals(uri.getHost())
                && uri.getUserInfo() == null && (uri.getPort() == -1 || uri.getPort() == 443);
    }

    private static boolean allowedAsset(Uri uri) {
        if (!isLocalOrigin(uri)) return false;
        String path = uri.getEncodedPath();
        return path != null && !path.contains("..") && ASSET_PATH.matcher(path).matches();
    }

    private static boolean allowedPage(Uri uri) {
        return isLocalOrigin(uri) && isPagePath(uri.getEncodedPath());
    }

    private static boolean isPagePath(String path) {
        return MENU_PAGE.equals(path) || CARRIER_PAGE.equals(path) || PRIVACY_PAGE.equals(path);
    }

    private static boolean isAudioPage(Uri uri) {
        return allowedPage(uri) && MENU_PAGE.equals(uri.getEncodedPath());
    }

    private static String findHeader(Map<String, String> headers, String name) {
        if (headers == null) return null;
        for (Map.Entry<String, String> header : headers.entrySet()) {
            if (name.equalsIgnoreCase(header.getKey())) return header.getValue();
        }
        return null;
    }

    private static WebResourceResponse response(int status, String reason, Map<String, String> headers) {
        return new WebResourceResponse("text/plain", "UTF-8", status, reason,
                headers, new ByteArrayInputStream(new byte[0]));
    }

    private WebResourceResponse videoRange(String asset, String header, boolean headOnly) {
        AssetFileDescriptor descriptor = null;
        try {
            descriptor = getAssets().openFd(asset);
            long full = descriptor.getLength();
            if (full <= 0) return null;
            Map<String, String> headers = new HashMap<>();
            headers.put("Accept-Ranges", "bytes");
            Matcher matcher = RANGE.matcher(header.trim());
            if (!matcher.matches() || (matcher.group(1).isEmpty() && matcher.group(2).isEmpty())) {
                headers.put("Content-Range", "bytes */" + full);
                return response(416, "Range Not Satisfiable", headers);
            }
            long start;
            long end;
            if (matcher.group(1).isEmpty()) {
                long suffix = Long.parseLong(matcher.group(2));
                start = suffix == 0 ? full : full - Math.min(full, suffix);
                end = full - 1;
            } else {
                start = Long.parseLong(matcher.group(1));
                end = matcher.group(2).isEmpty() ? full - 1 : Math.min(full - 1, Long.parseLong(matcher.group(2)));
            }
            if (start >= full || start > end) {
                headers.put("Content-Range", "bytes */" + full);
                return response(416, "Range Not Satisfiable", headers);
            }
            long count = end - start + 1;
            headers.put("Content-Length", Long.toString(count));
            headers.put("Content-Range", "bytes " + start + "-" + end + "/" + full);
            if (headOnly) {
                return new WebResourceResponse("video/mp4", null, 206, "Partial Content",
                        headers, new ByteArrayInputStream(new byte[0]));
            }
            InputStream stream = descriptor.createInputStream();
            descriptor = null; // AutoCloseInputStream owns the descriptor now.
            try {
                for (long left = start; left > 0;) {
                    long skipped = stream.skip(left);
                    if (skipped == 0) {
                        if (stream.read() == -1) throw new IOException("Invalid video offset.");
                        skipped = 1;
                    }
                    left -= skipped;
                }
                return new WebResourceResponse("video/mp4", null, 206, "Partial Content",
                        headers, new LimitedStream(stream, count));
            } catch (IOException exception) {
                stream.close();
                return null;
            }
        } catch (IOException | NumberFormatException ignored) {
            return null; // Full local asset response; never fall through to a real network request.
        } finally {
            if (descriptor != null) {
                try { descriptor.close(); } catch (IOException ignored) {}
            }
        }
    }

    private static final class LimitedStream extends FilterInputStream {
        private long remaining;
        LimitedStream(InputStream source, long count) {
            super(source);
            remaining = count;
        }
        @Override public int read() throws IOException {
            if (remaining == 0) return -1;
            int read = in.read();
            if (read >= 0) remaining--;
            return read;
        }
        @Override public int read(byte[] bytes, int offset, int count) throws IOException {
            if (count == 0) return 0;
            if (remaining == 0) return -1;
            int read = in.read(bytes, offset, (int) Math.min(count, remaining));
            if (read > 0) remaining -= read;
            return read;
        }
        @Override public long skip(long count) throws IOException {
            long skipped = in.skip(Math.min(Math.max(count, 0), remaining));
            remaining -= skipped;
            return skipped;
        }
        @Override public int available() throws IOException {
            return (int) Math.min(in.available(), remaining);
        }
    }

    private void receiveMusicMessage(String raw) {
        if (raw == null || raw.length() > 100) return;
        try {
            JSONObject payload = new JSONObject(raw);
            if (payload.length() != 2) return;
            Object level = payload.opt("level");
            Object action = payload.opt("action");
            if (!(level instanceof Number) || !("start".equals(action) || "level".equals(action))) return;
            double requested = ((Number) level).doubleValue();
            if (!Double.isFinite(requested)) return;
            musicLevel = (float) Math.max(0, Math.min(1, requested));
            if ("start".equals(action)) musicRequested = true;
            if (music != null && musicReady) music.setVolume(musicLevel, musicLevel);
            if (musicLevel <= 0) suspendMusic();
            else resumeMusicIfNeeded();
        } catch (JSONException | IllegalStateException ignored) {
            // Ignore malformed or obsolete messages; only bundled gameplay sends this message.
        }
    }

    private static AudioAttributes gameAudioAttributes() {
        return new AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_GAME)
                .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC).build();
    }

    private void prepareMusic() {
        if (music != null || musicBroken) return;
        MediaPlayer player = new MediaPlayer();
        try (AssetFileDescriptor track = getAssets().openFd(MUSIC_FILE)) {
            player.setAudioAttributes(gameAudioAttributes());
            player.setDataSource(track);
            player.setLooping(true);
            player.setVolume(musicLevel, musicLevel);
            player.setOnErrorListener((failed, what, extra) -> {
                if (failed == music) {
                    musicBroken = true;
                    releaseMusic();
                }
                return true;
            });
            player.setOnPreparedListener(prepared -> {
                if (prepared == music) {
                    musicReady = true;
                    prepared.setVolume(musicLevel, musicLevel);
                    resumeMusicIfNeeded();
                }
            });
            music = player;
            player.prepareAsync();
        } catch (IOException | RuntimeException ignored) {
            musicBroken = true;
            if (music == player) releaseMusic();
            else player.release();
        }
    }

    private final AudioManager.OnAudioFocusChangeListener focusListener = change -> {
        if (!hasFocus) return;
        if (change == AudioManager.AUDIOFOCUS_GAIN) {
            focusInterrupted = false;
            resumeMusicIfNeeded();
        } else {
            focusInterrupted = true;
            pausePlayer();
            if (change == AudioManager.AUDIOFOCUS_LOSS) {
                musicRequested = false;
                abandonFocus();
            }
        }
    };

    @SuppressWarnings("deprecation")
    private boolean acquireFocus() {
        if (hasFocus) return !focusInterrupted;
        if (audioManager == null) return false;
        int result;
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && focusRequest != null) {
            result = audioManager.requestAudioFocus(focusRequest);
        } else {
            result = audioManager.requestAudioFocus(focusListener, AudioManager.STREAM_MUSIC, AudioManager.AUDIOFOCUS_GAIN);
        }
        hasFocus = result == AudioManager.AUDIOFOCUS_REQUEST_GRANTED;
        focusInterrupted = !hasFocus;
        return hasFocus;
    }

    @SuppressWarnings("deprecation")
    private void abandonFocus() {
        if (!hasFocus || audioManager == null) return;
        hasFocus = false;
        focusInterrupted = false;
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && focusRequest != null) {
            audioManager.abandonAudioFocusRequest(focusRequest);
        } else {
            audioManager.abandonAudioFocus(focusListener);
        }
    }

    private void resumeMusicIfNeeded() {
        if (!foreground || !musicRequested || musicLevel <= 0 || webView == null
                || webView.getUrl() == null || !isAudioPage(Uri.parse(webView.getUrl()))) return;
        prepareMusic();
        if (music == null || !musicReady || !acquireFocus()) return;
        try {
            if (!music.isPlaying()) music.start();
        } catch (IllegalStateException ignored) {
            releaseMusic();
        }
    }

    private void pausePlayer() {
        try { if (music != null && musicReady && music.isPlaying()) music.pause(); }
        catch (IllegalStateException ignored) {}
    }

    private void suspendMusic() {
        pausePlayer();
        abandonFocus();
    }

    private void releaseMusic() {
        suspendMusic();
        if (music != null) {
            music.release();
            music = null;
            musicReady = false;
        }
    }

    private void sendVisibility(boolean active) {
        if (webView != null) {
            webView.evaluateJavascript("window.dispatchEvent(new CustomEvent('novaforce-visibility',"
                    + "{detail:{active:" + active + "}}))", null);
        }
    }

    @Override protected void onPause() {
        foreground = false;
        if (ads != null) ads.setForeground(false);
        if (billing != null) billing.setForeground(false);
        sendVisibility(false);
        suspendMusic();
        if (webView != null) webView.onPause();
        super.onPause();
    }

    @Override protected void onResume() {
        super.onResume();
        foreground = true;
        if (billing != null) billing.setForeground(true);
        if (ads != null) ads.setForeground(true);
        if (webView != null) webView.onResume();
        sendVisibility(true);
        resumeMusicIfNeeded();
    }

    private boolean navigateBack() {
        if (webView == null || !webView.canGoBack()) return false;
        webView.goBack();
        return true;
    }

    @Override public void onBackPressed() {
        if (!navigateBack()) super.onBackPressed();
    }

    @Override protected void onDestroy() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU && backCallback != null) {
            getOnBackInvokedDispatcher().unregisterOnBackInvokedCallback(backCallback);
            backCallback = null;
        }
        foreground = false;
        releaseMusic();
        if (premiumCard != null) premiumCard.close();
        if (billing != null) billing.close();
        if (ads != null) ads.destroy();
        if (webView != null) {
            if (bridgeInstalled && WebViewFeature.isFeatureSupported(WebViewFeature.WEB_MESSAGE_LISTENER)) {
                WebViewCompat.removeWebMessageListener(webView, AUDIO_BRIDGE);
                WebViewCompat.removeWebMessageListener(webView, AD_BRIDGE);
            }
            webView.stopLoading();
            if (webView.getParent() instanceof android.view.ViewGroup) {
                ((android.view.ViewGroup) webView.getParent()).removeView(webView);
            }
            webView.destroy();
            webView = null;
        }
        super.onDestroy();
    }
}
