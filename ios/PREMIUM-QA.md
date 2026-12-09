# Pulse Drift iOS Premium

Product ID: games.novaforce.pulsedrift.premium.yearly. The test-only StoreKit
configuration mirrors an annual auto-renewing subscription in a single Premium
group at the proposed U.S. price. The production UI has no fallback price: it
uses StoreKit's localized Product.displayPrice. Muse creates the separate
App Store Connect subscription group and product, assigns the $1.99 U.S. tier,
adds storefront localizations, and verifies production consent configuration.
This branch does not access the live store or change a submitted version.

On launch/foreground the app checks verified current entitlements. It listens
for transaction updates, rechecks during an active term and on expiry, and
keeps ads suppressed while offline or when StoreKit cannot confirm inactive.
The active state blocks SDK start and ad requests/presentation and invalidates
old ad load callbacks. UMP and ATT consent handling are independent. The iOS
game already has no rewarded ad SDK entry point; its free continue stays local.

## Test without a real purchase

Open the PulseDriftPremiumQA scheme and PulseDriftPremium.storekit local
configuration. The test target uses StoreKitTest, not the live App Store. The
workflow on ios-admob-1.1 runs the local fixture automated tests and publishes
the card images in xcresult when produced. The ordinary simulator smoke still
captures the real menu. No production app signature is needed.

1. Fresh local fixture: price appears from StoreKit; no requests until
   StoreKit verifies inactive and the independent privacy flow allows ads.
2. Buy locally, close/reopen, then Restore Purchases: use the same Test
   StoreKit identity; Premium remains active and ad gates remain closed.
3. Cancel the local purchase sheet: no entitlement is granted. The
   automated cancellation test exercises StoreKit's .userCancelled response
   directly; manual simulator QA should also tap the system cancel control.
4. Locally expire the annual subscription: only confirmed inactive can return
   the user to standard ad eligibility, never during active gameplay.
5. Also try a fresh simulator with network unavailable, with UMP/ATT denial,
   and rotate a supported phone on menu/debrief; check no ad frame is left
   behind for an active subscriber.

Check Terms/Privacy and final storefront pricing on the approved signed
candidate before submission. Do not use a personal payment or account to test.
