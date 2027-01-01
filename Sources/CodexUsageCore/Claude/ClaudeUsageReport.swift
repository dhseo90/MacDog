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
            // Claude may return old bars alongside a throttling notice.
            if line.contains(#/(?i)\b(?:as\s+of|last[\s-]+known|rate[\s-]+limited)\b/#) {
                throw Failure.unavailable
            }

            guard let colon = line.firstIndex(of: ":") else { continue }
            let label = line[..<colon].split(whereSeparator: \.isWhitespace).joined(separator: " ").lowercased()
            let kind: ClaudeUsageWindowKind
            switch label {
            case "current session": kind = .fiveHour
            case "current week", "current week (all models)": kind = .sevenDay
            default: continue
            }

            // A missing window is valid. A malformed or repeated plan row must
            // never replace a complete cache with a misleading partial success.
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            guard windows[kind] == nil,
                  let match = value.wholeMatch(of: #/(?i)([0-9]{1,3}(?:\.[0-9]+)?)\s*%\s+(used|left|remaining)(?:\s*·\s*(.+))?/#),
                  let percent = Double(match.1) else { throw Failure.invalid }
            let used = match.2.lowercased() == "used" ? percent : 100 - percent
            let resetsAt = match.3.flatMap {
                resetTimestamp(in: String($0), kind: kind, observedAt: observedAt)
            }
            windows[kind] = try ClaudeUsageWindowSnapshot(usedPercent: used, resetsAt: resetsAt)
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
        let reset = text.split(separator: "·").last?.trimmingCharacters(in: .whitespaces)
        guard let match = reset?.wholeMatch(of: #/(?i)resets\s+([a-z]{3})\s+(\d{1,2})(?:\s+at|,)\s+(\d{1,2})(?::(\d{2}))?\s*(am|pm)?\s+\(([^)]+)\)/#),
              let zone = TimeZone(identifier: String(match.6)),
              let month = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"].firstIndex(of: match.1.lowercased()),
              let day = Int(match.2), (1...31).contains(day),
              let hour = Int(match.3) else { return nil }
        let minute = match.4.flatMap { Int($0) } ?? 0
        guard minute < 60 else { return nil }
        let hour24: Int
        if let meridiem = match.5 {
            guard (1...12).contains(hour) else { return nil }
            hour24 = hour % 12 + (meridiem.lowercased() == "pm" ? 12 : 0)
        } else {
            guard match.4 != nil, (0...23).contains(hour) else { return nil }
            hour24 = hour
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let now = Date(timeIntervalSince1970: TimeInterval(observedAt))
        let year = calendar.component(.year, from: now)
        for y in year...year + 1 {
            let parts = DateComponents(year: y, month: month + 1, day: day,
                                       hour: hour24, minute: minute)
            guard let date = calendar.date(from: parts), calendar.date(date, matchesComponents: parts),
                  date > now, date.timeIntervalSince(now) <= Double(kind.windowDurationMins * 60)
            else { continue }
            return Int(date.timeIntervalSince1970)
        }
        return nil
    }
}
