import Darwin
import Foundation

enum AntigravityFileStorage {
    static func writeAtomic<T: Encodable>(
        _ value: T,
        to fileURL: URL,
        encoder: JSONEncoder,
        fileManager: FileManager,
        dataWriter: (Data, URL, Data.WritingOptions) throws -> Void
    ) throws {
        let directory = fileURL.deletingLastPathComponent()
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        try fileManager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        try dataWriter(try encoder.encode(value), fileURL, [.atomic])
        try fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
    }

    static func withFileLock<T>(
        lockFileURL: URL,
        processLock: NSLock,
        fileManager: FileManager,
        type: Int16,
        _ body: () throws -> T
    ) throws -> T {
        processLock.lock()
        defer { processLock.unlock() }

        let directory = lockFileURL.deletingLastPathComponent()
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        try fileManager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)

        let descriptor = lockFileURL.path.withCString {
            Darwin.open($0, O_CREAT | O_RDWR, S_IRUSR | S_IWUSR)
        }
        guard descriptor >= 0 else {
            throw CocoaError(.fileWriteUnknown)
        }
        defer { Darwin.close(descriptor) }

        guard Darwin.fchmod(descriptor, S_IRUSR | S_IWUSR) == 0 else {
            throw CocoaError(.fileWriteUnknown)
        }

        var lock = Darwin.flock()
        lock.l_type = type
        lock.l_whence = Int16(SEEK_SET)
        lock.l_start = 0
        lock.l_len = 0
        guard Darwin.fcntl(descriptor, F_SETLKW, &lock) == 0 else {
            throw CocoaError(.fileWriteUnknown)
        }
        defer {
            lock.l_type = Int16(F_UNLCK)
            _ = Darwin.fcntl(descriptor, F_SETLK, &lock)
        }
        return try body()
    }
}

/// Persists Antigravity weekly usage samples using the shared `CodexUsageWeeklyHistory` format.
public struct AntigravityUsageHistoryStore {
    public static let maximumSampleCount = 4_096

    public let fileURL: URL
    private let fileManager: FileManager
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder
    private let dataWriter: (Data, URL, Data.WritingOptions) throws -> Void

    public init(
        fileURL: URL,
        fileManager: FileManager = .default,
        dataWriter: @escaping (Data, URL, Data.WritingOptions) throws -> Void = {
            try $0.write(to: $1, options: $2)
        }
    ) {
        self.fileURL = fileURL
        self.fileManager = fileManager
        self.encoder = JSONEncoder()
        self.encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        self.decoder = JSONDecoder()
        self.dataWriter = dataWriter
    }

    public static func defaultFileURL(adjacentToCacheFileURL fileURL: URL) -> URL {
        fileURL.deletingLastPathComponent().appendingPathComponent("antigravity-usage-history.json")
    }

    public func read() throws -> CodexUsageWeeklyHistory {
        guard fileManager.fileExists(atPath: fileURL.path) else { return .empty }
        return try decoder.decode(CodexUsageWeeklyHistory.self, from: Data(contentsOf: fileURL))
    }

    @discardableResult
    public func append(_ newSamples: [CodexUsageWeeklyHistorySample]) throws -> CodexUsageWeeklyHistory {
        guard !newSamples.isEmpty else { return try read() }
        let existing = try read()
        var keyed = Dictionary(uniqueKeysWithValues: existing.samples.map { (Key($0), $0) })

        for sample in newSamples {
            let priorWindowMaximum = keyed.values.lazy
                .filter {
                    $0.resetsAt == sample.resetsAt &&
                        $0.recordedAt <= sample.recordedAt
                }
                .map(\.usedPercent)
                .max() ?? 0
            let monotonicUsedPercent = max(sample.usedPercent, priorWindowMaximum)
            let key = Key(sample)
            let resolvedUsed = keyed[key].map { max($0.usedPercent, monotonicUsedPercent) } ?? monotonicUsedPercent
            keyed[key] = CodexUsageWeeklyHistorySample(
                recordedAt: sample.recordedAt,
                usedPercent: resolvedUsed,
                remainingPercent: 100 - resolvedUsed,
                resetsAt: sample.resetsAt,
                windowDurationMins: sample.windowDurationMins
            )
        }

        let retained = CodexUsageWeeklyHistory(samples: Array(keyed.values)).samples
            .suffix(Self.maximumSampleCount)
        let history = CodexUsageWeeklyHistory(samples: Array(retained))
        try write(history)
        return history
    }

    public func write(_ history: CodexUsageWeeklyHistory) throws {
        try AntigravityFileStorage.writeAtomic(
            history,
            to: fileURL,
            encoder: encoder,
            fileManager: fileManager,
            dataWriter: dataWriter
        )
    }

    private struct Key: Hashable {
        let recordedAt: Int
        let resetsAt: Int

        init(_ sample: CodexUsageWeeklyHistorySample) {
            recordedAt = sample.recordedAt
            resetsAt = sample.resetsAt
        }
    }
}
