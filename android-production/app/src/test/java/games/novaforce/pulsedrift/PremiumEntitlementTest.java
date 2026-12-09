package games.novaforce.pulsedrift;

import org.junit.Test;
import static org.junit.Assert.*;

public final class PremiumEntitlementTest {
    @Test public void initialAndOfflineChecksNeverAdmitAds() {
        assertFalse(PremiumEntitlement.UNKNOWN.adsAllowed());
        assertEquals(PremiumEntitlement.UNKNOWN, PremiumEntitlement.fromPlay(false, false));
        assertFalse(PremiumEntitlement.fromPlay(false, true).adsAllowed());
    }

    @Test public void onlyConfirmedInactiveAllowsAdsAgain() {
        assertFalse(PremiumEntitlement.fromPlay(true, true).adsAllowed());
        assertTrue(PremiumEntitlement.fromPlay(true, false).adsAllowed());
    }

    @Test public void pendingSuspendedOrAnotherAppNeverGrantsPremium() {
        assertTrue(PremiumEntitlement.qualifyingPurchase(true, true, true, false));
        assertFalse(PremiumEntitlement.qualifyingPurchase(true, true, false, false));
        assertFalse(PremiumEntitlement.qualifyingPurchase(true, true, true, true));
        assertFalse(PremiumEntitlement.qualifyingPurchase(false, true, true, false));
        assertFalse(PremiumEntitlement.qualifyingPurchase(true, false, true, false));
    }

    @Test public void acceptsOnlyUnpromotedAutoRenewingAnnualOffer() {
        assertTrue(PremiumEntitlement.qualifyingOffer(true, true, true, "P1Y"));
        assertFalse(PremiumEntitlement.qualifyingOffer(false, true, true, "P1Y"));
        assertFalse(PremiumEntitlement.qualifyingOffer(true, false, true, "P1Y"));
        assertFalse(PremiumEntitlement.qualifyingOffer(true, true, true, "P1M"));
        assertFalse(PremiumEntitlement.qualifyingOffer(true, true, false, "P1Y"));
    }
}
