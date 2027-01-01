import Foundation

/// The built-in /usage command returns plan limits and unrelated activity statistics.
/// Decode the local-command envelope, then accept only the two plan rows.
public enum ClaudeUsageReport {
    public enum Failure: Error {
        case unavailable
        case invalid
    }

    private struct Result: Decodable {
        let type: String
        let is_error: Bool
        let num_turns: Int
        let total_cost_usd: Double
        let result: String
    }

    public static func snapshot(from data: Data, observedAt: Int) throws -> ClaudeStatusLineSnapshot {
        guard data.count <= ClaudeUsageCacheStore.maximumStatusLineBytes,
              let response = try? JSONDecoder().decode(Result.self, from: data),
              response.type == "result", !response.is_error,
              response.num_turns == 0, response.total_cost_usd == 0 else { throw Failure.invalid }

        var windows: [ClaudeUsageWindowKind: ClaudeUsageWindowSnapshot] = [:]
        for line in response.result.split(whereSeparator: \.isNewline) {
            let row = line.trimmingCharacters(in: .whitespaces)
            // Claude may report old bars instead of fresh limits when throttled.
            if row.localizedCaseInsensitiveContains("as of ") ||
                row.localizedCaseInsensitiveContains("last known") ||
                row.localizedCaseInsensitiveContains("rate limited") {
                throw Failure.unavailable
            }
            guard let match = row.wholeMatch(of: #/Current (session|week \(all models\)|week):\s+([0-9]{1,3}(?:\.[0-9]+)?)% used(?:\s+·\s+(.+))?/#),
                  let percent = Double(match.2) else { continue }
            let kind: ClaudeUsageWindowKind = match.1 == "session" ? .fiveHour : .sevenDay
            guard windows[kind] == nil else { throw Failure.invalid }
            let resetsAt = match.3.flatMap {
                resetTimestamp(in: String($0), kind: kind, observedAt: observedAt)
            }
            windows[kind] = try ClaudeUsageWindowSnapshot(usedPercent: percent, resetsAt: resetsAt)
        }
        guard !windows.isEmpty else { throw Failure.unavailable }
        return ClaudeStatusLineSnapshot(
            observedAt: observedAt, fiveHour: windows[.fiveHour], sevenDay: windows[.sevenDay]
        )
    }

    // The CLI omits the year. Only accept a future occurrence inside this quota window.
    // Unknown dates leave the percentage usable but never create a synthetic history sample.
    private static func resetTimestamp(
        in text: String, kind: ClaudeUsageWindowKind, observedAt: Int
    ) -> Int? {
        guard let match = text.firstMatch(of: #/(?:^|· )resets ([A-Z][a-z]{2}) (\d{1,2}) at (\d{1,2})(?::(\d{2}))?(am|pm) \(([^)]+)\)$/#),
              let zone = TimeZone(identifier: String(match.6)),
              let month = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"].firstIndex(of: String(match.1)),
              let day = Int(match.2), (1...31).contains(day),
              let hour = Int(match.3), (1...12).contains(hour) else { return nil }
        let minute = match.4.flatMap { Int($0) } ?? 0
        guard minute < 60 else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let now = Date(timeIntervalSince1970: TimeInterval(observedAt))
        let year = calendar.component(.year, from: now)
        for y in year...year + 1 {
            let parts = DateComponents(year: y, month: month + 1, day: day,
                                       hour: hour % 12 + (match.5 == "pm" ? 12 : 0), minute: minute)
            guard let date = calendar.date(from: parts), calendar.date(date, matchesComponents: parts),
                  date > now, date.timeIntervalSince(now) <= Double(kind.windowDurationMins * 60)
            else { continue }
            return Int(date.timeIntervalSince1970)
        }
        return nil
    }
}
