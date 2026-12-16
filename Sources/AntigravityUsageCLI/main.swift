import CodexUsageCore
import Foundation

enum ExitCode: Int32 {
    case success = 0
    case usage = 2
    case failure = 1
}

struct CLI {
    let arguments: [String]
    let output: (String) -> Void
    let errorOutput: (String) -> Void

    func run() -> ExitCode {
        let command = arguments.dropFirst().first ?? "status"
        switch command {
        case "status":
            return runStatus(Array(arguments.dropFirst().dropFirst()))
        case "-h", "--help", "help":
            output(Self.help)
            return .success
        default:
            errorOutput("Unknown command: \(command)\n\n\(Self.help)")
            return .usage
        }
    }

    private func runStatus(_ args: [String]) -> ExitCode {
        var writeCache = false
        var timeout: TimeInterval = AntigravityUsageFetchService.defaultTimeout
        var cacheDirectory: URL?
        var agyPath: String?
        var index = 0

        while index < args.count {
            switch args[index] {
            case "--write-cache":
                writeCache = true
            case "--timeout":
                guard index + 1 < args.count,
                      let value = TimeInterval(args[index + 1]),
                      value > 0 else {
                    errorOutput("--timeout requires a positive number of seconds.")
                    return .usage
                }
                timeout = value
                index += 1
            case "--cache-directory":
                guard index + 1 < args.count else {
                    errorOutput("--cache-directory requires a directory path.")
                    return .usage
                }
                cacheDirectory = URL(fileURLWithPath: args[index + 1], isDirectory: true)
                index += 1
            case "--agy-path":
                guard index + 1 < args.count, !args[index + 1].isEmpty else {
                    errorOutput("--agy-path requires an executable path.")
                    return .usage
                }
                agyPath = args[index + 1]
                index += 1
            default:
                errorOutput("Unknown status option: \(args[index])")
                return .usage
            }
            index += 1
        }

        guard writeCache else {
            errorOutput("status requires --write-cache.")
            return .usage
        }

        let store: AntigravityUsageCacheStore
        if let cacheDirectory {
            guard let allowed = Self.allowedCacheStore(directory: cacheDirectory) else {
                errorOutput("cache directory is not allowed.")
                return .usage
            }
            store = allowed
        } else {
            store = AntigravityUsageCacheStore()
        }

        var environment = ProcessInfo.processInfo.environment
        if let agyPath {
            environment["AGY_CLI_PATH"] = agyPath
        }
        let resolver = AntigravityCLIResolver(environment: environment)

        do {
            let service = AntigravityUsageFetchService(
                store: store,
                resolver: resolver,
                runner: ProcessAntigravityUsageCommandRunner(),
                timeout: timeout
            )
            let result = try service.writeCache()
            output(Self.statusLine(for: result, store: store))
            if case .failed = result {
                return .failure
            }
            return .success
        } catch {
            errorOutput("Antigravity usage cache write failed.")
            return .failure
        }
    }

    private static func statusLine(
        for result: AntigravityUsageIngestResult,
        store: AntigravityUsageCacheStore
    ) -> String {
        switch result {
        case .stored(let snapshot):
            var parts = ["Antigravity", "주간 \(Int(snapshot.weekly.usedPercent.rounded()))%"]
            if let fiveHour = snapshot.fiveHour {
                parts.append("5시간 \(Int(fiveHour.usedPercent.rounded()))%")
            }
            return parts.joined(separator: " · ")
        case .failed(let code):
            if let weekly = try? store.read().weekly {
                return "Antigravity · \(code) · 주간 \(Int(weekly.usedPercent.rounded()))%"
            }
            return "Antigravity · \(code)"
        }
    }

    private static func allowedCacheStore(directory: URL) -> AntigravityUsageCacheStore? {
        let requestedDirectory = directory.standardizedFileURL.resolvingSymlinksInPath()
        let allowedRoots = [
            FileManager.default.temporaryDirectory.standardizedFileURL.resolvingSymlinksInPath(),
            URL(fileURLWithPath: "/private/tmp", isDirectory: true)
                .standardizedFileURL
                .resolvingSymlinksInPath()
        ]
        let requestedPath = requestedDirectory.path.hasSuffix("/")
            ? requestedDirectory.path
            : requestedDirectory.path + "/"
        guard allowedRoots.contains(where: { root in
            let rootPath = root.path.hasSuffix("/") ? root.path : root.path + "/"
            return requestedPath.hasPrefix(rootPath) && requestedPath != rootPath
        }) else {
            return nil
        }
        return AntigravityUsageCacheStore(
            fileURL: requestedDirectory.appendingPathComponent("antigravity-usage.json"),
            historyFileURL: requestedDirectory.appendingPathComponent("antigravity-usage-history.json")
        )
    }

    static let help = """
    usage: macdog-antigravity-usage status --write-cache [--timeout SECONDS]

    Writes sanitized Antigravity quota windows from `agy usage --json` into antigravity-usage.json.
    --timeout is the CLI execution timeout in seconds (default 30).
    Does not print tokens or raw responses.
    """
}

exit(Int32(CLI(
    arguments: CommandLine.arguments,
    output: { FileHandle.standardOutput.write(Data(($0 + "\n").utf8)) },
    errorOutput: { FileHandle.standardError.write(Data(($0 + "\n").utf8)) }
).run().rawValue))
