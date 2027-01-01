import CodexUsageCore
import Darwin
import Foundation
import XCTest
@testable import MacDog

final class ClaudeStatusLineConnectionTests: XCTestCase {
    private var bridge: URL {
        Bundle(for: Self.self).bundleURL.deletingLastPathComponent()
            .appendingPathComponent("macdog-claude-statusline")
    }

    func testCopiedCommandStartsClaudeWithWorkingStatusLineAndSanitizedCache() throws {
        let root = try temporaryDirectory()
        let wrapper = root.appendingPathComponent("MacDog's $test \"app\"/macdog-claude-statusline")
        try FileManager.default.createDirectory(at: wrapper.deletingLastPathComponent(), withIntermediateDirectories: true)
        try writeExecutable("exec \"$BRIDGE\" --test-cache-directory \"$HOME\"", to: wrapper)
        try writeExecutable("""
            [ "$#" = 2 ] && [ "$1" = --settings ] || exit 42
            printf '%s' "$2"
            """, to: root.appendingPathComponent("claude"))
        let guide = ClaudeStatusLineConnectionGuide(bridgePath: wrapper.path)
        let command = guide.standaloneCommand
        guard command.hasPrefix("claude --settings ") else {
            return XCTFail("The connection command must launch Claude Code with session settings")
        }

        let json = try runShell(command, in: root)
        XCTAssertEqual(String(decoding: json, as: UTF8.self), guide.settingsJSON)
        let settings = try JSONDecoder().decode([String: [String: String]].self, from: json)
        XCTAssertEqual(Array(settings.keys), ["statusLine"])
        XCTAssertEqual(settings["statusLine"]?["type"], "command")
        let lineCommand = try XCTUnwrap(settings["statusLine"]?["command"])
        let payload = #"{"rate_limits":{"seven_day":{"used_percentage":23,"resets_at":2100000000}},"extra":"discard-me"}"#
        let output = try runShell(lineCommand, in: root, input: payload)
        XCTAssertEqual(String(decoding: output, as: UTF8.self), "Claude · 7일 23%\n")
        let cacheURL = root.appendingPathComponent("claude-usage.json")
        let state = try ClaudeUsageCacheStore(fileURL: cacheURL).readState()
        XCTAssertEqual(state.cacheSnapshot?.usage?.sevenDay?.usedPercent, 23)
        XCTAssertNil(state.cacheSnapshot?.usage?.fiveHour)
        XCTAssertEqual(state.history.samples.count, 1)
        for name in ["claude-usage.json", "claude-usage-history.json"] {
            let contents = try String(contentsOf: root.appendingPathComponent(name), encoding: .utf8)
            XCTAssertFalse(contents.contains("discard-me"))
        }
    }

    func testInteractiveBridgePrintsGuidanceWithoutWaitingForTerminalInput() throws {
        let root = try temporaryDirectory()
        var master: Int32 = -1
        var slave: Int32 = -1
        guard openpty(&master, &slave, nil, nil, nil) == 0 else { return XCTFail("openpty failed") }
        defer { close(master); close(slave) }
        let process = Process()
        process.executableURL = bridge
        process.arguments = ["--test-cache-directory", root.path]
        process.standardInput = FileHandle(fileDescriptor: slave, closeOnDealloc: false)
        let output = Pipe()
        process.standardOutput = output
        let finished = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in finished.signal() }
        try process.run()
        guard finished.wait(timeout: .now() + 2) == .success else {
            process.terminate()
            process.waitUntilExit()
            return XCTFail("Bridge waited for keyboard input instead of explaining statusLine setup")
        }
        XCTAssertEqual(process.terminationStatus, 0)
        XCTAssertTrue(String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            .contains("statusLine"))
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: root.path).isEmpty)
    }

    func testEventWithoutRateLimitsShowsUsageWaitingInsteadOfMissingConnection() {
        let preview = ClaudeUsagePreviewState(
            isEnabled: true,
            cacheSnapshot: ClaudeUsageCacheSnapshot(
                lastEventAt: 1_900_000_000, lastUsageObservedAt: nil, staleAfterSeconds: 900, usage: nil, issue: nil
            ),
            history: .empty, loadIssue: nil
        )
        let now = Date(timeIntervalSince1970: 1_900_000_001)
        let state = UsageMonitorState(report: nil, cacheSnapshot: nil, errorMessage: nil,
                                      claudeUsagePreview: preview, usageProviderMode: .claude)
        XCTAssertEqual(preview.statusTitle(now: now), "사용량 대기")
        XCTAssertEqual(CombinedUsageGauges.make(state: state, now: now).items.first?.value, .unavailable("사용량 대기"))
        XCTAssertFalse(preview.showsStatusLineBridge)
        XCTAssertFalse(preview.waitingDetail(now: now).contains("연결 대기"))
    }

    func testIndependentUsageCommandWritesOnlyPlanWindowsWithoutStatusLine() throws {
        let root = try temporaryDirectory()
        let fixture = root.appendingPathComponent("claude")
        let store = ClaudeUsageCacheStore(fileURL: root.appendingPathComponent("claude-usage.json"))
        let report = """
        Current session: 8% used · resets Jan 1 at 9pm (Asia/Seoul)
        Current week (all models): 2% used · resets Jan 3 at 4pm (Asia/Seoul)
        Current week (Sonnet only): 89% used
        76% activity · discard-me
        """
        let data = try JSONSerialization.data(withJSONObject: [
            "type": "result", "is_error": false, "num_turns": 0, "total_cost_usd": 0, "result": report
        ])
        try writeExecutable("""
            [ "$*" = "--safe-mode --print --no-session-persistence --restricted --strict-mcp-config --tools  --output-format json /usage" ] || exit 7
            [ "$PWD" = "/" ] || exit 8
            [ -z "$MACDOG_TEST_UNRELATED" ] || exit 9
            echo discard-me >&2
            printf '%s' '\(String(decoding: data, as: UTF8.self))'
            """, to: fixture)
        XCTAssertEqual(try runPoll(in: root), 0)
        let loaded = try store.readState()
        let cache = try XCTUnwrap(loaded.cacheSnapshot)
        XCTAssertEqual(cache.usage?.fiveHour?.usedPercent, 8)
        XCTAssertEqual(cache.usage?.sevenDay?.usedPercent, 2)
        XCTAssertNil(cache.issue)
        try writeExecutable("echo discard-me >&2; exit 1", to: fixture)
        XCTAssertEqual(try runPoll(in: root), 1)
        let failed = try XCTUnwrap(store.readState().cacheSnapshot)
        XCTAssertEqual(failed.usage, cache.usage)
        XCTAssertEqual(failed.lastUsageObservedAt, cache.lastUsageObservedAt)
        XCTAssertEqual(failed.issue?.code, "claude_query_failed")
        for url in [store.fileURL, store.historyFileURL] where FileManager.default.fileExists(atPath: url.path) {
            XCTAssertFalse(try String(contentsOf: url, encoding: .utf8).contains("discard-me"))
        }
    }

    func testIncompatiblePollPreservesLastSuccessAndHistoryUntilRecovery() throws {
        let root = try temporaryDirectory()
        let store = ClaudeUsageCacheStore(fileURL: root.appendingPathComponent("claude-usage.json"))
        let previous = Int(Date().timeIntervalSince1970) - 60
        let good = ClaudeStatusLineSnapshot(
            observedAt: previous, fiveHour: nil,
            sevenDay: try ClaudeUsageWindowSnapshot(usedPercent: 12, resetsAt: previous + 3600)
        )
        try store.record(good)
        let history = try store.readHistory()
        XCTAssertEqual(history.samples.count, 1)

        func poll(_ report: String) throws -> Int32 {
            let data = try JSONSerialization.data(withJSONObject: [
                "type": "result", "is_error": false, "num_turns": 0, "total_cost_usd": 0, "result": report
            ])
            try writeExecutable("printf '%s' '\(String(decoding: data, as: UTF8.self))'", to: root.appendingPathComponent("claude"))
            return try runPoll(in: root)
        }

        for (message, code) in [
            ("Current week: unavailable · discard-me", "claude_query_failed"),
            ("Rate-limited · discard-me", "claude_limits_unavailable")
        ] {
            XCTAssertEqual(try poll("Current session: 40% used\n\(message)"), 1)
            let failed = try store.read()
            XCTAssertEqual(failed.usage, good)
            XCTAssertEqual(failed.lastUsageObservedAt, previous)
            XCTAssertEqual(failed.issue?.code, code)
            XCTAssertEqual(try store.readHistory(), history)
            XCTAssertFalse(try String(contentsOf: store.fileURL, encoding: .utf8).contains("discard-me"))
        }
        XCTAssertEqual(try poll("Current week (All Models): 82% remaining"), 0)
        let recovered = try store.read()
        XCTAssertNil(recovered.issue)
        XCTAssertEqual(recovered.usage?.sevenDay?.usedPercent, 18)
        XCTAssertNil(recovered.usage?.fiveHour)
        XCTAssertEqual(try store.readHistory(), history)
    }

    func testMissingCLIAndActivityOnlyReportGiveActionableErrors() throws {
        let root = try temporaryDirectory()
        let store = ClaudeUsageCacheStore(fileURL: root.appendingPathComponent("claude-usage.json"))
        for (code, title) in [("claude_cli_missing", "Claude Code 설치 필요"),
                              ("claude_limits_unavailable", "한도 미제공")] {
            XCTAssertEqual(try runPoll(in: root), 1)
            let cache = try store.read()
            XCTAssertNil(cache.lastUsageObservedAt)
            XCTAssertNil(cache.usage)
            XCTAssertEqual(cache.issue?.code, code)
            let preview = ClaudeUsagePreviewState(
                isEnabled: true, cacheSnapshot: cache, history: .empty, loadIssue: nil
            )
            XCTAssertEqual(preview.statusTitle(now: Date()), title)
            XCTAssertTrue(preview.waitingDetail(now: Date()).contains("Claude Code"))
            try writeExecutable("""
                printf '%s' '{"type":"result","is_error":false,"num_turns":0,"total_cost_usd":0,"result":"93% activity"}'
                """, to: root.appendingPathComponent("claude"))
        }
    }

    func testPollCapsOutputAndDoesNotForwardUntrustedOutput() throws {
        let root = try temporaryDirectory()
        try writeExecutable("exec /bin/dd if=/dev/zero bs=16384 count=65", to: root.appendingPathComponent("claude"))
        XCTAssertEqual(try runPoll(in: root), 1)
        let store = ClaudeUsageCacheStore(fileURL: root.appendingPathComponent("claude-usage.json"))
        XCTAssertEqual(try store.read().issue?.code, "claude_query_failed")
        XCTAssertNil(try store.read().lastUsageObservedAt)
        XCTAssertFalse(try String(contentsOf: store.fileURL, encoding: .utf8).contains("discard-me"))
    }

    private func runPoll(in root: URL) throws -> Int32 {
        let process = Process()
        process.executableURL = bridge
        process.arguments = ["status", "--write-cache", "--test-cache-directory", root.path]
        process.environment = ["MACDOG_TEST_UNRELATED": "discard-me", "HOME": root.path, "PATH": "/usr/bin:/bin"]
        process.standardInput = FileHandle.nullDevice
        let output = Pipe()
        process.standardError = output
        process.standardOutput = output
        try process.run()
        let result = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        XCTAssertTrue(result.isEmpty, "The background writer must not print the CLI response")
        return process.terminationStatus
    }

    private func temporaryDirectory() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: root) }
        return root
    }

    private func writeExecutable(_ body: String, to url: URL) throws {
        try Data(("#!/bin/sh\n" + body + "\n").utf8).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
    }

    private func runShell(_ command: String, in root: URL, input: String = "") throws -> Data {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", command]
        process.environment = ["HOME": root.path, "PATH": root.path, "BRIDGE": bridge.path]
        process.currentDirectoryURL = root
        let stdin = Pipe()
        let stdout = Pipe()
        process.standardInput = stdin
        process.standardOutput = stdout
        try process.run()
        try stdin.fileHandleForWriting.write(contentsOf: Data(input.utf8))
        try stdin.fileHandleForWriting.close()
        let result = stdout.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0)
        return result
    }
}
