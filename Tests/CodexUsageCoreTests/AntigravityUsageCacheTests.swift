import Foundation
import XCTest
@testable import CodexUsageCore

final class AntigravityUsageCacheTests: XCTestCase {
    func testDefaultFilesAreSeparatedFromCodexGrokAndClaudeFiles() {
        XCTAssertEqual(AntigravityUsageCacheStore.defaultFileURL().lastPathComponent, "antigravity-usage.json")
        XCTAssertEqual(
            AntigravityUsageHistoryStore.defaultFileURL(
                adjacentToCacheFileURL: AntigravityUsageCacheStore.defaultFileURL()
            ).lastPathComponent,
            "antigravity-usage-history.json"
        )
        XCTAssertNotEqual(AntigravityUsageCacheStore.defaultFileURL(), CodexUsageCacheStore.defaultFileURL())
        XCTAssertNotEqual(AntigravityUsageCacheStore.defaultFileURL(), GrokUsageCacheStore.defaultFileURL())
        XCTAssertNotEqual(AntigravityUsageCacheStore.defaultFileURL(), ClaudeUsageCacheStore.defaultFileURL())
    }

    func testSuccessfulRecordWritesAtomicCacheAndSharedWeeklyHistoryWithStrictPermissions() throws {
        let fixture = try Fixture()
        var writes: [(String, Data.WritingOptions)] = []
        let store = fixture.store(dataWriter: { data, url, options in
            writes.append((url.lastPathComponent, options))
            try data.write(to: url, options: options)
        })
        let weekly = try XCTUnwrap(AntigravityUsageWindow(remainingFraction: 0.415, resetsAt: 1_900_600_000))
        let snapshot = AntigravityUsageSnapshot(groupName: "Gemini Models", weekly: weekly, fiveHour: nil)

        XCTAssertEqual(try store.record(snapshot, at: fixture.timestamp), .stored(snapshot))
        let cache = try store.read()
        XCTAssertEqual(cache.status(now: fixture.now), .available)
        XCTAssertEqual(cache.source, "agy-cli-usage")
        XCTAssertEqual(cache.groupName, "Gemini Models")
        XCTAssertEqual(cache.weekly?.usedPercent ?? -1, 58, accuracy: 0.0001)
        XCTAssertEqual(cache.weekly?.remainingPercent ?? -1, 42, accuracy: 0.0001)
        XCTAssertNil(cache.fiveHour)
        XCTAssertEqual(cache.freshWeekly(now: fixture.now), weekly)
        XCTAssertNil(cache.freshFiveHour(now: fixture.now))

        let history = try store.readHistory()
        XCTAssertEqual(history.samples.count, 1)
        XCTAssertEqual(history.samples.first?.windowDurationMins, 10_080)
        XCTAssertEqual(history.samples.first?.resetsAt, 1_900_600_000)

        XCTAssertEqual(Set(writes.map(\.0)), ["antigravity-usage.json", "antigravity-usage-history.json"])
        XCTAssertTrue(writes.allSatisfy { $0.1.contains(.atomic) })
        XCTAssertEqual(try fixture.permissions(at: fixture.directory), 0o700)
        XCTAssertEqual(try fixture.permissions(at: fixture.cacheURL), 0o600)
        XCTAssertEqual(try fixture.permissions(at: fixture.historyURL), 0o600)
        XCTAssertEqual(
            try fixture.permissions(at: fixture.directory.appendingPathComponent("antigravity-usage.lock")),
            0o600
        )
        XCTAssertFalse(try String(contentsOf: fixture.cacheURL).contains("fiveHour"))
    }

    func testRecordWithOptionalFiveHourExposesFreshMaxUsedPercentAndReports() throws {
        let fixture = try Fixture()
        let store = fixture.store()
        let weekly = try XCTUnwrap(AntigravityUsageWindow(remainingFraction: 0.8, resetsAt: 1_900_600_000))
        let fiveHour = try XCTUnwrap(AntigravityUsageWindow(remainingFraction: 0.15, resetsAt: 1_900_018_000))
        let partnerWeekly = try XCTUnwrap(AntigravityUsageWindow(remainingFraction: 1.0, resetsAt: nil))
        let partnerFiveHour = try XCTUnwrap(AntigravityUsageWindow(remainingFraction: 0.05, resetsAt: 1_900_018_000))
        let snapshot = AntigravityUsageSnapshot(
            groupName: "Gemini Models",
            weekly: weekly,
            fiveHour: fiveHour,
            additionalGroups: [
                AntigravityUsageGroupSnapshot(
                    name: "Claude and GPT models",
                    weekly: partnerWeekly,
                    fiveHour: partnerFiveHour
                )
            ]
        )

        _ = try store.record(snapshot, at: fixture.timestamp)
        let cache = try store.read()
        XCTAssertEqual(cache.status(now: fixture.now), .available)
        XCTAssertEqual(cache.freshFiveHour(now: fixture.now), fiveHour)
        XCTAssertEqual(cache.freshMaxUsedPercent(now: fixture.now) ?? -1, 85, accuracy: 0.0001)
        XCTAssertEqual(cache.displayedAdditionalGroups(now: fixture.now).count, 1)
        XCTAssertEqual(cache.displayedAdditionalGroups(now: fixture.now).first?.name, "Claude and GPT models")
        XCTAssertEqual(fiveHour.windowReport(kind: .fiveHour).windowDurationMins, 300)
        XCTAssertEqual(weekly.windowReport(kind: .weekly).windowDurationMins, 10_080)
    }

    func testFailurePreservesLastWeeklyAndSanitizesIssueCode() throws {
        let fixture = try Fixture()
        let store = fixture.store()
        let weekly = try XCTUnwrap(AntigravityUsageWindow(remainingFraction: 0.67, resetsAt: 1_900_600_000))
        _ = try store.record(AntigravityUsageSnapshot(groupName: "Gemini Models", weekly: weekly), at: fixture.timestamp)

        fixture.timestamp += 60
        XCTAssertEqual(
            try store.recordFailure(code: "ya29.secret-oauth-token-leak", at: fixture.timestamp),
            .failed(code: "unknown_error")
        )
        let cache = try store.read()
        XCTAssertEqual(cache.status(now: fixture.now), .error)
        XCTAssertEqual(cache.issue?.code, "unknown_error")
        XCTAssertNil(cache.freshWeekly(now: fixture.now))
        XCTAssertEqual(cache.displayedWeekly(now: fixture.now), weekly)
        XCTAssertFalse(try String(contentsOf: fixture.cacheURL).contains("ya29."))
    }

    func testStaleAndExpiredResetReturnNilForFreshWindows() throws {
        let fixture = try Fixture()
        let store = fixture.store()
        let weekly = try XCTUnwrap(AntigravityUsageWindow(remainingFraction: 0.9, resetsAt: fixture.timestamp + 300))
        _ = try store.record(
            AntigravityUsageSnapshot(groupName: "Gemini Models", weekly: weekly),
            at: fixture.timestamp,
            staleAfterSeconds: 120
        )

        fixture.timestamp += 121
        XCTAssertEqual(try store.read().status(now: fixture.now), .stale)
        XCTAssertNil(try store.read().freshWeekly(now: fixture.now))
    }

    func testHistoryDoesNotDecreaseUsedPercentWithinSameResetWindow() throws {
        let fixture = try Fixture()
        let store = fixture.store()
        let resetAt = 1_900_600_000
        let first = try XCTUnwrap(AntigravityUsageWindow(usedPercent: 40, resetsAt: resetAt))
        let lowerInSameWindow = try XCTUnwrap(AntigravityUsageWindow(usedPercent: 32, resetsAt: resetAt))
        let nextWindow = try XCTUnwrap(AntigravityUsageWindow(usedPercent: 5, resetsAt: resetAt + 604_800))

        _ = try store.record(AntigravityUsageSnapshot(groupName: "Gemini Models", weekly: first), at: fixture.timestamp)
        fixture.timestamp += 60
        _ = try store.record(AntigravityUsageSnapshot(groupName: "Gemini Models", weekly: lowerInSameWindow), at: fixture.timestamp)
        fixture.timestamp += 60
        _ = try store.record(AntigravityUsageSnapshot(groupName: "Gemini Models", weekly: nextWindow), at: fixture.timestamp)

        let history = try store.readHistory()
        XCTAssertEqual(history.samples.map(\.usedPercent), [40, 40, 5])
    }

    private final class Fixture {
        let directory: URL
        let cacheURL: URL
        let historyURL: URL
        var timestamp = 1_900_000_000
        var now: Date { Date(timeIntervalSince1970: TimeInterval(timestamp)) }

        init() throws {
            directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("antigravity-cache-tests-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            cacheURL = directory.appendingPathComponent("antigravity-usage.json")
            historyURL = directory.appendingPathComponent("antigravity-usage-history.json")
        }

        deinit {
            try? FileManager.default.removeItem(at: directory)
        }

        func store(
            dataWriter: @escaping (Data, URL, Data.WritingOptions) throws -> Void = {
                try $0.write(to: $1, options: $2)
            }
        ) -> AntigravityUsageCacheStore {
            AntigravityUsageCacheStore(
                fileURL: cacheURL,
                historyFileURL: historyURL,
                dateProvider: { self.now },
                dataWriter: dataWriter
            )
        }

        func permissions(at url: URL) throws -> Int {
            let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
            return try XCTUnwrap(attributes[.posixPermissions] as? Int) & 0o777
        }
    }
}
