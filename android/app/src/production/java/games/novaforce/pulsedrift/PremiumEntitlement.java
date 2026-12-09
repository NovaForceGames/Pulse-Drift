package games.novaforce.pulsedrift;

/** Do not run ad requests without a fresh, successful store check. */
enum PremiumEntitlement {
    UNKNOWN, INACTIVE, ACTIVE;

    static final String SKU = "games.novaforce.pulsedrift.premium.yearly";

    static PremiumEntitlement fromPlay(boolean success, boolean ownsActiveProduct) {
        if (!success) return UNKNOWN;
        return ownsActiveProduct ? ACTIVE : INACTIVE;
    }

    static boolean qualifyingPurchase(boolean correctPackage, boolean correctProduct,
                                      boolean purchased, boolean suspended) {
        return correctPackage && correctProduct && purchased && !suspended;
    }

    static boolean qualifyingOffer(boolean basePlanOnly, boolean infiniteRenewal,
                                   boolean singlePhase, String billingPeriod) {
        return basePlanOnly && infiniteRenewal && singlePhase && "P1Y".equals(billingPeriod);
    }

    boolean adsAllowed() { return this == INACTIVE; }
}
