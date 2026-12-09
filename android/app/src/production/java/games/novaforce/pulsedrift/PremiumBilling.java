package games.novaforce.pulsedrift;

import android.app.Activity;
import android.os.Handler;
import android.os.Looper;

import com.android.billingclient.api.AcknowledgePurchaseParams;
import com.android.billingclient.api.BillingClient;
import com.android.billingclient.api.BillingClientStateListener;
import com.android.billingclient.api.BillingFlowParams;
import com.android.billingclient.api.BillingResult;
import com.android.billingclient.api.PendingPurchasesParams;
import com.android.billingclient.api.ProductDetails;
import com.android.billingclient.api.Purchase;
import com.android.billingclient.api.QueryProductDetailsParams;
import com.android.billingclient.api.QueryPurchasesParams;

import java.util.Collections;
import java.util.HashSet;
import java.util.List;
import java.util.Set;

/** Only Play's current purchases grant access; no cached local "premium" flag. */
final class PremiumBilling {
    enum Notice { NONE, CHECKING, PENDING, RESTORED, NONE_TO_RESTORE, UNAVAILABLE, CANCELLED }
    interface Listener {
        void changed(PremiumEntitlement entitlement, String price, boolean canBuy, Notice notice);
    }

    private static final long RECHECK_MS = 60_000L;
    private final Activity activity;
    private final Listener listener;
    private final BillingClient client;
    private final Handler handler = new Handler(Looper.getMainLooper());
    private final Set<String> acknowledgementInFlight = new HashSet<>();
    private final Runnable periodic = this::tick;
    private PremiumEntitlement entitlement = PremiumEntitlement.UNKNOWN;
    private Notice notice = Notice.NONE;
    private boolean foreground, closed, connecting, loadingOffer, awaitingPurchase, pending;
    private boolean restoreRequested, queryBusy, queryAgain;
    private int queryGeneration;
    private ProductDetails product;
    private ProductDetails.SubscriptionOfferDetails offer;
    private String price;

    PremiumBilling(Activity activity, Listener listener) {
        this.activity = activity;
        this.listener = listener;
        client = BillingClient.newBuilder(activity.getApplicationContext())
                .setListener((result, purchases) -> onMain(() -> purchaseUpdated(result, purchases)))
                .enablePendingPurchases(PendingPurchasesParams.newBuilder().enableOneTimeProducts().build())
                .enableAutoServiceReconnection()
                .build();
    }

    private void onMain(Runnable work) {
        handler.post(() -> { if (!closed) work.run(); });
    }

    private boolean canBuy() {
        return entitlement == PremiumEntitlement.INACTIVE && product != null && offer != null
                && client.isReady() && !loadingOffer && !pending && !awaitingPurchase && !restoreRequested;
    }

    private void emit() {
        if (!closed) listener.changed(entitlement, price, canBuy(), notice);
    }

    void setForeground(boolean active) {
        foreground = active;
        handler.removeCallbacks(periodic);
        if (!active || closed) return;
        // A snapshot can go stale after returning from Play or on a different account.
        entitlement = PremiumEntitlement.UNKNOWN;
        if (!awaitingPurchase && !loadingOffer) {
            product = null;
            offer = null;
            price = null;
        }
        emit();
        tick();
    }

    private void tick() {
        if (closed || !foreground) return;
        connectOrRefresh();
        handler.removeCallbacks(periodic);
        handler.postDelayed(periodic, RECHECK_MS);
    }

    private void connectOrRefresh() {
        if (client.isReady()) {
            refreshPurchases();
            return;
        }
        if (connecting || closed) return;
        connecting = true;
        client.startConnection(new BillingClientStateListener() {
            @Override public void onBillingSetupFinished(BillingResult result) {
                onMain(() -> {
                    connecting = false;
                    if (ok(result)) refreshPurchases();
                    else unavailable();
                });
            }
            @Override public void onBillingServiceDisconnected() {
                onMain(() -> {
                    connecting = false;
                    queryBusy = false;
                    queryAgain = false;
                    queryGeneration++;
                    loadingOffer = false;
                    unavailable();
                });
            }
        });
    }

    void restore() {
        if (closed || restoreRequested || awaitingPurchase) return;
        restoreRequested = true;
        notice = Notice.CHECKING;
        emit();
        connectOrRefresh();
    }

    private void unavailable() {
        entitlement = PremiumEntitlement.UNKNOWN;
        restoreRequested = false;
        notice = Notice.UNAVAILABLE;
        emit();
    }

    private void refreshPurchases() {
        if (queryBusy) { queryAgain = true; return; }
        queryBusy = true;
        int ticket = ++queryGeneration;
        QueryPurchasesParams params = QueryPurchasesParams.newBuilder()
                .setProductType(BillingClient.ProductType.SUBS)
                .includeSuspendedSubscriptions(true).build();
        client.queryPurchasesAsync(params, (result, purchases) -> onMain(() -> {
            if (ticket != queryGeneration) return;
            queryBusy = false;
            if (ok(result)) {
                acceptSnapshot(purchases);
                if (product == null && !loadingOffer && foreground) fetchOffer();
            } else unavailable();
            if (queryAgain && client.isReady()) {
                queryAgain = false;
                refreshPurchases();
            }
        }));
    }

    private boolean matching(Purchase p) {
        return activity.getPackageName().equals(p.getPackageName())
                && p.getProducts().contains(PremiumEntitlement.SKU);
    }

    private boolean qualifies(Purchase p) {
        return PremiumEntitlement.qualifyingPurchase(activity.getPackageName().equals(p.getPackageName()),
                p.getProducts().contains(PremiumEntitlement.SKU),
                p.getPurchaseState() == Purchase.PurchaseState.PURCHASED, p.isSuspended());
    }

    private void acceptSnapshot(List<Purchase> purchases) {
        boolean active = false;
        pending = false;
        for (Purchase purchase : purchases) {
            if (qualifies(purchase)) {
                active = true; // A cancelled renewal still has access until Play removes it.
                acknowledge(purchase);
            } else if (matching(purchase) && purchase.getPurchaseState() == Purchase.PurchaseState.PENDING) {
                pending = true;
            }
        }
        if (!awaitingPurchase || active) entitlement = PremiumEntitlement.fromPlay(true, active);
        if (restoreRequested) {
            restoreRequested = false;
            notice = active ? Notice.RESTORED : (pending ? Notice.PENDING : Notice.NONE_TO_RESTORE);
        } else if (pending) notice = Notice.PENDING;
        else if (notice == Notice.CHECKING || notice == Notice.PENDING || notice == Notice.UNAVAILABLE) notice = Notice.NONE;
        emit();
    }

    private void acknowledge(Purchase purchase) {
        String token = purchase.getPurchaseToken();
        if (purchase.isAcknowledged() || token == null || token.isEmpty() || !acknowledgementInFlight.add(token)) return;
        client.acknowledgePurchase(AcknowledgePurchaseParams.newBuilder().setPurchaseToken(token).build(),
                result -> onMain(() -> acknowledgementInFlight.remove(token)));
        // On failure a fresh current-purchases query retries; never consume a subscription.
    }

    private void fetchOffer() {
        loadingOffer = true;
        QueryProductDetailsParams.Product wanted = QueryProductDetailsParams.Product.newBuilder()
                .setProductId(PremiumEntitlement.SKU).setProductType(BillingClient.ProductType.SUBS).build();
        client.queryProductDetailsAsync(QueryProductDetailsParams.newBuilder()
                .setProductList(Collections.singletonList(wanted)).build(), (result, details) -> onMain(() -> {
            loadingOffer = false;
            product = null;
            offer = null;
            price = null;
            if (ok(result)) {
                outer: for (ProductDetails candidate : details.getProductDetailsList()) {
                    if (!PremiumEntitlement.SKU.equals(candidate.getProductId())
                            || candidate.getSubscriptionOfferDetails() == null) continue;
                    for (ProductDetails.SubscriptionOfferDetails candidateOffer : candidate.getSubscriptionOfferDetails()) {
                        List<ProductDetails.PricingPhase> phases = candidateOffer.getPricingPhases().getPricingPhaseList();
                        if (phases.size() != 1) continue;
                        ProductDetails.PricingPhase phase = phases.get(0);
                        if (!PremiumEntitlement.qualifyingOffer(candidateOffer.getOfferId() == null,
                                phase.getRecurrenceMode() == ProductDetails.RecurrenceMode.INFINITE_RECURRING,
                                true, phase.getBillingPeriod())) continue;
                        if (phase.getFormattedPrice().isEmpty()) continue;
                        product = candidate;
                        offer = candidateOffer;
                        price = phase.getFormattedPrice();
                        break outer;
                    }
                }
            }
            emit();
        }));
    }

    void buy() {
        if (!foreground || !canBuy()) return;
        BillingFlowParams.ProductDetailsParams selection = BillingFlowParams.ProductDetailsParams.newBuilder()
                .setProductDetails(product).setOfferToken(offer.getOfferToken()).build();
        awaitingPurchase = true;
        entitlement = PremiumEntitlement.UNKNOWN;
        notice = Notice.CHECKING;
        emit();
        BillingResult result = client.launchBillingFlow(activity, BillingFlowParams.newBuilder()
                .setProductDetailsParamsList(Collections.singletonList(selection)).build());
        if (!ok(result)) purchaseUpdated(result, null);
        // A killed/restarted app always reconstructs state from Play.
    }

    private void purchaseUpdated(BillingResult result, List<Purchase> returned) {
        awaitingPurchase = false;
        if (ok(result) && returned != null) {
            for (Purchase purchase : returned) {
                if (qualifies(purchase)) {
                    entitlement = PremiumEntitlement.ACTIVE;
                    acknowledge(purchase);
                } else if (matching(purchase) && purchase.getPurchaseState() == Purchase.PurchaseState.PENDING) {
                    pending = true;
                    notice = Notice.PENDING;
                }
            }
        } else if (result.getResponseCode() == BillingClient.BillingResponseCode.USER_CANCELED) {
            notice = Notice.CANCELLED;
        } else if (result.getResponseCode() != BillingClient.BillingResponseCode.ITEM_ALREADY_OWNED) {
            notice = Notice.UNAVAILABLE;
        }
        // Ignore a stale in-flight snapshot captured before this transaction update.
        queryGeneration++;
        queryBusy = false;
        queryAgain = false;
        emit();
        connectOrRefresh();
    }

    private static boolean ok(BillingResult result) {
        return result.getResponseCode() == BillingClient.BillingResponseCode.OK;
    }

    void close() {
        closed = true;
        handler.removeCallbacksAndMessages(null);
        client.endConnection();
    }
}
