import Foundation
import XCTest
@testable import CodexUsageCore

final class AntigravityUsageParserTests: XCTestCase {
    func testParsesObservedPlusWeeklyOnlyPayloadWithoutSynthesizingFiveHour() throws {
        let payload = """
        {
          "conversation_id": "conv-secret-123",
          "status": "SUCCESS",
          "response": "Gemini Models\\tWeekly Limit Remaining\\t42%\\t2026-12-13T11:01:33Z\\n",
          "duration_seconds": 0,
          "num_turns": 0,
          "usage": {
            "input_tokens": 0,
            "output_tokens": 0,
            "thinking_tokens": 0,
            "cache_read_tokens": 0,
            "total_tokens": 0
          },
          "command": {
            "name": "usage",
            "data": {
              "description": "Within each group, models share a weekly limit.",
              "groups": [
                {
                  "name": "Gemini Models",
                  "description": "Models within this group: Gemini 4 Hydrogen",
                  "buckets": [
                    {
                      "id": "gemini-weekly",
                      "name": "Weekly Limit Remaining",
                      "description": "You have used some of your weekly limit.",
                      "window": "weekly",
                      "remaining_fraction": 0.41670161485671997,
                      "reset_time": "2026-12-13T11:01:33Z"
                    }
                  ]
                }
              ]
            }
          }
        }
        """

        let snapshot = try AntigravityUsageParser.snapshot(from: Data(payload.utf8))

        XCTAssertEqual(snapshot.groupName, "Gemini Models")
        XCTAssertEqual(snapshot.weekly.remainingPercent, 42, accuracy: 0.0001)
        XCTAssertEqual(snapshot.weekly.usedPercent, 58, accuracy: 0.0001)
        XCTAssertEqual(snapshot.weekly.resetsAt, 1_797_159_693)
        XCTAssertNil(snapshot.fiveHour)
    }

    func testParsesOptionalFiveHourAndPrefersGeminiGroup() throws {
        let payload = """
        {
          "status": "SUCCESS",
          "command": {
            "name": "usage",
            "data": {
              "groups": [
                {
                  "name": "Claude and GPT models",
                  "buckets": [
                    {
                      "id": "partner-weekly",
                      "window": "weekly",
                      "remaining_fraction": 0.9,
                      "reset_time": "2026-12-14T00:00:00.500Z"
                    }
                  ]
                },
                {
                  "name": "Gemini Models",
                  "buckets": [
                    {
                      "id": "gemini-5h",
                      "window": "5h",
                      "remaining_fraction": 0.25,
                      "reset_time": "2026-12-06T16:00:00.123456Z"
                    },
                    {
                      "id": "gemini-weekly",
                      "window": "weekly",
                      "remaining_fraction": 0.7,
                      "reset_time": "2026-12-13T11:01:33Z"
                    }
                  ]
                }
              ]
            }
          }
        }
        """

        let snapshot = try AntigravityUsageParser.snapshot(from: Data(payload.utf8))

        XCTAssertEqual(snapshot.groupName, "Gemini Models")
        XCTAssertEqual(snapshot.weekly.usedPercent, 30, accuracy: 0.0001)
        XCTAssertEqual(snapshot.weekly.remainingPercent, 70, accuracy: 0.0001)
        XCTAssertEqual(snapshot.weekly.resetsAt, 1_797_159_693)
        XCTAssertEqual(snapshot.fiveHour?.usedPercent ?? -1, 75, accuracy: 0.0001)
        XCTAssertEqual(snapshot.fiveHour?.remainingPercent ?? -1, 25, accuracy: 0.0001)
        XCTAssertEqual(snapshot.fiveHour?.resetsAt, 1_796_572_800)
        XCTAssertEqual(snapshot.maxUsedPercent, 75, accuracy: 0.0001)
        XCTAssertEqual(snapshot.additionalGroups.count, 1)
        XCTAssertEqual(snapshot.additionalGroups.first?.name, "Claude and GPT models")
        XCTAssertEqual(snapshot.additionalGroups.first?.weekly.remainingPercent ?? -1, 90, accuracy: 0.0001)
        XCTAssertEqual(snapshot.additionalGroups.first?.weekly.usedPercent ?? -1, 10, accuracy: 0.0001)
        XCTAssertNil(snapshot.additionalGroups.first?.fiveHour)
    }

    func testNormalizesUnixEpochZeroResetTimeToNil() throws {
        let payload = """
        {
          "status": "SUCCESS",
          "command": {
            "name": "usage",
            "data": {
              "groups": [
                {
                  "name": "Gemini Models",
                  "buckets": [
                    {
                      "id": "gemini-weekly",
                      "window": "weekly",
                      "remaining_fraction": 1,
                      "reset_time": "1970-01-01T00:00:00Z"
                    },
                    {
                      "id": "gemini-5h",
                      "window": "5h",
                      "remaining_fraction": 1,
                      "reset_time": "1970-01-01T00:00:00Z"
                    }
                  ]
                }
              ]
            }
          }
        }
        """

        let snapshot = try AntigravityUsageParser.snapshot(from: Data(payload.utf8))

        XCTAssertEqual(snapshot.weekly.usedPercent, 0, accuracy: 0.0001)
        XCTAssertEqual(snapshot.weekly.remainingPercent, 100, accuracy: 0.0001)
        XCTAssertNil(snapshot.weekly.resetsAt)
        XCTAssertEqual(snapshot.fiveHour?.usedPercent ?? -1, 0, accuracy: 0.0001)
        XCTAssertNil(snapshot.fiveHour?.resetsAt)
    }

    func testRejectsMissingWeeklyWindowAndOutOfRangeFraction() {
        let missingWeekly = """
        {
          "status": "SUCCESS",
          "command": {
            "name": "usage",
            "data": {
              "groups": [
                {
                  "name": "Gemini Models",
                  "buckets": [
                    {
                      "id": "gemini-5h",
                      "window": "5h",
                      "remaining_fraction": 0.5,
                      "reset_time": "2026-12-06T16:00:00Z"
                    }
                  ]
                }
              ]
            }
          }
        }
        """
        XCTAssertThrowsError(try AntigravityUsageParser.snapshot(from: Data(missingWeekly.utf8))) { error in
            XCTAssertEqual(error as? AntigravityUsageParseError, .weeklyWindowMissing)
        }

        let invalidFraction = """
        {
          "status": "SUCCESS",
          "command": {
            "name": "usage",
            "data": {
              "groups": [
                {
                  "name": "Gemini Models",
                  "buckets": [
                    {
                      "id": "gemini-weekly",
                      "window": "weekly",
                      "remaining_fraction": 1.25,
                      "reset_time": "2026-12-13T11:01:33Z"
                    }
                  ]
                }
              ]
            }
          }
        }
        """
        XCTAssertThrowsError(try AntigravityUsageParser.snapshot(from: Data(invalidFraction.utf8))) { error in
            XCTAssertEqual(error as? AntigravityUsageParseError, .invalidRemainingFraction)
        }
    }

    func testRejectsNonSuccessStatusInvalidJSONAndOversizedPayload() {
        let failedStatus = """
        {
          "status": "ERROR",
          "command": { "name": "usage", "data": { "groups": [] } }
        }
        """
        XCTAssertThrowsError(try AntigravityUsageParser.snapshot(from: Data(failedStatus.utf8))) { error in
            XCTAssertEqual(error as? AntigravityUsageParseError, .usageUnavailable)
        }

        XCTAssertThrowsError(try AntigravityUsageParser.snapshot(from: Data("not-json".utf8))) { error in
            XCTAssertEqual(error as? AntigravityUsageParseError, .decodeFailed)
        }

        let oversized = Data(repeating: 0x20, count: AntigravityUsageParser.maximumPayloadBytes + 1)
        XCTAssertThrowsError(try AntigravityUsageParser.snapshot(from: oversized)) { error in
            XCTAssertEqual(error as? AntigravityUsageParseError, .payloadTooLarge)
        }
    }
}
