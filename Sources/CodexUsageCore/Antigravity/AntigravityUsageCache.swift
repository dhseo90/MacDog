import Darwin
import Foundation

public enum AntigravityUsageCacheStatus: String, Equatable, Sendable {
    case waiting
    case available
    case stale
    case error
}

public struct AntigravityUsageCacheIssue: Codable, Equatable, Sendable {
    public let code: String
    public let recordedAt: Int

    public init(code: String, recordedAt: Int) {
        self.code = code
        self.recordedAt = recordedAt
    }
}

public struct AntigravityUsageCacheSnapshot: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1
    public static let allowedSource = "agy-cli-usage"

    public let schemaVersion: Int
    public let source: String
    public let fetchedAt: Int
    public let lastUsageObservedAt: Int?
    public let staleAfterSeconds: Int
    public let groupName: String?
    public let weekly: AntigravityUsageWindow?
    public let fiveHour: AntigravityUsageWindow?
    public let additionalGroups: [AntigravityUsageGroupSnapshot]
    public let issue: AntigravityUsageCacheIssue?

    public init(
        schemaVersion: Int = Self.currentSchemaVersion,
        source: String = Self.allowedSource,
        fetchedAt: Int,
        lastUsageObservedAt: Int?,
        staleAfterSeconds: Int,
        groupName: String? = nil,
        weekly: AntigravityUsageWindow?,
        fiveHour: AntigravityUsageWindow? = nil,
        additionalGroups: [AntigravityUsageGroupSnapshot] = [],
        issue: AntigravityUsageCacheIssue?
    ) {
        self.schemaVersion = schemaVersion
        self.source = source == Self.allowedSource ? source : Self.allowedSource
        self.fetchedAt = fetchedAt
        self.lastUsageObservedAt = lastUsageObservedAt
        self.staleAfterSeconds = staleAfterSeconds
        self.groupName = groupName
        self.weekly = weekly
        self.fiveHour = fiveHour
        self.additionalGroups = additionalGroups
        self.issue = issue
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        let decodedSource = try container.decode(String.self, forKey: .source)
        source = decodedSource == Self.allowedSource ? decodedSource : Self.allowedSource
        fetchedAt = try container.decode(Int.self, forKey: .fetchedAt)
        lastUsageObservedAt = try container.decodeIfPresent(Int.self, forKey: .lastUsageObservedAt)
        staleAfterSeconds = try container.decode(Int.self, forKey: .staleAfterSeconds)
        groupName = try container.decodeIfPresent(String.self, forKey: .groupName)
        weekly = try container.decodeIfPresent(AntigravityUsageWindow.self, forKey: .weekly)
        fiveHour = try container.decodeIfPresent(AntigravityUsageWindow.self, forKey: .fiveHour)
        additionalGroups = try container.decodeIfPresent([AntigravityUsageGroupSnapshot].self, forKey: .additionalGroups) ?? []
        issue = try container.decodeIfPresent(AntigravityUsageCacheIssue.self, forKey: .issue)
    }

    public func status(now: Date = Date()) -> AntigravityUsageCacheStatus {
        if issue != nil { return .error }
        guard weekly != nil, let lastUsageObservedAt else { return .waiting }
        let timestamp = Int(now.timeIntervalSince1970)
        if timestamp - lastUsageObservedAt > staleAfterSeconds {
            return .stale
        }
        if let resetsAt = weekly?.resetsAt, resetsAt <= timestamp {
            return .stale
        }
        return .available
    }

    public func freshWeekly(now: Date = Date()) -> AntigravityUsageWindow? {
        guard status(now: now) == .available else { return nil }
        return weekly
    }

    public func freshFiveHour(now: Date = Date()) -> AntigravityUsageWindow? {
        guard status(now: now) == .available, let fiveHour else { return nil }
        let timestamp = Int(now.timeIntervalSince1970)
        if let resetsAt = fiveHour.resetsAt, resetsAt <= timestamp {
            return nil
        }
        return fiveHour
    }

    /// Gauge and panel keep the last known weekly window after a failure; runner, menu-bar %, and alerts use `freshWeekly`.
    public func displayedWeekly(now: Date = Date()) -> AntigravityUsageWindow? {
        if issue != nil { return weekly }
        return freshWeekly(now: now)
    }

    public func displayedFiveHour(now: Date = Date()) -> AntigravityUsageWindow? {
        if issue != nil {
            guard let fiveHour else { return nil }
            let timestamp = Int(now.timeIntervalSince1970)
            if let resetsAt = fiveHour.resetsAt, resetsAt <= timestamp {
                return nil
            }
            return fiveHour
        }
        return freshFiveHour(now: now)
    }

    public func freshMaxUsedPercent(now: Date = Date()) -> Double? {
        guard let weekly = freshWeekly(now: now) else { return nil }
        return max(weekly.usedPercent, freshFiveHour(now: now)?.usedPercent ?? 0)
    }

    public func displayedAdditionalGroups(now: Date = Date()) -> [AntigravityUsageGroupSnapshot] {
        guard issue != nil || status(now: now) == .available else { return [] }
        let timestamp = Int(now.timeIntervalSince1970)
        return additionalGroups.map { group in
            let validFiveHour: AntigravityUsageWindow?
            if let fiveHour = group.fiveHour,
               fiveHour.resetsAt.map({ $0 > timestamp }) ?? true {
                validFiveHour = fiveHour
            } else {
                validFiveHour = nil
            }
            return AntigravityUsageGroupSnapshot(
                name: group.name,
                weekly: group.weekly,
                fiveHour: validFiveHour
            )
        }
    }
}

public enum AntigravityUsageIngestResult: Equatable, Sendable {
    case stored(AntigravityUsageSnapshot)
    case failed(code: String)
}

public struct AntigravityUsageStoredState: Equatable, Sendable {
    public let cacheSnapshot: AntigravityUsageCacheSnapshot?
    public let history: CodexUsageWeeklyHistory

    public init(
        cacheSnapshot: AntigravityUsageCacheSnapshot?,
        history: CodexUsageWeeklyHistory
    ) {
        self.cacheSnapshot = cacheSnapshot
        self.history = history
    }
}

public struct AntigravityUsageCacheStore {
    public static let defaultRefreshIntervalSeconds = CodexUsageCacheStore.cacheAgentRefreshIntervalSeconds
    public static let defaultStaleAfterSeconds = 600
    public static let defaultSource = AntigravityUsageCacheSnapshot.allowedSource

    public let fileURL: URL
    public let historyFileURL: URL
    private let lockFileURL: URL
    private let fileManager: FileManager
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder
    private let dateProvider: () -> Date
    private let dataWriter: (Data, URL, Data.WritingOptions) throws -> Void
    private static let processLock = NSLock()

    public init(
        fileURL: URL = Self.defaultFileURL(),
        historyFileURL: URL? = nil,
        fileManager: FileManager = .default,
        dateProvider: @escaping () -> Date = Date.init,
        dataWriter: @escaping (Data, URL, Data.WritingOptions) throws -> Void = {
            try $0.write(to: $1, options: $2)
        }
    ) {
        self.fileURL = fileURL
        self.historyFileURL = historyFileURL ?? AntigravityUsageHistoryStore.defaultFileURL(
            adjacentToCacheFileURL: fileURL
        )
        self.lockFileURL = fileURL.deletingLastPathComponent()
            .appendingPathComponent("antigravity-usage.lock")
        self.fileManager = fileManager
        self.dateProvider = dateProvider
        self.encoder = JSONEncoder()
        self.encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        self.decoder = JSONDecoder()
        self.dataWriter = dataWriter
    }

    public static func defaultFileURL() -> URL {
        CodexUsageCacheStore.defaultApplicationSupportDirectoryURL()
            .appendingPathComponent("antigravity-usage.json")
    }

    public func read() throws -> AntigravityUsageCacheSnapshot {
        try withFileLock(type: Int16(F_RDLCK)) {
            try readCacheUnlocked()
        }
    }

    public func readHistory() throws -> CodexUsageWeeklyHistory {
        try withFileLock(type: Int16(F_RDLCK)) {
            try readHistoryUnlocked()
        }
    }

    public func readState() throws -> AntigravityUsageStoredState {
        try withFileLock(type: Int16(F_RDLCK)) {
            let cacheSnapshot = fileManager.fileExists(atPath: fileURL.path)
                ? try readCacheUnlocked()
                : nil
            return AntigravityUsageStoredState(
                cacheSnapshot: cacheSnapshot,
                history: try readHistoryUnlocked()
            )
        }
    }

    public func record(
        _ usage: AntigravityUsageSnapshot,
        at timestamp: Int? = nil,
        staleAfterSeconds: Int = Self.defaultStaleAfterSeconds
    ) throws -> AntigravityUsageIngestResult {
        let fetchedAt = timestamp ?? Int(dateProvider().timeIntervalSince1970)
        try withFileLock(type: Int16(F_WRLCK)) {
            if let resetsAt = usage.weekly.resetsAt, resetsAt > 0 {
                let sample = CodexUsageWeeklyHistorySample(
                    recordedAt: fetchedAt,
                    usedPercent: usage.weekly.usedPercent,
                    remainingPercent: usage.weekly.remainingPercent,
                    resetsAt: resetsAt,
                    windowDurationMins: 10_080
                )
                _ = try AntigravityUsageHistoryStore(
                    fileURL: historyFileURL,
                    fileManager: fileManager,
                    dataWriter: dataWriter
                ).append([sample])
            }
            try write(AntigravityUsageCacheSnapshot(
                fetchedAt: fetchedAt,
                lastUsageObservedAt: fetchedAt,
                staleAfterSeconds: staleAfterSeconds,
                groupName: usage.groupName,
                weekly: usage.weekly,
                fiveHour: usage.fiveHour,
                additionalGroups: usage.additionalGroups,
                issue: nil
            ))
        }
        return .stored(usage)
    }

    public func recordFailure(
        code: String,
        at timestamp: Int? = nil,
        staleAfterSeconds: Int = Self.defaultStaleAfterSeconds
    ) throws -> AntigravityUsageIngestResult {
        let fetchedAt = timestamp ?? Int(dateProvider().timeIntervalSince1970)
        let sanitized = Self.sanitizedIssueCode(code)
        try withFileLock(type: Int16(F_WRLCK)) {
            let existing = try? readCacheUnlocked()
            try write(AntigravityUsageCacheSnapshot(
                fetchedAt: fetchedAt,
                lastUsageObservedAt: existing?.lastUsageObservedAt,
                staleAfterSeconds: staleAfterSeconds,
                groupName: existing?.groupName,
                weekly: existing?.weekly,
                fiveHour: existing?.fiveHour,
                additionalGroups: existing?.additionalGroups ?? [],
                issue: AntigravityUsageCacheIssue(code: sanitized, recordedAt: fetchedAt)
            ))
        }
        return .failed(code: sanitized)
    }

    private func write(_ snapshot: AntigravityUsageCacheSnapshot) throws {
        try AntigravityFileStorage.writeAtomic(
            snapshot,
            to: fileURL,
            encoder: encoder,
            fileManager: fileManager,
            dataWriter: dataWriter
        )
    }

    private func readCacheUnlocked() throws -> AntigravityUsageCacheSnapshot {
        try decoder.decode(AntigravityUsageCacheSnapshot.self, from: Data(contentsOf: fileURL))
    }

    private func readHistoryUnlocked() throws -> CodexUsageWeeklyHistory {
        try AntigravityUsageHistoryStore(
            fileURL: historyFileURL,
            fileManager: fileManager,
            dataWriter: dataWriter
        ).read()
    }

    private func withFileLock<T>(
        type: Int16,
        _ body: () throws -> T
    ) throws -> T {
        try AntigravityFileStorage.withFileLock(
            lockFileURL: lockFileURL,
            processLock: Self.processLock,
            fileManager: fileManager,
            type: type,
            body
        )
    }

    private static func sanitizedIssueCode(_ code: String) -> String {
        switch code {
        case "cli-not-found",
             "auth-required",
             "timeout",
             "command-failed",
             "decode-failed",
             "payload-too-large",
             "weekly-window-missing",
             "invalid-remaining-fraction",
             "usage-unavailable":
            return code
        default:
            return "unknown_error"
        }
    }
}
