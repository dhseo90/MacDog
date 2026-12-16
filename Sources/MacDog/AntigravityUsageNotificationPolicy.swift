import CodexUsageCore
import Foundation

struct AntigravityUsageNotificationPolicy: Equatable {
    func candidates(
        for preview: AntigravityUsagePreviewState,
        now: Date = Date()
    ) -> [AntigravityUsageNotificationCandidate] {
        guard preview.status(now: now) == .available,
              let cacheSnapshot = preview.cacheSnapshot else {
            return []
        }

        let windows: [(UsageWindowKind, AntigravityUsageWindow?)] = [
            (.weekly, cacheSnapshot.freshWeekly(now: now)),
            (.fiveHour, cacheSnapshot.freshFiveHour(now: now))
        ]

        return windows.flatMap { kind, window -> [AntigravityUsageNotificationCandidate] in
            guard let window, let resetsAt = window.resetsAt else { return [] }
            let usedPercent = window.usedPercent
            var results: [AntigravityUsageNotificationCandidate] = []
            let event: UsageNotificationEvent?
            switch usedPercent {
            case UsageNotificationPolicy.limitReachedThresholdPercent...:
                event = .limitReached
            case UsageNotificationPolicy.approachingLimitThresholdPercent..<UsageNotificationPolicy.limitReachedThresholdPercent:
                event = .approachingLimit
            case UsageNotificationPolicy.highUsageThresholdPercent..<UsageNotificationPolicy.approachingLimitThresholdPercent:
                event = .highUsage
            default:
                event = nil
            }
            if let event {
                results.append(AntigravityUsageNotificationCandidate(
                    event: event,
                    window: kind,
                    usedPercent: usedPercent,
                    resetsAt: resetsAt
                ))
            }
            if usedPercent >= UsageNotificationPolicy.highUsageThresholdPercent {
                let remaining = Date(timeIntervalSince1970: TimeInterval(resetsAt)).timeIntervalSince(now)
                if remaining > 0, remaining <= UsageNotificationPolicy.resetSoonLeadTime {
                    results.append(AntigravityUsageNotificationCandidate(
                        event: .resetSoon,
                        window: kind,
                        usedPercent: usedPercent,
                        resetsAt: resetsAt
                    ))
                }
            }
            return results
        }
    }
}

struct AntigravityUsageNotificationCandidate: Equatable, Sendable {
    let event: UsageNotificationEvent
    let window: UsageWindowKind
    let usedPercent: Double
    let resetsAt: Int

    var dedupeKey: AntigravityUsageNotificationDedupeKey {
        AntigravityUsageNotificationDedupeKey(event: event, window: window, resetsAt: resetsAt)
    }

    var content: UsageNotificationContent {
        UsageNotificationContent(
            identifier: dedupeKey.rawValue,
            title: title,
            body: body
        )
    }

    private var title: String {
        switch event {
        case .highUsage: "Antigravity 사용량 높음"
        case .approachingLimit: "Antigravity 한도 임박"
        case .limitReached: "Antigravity 한도 도달"
        case .resetSoon: "Antigravity 회복 임박"
        case .dailyTargetApproaching, .dailyTargetExceeded, .cumulativePaceExceeded:
            "Antigravity 사용량"
        }
    }

    private var body: String {
        let label = window == .fiveHour ? "5시간" : "주간"
        let percent = UsageMonitorState.percent(usedPercent)
        switch event {
        case .highUsage:
            return "\(label) 사용량이 \(percent)%입니다."
        case .approachingLimit:
            return "\(label) 사용량이 \(percent)%입니다. 한도에 가까워지고 있습니다."
        case .limitReached:
            return "\(label) 사용량이 \(percent)%입니다. 한도 도달 상태를 확인하세요."
        case .resetSoon:
            return "\(label) 한도가 곧 회복됩니다."
        case .dailyTargetApproaching, .dailyTargetExceeded, .cumulativePaceExceeded:
            return "\(label) 사용량 상태를 확인하세요."
        }
    }
}

struct AntigravityUsageNotificationDedupeKey: Codable, Hashable, Sendable {
    let event: UsageNotificationEvent
    let window: UsageWindowKind
    let resetsAt: Int

    var rawValue: String {
        "antigravity.usage.\(event.rawValue).\(window.rawValue).reset.\(resetsAt)"
    }
}

private struct AntigravityUsageNotificationLedger: Codable, Equatable {
    var deliveredKeys: [AntigravityUsageNotificationDedupeKey]
}

@MainActor
final class AntigravityUsageNotificationDispatcher {
    private static let ledgerKey = "antigravityUsageNotificationDeliveredDedupeKeys"

    private let policy: AntigravityUsageNotificationPolicy
    private let authorizationClient: any UsageNotificationAuthorizationProviding
    private let deliveryClient: any UsageNotificationDelivering
    private let defaults: UserDefaults
    private let now: () -> Date
    private var inFlightKeys: Set<AntigravityUsageNotificationDedupeKey> = []

    init(
        policy: AntigravityUsageNotificationPolicy = AntigravityUsageNotificationPolicy(),
        authorizationClient: any UsageNotificationAuthorizationProviding = UsageNotificationAuthorizationClient(),
        deliveryClient: any UsageNotificationDelivering = UsageNotificationCenterDeliveryClient(),
        defaults: UserDefaults = .standard,
        now: @escaping () -> Date = Date.init
    ) {
        self.policy = policy
        self.authorizationClient = authorizationClient
        self.deliveryClient = deliveryClient
        self.defaults = defaults
        self.now = now
    }

    @discardableResult
    func dispatch(
        for preview: AntigravityUsagePreviewState,
        enabled: Bool,
        resetSoonEnabled: Bool
    ) async -> [UsageNotificationContent] {
        guard enabled else { return [] }
        let candidates = policy.candidates(for: preview, now: now()).filter {
            resetSoonEnabled || $0.event != .resetSoon
        }
        guard !candidates.isEmpty,
              (await authorizationClient.authorizationStatus()).allowsDelivery else { return [] }

        var ledger = loadLedger()
        var delivered: [UsageNotificationContent] = []
        for candidate in candidates {
            let key = candidate.dedupeKey
            guard !ledger.deliveredKeys.contains(key), !inFlightKeys.contains(key) else { continue }
            inFlightKeys.insert(key)
            defer { inFlightKeys.remove(key) }
            do {
                try await deliveryClient.deliver(candidate.content)
                ledger.deliveredKeys.append(key)
                if ledger.deliveredKeys.count > 128 {
                    ledger.deliveredKeys.removeFirst(ledger.deliveredKeys.count - 128)
                }
                saveLedger(ledger)
                delivered.append(candidate.content)
            } catch {
                continue
            }
        }
        return delivered
    }

    private func loadLedger() -> AntigravityUsageNotificationLedger {
        guard let data = defaults.data(forKey: Self.ledgerKey),
              let ledger = try? JSONDecoder().decode(AntigravityUsageNotificationLedger.self, from: data) else {
            return AntigravityUsageNotificationLedger(deliveredKeys: [])
        }
        return ledger
    }

    private func saveLedger(_ ledger: AntigravityUsageNotificationLedger) {
        guard let data = try? JSONEncoder().encode(ledger) else { return }
        defaults.set(data, forKey: Self.ledgerKey)
    }
}
