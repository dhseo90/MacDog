import Foundation
import XCTest
@testable import CodexUsageCore

final class AntigravityUsagePrivacyTests: XCTestCase {
    func testEncodedCacheOmitsForbiddenAuthConversationAndRawPayloadKeys() throws {
        let weekly = try XCTUnwrap(AntigravityUsageWindow(remainingFraction: 0.42, resetsAt: 1_900_600_000))
        let snapshot = AntigravityUsageCacheSnapshot(
            fetchedAt: 1_900_000_000,
            lastUsageObservedAt: 1_900_000_000,
            staleAfterSeconds: 600,
            groupName: "Gemini Models",
            weekly: weekly,
            fiveHour: nil,
            issue: nil
        )
        let encoded = try XCTUnwrap(String(data: JSONEncoder().encode(snapshot), encoding: .utf8))

        for forbidden in [
            "Authorization",
            "Bearer",
            "access_token",
            "refresh_token",
            "oauth_creds",
            "google_accounts",
            "ya29.",
            "AIza",
            "conversation_id",
            "fiveHour",
            "response"
        ] {
            XCTAssertFalse(encoded.contains(forbidden), "cache retained forbidden key: \(forbidden)")
        }
        XCTAssertTrue(encoded.contains("agy-cli-usage"))
        XCTAssertTrue(encoded.contains("Gemini Models"))
    }

    func testWindowInitDoesNotKeepDriftedRemainingPercent() throws {
        let window = try XCTUnwrap(AntigravityUsageWindow(usedPercent: 12, remainingPercent: 99, resetsAt: 1_900_600_000))
        XCTAssertEqual(window.remainingPercent, 88)
        let encoded = try XCTUnwrap(String(data: JSONEncoder().encode(window), encoding: .utf8))
        XCTAssertFalse(encoded.contains("\"remainingPercent\":99"))
        XCTAssertTrue(encoded.contains("88"))
    }
}
