import Foundation

public struct AntigravityUsageWindow: Codable, Equatable, Sendable {
    public let usedPercent: Double
    public let remainingPercent: Double
    public let resetsAt: Int?

    public init?(remainingFraction: Double, resetsAt: Int?) {
        guard remainingFraction.isFinite, (0...1).contains(remainingFraction) else {
            return nil
        }
        let remaining = min(max((remainingFraction * 100).rounded(.toNearestOrAwayFromZero), 0), 100)
        self.usedPercent = 100 - remaining
        self.remainingPercent = remaining
        self.resetsAt = resetsAt.flatMap { $0 > 0 ? $0 : nil }
    }

    public init?(usedPercent: Double, remainingPercent _: Double? = nil, resetsAt: Int?) {
        guard usedPercent.isFinite, (0...100).contains(usedPercent) else {
            return nil
        }
        self.usedPercent = usedPercent
        self.remainingPercent = 100 - usedPercent
        self.resetsAt = resetsAt.flatMap { $0 > 0 ? $0 : nil }
    }

    public func windowReport(kind: UsageWindowKind) -> UsageWindowReport {
        UsageWindowReport(
            kind: kind,
            usedPercent: usedPercent,
            remainingPercent: remainingPercent,
            windowDurationMins: kind == .fiveHour ? 300 : 10_080,
            resetsAt: resetsAt
        )
    }
}

public struct AntigravityUsageGroupSnapshot: Codable, Equatable, Sendable {
    public let name: String
    public let weekly: AntigravityUsageWindow
    public let fiveHour: AntigravityUsageWindow?

    public init(
        name: String,
        weekly: AntigravityUsageWindow,
        fiveHour: AntigravityUsageWindow? = nil
    ) {
        self.name = name
        self.weekly = weekly
        self.fiveHour = fiveHour
    }
}

public struct AntigravityUsageSnapshot: Codable, Equatable, Sendable {
    public let groupName: String?
    public let weekly: AntigravityUsageWindow
    public let fiveHour: AntigravityUsageWindow?
    public let additionalGroups: [AntigravityUsageGroupSnapshot]

    public init(
        groupName: String?,
        weekly: AntigravityUsageWindow,
        fiveHour: AntigravityUsageWindow? = nil,
        additionalGroups: [AntigravityUsageGroupSnapshot] = []
    ) {
        self.groupName = groupName
        self.weekly = weekly
        self.fiveHour = fiveHour
        self.additionalGroups = additionalGroups
    }

    public var maxUsedPercent: Double {
        max(weekly.usedPercent, fiveHour?.usedPercent ?? 0)
    }
}

public enum AntigravityUsageParseError: Error, Equatable, Sendable {
    case payloadTooLarge
    case decodeFailed
    case usageUnavailable
    case weeklyWindowMissing
    case invalidRemainingFraction

    public var cacheCode: String {
        switch self {
        case .payloadTooLarge:
            "payload-too-large"
        case .decodeFailed:
            "decode-failed"
        case .usageUnavailable:
            "usage-unavailable"
        case .weeklyWindowMissing:
            "weekly-window-missing"
        case .invalidRemainingFraction:
            "invalid-remaining-fraction"
        }
    }
}

/// Parses and sanitizes `agy usage --json` output into normalized quota windows.
public enum AntigravityUsageParser: Sendable {
    public static let maximumPayloadBytes = 1_048_576
    private static let maximumGroupNameLength = 64

    public static func snapshot(from data: Data) throws -> AntigravityUsageSnapshot {
        guard data.count <= maximumPayloadBytes else {
            throw AntigravityUsageParseError.payloadTooLarge
        }

        let json: Any
        do {
            json = try JSONSerialization.jsonObject(with: data)
        } catch {
            throw AntigravityUsageParseError.decodeFailed
        }
        guard let root = json as? [String: Any] else {
            throw AntigravityUsageParseError.decodeFailed
        }

        if let status = root["status"] as? String,
           status.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() != "SUCCESS" {
            throw AntigravityUsageParseError.usageUnavailable
        }

        guard let command = root["command"] as? [String: Any],
              let payloadData = command["data"] as? [String: Any],
              let groups = payloadData["groups"] as? [[String: Any]] else {
            throw AntigravityUsageParseError.weeklyWindowMissing
        }

        let parsedGroups = try groups.compactMap(parseGroup)
        guard let selectedIndex = selectRepresentativeGroupIndex(from: parsedGroups) else {
            throw AntigravityUsageParseError.weeklyWindowMissing
        }
        let selected = parsedGroups[selectedIndex]
        let additional = parsedGroups.enumerated().compactMap { index, group -> AntigravityUsageGroupSnapshot? in
            guard index != selectedIndex else { return nil }
            return AntigravityUsageGroupSnapshot(
                name: group.groupName ?? "Partner Models",
                weekly: group.weekly,
                fiveHour: group.fiveHour
            )
        }
        return AntigravityUsageSnapshot(
            groupName: selected.groupName,
            weekly: selected.weekly,
            fiveHour: selected.fiveHour,
            additionalGroups: additional
        )
    }

    private static func parseGroup(_ group: [String: Any]) throws -> AntigravityUsageSnapshot? {
        guard let buckets = group["buckets"] as? [[String: Any]] else {
            return nil
        }

        var weekly: AntigravityUsageWindow?
        var fiveHour: AntigravityUsageWindow?

        for bucket in buckets {
            if isWeeklyBucket(bucket) {
                weekly = try parseWindow(bucket)
            } else if isFiveHourBucket(bucket) {
                fiveHour = try parseWindow(bucket)
            }
        }

        guard let weekly else {
            return nil
        }

        return AntigravityUsageSnapshot(
            groupName: sanitizedGroupName(group["name"] as? String),
            weekly: weekly,
            fiveHour: fiveHour
        )
    }

    private static func selectRepresentativeGroupIndex(
        from groups: [AntigravityUsageSnapshot]
    ) -> Int? {
        if let exactGemini = groups.firstIndex(where: {
            $0.groupName?.caseInsensitiveCompare("Gemini Models") == .orderedSame
        }) {
            return exactGemini
        }
        if let anyGemini = groups.firstIndex(where: {
            $0.groupName?.localizedCaseInsensitiveContains("gemini") == true
        }) {
            return anyGemini
        }
        return groups.indices.first
    }

    private static func isWeeklyBucket(_ bucket: [String: Any]) -> Bool {
        let window = (bucket["window"] as? String)?.lowercased() ?? ""
        if window == "weekly" || window == "7d" || window == "seven_day" {
            return true
        }
        let id = (bucket["id"] as? String)?.lowercased() ?? ""
        return id.contains("weekly")
    }

    private static func isFiveHourBucket(_ bucket: [String: Any]) -> Bool {
        let window = (bucket["window"] as? String)?.lowercased() ?? ""
        if ["5h", "five_hour", "five-hour", "5_hour", "rolling_5h"].contains(window) {
            return true
        }
        let id = (bucket["id"] as? String)?.lowercased() ?? ""
        return id.contains("5h") || id.contains("five-hour") || id.contains("five_hour")
    }

    private static func parseWindow(_ bucket: [String: Any]) throws -> AntigravityUsageWindow {
        guard let remainingFraction = doubleValue(bucket["remaining_fraction"]) else {
            throw AntigravityUsageParseError.invalidRemainingFraction
        }
        let resetsAt = parseResetTimestamp(bucket["reset_time"])
        guard let window = AntigravityUsageWindow(
            remainingFraction: remainingFraction,
            resetsAt: resetsAt
        ) else {
            throw AntigravityUsageParseError.invalidRemainingFraction
        }
        return window
    }

    private static func sanitizedGroupName(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        return String(trimmed.prefix(maximumGroupNameLength))
    }

    private static func doubleValue(_ value: Any?) -> Double? {
        guard let value else { return nil }
        if let number = value as? NSNumber {
            guard CFGetTypeID(number) != CFBooleanGetTypeID() else {
                return nil
            }
            return number.doubleValue
        }
        switch value {
        case let number as Double:
            return number
        case let number as Int:
            return Double(number)
        default:
            return nil
        }
    }

    private static func parseResetTimestamp(_ value: Any?) -> Int? {
        if let number = value as? NSNumber {
            guard CFGetTypeID(number) != CFBooleanGetTypeID() else {
                return nil
            }
            let intValue = number.intValue
            return intValue > 0 ? intValue : nil
        }
        if let number = value as? Int {
            return number > 0 ? number : nil
        }
        guard let raw = value as? String, !raw.isEmpty else {
            return nil
        }

        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: raw) {
            let seconds = Int(date.timeIntervalSince1970)
            return seconds > 0 ? seconds : nil
        }

        let basic = ISO8601DateFormatter()
        basic.formatOptions = [.withInternetDateTime]
        if let date = basic.date(from: raw) {
            let seconds = Int(date.timeIntervalSince1970)
            return seconds > 0 ? seconds : nil
        }

        if let trimmed = trimmedFractionalISO8601(raw),
           let date = fractional.date(from: trimmed) ?? basic.date(from: trimmed) {
            let seconds = Int(date.timeIntervalSince1970)
            return seconds > 0 ? seconds : nil
        }
        return nil
    }

    private static func trimmedFractionalISO8601(_ raw: String) -> String? {
        guard let dot = raw.firstIndex(of: "."),
              let timezone = raw.lastIndex(where: { $0 == "+" || $0 == "-" || $0 == "Z" }),
              dot < timezone else {
            return nil
        }
        let fraction = raw[raw.index(after: dot)..<timezone]
        let digits = fraction.prefix { $0.isNumber }
        guard digits.count > 3 else { return nil }
        return String(raw[..<raw.index(after: dot)]) + String(digits.prefix(3)) + String(raw[timezone...])
    }
}
