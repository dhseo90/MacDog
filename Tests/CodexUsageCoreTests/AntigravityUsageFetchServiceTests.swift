import Foundation
import XCTest
@testable import CodexUsageCore

final class AntigravityUsageFetchServiceTests: XCTestCase {
    func testSuccessfulFetchWritesSanitizedCacheAndHistory() throws {
        let fixture = try Fixture()
        let payload = """
        {
          "conversation_id": "conv-secret-xyz",
          "status": "SUCCESS",
          "response": "ya29.should-never-persist",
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
                      "remaining_fraction": 0.98,
                      "reset_time": "2026-12-23T09:31:40Z"
                    },
                    {
                      "id": "gemini-5h",
                      "window": "5h",
                      "remaining_fraction": 0.95,
                      "reset_time": "2026-12-16T14:31:41Z"
                    }
                  ]
                }
              ]
            }
          }
        }
        """
        let runner = RecordingRunner(result: .success(AntigravityUsageCommandOutput(
            exitCode: 0,
            stdout: Data(payload.utf8)
        )))
        let service = AntigravityUsageFetchService(
            store: fixture.store,
            resolver: fixture.resolverWithBinary(),
            runner: runner,
            timeout: 25
        )

        guard case .stored(let snapshot) = try service.writeCache() else {
            return XCTFail("expected stored snapshot")
        }
        XCTAssertEqual(snapshot.groupName, "Gemini Models")
        XCTAssertEqual(snapshot.weekly.usedPercent, 2, accuracy: 0.0001)
        XCTAssertEqual(snapshot.fiveHour?.usedPercent ?? -1, 5, accuracy: 0.0001)
        XCTAssertEqual(runner.invocations.count, 1)
        XCTAssertEqual(runner.invocations.first?.arguments, ["usage", "--json"])
        XCTAssertEqual(runner.invocations.first?.timeout, 25)
        XCTAssertEqual(try fixture.store.readHistory().samples.count, 1)

        let cacheText = try String(contentsOf: fixture.cacheURL)
        XCTAssertFalse(cacheText.contains("ya29."))
        XCTAssertFalse(cacheText.contains("conv-secret-xyz"))
    }

    func testMissingCLIRecordsCLINOtFoundWithoutRunningCommand() throws {
        let fixture = try Fixture()
        let runner = RecordingRunner(result: .success(AntigravityUsageCommandOutput(exitCode: 0, stdout: Data())))
        let service = AntigravityUsageFetchService(
            store: fixture.store,
            resolver: AntigravityCLIResolver(environment: [:], candidates: [fixture.directory.appendingPathComponent("missing/agy").path]),
            runner: runner
        )

        XCTAssertEqual(try service.writeCache(), .failed(code: "cli-not-found"))
        XCTAssertTrue(runner.invocations.isEmpty)
        XCTAssertEqual(try fixture.store.read().issue?.code, "cli-not-found")
    }

    func testSignInErrorRecordsAuthRequiredAndPreservesLastWeekly() throws {
        let fixture = try Fixture()
        let existingWeekly = try XCTUnwrap(AntigravityUsageWindow(usedPercent: 30, resetsAt: 1_900_600_000))
        _ = try fixture.store.record(AntigravityUsageSnapshot(groupName: "Gemini Models", weekly: existingWeekly), at: 1_900_000_000)

        let runner = RecordingRunner(result: .success(AntigravityUsageCommandOutput(
            exitCode: 1,
            stdout: Data(),
            stderr: Data("Error: Please sign in to view account usage. Launch the CLI without arguments to sign in. Bearer secret-token".utf8)
        )))
        let service = AntigravityUsageFetchService(
            store: fixture.store,
            resolver: fixture.resolverWithBinary(),
            runner: runner
        )

        XCTAssertEqual(try service.writeCache(), .failed(code: "auth-required"))
        let cache = try fixture.store.read()
        XCTAssertEqual(cache.issue?.code, "auth-required")
        XCTAssertEqual(cache.weekly?.usedPercent, 30)
        XCTAssertFalse(try String(contentsOf: fixture.cacheURL).contains("secret-token"))
    }

    func testTimeoutAndCommandFailureRecordSanitizedIssueCodes() throws {
        let fixture = try Fixture()
        let timeoutService = AntigravityUsageFetchService(
            store: fixture.store,
            resolver: fixture.resolverWithBinary(),
            runner: RecordingRunner(result: .failure(AntigravityUsageCommandError.timedOut))
        )
        XCTAssertEqual(try timeoutService.writeCache(), .failed(code: "timeout"))
        XCTAssertEqual(try fixture.store.read().issue?.code, "timeout")

        let failedService = AntigravityUsageFetchService(
            store: fixture.store,
            resolver: fixture.resolverWithBinary(),
            runner: RecordingRunner(result: .success(AntigravityUsageCommandOutput(
                exitCode: 2,
                stdout: Data(),
                stderr: Data("unexpected failure".utf8)
            )))
        )
        XCTAssertEqual(try failedService.writeCache(), .failed(code: "command-failed"))
        XCTAssertEqual(try fixture.store.read().issue?.code, "command-failed")
    }

    func testProcessRunnerExecutesMockScriptAndEnforcesTimeout() throws {
        let fixture = try Fixture()
        let okScript = fixture.directory.appendingPathComponent("mock-agy-ok.sh")
        try writeExecutable(at: okScript, body: "#!/bin/sh\nprintf '{\"ok\":true}'\n")
        let runner = ProcessAntigravityUsageCommandRunner()

        let output = try runner.run(executableURL: okScript, arguments: ["usage", "--json"], timeout: 5)
        XCTAssertEqual(output.exitCode, 0)
        XCTAssertEqual(String(data: output.stdout, encoding: .utf8), #"{"ok":true}"#)

        let slowScript = fixture.directory.appendingPathComponent("mock-agy-slow.sh")
        try writeExecutable(at: slowScript, body: "#!/bin/sh\n/bin/sleep 5\n")
        XCTAssertThrowsError(
            try runner.run(executableURL: slowScript, arguments: [], timeout: 0.2)
        ) { error in
            XCTAssertEqual(error as? AntigravityUsageCommandError, .timedOut)
        }
    }

    private func writeExecutable(at url: URL, body: String) throws {
        try Data(body.utf8).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
    }

    private final class RecordingRunner: AntigravityUsageCommandRunning {
        struct Invocation {
            let executableURL: URL
            let arguments: [String]
            let timeout: TimeInterval
        }

        let result: Result<AntigravityUsageCommandOutput, Error>
        var invocations: [Invocation] = []

        init(result: Result<AntigravityUsageCommandOutput, Error>) {
            self.result = result
        }

        func run(
            executableURL: URL,
            arguments: [String],
            timeout: TimeInterval
        ) throws -> AntigravityUsageCommandOutput {
            invocations.append(Invocation(executableURL: executableURL, arguments: arguments, timeout: timeout))
            return try result.get()
        }
    }

    private final class Fixture {
        let directory: URL
        let cacheURL: URL
        let historyURL: URL
        let binaryURL: URL
        let store: AntigravityUsageCacheStore

        init() throws {
            directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("antigravity-fetch-tests-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            cacheURL = directory.appendingPathComponent("antigravity-usage.json")
            historyURL = directory.appendingPathComponent("antigravity-usage-history.json")
            binaryURL = directory.appendingPathComponent("agy")
            try Data("#!/bin/sh\nexit 0\n".utf8).write(to: binaryURL)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: binaryURL.path)
            store = AntigravityUsageCacheStore(
                fileURL: cacheURL,
                historyFileURL: historyURL,
                dateProvider: { Date(timeIntervalSince1970: 1_900_000_000) }
            )
        }

        deinit {
            try? FileManager.default.removeItem(at: directory)
        }

        func resolverWithBinary() -> AntigravityCLIResolver {
            AntigravityCLIResolver(environment: ["AGY_CLI_PATH": binaryURL.path], candidates: [])
        }
    }
}
