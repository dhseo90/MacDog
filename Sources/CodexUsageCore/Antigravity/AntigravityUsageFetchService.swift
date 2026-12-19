import Foundation

public struct AntigravityUsageCommandOutput: Equatable, Sendable {
    public let exitCode: Int32
    public let stdout: Data
    public let stderr: Data

    public init(exitCode: Int32, stdout: Data, stderr: Data = Data()) {
        self.exitCode = exitCode
        self.stdout = stdout
        self.stderr = stderr
    }
}

public enum AntigravityUsageCommandError: Error, Equatable, Sendable {
    case timedOut
    case launchFailed
}

public protocol AntigravityUsageCommandRunning {
    func run(
        executableURL: URL,
        arguments: [String],
        timeout: TimeInterval
    ) throws -> AntigravityUsageCommandOutput
}

/// Runs `agy usage --json` via `AntigravityCLIResolver` and persists sanitized cache/history.
public struct AntigravityUsageFetchService {
    public static let defaultTimeout: TimeInterval = 30

    private let store: AntigravityUsageCacheStore
    private let resolver: AntigravityCLIResolver
    private let runner: any AntigravityUsageCommandRunning
    private let timeout: TimeInterval

    public init(
        store: AntigravityUsageCacheStore = AntigravityUsageCacheStore(),
        resolver: AntigravityCLIResolver = AntigravityCLIResolver(),
        runner: any AntigravityUsageCommandRunning = ProcessAntigravityUsageCommandRunner(),
        timeout: TimeInterval = AntigravityUsageFetchService.defaultTimeout
    ) {
        self.store = store
        self.resolver = resolver
        self.runner = runner
        self.timeout = timeout
    }

    public func writeCache() throws -> AntigravityUsageIngestResult {
        let executableURL: URL
        do {
            executableURL = try resolver.resolve()
        } catch {
            return try store.recordFailure(code: "cli-not-found")
        }

        let output: AntigravityUsageCommandOutput
        do {
            output = try runner.run(
                executableURL: executableURL,
                arguments: ["usage", "--json"],
                timeout: timeout
            )
        } catch AntigravityUsageCommandError.timedOut {
            return try store.recordFailure(code: "timeout")
        } catch {
            return try store.recordFailure(code: "command-failed")
        }

        guard output.exitCode == 0 else {
            let code = Self.isAuthRequired(stdout: output.stdout, stderr: output.stderr)
                ? "auth-required"
                : "command-failed"
            return try store.recordFailure(code: code)
        }

        do {
            let snapshot = try AntigravityUsageParser.snapshot(from: output.stdout)
            return try store.record(snapshot)
        } catch let error as AntigravityUsageParseError {
            return try store.recordFailure(code: error.cacheCode)
        } catch {
            return try store.recordFailure(code: "decode-failed")
        }
    }

    private static func isAuthRequired(stdout: Data, stderr: Data) -> Bool {
        let combined = [
            String(data: stderr, encoding: .utf8),
            String(data: stdout, encoding: .utf8)
        ]
        .compactMap(\.self)
        .joined(separator: "\n")
        .lowercased()

        return combined.contains("please sign in")
            || combined.contains("not signed in")
            || combined.contains("login required")
            || combined.contains("unauthenticated")
    }
}

public struct ProcessAntigravityUsageCommandRunner: AntigravityUsageCommandRunning {
    public init() {}

    public func run(
        executableURL: URL,
        arguments: [String],
        timeout: TimeInterval
    ) throws -> AntigravityUsageCommandOutput {
        let process = Process()
        process.executableURL = executableURL
        process.arguments = arguments

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        let state = OutputBox()
        let group = DispatchGroup()
        let terminationSemaphore = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in
            terminationSemaphore.signal()
        }

        do {
            try process.run()
        } catch {
            throw AntigravityUsageCommandError.launchFailed
        }

        group.enter()
        DispatchQueue.global(qos: .utility).async {
            let data = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
            state.setStdout(data)
            group.leave()
        }

        group.enter()
        DispatchQueue.global(qos: .utility).async {
            let data = stderrPipe.fileHandleForReading.readDataToEndOfFile()
            state.setStderr(data)
            group.leave()
        }

        let effectiveTimeout = max(timeout, 0.05)
        let waitResult = terminationSemaphore.wait(timeout: .now() + effectiveTimeout)
        if waitResult == .timedOut {
            if process.isRunning {
                process.terminate()
            }
            _ = terminationSemaphore.wait(timeout: .now() + 0.5)
            if process.isRunning {
                kill(process.processIdentifier, SIGKILL)
            }
            throw AntigravityUsageCommandError.timedOut
        }

        group.wait()
        return AntigravityUsageCommandOutput(
            exitCode: process.terminationStatus,
            stdout: state.stdout,
            stderr: state.stderr
        )
    }

    private final class OutputBox: @unchecked Sendable {
        private let lock = NSLock()
        private var _stdout = Data()
        private var _stderr = Data()

        var stdout: Data {
            lock.lock()
            defer { lock.unlock() }
            return _stdout
        }

        var stderr: Data {
            lock.lock()
            defer { lock.unlock() }
            return _stderr
        }

        func setStdout(_ data: Data) {
            lock.lock()
            _stdout = data
            lock.unlock()
        }

        func setStderr(_ data: Data) {
            lock.lock()
            _stderr = data
            lock.unlock()
        }
    }
}
