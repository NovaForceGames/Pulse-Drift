import XCTest
import UIKit
import WebKit
@testable import PulseDrift

@MainActor
final class BannerPlacementTests: XCTestCase {
    func testActiveTransitionPublishesRemovalEvenWithNoAdHost() {
        let service = AdsService()
        service.enter(.menu)
        var updates = 0
        service.chrome = { banner, showPrivacy in
            XCTAssertNil(banner)
            XCTAssertFalse(showPrivacy)
            updates += 1
        }
        service.enter(.active)
        XCTAssertEqual(updates, 1, "Do not rely on screenReady(), which skips active surfaces.")
    }

    func testRealLevelOnePlayAndPauseRemoveMountedBannerAndReclaimSpace() async throws {
        let delegate = try XCTUnwrap(UIApplication.shared.delegate as? AppDelegate)
        let host = try XCTUnwrap(delegate.window?.rootViewController as? ViewController)
        let game = host.bannerTestGameView
        try await waitForGameMenu(host, game)

        let banner = UILabel()
        banner.text = "QA Banner Fixture"
        banner.textAlignment = .center
        banner.textColor = .white
        banner.backgroundColor = UIColor(red: 0.1, green: 0.3, blue: 0.38, alpha: 1)
        banner.widthAnchor.constraint(equalToConstant: 320).isActive = true
        banner.heightAnchor.constraint(equalToConstant: 50).isActive = true
        host.mountBannerFixture(banner)
        XCTAssertNotNil(banner.superview)
        XCTAssertLessThan(game.frame.maxY, host.view.bounds.maxY)
        try await addGameEvidence(host, game, banner, named: "01-Level-1-menu-fixture")

        XCTAssertNotNil(banner.superview, "The native fixture must be mounted immediately before flight.")
        // Use the actual start and pause handlers in the bundled game, not an
        // injected placement message or a manually altered data-mode value.
        let activeMode = try await game.evaluateJavaScript(
            "document.getElementById('start').click(); document.getElementById('app').dataset.mode"
        ) as? String
        XCTAssertEqual(activeMode, "playing")
        try await waitUntil("real Level 1 flight has reached native host") { host.bannerTestSurface == .active }
        host.view.layoutIfNeeded()
        XCTAssertNil(banner.superview, "Flying must remove the previously mounted banner view.")
        XCTAssertEqual(game.frame.maxY, host.view.bounds.maxY, accuracy: 1, "Flight must restore the entire game viewport.")
        try await addGameEvidence(host, game, nil, named: "02-Level-1-flying-no-banner")

        let pausedMode = try await game.evaluateJavaScript(
            "document.getElementById('pause').click(); document.getElementById('app').dataset.mode"
        ) as? String
        XCTAssertEqual(pausedMode, "paused")
        host.view.layoutIfNeeded()
        XCTAssertNil(banner.superview, "Pause must not put the banner back.")
        XCTAssertEqual(game.frame.maxY, host.view.bounds.maxY, accuracy: 1)
        try await addGameEvidence(host, game, nil, named: "03-Level-1-paused-no-banner")

        _ = try await game.evaluateJavaScript("document.getElementById('quit').click(); true")
        try await waitUntil("return to menu") { host.bannerTestSurface == .menu }
    }

    private func waitForGameMenu(_ host: ViewController, _ game: WKWebView) async throws {
        // Cold boots on hosted Intel simulators can take >30 seconds before
        // WKWebView can run the large bundled game. Verify both sides of the
        // actual bridge, rather than injecting a test .menu event.
        var diagnostic = "no response from WebKit"
        let deadline = Date().addingTimeInterval(75)
        var check = 0
        while Date() < deadline {
            do {
                let value = try await game.evaluateJavaScript(
                    "JSON.stringify({ready:document.readyState,mode:document.getElementById('app')?.dataset.mode,button:!!document.getElementById('start'),bridge:!!window.webkit?.messageHandlers?.pulseDriftPlacements})"
                ) as? String ?? "non-string response"
                diagnostic = value
                if host.bannerTestSurface == .menu && value.contains("\"mode\":\"menu\"") && value.contains("\"button\":true") {
                    return
                }
            } catch { diagnostic = error.localizedDescription }
            if check == 40 && host.bannerTestSurface != .menu && !game.isLoading {
                game.reload()
            }
            if check == 20 || check == 60 {
                print("Banner QA startup: native=\(host.bannerTestSurface.rawValue), loading=\(game.isLoading), page=\(diagnostic)")
            }
            check += 1
            try await Task.sleep(nanoseconds: 500_000_000)
        }
        let screenshot = UIGraphicsImageRenderer(bounds: host.view.bounds).image { _ in
            host.view.drawHierarchy(in: host.view.bounds, afterScreenUpdates: false)
        }
        let proof = XCTAttachment(image: screenshot)
        proof.name = "00-WebKit-menu-startup-failure"
        proof.lifetime = .keepAlways
        add(proof)
        XCTFail("Bundled game menu did not become ready: native=\(host.bannerTestSurface.rawValue), page=\(diagnostic)")
        throw NSError(domain: "BannerPlacementTests.menu", code: 1)
    }

    private func waitUntil(_ reason: String, _ condition: @escaping @MainActor () -> Bool) async throws {
        for _ in 0..<60 {
            if condition() { return }
            try await Task.sleep(nanoseconds: 200_000_000)
        }
        XCTFail("Timed out: \(reason)")
        throw NSError(domain: "BannerPlacementTests", code: 1)
    }

    private func addGameEvidence(_ host: ViewController, _ game: WKWebView,
                                 _ fixture: UIView?, named name: String) async throws {
        // Snapshot the real WKWebView and native fixture at their UIKit frames.
        // This excludes unrelated system/UMP modal layers over the test window.
        let snap: UIImage = try await withCheckedThrowingContinuation { continuation in
            game.takeSnapshot(with: nil) { image, error in
                if let image { continuation.resume(returning: image) }
                else { continuation.resume(throwing: error ?? NSError(domain: "BannerPlacementTests.snapshot", code: 1)) }
            }
        }
        let image = UIGraphicsImageRenderer(bounds: host.view.bounds).image { context in
            (host.view.backgroundColor ?? .black).setFill()
            context.fill(host.view.bounds)
            snap.draw(in: game.frame)
            if let fixture, let parent = fixture.superview {
                let frame = parent.convert(fixture.frame, to: host.view)
                context.cgContext.saveGState()
                context.cgContext.translateBy(x: frame.minX, y: frame.minY)
                fixture.layer.render(in: context.cgContext)
                context.cgContext.restoreGState()
            }
        }
        let attachment = XCTAttachment(image: image)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
