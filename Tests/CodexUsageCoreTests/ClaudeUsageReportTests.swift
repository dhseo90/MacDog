import Foundation
import XCTest
@testable import CodexUsageCore

final class ClaudeUsageReportTests: XCTestCase {
    private func epoch(_ timestamp: String) throws -> Int {
        Int(try XCTUnwrap(ISO8601DateFormatter().date(from: timestamp)).timeIntervalSince1970)
    }

    private func parse(
        _ text: String, turns: Int = 0, cost: Double = 0, failed: Bool = false
    ) throws -> ClaudeStatusLineSnapshot {
        let data = try JSONSerialization.data(withJSONObject: [
            "type": "result", "is_error": failed, "num_turns": turns,
            "total_cost_usd": cost, "result": text, "ignored": "discard-me"
        ])
        return try ClaudeUsageReport.snapshot(from: data, observedAt: epoch("2026-12-31T14:40:00Z"))
    }

    func testRecognizesOnlyPlanLimitsAndResolvesLocalResetDatesAcrossNewYear() throws {
        let usage = try parse("""
        Current session: 8% used · hour 1 of 5 · resets Jan 1 at 12:30am (Asia/Seoul)
        Current week (all models): 2.5% used · day 5 of 7 · resets Jan 3 at 4pm (Asia/Seoul)
        Current week (Sonnet only): 74% used
        Usage credits: 100% used
        86% activity
        """)
        XCTAssertEqual(usage.fiveHour?.usedPercent, 8)
        XCTAssertEqual(usage.sevenDay?.usedPercent, 2.5)
        XCTAssertEqual(usage.fiveHour?.resetsAt, try epoch("2026-12-31T15:30:00Z"))
        XCTAssertEqual(usage.sevenDay?.resetsAt, try epoch("2027-01-03T07:00:00Z"))
    }

    func testAcceptsExplicitPlanLabelsAcrossSpacingCaseAndClockFormats() throws {
        let usage = try parse("""
          CURRENT  SESSION : 8.5 % USED · Resets Jan 1 at 12:30 AM (Asia/Seoul)
          Current week (All Models): 97 % remaining · day 5 of 7 · resets Jan 3, 16:05 (Asia/Seoul)
          Current week (Sonnet only): 41% left
          Context window: 2% used
          """)
        XCTAssertEqual(usage.fiveHour?.usedPercent, 8.5)
        XCTAssertEqual(usage.fiveHour?.resetsAt, try epoch("2026-12-31T15:30:00Z"))
        XCTAssertEqual(usage.sevenDay?.usedPercent, 3)
        XCTAssertEqual(usage.sevenDay?.resetsAt, try epoch("2027-01-03T07:05:00Z"))
        let weekly = try parse("Current week: 100% left · resets Jan 3 at 25:05 (Asia/Seoul)")
        XCTAssertEqual(weekly.sevenDay?.usedPercent, 0)
        XCTAssertNil(weekly.sevenDay?.resetsAt)
        XCTAssertNil(weekly.fiveHour)
    }

    func testRejectsStaleAmbiguousAndPartlyMalformedPlanReports() {
        let row = "Current session: 8% used"
        for extra in [
            "Rate-limited", "LAST   KNOWN limits", "Limits as of: 4pm",
            "Current week: 3% of context", "Current week: 101% remaining",
            "Current session : 9% used", "Current week: --% used",
            "Current week (all models): 80% used yesterday"
        ] {
            XCTAssertThrowsError(try parse("\(row)\n\(extra)"), extra)
        }
    }

    func testPartialLimitsAndUnknownDatesDoNotCreateOtherWindowsOrResets() throws {
        let weekly = try parse("Current week: 0% used · resets Feb 31 at 4pm (Asia/Seoul)")
        XCTAssertEqual(weekly.sevenDay?.usedPercent, 0)
        XCTAssertNil(weekly.sevenDay?.resetsAt)
        XCTAssertNil(weekly.fiveHour)
        let session = try parse("Current session: 100% used · resets Jan 3 at 4pm (Asia/Seoul)")
        XCTAssertEqual(session.fiveHour?.usedPercent, 100)
        XCTAssertNil(session.fiveHour?.resetsAt)
        XCTAssertNil(session.sevenDay)
    }

    func testRejectsModelResultsMissingLimitsStaleBarsAndInvalidReports() throws {
        let row = "Current session: 8% used"
        XCTAssertThrowsError(try parse(row, turns: 1))
        XCTAssertThrowsError(try parse(row, cost: 1))
        XCTAssertThrowsError(try parse(row, failed: true))
        for text in [
            "80% activity", "Current week (Sonnet only): 2% used", "Current session: 101% used",
            "Current session: -1% used", "\(row)\n\(row)", "\(row)\nAs of 2pm", "\(row)\nLast known usage"
        ] {
            XCTAssertThrowsError(try parse(text))
        }
        XCTAssertThrowsError(try ClaudeUsageReport.snapshot(from: Data(), observedAt: 1))
    }

    func testEmptyStatusLineDoesNotMaskPollFailureOrDiscardAnInFlightSuccess() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ClaudeUsageCacheStore(fileURL: directory.appendingPathComponent("claude-usage.json"))
        let poll = try parse("Current week: 26% used · resets Jan 3 at 4pm (Asia/Seoul)")
        let start = poll.observedAt
        try store.recordFailure(code: "claude_query_timeout", at: start - 10)
        try store.record(ClaudeStatusLineSnapshot(observedAt: start + 1, fiveHour: nil, sevenDay: nil))
        XCTAssertEqual(try store.read().issue?.code, "claude_query_timeout")
        try store.record(poll)
        let snapshot = try store.read()
        XCTAssertEqual(snapshot.lastEventAt, start + 1)
        XCTAssertEqual(snapshot.lastUsageObservedAt, start)
        XCTAssertEqual(snapshot.usage?.sevenDay?.usedPercent, 26)
        XCTAssertNil(snapshot.issue)
        XCTAssertEqual(try store.readHistory().samples.count, 1)
        try store.recordFailure(code: "claude_query_failed", at: start - 1)
        XCTAssertEqual(try store.read(), snapshot)
    }
}
