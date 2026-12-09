import XCTest
import StoreKit
import StoreKitTest
import UIKit
@testable import PulseDrift

@MainActor
final class PremiumTests: XCTestCase {
    func testUnknownAndCancellationDoNotUnlockPremium() async {
        let store = PremiumStore()
        XCTAssertEqual(store.entitlement, .unknown)
        XCTAssertFalse(store.storesAllowAds)
        XCTAssertNil(store.displayPrice)
        await store.applyPurchaseResult(.userCancelled)
        XCTAssertNotEqual(store.entitlement, .active)
        XCTAssertFalse(store.storesAllowAds)
    }

    func testLocalAnnualPurchaseRestoreAndExpiry() async throws {
        guard #available(iOS 17.0, *) else { throw XCTSkip("Local test purchase API requires iOS 17 or newer; the app still supports iOS 16.") }
        let configURL = try XCTUnwrap(Bundle(for: PremiumTests.self).url(forResource: "PulseDriftPremium", withExtension: "storekit"))
        let session = try SKTestSession(contentsOf: configURL)
        session.resetToDefaultState()
        session.disableDialogs = true
        session.clearTransactions()
        defer { session.clearTransactions() }
        let store = PremiumStore()
        store.start()
        try await waitFor("confirmed inactive and eligible for ads") { store.storesAllowAds }
        let products = try await Product.products(for: [PremiumStore.productID])
        let product = try XCTUnwrap(products.first)
        XCTAssertEqual(store.displayPrice, product.displayPrice)
        XCTAssertEqual(product.subscription?.subscriptionPeriod.unit, .year)
        XCTAssertEqual(product.subscription?.subscriptionPeriod.value, 1)
        attachCard(store, named: "01-Premium-offer-store-price")

        let transaction = try await session.buyProduct(identifier: PremiumStore.productID, options: [])
        XCTAssertEqual(transaction.environment, .xcode)
        try await waitFor("StoreKit update unlocked Premium") { store.entitlement == .active }
        XCTAssertFalse(store.storesAllowAds)

        let restored = PremiumStore()
        restored.start()
        try await waitFor("new instance recovers verified entitlement") { restored.entitlement == .active }
        await restored.restore()
        try await waitFor("restore by AppStore.sync") { restored.entitlement == .active }
        XCTAssertEqual(restored.notice, .restored)
        XCTAssertFalse(restored.storesAllowAds)
        attachCard(restored, named: "02-Premium-restored")

        try session.expireSubscription(productIdentifier: PremiumStore.productID)
        restored.refresh()
        try await waitFor("expired subscription resumes eligibility only after confirmation") { restored.storesAllowAds }
        XCTAssertEqual(restored.entitlement, .inactive)
    }

    private func waitFor(_ reason: String, _ condition: @escaping @MainActor () -> Bool) async throws {
        for _ in 0..<120 {
            if condition() { return }
            try await Task.sleep(nanoseconds: 250_000_000)
        }
        XCTFail("Timed out: \(reason)")
        throw NSError(domain: "PulseDriftPremiumTests", code: 1)
    }

    private func attachCard(_ store: PremiumStore, named name: String) {
        let card = PremiumCard(frame: .zero)
        card.render(store)
        let fit = card.systemLayoutSizeFitting(CGSize(width: 375, height: 0),
            withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel)
        card.frame = CGRect(x: 0, y: 0, width: 375, height: max(94, fit.height))
        card.layoutIfNeeded()
        let image = UIGraphicsImageRenderer(size: card.bounds.size).image { context in
            card.layer.render(in: context.cgContext)
        }
        let attachment = XCTAttachment(image: image)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
