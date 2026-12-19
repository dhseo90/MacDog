import CodexUsageCore
import Foundation
import MacDogPrivilegedHelperSupport

struct UsageMonitorState: Equatable {
    static let empty = UsageMonitorState(
        report: nil,
        cacheSnapshot: nil,
        errorMessage: nil,
        systemMetrics: .unavailable
    )

    let report: CodexUsageReport?
    let cacheSnapshot: CodexUsageCacheSnapshot?
    let fiveHourUsageHistory: CodexUsageFiveHourHistory
    let weeklyUsageHistory: CodexUsageWeeklyHistory
    let resetWindowHistory: CodexUsageResetWindowHistory
    let errorMessage: String?
    let displayBasis: UsageDisplayBasis
    let reducedMotion: Bool
    let animationPaused: Bool
    let isRefreshing: Bool
    let systemMetrics: SystemMetricsSnapshot
    let systemMetricsHistory: SystemMetricsHistory
    let sleepPreventionStatus: SleepPreventionStatus
    let sleepPreventionTriggerStatus: SleepPreventionTriggerStatus
    let privilegedHelperInstallSnapshot: PrivilegedHelperInstallSnapshot
    let claudeUsagePreview: ClaudeUsagePreviewState
    let grokUsage: GrokUsagePreviewState
    let antigravityUsage: AntigravityUsagePreviewState
    let usageProviderMode: UsageProviderMode
    let usageProviderSelection: UsageProviderSelection
    let runnerEvaluationDate: Date

    init(
        report: CodexUsageReport?,
        cacheSnapshot: CodexUsageCacheSnapshot?,
        fiveHourUsageHistory: CodexUsageFiveHourHistory = .empty,
        weeklyUsageHistory: CodexUsageWeeklyHistory = .empty,
        resetWindowHistory: CodexUsageResetWindowHistory = .empty,
        errorMessage: String?,
        displayBasis: UsageDisplayBasis = .max,
        reducedMotion: Bool = false,
        animationPaused: Bool = false,
        isRefreshing: Bool = false,
        systemMetrics: SystemMetricsSnapshot = .unavailable,
        systemMetricsHistory: SystemMetricsHistory = .empty,
        sleepPreventionStatus: SleepPreventionStatus = .disabled,
        sleepPreventionTriggerStatus: SleepPreventionTriggerStatus = .disabled,
        privilegedHelperInstallSnapshot: PrivilegedHelperInstallSnapshot = .missing,
        claudeUsagePreview: ClaudeUsagePreviewState = .disabled,
        grokUsage: GrokUsagePreviewState = .disabled,
        antigravityUsage: AntigravityUsagePreviewState = .disabled,
        usageProviderMode: UsageProviderMode = .codex,
        usageProviderSelection: UsageProviderSelection? = nil,
        runnerEvaluationDate: Date = Date()
    ) {
        self.report = report
        self.cacheSnapshot = cacheSnapshot
        self.fiveHourUsageHistory = fiveHourUsageHistory
        self.weeklyUsageHistory = weeklyUsageHistory
        self.resetWindowHistory = resetWindowHistory
        self.errorMessage = errorMessage
        self.displayBasis = displayBasis
        self.reducedMotion = reducedMotion
        self.animationPaused = animationPaused
        self.isRefreshing = isRefreshing
        self.systemMetrics = systemMetrics
        self.systemMetricsHistory = systemMetricsHistory
        self.sleepPreventionStatus = sleepPreventionStatus
        self.sleepPreventionTriggerStatus = sleepPreventionTriggerStatus
        self.privilegedHelperInstallSnapshot = privilegedHelperInstallSnapshot
        self.claudeUsagePreview = claudeUsagePreview
        self.grokUsage = grokUsage
        self.antigravityUsage = antigravityUsage
        self.usageProviderMode = usageProviderMode
        self.usageProviderSelection = usageProviderSelection ?? .exclusive(for: usageProviderMode)
        self.runnerEvaluationDate = runnerEvaluationDate
    }

    var runtimeProviderMode: UsageProviderMode {
        usageProviderSelection.main
    }

    func withRefreshing(_ isRefreshing: Bool) -> UsageMonitorState {
        UsageMonitorState(
            report: report,
            cacheSnapshot: cacheSnapshot,
            fiveHourUsageHistory: fiveHourUsageHistory,
            weeklyUsageHistory: weeklyUsageHistory,
            resetWindowHistory: resetWindowHistory,
            errorMessage: errorMessage,
            displayBasis: displayBasis,
            reducedMotion: reducedMotion,
            animationPaused: animationPaused,
            isRefreshing: isRefreshing,
            systemMetrics: systemMetrics,
            systemMetricsHistory: systemMetricsHistory,
            sleepPreventionStatus: sleepPreventionStatus,
            sleepPreventionTriggerStatus: sleepPreventionTriggerStatus,
            privilegedHelperInstallSnapshot: privilegedHelperInstallSnapshot,
            claudeUsagePreview: claudeUsagePreview,
            grokUsage: grokUsage,
            antigravityUsage: antigravityUsage,
            usageProviderMode: usageProviderMode,
            usageProviderSelection: usageProviderSelection,
            runnerEvaluationDate: runnerEvaluationDate
        )
    }

    func withSystemMetrics(
        _ systemMetrics: SystemMetricsSnapshot,
        systemMetricsHistory: SystemMetricsHistory? = nil,
        sleepPreventionStatus: SleepPreventionStatus,
        sleepPreventionTriggerStatus: SleepPreventionTriggerStatus,
        privilegedHelperInstallSnapshot: PrivilegedHelperInstallSnapshot
    ) -> UsageMonitorState {
        UsageMonitorState(
            report: report,
            cacheSnapshot: cacheSnapshot,
            fiveHourUsageHistory: fiveHourUsageHistory,
            weeklyUsageHistory: weeklyUsageHistory,
            resetWindowHistory: resetWindowHistory,
            errorMessage: errorMessage,
            displayBasis: displayBasis,
            reducedMotion: reducedMotion,
            animationPaused: animationPaused,
            isRefreshing: isRefreshing,
            systemMetrics: systemMetrics,
            systemMetricsHistory: systemMetricsHistory ?? self.systemMetricsHistory,
            sleepPreventionStatus: sleepPreventionStatus,
            sleepPreventionTriggerStatus: sleepPreventionTriggerStatus,
            privilegedHelperInstallSnapshot: privilegedHelperInstallSnapshot,
            claudeUsagePreview: claudeUsagePreview,
            grokUsage: grokUsage,
            antigravityUsage: antigravityUsage,
            usageProviderMode: usageProviderMode,
            usageProviderSelection: usageProviderSelection,
            runnerEvaluationDate: runnerEvaluationDate
        )
    }

    var codexLimit: UsageLimitReport? {
        report?.codexLimit
    }

    var codexWeeklyPacemaker: CodexWeeklyPacemaker? {
        let recordedAt = cacheSnapshot?.cachedAt ?? report?.generatedAt
        guard let recordedAt else { return nil }
        return CodexWeeklyPacemakerBuilder().pacemaker(
            weeklyWindow: codexLimit?.weekly,
            history: weeklyUsageHistory,
            recordedAt: recordedAt
        )
    }

    var codexFiveHourPaceProjection: CodexUsagePaceProjection? {
        guard codexLimit?.fiveHour != nil, let cacheSnapshot else { return nil }
        return CodexFiveHourPaceProjectionBuilder().projection(
            snapshot: cacheSnapshot,
            history: fiveHourUsageHistory,
            now: runnerEvaluationDate
        )
    }

    var codexPhase: UsagePressurePhase {
        if codexLimit?.rateLimitReachedType != nil {
            return .limit
        }
        return UsagePressurePhase(usedPercent: selectedUsedPercent)
    }

    var phase: UsagePressurePhase {
        switch runtimeProviderMode {
        case .codex:
            return codexPhase
        case .grok:
            guard let usedPercent = grokUsage.runnerUsedPercent(now: runnerEvaluationDate) else {
                return .calm
            }
            return UsagePressurePhase(usedPercent: usedPercent)
        case .claude:
            guard let usedPercent = claudeUsagePreview.runnerUsedPercent(now: runnerEvaluationDate) else {
                return .calm
            }
            return UsagePressurePhase(usedPercent: usedPercent)
        case .antigravity:
            guard let usedPercent = antigravityUsage.runnerUsedPercent(now: runnerEvaluationDate) else {
                return .calm
            }
            return UsagePressurePhase(usedPercent: usedPercent)
        }
    }

    var petReaction: PetStatusReaction {
        if (systemMetrics.cpuLoadPercent ?? 0) >= PetStatusReaction.systemLoadThresholdPercent ||
            (systemMetrics.memoryUsedPercent ?? 0) >= PetStatusReaction.systemLoadThresholdPercent {
            return .systemLoad
        }

        let battery = systemMetrics.battery
        if battery.isPresent,
           let percent = battery.percent,
           percent <= PetStatusReaction.lowBatteryThresholdPercent,
           battery.isConnectedToPower != true {
            return .lowBattery
        }

        if battery.isPresent, battery.isCharging == true {
            return .charging
        }

        return .normal
    }

    var selectedUsedPercent: Double {
        guard let limit = codexLimit else { return 0 }

        switch displayBasis {
        case .max:
            return limit.maxUsedPercent
        case .fiveHour:
            return (limit.fiveHour ?? limit.weekly)?.usedPercent ?? 0
        case .weekly:
            return limit.weekly?.usedPercent ?? 0
        }
    }

    var selectedWindowStatus: UsageWindowStatus? {
        guard let limit = codexLimit else { return nil }

        switch displayBasis {
        case .max:
            return [
                UsageWindowStatus(label: "5시간", window: limit.fiveHour),
                UsageWindowStatus(label: "주간", window: limit.weekly)
            ]
            .compactMap(\.self)
            .max { $0.window.usedPercent < $1.window.usedPercent }
        case .fiveHour:
            return UsageWindowStatus(label: "5시간", window: limit.fiveHour) ??
                UsageWindowStatus(label: "주간", window: limit.weekly)
        case .weekly:
            return UsageWindowStatus(label: "주간", window: limit.weekly)
        }
    }

    func codexPanelSummary(
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> CodexUsagePanelSummary? {
        guard let limit = codexLimit,
              let status = selectedWindowStatus else {
            return nil
        }

        return CodexUsagePanelSummary(
            statusTitle: codexPhase.statusLabel,
            statusDetail: "기준 \(status.summary)",
            notificationThresholdSummary: Self.notificationThresholdSummary,
            resetCountdowns: [
                resetCountdown(label: "5시간", window: limit.fiveHour, now: now, calendar: calendar),
                resetCountdown(label: "주간", window: limit.weekly, now: now, calendar: calendar)
            ]
        )
    }

    func nextResetGlance(now: Date = Date()) -> String? {
        switch runtimeProviderMode {
        case .codex:
            return codexNextResetGlance(now: now)
        case .grok:
            return grokNextResetGlance(now: now)
        case .claude:
            return claudeNextResetGlance(now: now)
        case .antigravity:
            return antigravityNextResetGlance(now: now)
        }
    }

    private func codexNextResetGlance(now: Date) -> String? {
        let candidates = [
            UsageWindowStatus(label: "5시간", window: codexLimit?.fiveHour),
            UsageWindowStatus(label: "주간", window: codexLimit?.weekly)
        ]
        .compactMap { status -> (label: String, remainingSeconds: Int)? in
            guard let status,
                  let resetsAt = status.window.resetsAt
            else { return nil }

            let resetDate = Date(timeIntervalSince1970: TimeInterval(resetsAt))
            let remainingSeconds = Int(ceil(resetDate.timeIntervalSince(now)))
            return remainingSeconds > 0 ? (status.label, remainingSeconds) : nil
        }
        .sorted { $0.remainingSeconds < $1.remainingSeconds }

        guard let next = candidates.first else { return nil }
        return "다음 초기화: \(next.label) \(Self.relativeDuration(next.remainingSeconds))"
    }

    private func grokNextResetGlance(now: Date) -> String? {
        guard let resetsAt = grokUsage.cacheSnapshot?.freshWeekly(now: now)?.resetsAt else {
            return nil
        }
        let remaining = Int(ceil(Date(timeIntervalSince1970: TimeInterval(resetsAt)).timeIntervalSince(now)))
        guard remaining > 0 else { return nil }
        return "다음 초기화: 주간 \(Self.relativeDuration(remaining))"
    }

    private func claudeNextResetGlance(now: Date) -> String? {
        let candidates: [(label: String, resetsAt: Int?)] = [
            ("5시간", claudeUsagePreview.usage?.fiveHour?.resetsAt),
            ("7일", claudeUsagePreview.usage?.sevenDay?.resetsAt)
        ]
        let next = candidates.compactMap { candidate -> (String, Int)? in
            guard let resetsAt = candidate.resetsAt else { return nil }
            let remaining = Int(ceil(Date(timeIntervalSince1970: TimeInterval(resetsAt)).timeIntervalSince(now)))
            return remaining > 0 ? (candidate.label, remaining) : nil
        }
        .min { $0.1 < $1.1 }
        guard let next else { return nil }
        return "다음 초기화: \(next.0) \(Self.relativeDuration(next.1))"
    }

    private func antigravityNextResetGlance(now: Date) -> String? {
        let candidates: [(label: String, resetsAt: Int?)] = [
            ("5시간", antigravityUsage.cacheSnapshot?.freshFiveHour(now: now)?.resetsAt),
            ("주간", antigravityUsage.cacheSnapshot?.freshWeekly(now: now)?.resetsAt)
        ]
        let next = candidates.compactMap { candidate -> (String, Int)? in
            guard let resetsAt = candidate.resetsAt else { return nil }
            let remaining = Int(ceil(Date(timeIntervalSince1970: TimeInterval(resetsAt)).timeIntervalSince(now)))
            return remaining > 0 ? (candidate.label, remaining) : nil
        }
        .min { $0.1 < $1.1 }
        guard let next else { return nil }
        return "다음 초기화: \(next.0) \(Self.relativeDuration(next.1))"
    }

    var codexDataStatus: CodexUsageDataStatus {
        if cacheSnapshot?.error != nil {
            return CodexUsageDataStatus(
                tone: .error,
                systemImage: "exclamationmark.triangle.fill",
                title: "cache 오류",
                detail: "마지막 성공 cache와 오류 상태를 함께 표시"
            )
        }
        if isStale {
            return CodexUsageDataStatus(
                tone: .warning,
                systemImage: "clock.badge.exclamationmark",
                title: "오래된 cache",
                detail: "stale/error 상태를 함께 확인"
            )
        }
        if report != nil, codexLimit == nil {
            return CodexUsageDataStatus(
                tone: .warning,
                systemImage: "rectangle.badge.exclamationmark",
                title: "프로토콜 확인 필요",
                detail: "필수 주간 window 누락"
            )
        }
        if isRefreshing {
            return CodexUsageDataStatus(
                tone: .waiting,
                systemImage: "arrow.clockwise",
                title: "데이터 갱신 중",
                detail: "cache/history 갱신 대기"
            )
        }
        if codexLimit == nil {
            return CodexUsageDataStatus(
                tone: .waiting,
                systemImage: "hourglass",
                title: "사용량 데이터 대기",
                detail: "cache snapshot 또는 live report 필요"
            )
        }
        if weeklyUsageHistory.samples.isEmpty || resetWindowHistory.records.isEmpty {
            return CodexUsageDataStatus(
                tone: .waiting,
                systemImage: "chart.xyaxis.line",
                title: "history 샘플 대기",
                detail: "그래프는 현재 cache 중심으로 표시"
            )
        }

        return CodexUsageDataStatus(
            tone: .ok,
            systemImage: "checkmark.circle.fill",
            title: "데이터 정상",
            detail: "cache 최신 · weekly \(weeklyUsageHistory.samples.count) · reset \(resetWindowHistory.records.count)"
        )
    }

    var isStale: Bool {
        cacheSnapshot?.isStale() ?? false
    }

    var sourceLabel: String {
        if isRefreshing {
            return "새로고침 중"
        }
        if cacheSnapshot != nil {
            return isStale ? "오래된 캐시" : "캐시"
        }
        if codexLimit != nil {
            return "실시간"
        }
        return "확인 불가"
    }

    var lastUpdatedSummary: String {
        let timestamp = cacheSnapshot?.cachedAt ?? report?.generatedAt
        guard let timestamp else { return "알 수 없음" }
        let date = Date(timeIntervalSince1970: TimeInterval(timestamp))
        return date.formatted(date: .omitted, time: .shortened)
    }

    var toolTip: String {
        switch runtimeProviderMode {
        case .codex:
            return codexToolTip
        case .grok:
            return grokToolTip
        case .claude:
            return claudeToolTip
        case .antigravity:
            return antigravityToolTip
        }
    }

    private var codexToolTip: String {
        if isRefreshing, codexLimit == nil {
            return "코덱스 사용량 새로고침 중"
        }
        guard let limit = codexLimit else {
            return "코덱스 사용량 확인 불가"
        }
        let fiveHour = limit.fiveHour.map { "\(Self.percent($0.usedPercent))% 5시간" } ??
            "5시간 현재 제공되지 않음"
        let weekly = limit.weekly.map { "\(Self.percent($0.usedPercent))% 주간" } ?? "주간 확인 불가"
        let motion = animationPaused ? ", 일시 정지" : ""
        return "코덱스 사용량: \(fiveHour), \(weekly), 기준 \(displayBasis.label)\(motion)"
    }

    private var grokToolTip: String {
        let motion = animationPaused ? ", 일시 정지" : ""
        guard let weekly = grokUsage.cacheSnapshot?.freshWeekly(now: runnerEvaluationDate) else {
            return "Grok 사용량: \(grokUsage.statusTitle(now: runnerEvaluationDate))\(motion)"
        }
        return "Grok 사용량: \(Self.percent(weekly.usedPercent))% 주간\(motion)"
    }

    private var claudeToolTip: String {
        let motion = animationPaused ? ", 일시 정지" : ""
        guard let usage = claudeUsagePreview.usage else {
            return "Claude 사용량: \(claudeUsagePreview.statusTitle())\(motion)"
        }
        let fiveHour = usage.fiveHour?.usedPercent.map { "\(Self.percent($0))% 5시간" } ?? "5시간 현재 제공되지 않음"
        let sevenDay = usage.sevenDay?.usedPercent.map { "\(Self.percent($0))% 7일" } ?? "7일 현재 제공되지 않음"
        return "Claude 사용량: \(fiveHour), \(sevenDay)\(motion)"
    }

    private var antigravityToolTip: String {
        let motion = animationPaused ? ", 일시 정지" : ""
        guard let weekly = antigravityUsage.cacheSnapshot?.freshWeekly(now: runnerEvaluationDate) else {
            return "Antigravity 사용량: \(antigravityUsage.statusTitle(now: runnerEvaluationDate))\(motion)"
        }
        let fiveHour = antigravityUsage.cacheSnapshot?.freshFiveHour(now: runnerEvaluationDate)
            .map { "\(Self.percent($0.usedPercent))% 5시간" } ?? "5시간 현재 제공되지 않음"
        return "Antigravity 사용량: \(fiveHour), \(Self.percent(weekly.usedPercent))% 주간\(motion)"
    }

    static func percent(_ value: Double) -> String {
        if value.rounded() == value {
            return String(Int(value))
        }
        return String(format: "%.1f", value)
    }

    private static var notificationThresholdSummary: String {
        let resetSoonMinutes = Int(UsageNotificationPolicy.resetSoonLeadTime / 60)
        let thresholds = [
            percent(UsageNotificationPolicy.highUsageThresholdPercent),
            percent(UsageNotificationPolicy.approachingLimitThresholdPercent),
            percent(UsageNotificationPolicy.limitReachedThresholdPercent)
        ].joined(separator: "/")
        return "알림 기준 \(thresholds)% · reset \(resetSoonMinutes)분 전"
    }

    private func resetCountdown(
        label: String,
        window: UsageWindowReport?,
        now: Date,
        calendar: Calendar
    ) -> CodexUsagePanelSummary.ResetCountdown {
        CodexUsagePanelSummary.ResetCountdown(
            label: "\(label) reset",
            value: Self.resetCountdownValue(window, now: now, calendar: calendar)
        )
    }

    private static func resetCountdownValue(
        _ window: UsageWindowReport?,
        now: Date,
        calendar: Calendar
    ) -> String {
        let summary = UsageWindowStatus.resetSummary(
            resetsAt: window?.resetsAt,
            now: now,
            calendar: calendar
        )
        if summary.hasPrefix("초기화까지 ") {
            return String(summary.dropFirst("초기화까지 ".count))
        }
        if summary.hasPrefix("초기화 ") {
            return String(summary.dropFirst("초기화 ".count))
        }
        return summary
    }

    private static func relativeDuration(_ seconds: Int?) -> String {
        guard let seconds else { return "시각 확인 불가" }
        if seconds <= 0 { return "곧" }

        let hours = seconds / 3_600
        let minutes = (seconds % 3_600) / 60
        if hours > 0, minutes > 0 {
            return "\(hours)시간 \(minutes)분 후"
        }
        if hours > 0 {
            return "\(hours)시간 후"
        }
        return "\(max(minutes, 1))분 후"
    }

}

struct CodexUsagePanelSummary: Equatable {
    struct ResetCountdown: Equatable {
        let label: String
        let value: String
    }

    let statusTitle: String
    let statusDetail: String
    let notificationThresholdSummary: String
    let resetCountdowns: [ResetCountdown]
}

struct CodexUsageDataStatus: Equatable {
    enum Tone: Equatable {
        case ok
        case waiting
        case warning
        case error
    }

    let tone: Tone
    let systemImage: String
    let title: String
    let detail: String
}

enum PetStatusReaction: Equatable {
    static let systemLoadThresholdPercent: Double = 85
    static let lowBatteryThresholdPercent = 20

    case normal
    case systemLoad
    case lowBattery
    case charging

    var pausesRoaming: Bool {
        switch self {
        case .normal:
            false
        case .systemLoad, .lowBattery, .charging:
            true
        }
    }
}

struct UsageWindowStatus: Equatable {
    let label: String
    let window: UsageWindowReport

    init?(label: String, window: UsageWindowReport?) {
        guard let window else { return nil }
        self.label = label
        self.window = window
    }

    var summary: String {
        "\(label) \(UsageMonitorState.percent(window.usedPercent))% 사용 / \(UsageMonitorState.percent(window.remainingPercent))% 남음"
    }

    var remainingSummary: String {
        "\(label) \(UsageMonitorState.percent(window.remainingPercent))% 남음"
    }

    static func resetSummary(
        resetsAt: Int?,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> String {
        guard let resetsAt else { return "초기화 시각 알 수 없음" }
        let resetDate = Date(timeIntervalSince1970: TimeInterval(resetsAt))
        let time = compactResetTime(resetDate, now: now, calendar: calendar)
        let remaining = resetRemainingSummary(until: resetDate, now: now)

        if remaining == "초기화 확인 중" {
            return "\(remaining) · \(time)"
        }
        return "초기화까지 \(remaining) · \(time)"
    }

    static func resetDateLabel(
        resetsAt: Int?,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> String {
        guard let resetsAt else { return "리셋 미정" }
        let resetDate = Date(timeIntervalSince1970: TimeInterval(resetsAt))
        return compactResetTime(resetDate, now: now, calendar: calendar)
    }

    static func resetRemainingSummary(until resetDate: Date, now: Date = Date()) -> String {
        let seconds = Int(ceil(resetDate.timeIntervalSince(now)))
        guard seconds > 0 else { return "초기화 확인 중" }
        guard seconds >= 60 else { return "1분 미만 남음" }

        let minutes = Int(ceil(Double(seconds) / 60))
        guard minutes >= 60 else { return "\(minutes)분 남음" }

        let hours = minutes / 60
        let remainingMinutes = minutes % 60
        guard hours >= 24 else {
            if remainingMinutes == 0 {
                return "\(hours)시간 남음"
            }
            return "\(hours)시간 \(remainingMinutes)분 남음"
        }

        let days = hours / 24
        let remainingHours = hours % 24
        if remainingHours == 0 {
            return "\(days)일 남음"
        }
        return "\(days)일 \(remainingHours)시간 남음"
    }

    private static func compactResetTime(
        _ resetDate: Date,
        now: Date,
        calendar inputCalendar: Calendar
    ) -> String {
        let calendar = inputCalendar
        let components = calendar.dateComponents([.month, .day, .hour, .minute], from: resetDate)
        let hour = components.hour ?? 0
        let minute = components.minute ?? 0

        if calendar.isDate(resetDate, inSameDayAs: now) {
            return String(format: "%02d:%02d", hour, minute)
        }

        let month = components.month ?? 0
        let day = components.day ?? 0
        return String(format: "%d/%d %02d:%02d", month, day, hour, minute)
    }
}

enum UsagePressurePhase: String, Equatable {
    case calm
    case active
    case fast
    case sprint
    case limit

    static let thresholdSummary = "50% 활발 · 80% 빠름 · 95% 질주"

    init(usedPercent: Double) {
        switch usedPercent {
        case 100...:
            self = .limit
        case 95..<100:
            self = .sprint
        case 80..<95:
            self = .fast
        case 50..<80:
            self = .active
        default:
            self = .calm
        }
    }

    var frameInterval: TimeInterval {
        switch self {
        case .calm:
            0.55
        case .active:
            0.32
        case .fast:
            0.18
        case .sprint:
            0.1
        case .limit:
            0.75
        }
    }

    func frameInterval(reducedMotion: Bool) -> TimeInterval {
        reducedMotion ? 1.5 : frameInterval
    }

    var label: String {
        switch self {
        case .calm:
            "여유"
        case .active:
            "활발"
        case .fast:
            "빠름"
        case .sprint:
            "질주"
        case .limit:
            "한도"
        }
    }

    var statusLabel: String {
        switch self {
        case .calm:
            "여유"
        case .active:
            "활발"
        case .fast:
            "사용량 높음"
        case .sprint:
            "한도 임박"
        case .limit:
            "한도 도달"
        }
    }
}
