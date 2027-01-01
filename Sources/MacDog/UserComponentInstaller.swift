import CodexUsageCore
import Darwin
import Foundation

struct UserComponentInstaller {
    static let cacheLabel = "com.dhseo.macdog.usage-cache"
    static let claudeCacheLabel = "com.dhseo.macdog.claude-usage-cache"
    static let grokCacheLabel = "com.dhseo.macdog.grok-usage-cache"
    static let antigravityCacheLabel = "com.dhseo.macdog.antigravity-usage-cache"
    static let firstRunHelperPromptDismissedKey = "firstRunHelperPromptDismissed"

    private let appBundleURL: URL
    private let homeDirectory: URL
    private let fileManager: FileManager
    private let launchctlRunner: ([String]) throws -> String

    init(
        appBundleURL: URL = Bundle.main.bundleURL,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        fileManager: FileManager = .default,
        launchctlRunner: @escaping ([String]) throws -> String = Self.runLaunchctl
    ) {
        self.appBundleURL = appBundleURL.standardizedFileURL
        self.homeDirectory = homeDirectory
        self.fileManager = fileManager
        self.launchctlRunner = launchctlRunner
    }

    static func shouldManage(appBundleURL: URL = Bundle.main.bundleURL, homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser) -> Bool {
        let path = appBundleURL.standardizedFileURL.path
        let userApplicationsPath = homeDirectory
            .appendingPathComponent("Applications", isDirectory: true)
            .appendingPathComponent("MacDog.app", isDirectory: true)
            .standardizedFileURL
            .path
        return path == "/Applications/MacDog.app" || path == userApplicationsPath
    }

    func installOrRepair(
        loginLaunchEnabled: Bool,
        usageProviderMode: UsageProviderMode,
        usageProviderSelection: UsageProviderSelection? = nil
    ) throws {
        guard Self.shouldManage(appBundleURL: appBundleURL, homeDirectory: homeDirectory) else { return }
        guard fileManager.isExecutableFile(atPath: bundledCLIURL.path) else {
            throw UserComponentInstallerError.missingBundledCLI(bundledCLIURL.path)
        }

        try fileManager.createDirectory(at: binDirectoryURL, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: launchAgentDirectoryURL, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: logDirectoryURL, withIntermediateDirectories: true)

        try installCLISymlink()
        if let usageProviderSelection {
            try synchronizeUsageCacheAgent(for: usageProviderSelection, mode: usageProviderMode)
        } else {
            try synchronizeUsageCacheAgent(for: usageProviderMode)
        }
        try installLoginLaunchIfNeeded(isEnabled: loginLaunchEnabled)
    }

    static func cacheAgentAction(for mode: UsageProviderMode) -> UsageCacheAgentAction {
        cacheAgentAction(for: .exclusive(for: mode))
    }

    static func grokCacheAgentAction(for mode: UsageProviderMode) -> UsageCacheAgentAction {
        grokCacheAgentAction(for: .exclusive(for: mode))
    }

    static func cacheAgentAction(for selection: UsageProviderSelection) -> UsageCacheAgentAction {
        UsageCacheAgentAction(.codex, enabled: selection.enabled)
    }

    static func grokCacheAgentAction(for selection: UsageProviderSelection) -> UsageCacheAgentAction {
        UsageCacheAgentAction(.grok, enabled: selection.enabled)
    }

    static func antigravityCacheAgentAction(for mode: UsageProviderMode) -> UsageCacheAgentAction {
        antigravityCacheAgentAction(for: .exclusive(for: mode))
    }

    static func antigravityCacheAgentAction(for selection: UsageProviderSelection) -> UsageCacheAgentAction {
        UsageCacheAgentAction(.antigravity, enabled: selection.enabled)
    }

    func synchronizeUsageCacheAgent(for mode: UsageProviderMode) throws {
        try synchronizeUsageCacheAgent(for: .exclusive(for: mode))
    }

    func synchronizeUsageCacheAgent(
        for selection: UsageProviderSelection,
        mode: UsageProviderMode? = nil,
        previousProviders: UsageProviderMask? = nil
    ) throws {
        guard Self.shouldManage(appBundleURL: appBundleURL, homeDirectory: homeDirectory) else { return }
        let enabled = selection.cacheAgentProviders(for: mode)
        // Repair all jobs at launch. A settings change should only touch the affected writers.
        let changes = previousProviders.map { enabled.symmetricDifference($0) } ?? .visible
        let jobs: [(UsageProviderMask, () throws -> Void, () throws -> Void)] = [
            (.codex, installCacheLaunchAgentIfNeeded, removeCacheLaunchAgentIfPresent),
            (.grok, installGrokCacheLaunchAgentIfNeeded, removeGrokCacheLaunchAgentIfPresent),
            (.antigravity, installAntigravityCacheLaunchAgentIfNeeded, removeAntigravityCacheLaunchAgentIfPresent),
            (.claude, installClaudeCacheLaunchAgent, removeClaudeCacheLaunchAgent)
        ]
        var firstError: Error?
        for (provider, install, remove) in jobs where changes.contains(provider) {
            do {
                switch UsageCacheAgentAction(provider, enabled: enabled) {
                case .install:
                    try fileManager.createDirectory(at: launchAgentDirectoryURL, withIntermediateDirectories: true)
                    try fileManager.createDirectory(at: logDirectoryURL, withIntermediateDirectories: true)
                    try install()
                case .remove:
                    try remove()
                }
            } catch {
                if firstError == nil { firstError = error }
            }
        }
        if let firstError { throw firstError }
    }

    private var claudeCachePlistURL: URL {
        launchAgentDirectoryURL.appendingPathComponent("\(Self.claudeCacheLabel).plist")
    }

    private func installClaudeCacheLaunchAgent() throws {
        let cli = appBundleURL.appendingPathComponent("Contents/MacOS/macdog-claude-statusline")
        guard fileManager.isExecutableFile(atPath: cli.path) else {
            throw UserComponentInstallerError.missingBundledClaudeCLI(cli.path)
        }
        let plist: [String: Any] = [
            "Label": Self.claudeCacheLabel,
            "ProgramArguments": [cli.path, "status", "--write-cache"],
            "RunAtLoad": true,
            "StartInterval": CodexUsageCacheStore.cacheAgentRefreshIntervalSeconds,
            "ProcessType": "Background",
            "StandardOutPath": "/dev/null",
            "StandardErrorPath": "/dev/null"
        ]
        try installLaunchAgentPlist(
            PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0),
            at: claudeCachePlistURL
        )
    }

    private func removeClaudeCacheLaunchAgent() throws {
        try removeLaunchAgentIfPresent(label: Self.claudeCacheLabel, plistURL: claudeCachePlistURL)
    }

    static func cachePlistData(
        appCLIPath: String,
        logDirectoryPath: String,
        mirrorWidgetCache: Bool = false,
        codexCLIPath: String? = nil
    ) throws -> Data {
        var programArguments = [
            appCLIPath,
            "status",
            "--write-cache"
        ]
        if mirrorWidgetCache {
            programArguments.append("--mirror-cache")
        }
        programArguments.append(contentsOf: [
            "--timeout",
            String(Int(CodexUsageCacheRefreshPolicy.requestTimeout))
        ])

        var plist: [String: Any] = [
            "Label": cacheLabel,
            "ProgramArguments": programArguments,
            "RunAtLoad": true,
            "StartInterval": CodexUsageCacheStore.cacheAgentRefreshIntervalSeconds,
            "StandardOutPath": "\(logDirectoryPath)/cache.out.log",
            "StandardErrorPath": "\(logDirectoryPath)/cache.err.log"
        ]
        if let codexCLIPath, !codexCLIPath.isEmpty {
            plist["EnvironmentVariables"] = ["CODEX_CLI_PATH": codexCLIPath]
        }
        return try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
    }

    static func grokCachePlistData(
        appCLIPath: String,
        logDirectoryPath: String
    ) throws -> Data {
        let plist: [String: Any] = [
            "Label": grokCacheLabel,
            "ProgramArguments": [
                appCLIPath,
                "status",
                "--write-cache",
                "--timeout",
                String(Int(GrokUsageCacheRefreshPolicy.requestTimeout))
            ],
            "RunAtLoad": true,
            "StartInterval": CodexUsageCacheStore.cacheAgentRefreshIntervalSeconds,
            "StandardOutPath": "\(logDirectoryPath)/grok-cache.out.log",
            "StandardErrorPath": "\(logDirectoryPath)/grok-cache.err.log"
        ]
        return try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
    }

    static func antigravityCachePlistData(
        appCLIPath: String,
        logDirectoryPath: String
    ) throws -> Data {
        let plist: [String: Any] = [
            "Label": antigravityCacheLabel,
            "ProgramArguments": [
                appCLIPath,
                "status",
                "--write-cache",
                "--timeout",
                String(Int(AntigravityUsageCacheRefreshPolicy.requestTimeout))
            ],
            "RunAtLoad": true,
            "StartInterval": AntigravityUsageCacheStore.defaultRefreshIntervalSeconds,
            "StandardOutPath": "\(logDirectoryPath)/antigravity-cache.out.log",
            "StandardErrorPath": "\(logDirectoryPath)/antigravity-cache.err.log"
        ]
        return try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
    }

    private var bundledCLIURL: URL {
        appBundleURL
            .appendingPathComponent("Contents", isDirectory: true)
            .appendingPathComponent("MacOS", isDirectory: true)
            .appendingPathComponent("codex-usage")
    }

    private var bundledGrokCLIURL: URL {
        appBundleURL
            .appendingPathComponent("Contents", isDirectory: true)
            .appendingPathComponent("MacOS", isDirectory: true)
            .appendingPathComponent("macdog-grok-usage")
    }

    private var bundledAntigravityCLIURL: URL {
        appBundleURL
            .appendingPathComponent("Contents", isDirectory: true)
            .appendingPathComponent("MacOS", isDirectory: true)
            .appendingPathComponent("macdog-antigravity-usage")
    }

    private var bundledWidgetExtensionURL: URL {
        appBundleURL
            .appendingPathComponent("Contents", isDirectory: true)
            .appendingPathComponent("PlugIns", isDirectory: true)
            .appendingPathComponent("MacDogWidgetExtension.appex", isDirectory: true)
    }

    private var binDirectoryURL: URL {
        homeDirectory.appendingPathComponent("bin", isDirectory: true)
    }

    private var cliSymlinkURL: URL {
        binDirectoryURL.appendingPathComponent("codex-usage")
    }

    private var launchAgentDirectoryURL: URL {
        homeDirectory
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("LaunchAgents", isDirectory: true)
    }

    private var cachePlistURL: URL {
        launchAgentDirectoryURL.appendingPathComponent("\(Self.cacheLabel).plist")
    }

    private var grokCachePlistURL: URL {
        launchAgentDirectoryURL.appendingPathComponent("\(Self.grokCacheLabel).plist")
    }

    private var antigravityCachePlistURL: URL {
        launchAgentDirectoryURL.appendingPathComponent("\(Self.antigravityCacheLabel).plist")
    }

    private var logDirectoryURL: URL {
        homeDirectory
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Logs", isDirectory: true)
            .appendingPathComponent("MacDog", isDirectory: true)
    }

    private var guiTarget: String {
        "gui/\(getuid())"
    }

    func installCLISymlink() throws {
        if let existingTarget = try? fileManager.destinationOfSymbolicLink(atPath: cliSymlinkURL.path) {
            let existingTargetURL = Self.resolvedSymlinkDestination(
                existingTarget,
                relativeTo: cliSymlinkURL.deletingLastPathComponent()
            )
            guard Self.isMacDogCLISymlinkTarget(existingTargetURL) else {
                throw UserComponentInstallerError.cliSymlinkConflict(
                    path: cliSymlinkURL.path,
                    existingTarget: existingTargetURL.path
                )
            }
            guard existingTargetURL != bundledCLIURL.standardizedFileURL else { return }
            try fileManager.removeItem(at: cliSymlinkURL)
        } else if fileManager.fileExists(atPath: cliSymlinkURL.path) {
            throw UserComponentInstallerError.cliSymlinkConflict(
                path: cliSymlinkURL.path,
                existingTarget: nil
            )
        }
        try fileManager.createSymbolicLink(at: cliSymlinkURL, withDestinationURL: bundledCLIURL)
    }

    static func resolvedSymlinkDestination(_ destination: String, relativeTo directoryURL: URL) -> URL {
        if destination.hasPrefix("/") {
            return URL(fileURLWithPath: destination).standardizedFileURL
        }
        return directoryURL.appendingPathComponent(destination).standardizedFileURL
    }

    static func isMacDogCLISymlinkTarget(_ url: URL) -> Bool {
        let suffix = ["MacDog.app", "Contents", "MacOS", "codex-usage"]
        return Array(url.standardizedFileURL.pathComponents.suffix(suffix.count)) == suffix
    }

    private func installCacheLaunchAgentIfNeeded() throws {
        let plistData = try Self.cachePlistData(
            appCLIPath: bundledCLIURL.path,
            logDirectoryPath: logDirectoryURL.path,
            mirrorWidgetCache: fileManager.fileExists(atPath: bundledWidgetExtensionURL.path),
            codexCLIPath: CodexCLIPathStore(
                fileURL: homeDirectory
                    .appendingPathComponent("Library", isDirectory: true)
                    .appendingPathComponent("Application Support", isDirectory: true)
                    .appendingPathComponent("MacDog", isDirectory: true)
                    .appendingPathComponent(CodexCLIPathStore.fileName),
                launchAgentURL: cachePlistURL,
                fileManager: fileManager
            ).load()
        )
        let existingData = try? Data(contentsOf: cachePlistURL)
        guard existingData != plistData else {
            _ = try? launchctl(arguments: ["bootout", guiTarget, cachePlistURL.path])
            try launchctl(arguments: ["bootstrap", guiTarget, cachePlistURL.path])
            return
        }

        _ = try? launchctl(arguments: ["bootout", guiTarget, cachePlistURL.path])
        try plistData.write(to: cachePlistURL, options: .atomic)
        try launchctl(arguments: ["bootstrap", guiTarget, cachePlistURL.path])
    }

    private func removeCacheLaunchAgentIfPresent() throws {
        do {
            try launchctl(arguments: ["bootout", "\(guiTarget)/\(Self.cacheLabel)"])
        } catch {
            do {
                try launchctl(arguments: ["bootout", guiTarget, cachePlistURL.path])
            } catch {
                do {
                    try launchctl(arguments: ["print", "\(guiTarget)/\(Self.cacheLabel)"])
                    throw error
                } catch let verificationError {
                    guard Self.isMissingLaunchctlServiceError(verificationError) else {
                        throw verificationError
                    }
                }
            }
        }
        if fileManager.fileExists(atPath: cachePlistURL.path) {
            try fileManager.removeItem(at: cachePlistURL)
        }
    }

    private func installGrokCacheLaunchAgentIfNeeded() throws {
        guard fileManager.isExecutableFile(atPath: bundledGrokCLIURL.path) else {
            throw UserComponentInstallerError.missingBundledGrokCLI(bundledGrokCLIURL.path)
        }
        let plistData = try Self.grokCachePlistData(
            appCLIPath: bundledGrokCLIURL.path,
            logDirectoryPath: logDirectoryURL.path
        )
        let existingData = try? Data(contentsOf: grokCachePlistURL)
        guard existingData != plistData else {
            _ = try? launchctl(arguments: ["bootout", guiTarget, grokCachePlistURL.path])
            try launchctl(arguments: ["bootstrap", guiTarget, grokCachePlistURL.path])
            return
        }

        _ = try? launchctl(arguments: ["bootout", guiTarget, grokCachePlistURL.path])
        try plistData.write(to: grokCachePlistURL, options: .atomic)
        try launchctl(arguments: ["bootstrap", guiTarget, grokCachePlistURL.path])
    }

    private func removeGrokCacheLaunchAgentIfPresent() throws {
        try removeLaunchAgentIfPresent(label: Self.grokCacheLabel, plistURL: grokCachePlistURL)
    }

    private func installAntigravityCacheLaunchAgentIfNeeded() throws {
        guard fileManager.isExecutableFile(atPath: bundledAntigravityCLIURL.path) else {
            throw UserComponentInstallerError.missingBundledAntigravityCLI(bundledAntigravityCLIURL.path)
        }
        let plistData = try Self.antigravityCachePlistData(
            appCLIPath: bundledAntigravityCLIURL.path,
            logDirectoryPath: logDirectoryURL.path
        )
        try installLaunchAgentPlist(plistData, at: antigravityCachePlistURL)
    }

    private func removeAntigravityCacheLaunchAgentIfPresent() throws {
        try removeLaunchAgentIfPresent(label: Self.antigravityCacheLabel, plistURL: antigravityCachePlistURL)
    }

    private func installLaunchAgentPlist(_ plistData: Data, at plistURL: URL) throws {
        let existingData = try? Data(contentsOf: plistURL)
        guard existingData != plistData else {
            _ = try? launchctl(arguments: ["bootout", guiTarget, plistURL.path])
            try launchctl(arguments: ["bootstrap", guiTarget, plistURL.path])
            return
        }

        _ = try? launchctl(arguments: ["bootout", guiTarget, plistURL.path])
        try plistData.write(to: plistURL, options: .atomic)
        try launchctl(arguments: ["bootstrap", guiTarget, plistURL.path])
    }

    private func removeLaunchAgentIfPresent(label: String, plistURL: URL) throws {
        do {
            try launchctl(arguments: ["bootout", "\(guiTarget)/\(label)"])
        } catch {
            do {
                try launchctl(arguments: ["bootout", guiTarget, plistURL.path])
            } catch {
                do {
                    try launchctl(arguments: ["print", "\(guiTarget)/\(label)"])
                    throw error
                } catch let verificationError {
                    guard Self.isMissingLaunchctlServiceError(verificationError) else {
                        throw verificationError
                    }
                }
            }
        }
        if fileManager.fileExists(atPath: plistURL.path) {
            try fileManager.removeItem(at: plistURL)
        }
    }

    private func installLoginLaunchIfNeeded(isEnabled: Bool) throws {
        let controller = LoginLaunchController(
            appBundleURL: appBundleURL,
            homeDirectory: homeDirectory,
            fileManager: fileManager
        )
        let coordinator = LoginLaunchPreferenceCoordinator { enabled in
            try controller.setEnabled(enabled)
        }
        try coordinator.setEnabled(isEnabled)
    }

    @discardableResult
    private func launchctl(arguments: [String]) throws -> String {
        try launchctlRunner(arguments)
    }

    private static func runLaunchctl(arguments: [String]) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = arguments

        let outputPipe = Pipe()
        let errorPipe = Pipe()
        process.standardOutput = outputPipe
        process.standardError = errorPipe

        try process.run()
        process.waitUntilExit()

        let output = String(data: outputPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        let error = String(data: errorPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        guard process.terminationStatus == 0 else {
            throw UserComponentInstallerError.launchctlFailed(arguments.joined(separator: " "), (output + error).trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return output + error
    }

    private static func isMissingLaunchctlServiceError(_ error: Error) -> Bool {
        guard case UserComponentInstallerError.launchctlFailed(_, let detail) = error else {
            return false
        }
        let normalized = detail.lowercased()
        return normalized.contains("could not find service") ||
            normalized.contains("could not find specified service") ||
            normalized.contains("service not found")
    }
}

enum UsageCacheAgentAction: Equatable {
    case install
    case remove

    init(_ provider: UsageProviderMask, enabled: UsageProviderMask) {
        self = enabled.contains(provider) ? .install : .remove
    }
}

enum UserComponentInstallerError: LocalizedError, Equatable {
    case missingBundledCLI(String)
    case missingBundledClaudeCLI(String)
    case missingBundledGrokCLI(String)
    case missingBundledAntigravityCLI(String)
    case cliSymlinkConflict(path: String, existingTarget: String?)
    case launchctlFailed(String, String)

    var errorDescription: String? {
        switch self {
        case .missingBundledCLI(let path):
            return "번들 내부 codex-usage 실행 파일을 찾을 수 없습니다: \(path)"
        case .missingBundledClaudeCLI(let path):
            return "번들 내부 Claude 사용량 실행 파일을 찾을 수 없습니다. \(path)"
        case .missingBundledGrokCLI(let path):
            return "번들 내부 macdog-grok-usage 실행 파일을 찾을 수 없습니다: \(path)"
        case .missingBundledAntigravityCLI(let path):
            return "번들 내부 macdog-antigravity-usage 실행 파일을 찾을 수 없습니다: \(path)"
        case .cliSymlinkConflict(let path, let existingTarget):
            if let existingTarget {
                return "\(path)에 MacDog가 만들지 않은 codex-usage symlink가 있어 덮어쓰지 않았습니다: \(existingTarget)"
            }
            return "\(path)에 기존 파일이 있어 codex-usage symlink로 덮어쓰지 않았습니다."
        case .launchctlFailed(let command, let detail):
            if detail.isEmpty {
                return "사용자 자동 실행 설정 실패: launchctl \(command)"
            }
            return "사용자 자동 실행 설정 실패: launchctl \(command) · \(detail)"
        }
    }
}
