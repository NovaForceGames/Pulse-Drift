import Network
import StoreKit
import UIKit

@MainActor
final class PremiumStore {
    enum Entitlement: Equatable { case unknown, inactive, active }
    enum Notice: Equatable { case checking, cancelled, pending, restored, nothingToRestore, unavailable }

    static let productID = "games.novaforce.pulsedrift.premium.yearly"
    private(set) var entitlement: Entitlement = .unknown
    private(set) var notice: Notice?
    private(set) var product: Product?
    private(set) var busy = false
    private(set) var pending = false
    var onChange: (() -> Void)?
    var displayPrice: String? { product?.displayPrice }
    var canBuy: Bool { product != nil && entitlement == .inactive && !busy && !pending }
    var storesAllowAds: Bool { entitlement == .inactive && !busy && !pending }

    private let path = NWPathMonitor()
    private var connected = false
    private var updates: Task<Void, Never>?
    private var refreshTask: Task<Void, Never>?
    private var expiryTask: Task<Void, Never>?
    private var revision = 0
    private var started = false

    deinit { updates?.cancel(); refreshTask?.cancel(); expiryTask?.cancel(); path.cancel() }

    func start() {
        guard !started else { return }
        started = true
        // Install the listener before the initial entitlement scan.
        updates = Task { [weak self] in
            for await result in Transaction.updates {
                guard !Task.isCancelled else { return }
                await self?.received(result)
            }
        }
        path.pathUpdateHandler = { [weak self] status in
            let isConnected = status.status == .satisfied
            Task { @MainActor [weak self] in
                guard let self, self.connected != isConnected else { return }
                self.connected = isConnected
                self.refresh()
            }
        }
        path.start(queue: DispatchQueue(label: "games.novaforce.pulsedrift.premium.reachability"))
        refresh()
    }

    func refresh() {
        guard !busy else { return }
        let request = cancelRefresh()
        if entitlement == .inactive { entitlement = .unknown }
        notify()
        refreshTask = Task { [weak self] in
            guard let self else { return }
            await self.resolve(revision: request)
        }
    }

    func purchase() async {
        guard canBuy, let product else { return }
        _ = cancelRefresh()
        busy = true
        notice = nil
        notify()
        do { await applyPurchaseResult(try await product.purchase()) }
        catch {
            notice = .unavailable
            busy = false
            refresh()
        }
    }

    // The same routing handles actual StoreKit sheet outcomes and local tests.
    func applyPurchaseResult(_ result: Product.PurchaseResult) async {
        switch result {
        case .success(let verification):
            if case .verified(let tx) = verification, tx.productID == Self.productID {
                pending = false
                if Self.isUsable(tx) && tx.expirationDate.map({ $0 > Date() }) == true {
                    entitlement = .active
                    notify() // suppress existing and pending ads before finish
                }
                await tx.finish()
            } else {
                entitlement = .unknown
                notice = .unavailable
            }
        case .pending:
            pending = true
            notice = .pending
            entitlement = .unknown
        case .userCancelled:
            notice = .cancelled
        @unknown default:
            notice = .unavailable
        }
        busy = false
        refresh()
    }

    func restore() async {
        guard !busy else { return }
        _ = cancelRefresh()
        busy = true
        notice = .checking
        notify()
        do {
            try await AppStore.sync()
            pending = false
            let request = cancelRefresh()
            await resolve(revision: request)
            switch entitlement {
            case .active: notice = .restored
            case .inactive: notice = .nothingToRestore
            case .unknown: notice = .unavailable
            }
        } catch {
            notice = .unavailable
            if entitlement == .inactive { entitlement = .unknown }
        }
        busy = false
        notify()
    }

    private func received(_ result: VerificationResult<Transaction>) async {
        switch result {
        case .verified(let tx) where tx.productID == Self.productID:
            _ = cancelRefresh()
            pending = false
            if Self.isUsable(tx) && tx.expirationDate.map({ $0 > Date() }) == true {
                entitlement = .active
            } else {
                entitlement = .unknown
            }
            notice = nil
            notify()
            await tx.finish()
            refresh()
        case .unverified(let tx, _) where tx.productID == Self.productID:
            _ = cancelRefresh()
            entitlement = .unknown
            notice = .unavailable
            notify()
            refresh()
        default:
            break
        }
    }

    @discardableResult
    private func cancelRefresh() -> Int {
        revision += 1
        refreshTask?.cancel()
        expiryTask?.cancel()
        return revision
    }

    private func resolve(revision request: Int) async {
        var verified: Transaction?
        var ambiguous = false
        for await result in Transaction.currentEntitlements {
            if Task.isCancelled || revision != request { return }
            switch result {
            case .verified(let tx) where tx.productID == Self.productID && Self.isUsable(tx):
                verified = tx
            case .unverified(let tx, _) where tx.productID == Self.productID:
                ambiguous = true
            default:
                break
            }
        }
        guard revision == request, !Task.isCancelled else { return }
        if let verified {
            // currentEntitlements includes subscribed and Apple-recognized billing
            // grace; a past transaction expiry alone isn't grounds to remove it.
            entitlement = .active
            pending = false
            notify()
            scheduleNextCheck(for: verified)
        } else {
            entitlement = .unknown
            notify()
        }

        guard connected else { return }
        do {
            let options = try await Product.products(for: [Self.productID])
            guard revision == request, !Task.isCancelled else { return }
            let annual = options.first {
                $0.id == Self.productID && $0.type == .autoRenewable &&
                $0.subscription?.subscriptionPeriod.unit == .year &&
                $0.subscription?.subscriptionPeriod.value == 1
            }
            product = annual
            if verified == nil, !ambiguous, !pending, let subscription = annual?.subscription {
                // Absence from the local sequence alone is not proof of expiry.
                // Require a successful StoreKit status read and no conflicting
                // verified/unverified subscription or grace-period status.
                let statuses = try await subscription.status
                guard revision == request, !Task.isCancelled, connected else { return }
                let confirmInactive = statuses.allSatisfy { status in
                    guard case .verified = status.transaction, case .verified = status.renewalInfo else { return false }
                    return status.state == .expired || status.state == .revoked || status.state == .inBillingRetryPeriod
                }
                if confirmInactive { entitlement = .inactive }
            }
            notify()
        } catch {
            guard revision == request, !Task.isCancelled else { return }
            // A cached product price never proves lack of entitlement.
            notify()
        }
    }

    private static func isUsable(_ tx: Transaction) -> Bool {
        tx.productType == .autoRenewable && tx.revocationDate == nil && !tx.isUpgraded
    }

    private func scheduleNextCheck(for transaction: Transaction) {
        let remaining = transaction.expirationDate?.timeIntervalSinceNow ?? 60
        let delay = remaining > 0 ? min(remaining + 1, 900) : 60
        expiryTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.refresh()
        }
    }

    private func notify() { onChange?() }
}

@MainActor
final class PremiumCard: UIView {
    private let localizedTurkish = Locale.preferredLanguages.first?.hasPrefix("tr") == true
    private let price = UILabel()
    private let status = UILabel()
    private let buy = UIButton(type: .system)
    private let restore = UIButton(type: .system)
    private let terms = UIButton(type: .system)
    private let privacy = UIButton(type: .system)
    var onBuy: (() -> Void)?
    var onRestore: (() -> Void)?
    var onTerms: (() -> Void)?
    var onPrivacy: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        accessibilityIdentifier = "premium-card"
        backgroundColor = UIColor(red: 12/255, green: 23/255, blue: 39/255, alpha: 1)
        layer.cornerRadius = 10
        layer.borderWidth = 1
        layer.borderColor = UIColor(red: 91/255, green: 163/255, blue: 166/255, alpha: 0.65).cgColor
        let title = label("Premium", style: .headline)
        title.accessibilityTraits.insert(.header)
        price.font = .preferredFont(forTextStyle: .subheadline)
        price.adjustsFontForContentSizeCategory = true
        price.textColor = UIColor(red: 150/255, green: 250/255, blue: 230/255, alpha: 1)
        price.accessibilityIdentifier = "premium-price"
        let heading = UIStackView(arrangedSubviews: [title, UIView(), price])
        heading.spacing = 8
        let copy = label(text("No ads. Updates included while subscribed.", "Reklamsız. Abonelik boyunca güncellemeler dahil."), style: .footnote)
        status.textColor = .lightGray
        status.font = .preferredFont(forTextStyle: .caption1)
        status.adjustsFontForContentSizeCategory = true
        status.numberOfLines = 0
        status.accessibilityIdentifier = "premium-status"
        buy.setTitle(text("Subscribe", "Abone Ol"), for: .normal)
        restore.setTitle(text("Restore Purchases", "Satın Alımları Geri Yükle"), for: .normal)
        terms.setTitle(text("Terms", "Koşullar"), for: .normal)
        privacy.setTitle(text("Privacy", "Gizlilik"), for: .normal)
        buy.accessibilityIdentifier = "premium-buy"
        restore.accessibilityIdentifier = "premium-restore"
        buy.addTarget(self, action: #selector(didTapBuy), for: .touchUpInside)
        restore.addTarget(self, action: #selector(didTapRestore), for: .touchUpInside)
        terms.addTarget(self, action: #selector(didTapTerms), for: .touchUpInside)
        privacy.addTarget(self, action: #selector(didTapPrivacy), for: .touchUpInside)
        for b in [buy, restore, terms, privacy] {
            b.titleLabel?.font = .preferredFont(forTextStyle: .caption1)
            b.titleLabel?.adjustsFontForContentSizeCategory = true
            b.titleLabel?.numberOfLines = 2
            b.titleLabel?.textAlignment = .center
            b.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
            b.tintColor = price.textColor
        }
        let actions = UIStackView(arrangedSubviews: [buy, restore, terms, privacy])
        actions.spacing = 6
        let stack = UIStackView(arrangedSubviews: [heading, copy, status, actions])
        stack.axis = .vertical
        stack.spacing = 3
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.isLayoutMarginsRelativeArrangement = true
        stack.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 6, leading: 10, bottom: 0, trailing: 10)
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor)
        ])
    }

    required init?(coder: NSCoder) { fatalError("Use init(frame:)") }
    private func text(_ en: String, _ tr: String) -> String { localizedTurkish ? tr : en }
    private func label(_ title: String, style: UIFont.TextStyle) -> UILabel {
        let label = UILabel()
        label.text = title
        label.textColor = .white
        label.numberOfLines = 0
        label.font = .preferredFont(forTextStyle: style)
        label.adjustsFontForContentSizeCategory = true
        return label
    }

    func render(_ store: PremiumStore) {
        price.text = store.displayPrice.map { $0 + text(" / year", " / yıl") }
        buy.isEnabled = store.canBuy
        buy.isHidden = store.entitlement == .active
        restore.isEnabled = !store.busy
        switch store.notice {
        case .checking: status.text = text("Checking purchases…", "Satın alımlar kontrol ediliyor…")
        case .cancelled: status.text = text("Purchase cancelled.", "Satın alma iptal edildi.")
        case .pending: status.text = text("Purchase pending approval.", "Satın alma onay bekliyor.")
        case .restored: status.text = text("Premium restored.", "Premium geri yüklendi.")
        case .nothingToRestore: status.text = text("No active subscription to restore.", "Geri yüklenecek etkin abonelik yok.")
        case .unavailable: status.text = text("The App Store could not confirm this purchase.", "App Store satın alımı doğrulayamadı.")
        case nil:
            switch store.entitlement {
            case .active: status.text = text("Subscription active", "Abonelik etkin")
            case .inactive: status.text = text("Renews yearly until cancelled.", "İptal edilene kadar yıllık yenilenir.")
            case .unknown: status.text = store.busy
                ? text("Checking the App Store…", "App Store kontrol ediliyor…")
                : text("Waiting for App Store confirmation.", "App Store doğrulaması bekleniyor.")
            }
        }
    }

    @objc private func didTapBuy() { onBuy?() }
    @objc private func didTapRestore() { onRestore?() }
    @objc private func didTapTerms() { onTerms?() }
    @objc private func didTapPrivacy() { onPrivacy?() }
}
