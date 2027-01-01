import CodexUsageCore
import Darwin
import Foundation

enum ClaudeUsageCommand {
    private enum Failure: String, Error {
        case missing = "claude_cli_missing"
        case timeout = "claude_query_timeout"
        case failed = "claude_query_failed"
        case unavailable = "claude_limits_unavailable"
    }

    static func refresh(store: ClaudeUsageCacheStore, testDirectory: URL?) throws -> Bool {
        let observedAt = Int(Date().timeIntervalSince1970)
        let snapshot: ClaudeStatusLineSnapshot
        do {
            let data = try query(executable: executable(testDirectory: testDirectory))
            snapshot = try ClaudeUsageReport.snapshot(from: data, observedAt: observedAt)
        } catch {
            let reason: Failure
            switch error {
            case let failure as Failure: reason = failure
            case ClaudeUsageReport.Failure.unavailable: reason = .unavailable
            default: reason = .failed
            }
            try store.recordFailure(code: reason.rawValue, at: observedAt)
            return false
        }
        try store.record(snapshot)
        return true
    }

    private static func executable(testDirectory: URL?) throws -> URL {
        let files = FileManager.default
        let candidates = testDirectory.map { [$0.appendingPathComponent("claude")] } ?? [
            files.homeDirectoryForCurrentUser.appendingPathComponent(".local/bin/claude"),
            URL(fileURLWithPath: "/opt/homebrew/bin/claude"),
            URL(fileURLWithPath: "/usr/local/bin/claude")
        ]
        guard let url = candidates.first(where: { files.isExecutableFile(atPath: $0.path) }) else {
            throw Failure.missing
        }
        return url
    }

    private static func query(executable: URL) throws -> Data {
        let process = Process()
        process.executableURL = executable
        process.currentDirectoryURL = URL(fileURLWithPath: "/", isDirectory: true)
        process.arguments = [
            "--safe-mode", "--print", "--no-session-persistence", "--restricted",
            "--strict-mcp-config", "--tools", "", "--output-format", "json", "/usage"
        ]
        var environment = ProcessInfo.processInfo.environment.filter {
            ["HOME", "USER", "LOGNAME", "TMPDIR"].contains($0.key)
        }
        environment["PATH"] = "/usr/bin:/bin:/opt/homebrew/bin:/usr/local/bin"
        environment["LANG"] = "en_US.UTF-8"
        environment["DISABLE_AUTOUPDATER"] = "1"
        environment["NO_COLOR"] = "1"
        process.environment = environment
        let output = Pipe()
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        let finished = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in finished.signal() }
        try process.run()
        defer {
            if process.isRunning {
                process.terminate()
                if finished.wait(timeout: .now() + 0.5) == .timedOut, process.isRunning {
                    kill(process.processIdentifier, SIGKILL)
                }
            }
        }

        // Bound both the pipe read and process exit, including a child holding stdout open.
        let deadline = DispatchTime.now() + 20
        var descriptor = pollfd(fd: output.fileHandleForReading.fileDescriptor, events: Int16(POLLIN), revents: 0)
        var buffer = [UInt8](repeating: 0, count: 16_384)
        var data = Data()
        while DispatchTime.now() < deadline {
            let ready = poll(&descriptor, 1, 100)
            if ready == 0 || (ready < 0 && errno == EINTR) { continue }
            guard ready > 0 else { throw Failure.failed }
            let count = read(descriptor.fd, &buffer, buffer.count)
            if count < 0 && errno == EINTR { continue }
            guard count >= 0 else { throw Failure.failed }
            if count == 0 {
                guard finished.wait(timeout: deadline) == .success else { throw Failure.timeout }
                guard process.terminationStatus == 0 else { throw Failure.failed }
                return data
            }
            guard data.count + count <= ClaudeUsageCacheStore.maximumStatusLineBytes else { throw Failure.failed }
            data.append(contentsOf: buffer.prefix(count))
        }
        throw Failure.timeout
    }
}
