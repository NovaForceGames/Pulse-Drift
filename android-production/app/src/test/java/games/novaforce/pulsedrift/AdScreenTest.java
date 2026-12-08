package games.novaforce.pulsedrift;

import org.junit.Test;
import static org.junit.Assert.*;

public class AdScreenTest {
    private final String index = "/game/index.html";
    private final String carrier = "/game/carrier-strike/realistic.html";

    @Test public void bannersOnlyOnMenuAndRealResults() {
        assertTrue(AdScreen.decode(index, "menu").bannerAllowed());
        assertTrue(AdScreen.decode(index, "results").bannerAllowed());
        assertTrue(AdScreen.decode(carrier, "results").bannerAllowed());
        assertFalse(AdScreen.decode(index, "paused").bannerAllowed());
        assertFalse(AdScreen.decode(index, "playing").bannerAllowed());
        assertFalse(AdScreen.decode(carrier, "menu").bannerAllowed());
        assertFalse(AdScreen.decode("/game/privacy.html", "results").bannerAllowed());
        assertFalse(AdScreen.decode(index, null).bannerAllowed());
    }
    @Test public void interstitialNeverOnFirstLaunchOrWhenResumingGameplay() {
        assertFalse(AdScreen.resultTransition(AdScreen.OTHER, AdScreen.MENU));
        assertFalse(AdScreen.resultTransition(AdScreen.PAUSED, AdScreen.PLAYING));
        assertFalse(AdScreen.resultTransition(AdScreen.PLAYING, AdScreen.PAUSED));
        assertFalse(AdScreen.resultTransition(AdScreen.RESULTS, AdScreen.RESULTS));
        assertFalse(AdScreen.resultTransition(AdScreen.RESULTS, AdScreen.PLAYING));
        assertTrue(AdScreen.resultTransition(AdScreen.PLAYING, AdScreen.RESULTS));
        assertTrue(AdScreen.resultTransition(AdScreen.OTHER, AdScreen.RESULTS)); // Carrier debrief.
        assertTrue(AdScreen.resultTransition(AdScreen.PAUSED, AdScreen.MENU));
    }
    @Test public void cooldownBoundaryAndClockRollbackAreFailClosed() {
        long last = 400_000L;
        assertFalse(AdScreen.cooldownElapsed(last - 1, last));
        assertFalse(AdScreen.cooldownElapsed(last + 179_999, last));
        assertTrue(AdScreen.cooldownElapsed(last + 180_000, last));
        assertTrue(AdScreen.cooldownElapsed(0, -1));
    }
}
