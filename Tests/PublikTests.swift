import Foundation
import XCTest
@testable import Grasslook

final class PublikTests: XCTestCase {
    func testAppConfigurationMatchesGrasslook() {
        XCTAssertEqual(Publik.appSlug, "grasslook")
        XCTAssertEqual(Publik.appVersion, "1.0")
        XCTAssertFalse(Publik.usesAI)
    }

    func testSignInGateScreenWithoutBrowser() {
        let screen = Publik.gateScreen("sign_in", browser: false)

        XCTAssertEqual(screen.id, "sign_in")
        XCTAssertEqual(screen.title, "Sign in with publik")
        XCTAssertTrue(screen.body.localizedCaseInsensitiveContains("no browser opens"))
        XCTAssertNil(screen.note)
        XCTAssertEqual(screen.buttons.map(\.action), ["sign_in"])
        XCTAssertEqual(screen.buttons.map(\.label), ["Sign in with publik"])
    }

    func testUnreachableGateScreen() {
        let screen = Publik.gateScreen("unreachable", note: "Try again shortly.")

        XCTAssertEqual(screen.id, "unreachable")
        XCTAssertEqual(screen.title, "Sign in with publik")
        XCTAssertEqual(screen.body, "publik is not reachable. Check your connection.")
        XCTAssertEqual(screen.note, "Try again shortly.")
        XCTAssertEqual(screen.buttons.map(\.action), ["retry"])
        XCTAssertEqual(screen.buttons.map(\.label), ["Retry"])
    }

    func testTopUpURLFrom402ParsesTrustedFields() throws {
        let trustedPlanURL = "\(Publik.origin)/embed/plan/ticket-123"
        let topUpURL = "\(Publik.origin)/wallet"
        let payload: [String: Any] = [
            "error": [
                "message": "Monthly limit reached.",
                "top_up_url": topUpURL,
                "plan_embed_url": trustedPlanURL
            ]
        ]
        let data = try JSONSerialization.data(withJSONObject: payload)

        let parsed = Publik.topUpURLFrom402(data)

        XCTAssertEqual(parsed.message, "Monthly limit reached.")
        XCTAssertEqual(parsed.url, URL(string: topUpURL))
        XCTAssertEqual(parsed.insideURL, URL(string: trustedPlanURL))
    }

    func testTopUpURLFrom402RejectsUntrustedInsideOriginsAndPaths() throws {
        let untrustedOriginPayload: [String: Any] = [
            "error": [
                "message": "Upgrade required.",
                "top_up_url": "\(Publik.origin)/wallet",
                "plan_embed_url": "https://evil.example/embed/plan/ticket-123"
            ]
        ]
        let untrustedOriginData = try JSONSerialization.data(withJSONObject: untrustedOriginPayload)
        let untrustedOriginResult = Publik.topUpURLFrom402(untrustedOriginData)

        XCTAssertEqual(untrustedOriginResult.message, "Upgrade required.")
        XCTAssertEqual(untrustedOriginResult.url, URL(string: "\(Publik.origin)/wallet"))
        XCTAssertNil(untrustedOriginResult.insideURL)

        let prefixSpoofPayload: [String: Any] = [
            "error": [
                "message": "Upgrade required.",
                "plan_embed_url": "\(Publik.origin).evil.example/embed/plan/ticket-123"
            ]
        ]
        let prefixSpoofData = try JSONSerialization.data(withJSONObject: prefixSpoofPayload)
        let prefixSpoofResult = Publik.topUpURLFrom402(prefixSpoofData)
        // `hasPrefix(Publik.origin)` followed by `dropFirst(origin.count).hasPrefix("/embed/plan/")`
        // rejects domain suffix spoofing such as `https://publikhq.com.evil.example/embed/plan/...`.
        XCTAssertNil(prefixSpoofResult.insideURL)

        let wrongPathPayload: [String: Any] = [
            "error": [
                "message": "Upgrade required.",
                "plan_embed_url": "\(Publik.origin)/wallet/plan"
            ]
        ]
        let wrongPathData = try JSONSerialization.data(withJSONObject: wrongPathPayload)
        XCTAssertNil(Publik.topUpURLFrom402(wrongPathData).insideURL)
    }

    @MainActor
    func testPublikGateModelShowResolvesWithPressedAction() async {
        let model = PublikGateModel()
        let screen = Publik.gateScreen("sign_in", browser: false)

        let task = Task { @MainActor in
            await model.show(screen)
        }

        while model.screen == nil {
            await Task.yield()
        }

        XCTAssertEqual(model.screen?.id, "sign_in")
        model.press("sign_in")

        let action = await task.value
        XCTAssertEqual(action, "sign_in")
    }

    @MainActor
    func testPublikGateModelSignInResolvesWithEndSignInResult() async throws {
        let model = PublikGateModel()
        let embedURL = try XCTUnwrap(URL(string: "\(Publik.origin)/embed/claim/ticket-abc"))

        let task = Task { @MainActor in
            await model.signIn(embedURL)
        }

        while model.signInURL == nil {
            await Task.yield()
        }

        XCTAssertEqual(model.signInURL, embedURL)
        model.endSignIn("done")

        let result = await task.value
        XCTAssertEqual(result, "done")
        XCTAssertNil(model.signInURL)
    }

    @MainActor
    func testPublikGateModelShowCancellationResolvesWithNil() async {
        let model = PublikGateModel()
        let screen = Publik.gateScreen("sign_in", browser: false)

        let task = Task { @MainActor in
            await model.show(screen)
        }

        while model.screen == nil {
            await Task.yield()
        }

        task.cancel()

        let action = await task.value
        XCTAssertNil(action)
        XCTAssertNil(model.screen)
    }
}
