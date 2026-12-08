package games.novaforce.pulsedrift;

/** Fail-closed classification shared by the banner and interstitial gates. */
enum AdScreen {
    OTHER, MENU, PLAYING, PAUSED, RESULTS;

    static final long MIN_INTERVAL_MS = 180_000L;

    static AdScreen decode(String path, String value) {
        if (value == null) return OTHER;
        if ("/game/index.html".equals(path)) {
            switch (value) {
                case "menu": return MENU;
                case "playing": return PLAYING;
                case "paused": return PAUSED;
                case "results": return RESULTS;
                default: return OTHER;
            }
        }
        return "/game/carrier-strike/realistic.html".equals(path) && "results".equals(value)
                ? RESULTS : OTHER;
    }

    boolean bannerAllowed() { return this == MENU || this == RESULTS; }

    static boolean resultTransition(AdScreen previous, AdScreen current) {
        return current == RESULTS && previous != RESULTS
                || current == MENU && previous == PAUSED;
    }

    static boolean cooldownElapsed(long now, long last) {
        return last < 0 || (now >= last && now - last >= MIN_INTERVAL_MS);
    }
}
