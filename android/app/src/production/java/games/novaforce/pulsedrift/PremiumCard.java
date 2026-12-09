package games.novaforce.pulsedrift;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.ActivityNotFoundException;
import android.content.Intent;
import android.graphics.Color;
import android.net.Uri;
import android.view.View;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.TextView;

final class PremiumCard {
    private final Activity activity;
    private final Button card;
    private final boolean tr;
    private final Runnable privacy;
    private final PremiumBilling billing;
    private PremiumEntitlement state = PremiumEntitlement.UNKNOWN;
    private PremiumBilling.Notice notice = PremiumBilling.Notice.NONE;
    private String price;
    private boolean canBuy;
    private AlertDialog dialog;
    private TextView description;
    private Button buy, restore;

    PremiumCard(Activity activity, Button card, boolean tr, Runnable privacy,
                PremiumBilling billing) {
        this.activity = activity;
        this.card = card;
        this.tr = tr;
        this.privacy = privacy;
        this.billing = billing;
        card.setOnClickListener(view -> open());
        render();
    }

    void setMenu(boolean menu) {
        card.setVisibility(menu ? View.VISIBLE : View.GONE);
        if (!menu && dialog != null) dialog.dismiss();
    }

    void update(PremiumEntitlement state, String price, boolean canBuy, PremiumBilling.Notice notice) {
        this.state = state;
        this.notice = notice;
        this.price = price;
        this.canBuy = canBuy;
        render();
    }

    private String choose(String en, String turkish) { return tr ? turkish : en; }
    private String annualPrice() { return price == null ? "" : price + choose(" / year", " / yıl"); }

    private String status() {
        switch (notice) {
            case CHECKING: return choose("Checking Google Play…", "Google Play kontrol ediliyor…");
            case PENDING: return choose("Payment pending. Premium starts after Play confirms it.", "Ödeme beklemede. Play onaylayınca Premium başlar.");
            case RESTORED: return choose("Purchases restored.", "Satın alımlar geri yüklendi.");
            case NONE_TO_RESTORE: return choose("No active subscription found.", "Aktif abonelik bulunamadı.");
            case UNAVAILABLE: return choose("Google Play is unavailable. Try again when connected.", "Google Play’e ulaşılamıyor. Bağlanınca tekrar deneyin.");
            case CANCELLED: return choose("Purchase cancelled.", "Satın alma iptal edildi.");
            default: return "";
        }
    }

    private String body() {
        return choose("No ads. Updates included while subscribed.", "Reklamsız. Abonelik boyunca güncellemeler dahil.")
                + "\n\n" + (state == PremiumEntitlement.ACTIVE ? choose("Premium is active.", "Premium aktif.")
                : price == null ? choose("Price unavailable from Google Play.", "Fiyat Google Play’den alınamadı.") : annualPrice())
                + "\n\n" + choose("Auto-renews yearly unless cancelled in Google Play.", "Google Play’de iptal edilmezse yıllık otomatik yenilenir.")
                + (status().isEmpty() ? "" : "\n\n" + status());
    }

    private void render() {
        card.setText(state == PremiumEntitlement.ACTIVE ? choose("Premium · Active", "Premium · Aktif")
                : price != null ? "Premium · " + annualPrice() : "Premium");
        if (dialog == null || description == null) return;
        description.setText(body());
        buy.setEnabled(canBuy);
        restore.setEnabled(notice != PremiumBilling.Notice.CHECKING);
    }

    private int dp(int value) {
        return Math.round(value * activity.getResources().getDisplayMetrics().density);
    }

    private void open() {
        if (dialog != null || activity.isFinishing()) return;
        LinearLayout column = new LinearLayout(activity);
        column.setOrientation(LinearLayout.VERTICAL);
        column.setPadding(dp(24), dp(8), dp(24), dp(8));
        description = new TextView(activity);
        description.setTextSize(15);
        description.setTextColor(Color.WHITE);
        column.addView(description);
        buy = addAction(column, choose("Subscribe", "Abone Ol"), billing::buy);
        restore = addAction(column, choose("Restore Purchases", "Satın Alımları Geri Yükle"), billing::restore);
        addAction(column, choose("Manage Subscription", "Aboneliği Yönet"), () -> openPlay(
                "https://play.google.com/store/account/subscriptions?sku=" + PremiumEntitlement.SKU
                        + "&package=" + activity.getPackageName()));
        addAction(column, choose("Privacy Policy", "Gizlilik Politikası"), () -> {
            if (dialog != null) dialog.dismiss();
            privacy.run();
        });
        addAction(column, choose("Google Play Terms", "Google Play Şartları"),
                () -> openPlay("https://play.google.com/about/play-terms/"));
        android.widget.ScrollView scroll = new android.widget.ScrollView(activity);
        scroll.addView(column);
        dialog = new AlertDialog.Builder(activity).setTitle("Premium").setView(scroll)
                .setNegativeButton(choose("Close", "Kapat"), null).create();
        dialog.setOnDismissListener(unused -> { dialog = null; description = null; buy = null; restore = null; });
        render();
        dialog.show();
    }

    private Button addAction(LinearLayout column, String label, Runnable handler) {
        Button button = new Button(activity);
        button.setText(label);
        button.setAllCaps(false);
        button.setOnClickListener(view -> handler.run());
        column.addView(button, new LinearLayout.LayoutParams(-1, -2));
        return button;
    }

    private void openPlay(String url) {
        try { activity.startActivity(new Intent(Intent.ACTION_VIEW, Uri.parse(url))); }
        catch (ActivityNotFoundException ignored) {
            android.widget.Toast.makeText(activity,
                    choose("Could not open Google Play.", "Google Play açılamadı."),
                    android.widget.Toast.LENGTH_SHORT).show();
        }
    }

    void close() { if (dialog != null) dialog.dismiss(); }
}
