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
