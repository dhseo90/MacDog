import AppKit
import CodexUsageCore
import SwiftUI

struct AntigravityUsagePanel: View {
    let preview: AntigravityUsagePreviewState
    let now: Date
    let showsWeeklyGraph: Bool
    private let setupGuide = AntigravityCLISetupGuide()

    init(
        preview: AntigravityUsagePreviewState,
        now: Date = Date(),
        showsWeeklyGraph: Bool = true
    ) {
        self.preview = preview
        self.now = now
        self.showsWeeklyGraph = showsWeeklyGraph
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            statusHeader
            if let weekly = preview.cacheSnapshot?.displayedWeekly(now: now) {
                let hasAdditionalGroups = !(preview.cacheSnapshot?.displayedAdditionalGroups(now: now).isEmpty ?? true)
                if showsWeeklyGraph, let resetsAt = weekly.resetsAt, resetsAt > 0 {
                    WeeklyRemainingHistoryBlock(
                        history: mergedHistory(currentWeekly: weekly, resetsAt: resetsAt),
                        resetWindowHistory: .empty,
                        weeklyWindow: weekly.windowReport(kind: .weekly),
                        currentReport: nil,
                        currentTimestamp: preview.cacheSnapshot?.lastUsageObservedAt
                            ?? Int(now.timeIntervalSince1970),
                        graphHeight: CodexUsagePanelLayout.weeklyGraphHeight(
                            fiveHourIsAvailable: preview.cacheSnapshot?.displayedFiveHour(now: now) != nil,
                            showsResetCredit: true,
                            showsRemainingCredit: hasAdditionalGroups
                        )
                    )
                }
                if let groupName = preview.cacheSnapshot?.groupName, !groupName.isEmpty {
                    HStack(spacing: 5) {
                        Image(systemName: "sparkles")
                        Text("기본 그룹: \(groupName)")
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }
            } else {
                waitingContent
            }
        }
        .accessibilityIdentifier("antigravity-usage-panel")
    }

    private func mergedHistory(
        currentWeekly: AntigravityUsageWindow,
        resetsAt: Int
    ) -> CodexUsageWeeklyHistory {
        var samples = preview.history.samples
        let recordedAt = preview.cacheSnapshot?.lastUsageObservedAt ?? Int(now.timeIntervalSince1970)
        if recordedAt > 0, !samples.contains(where: { $0.recordedAt == recordedAt }) {
            samples.append(
                CodexUsageWeeklyHistorySample(
                    recordedAt: recordedAt,
                    usedPercent: currentWeekly.usedPercent,
                    remainingPercent: currentWeekly.remainingPercent,
                    resetsAt: resetsAt,
                    windowDurationMins: 10_080
                )
            )
        }
        return CodexUsageWeeklyHistory(samples: samples)
    }

    private var statusHeader: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Image(systemName: statusSystemImage)
                .font(.caption2.weight(.semibold))
                .frame(width: 12)
            Text(preview.statusTitle(now: now))
                .font(.caption2.weight(.semibold))
            Spacer(minLength: 0)
        }
        .foregroundStyle(statusColor)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(preview.statusTitle(now: now))
    }

    private var waitingContent: some View {
        VStack(alignment: .leading, spacing: 7) {
            Label(
                preview.emptyStateTitle(),
                systemImage: preview.loadIssue == nil ? "link.badge.plus" : "exclamationmark.triangle"
            )
            .font(.callout.weight(.medium))
            Text(preview.emptyStateDetail())
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if preview.showsInstallActions {
                HStack(spacing: 8) {
                    Button("설치 명령 복사") {
                        copyToPasteboard(AntigravityCLISetupGuide.installCommand)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button("터미널에서 설치") {
                        try? setupGuide.openTerminal(command: setupGuide.terminalInstallCommand)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            } else if preview.showsLoginActions {
                HStack(spacing: 8) {
                    Button("로그인 명령 복사") {
                        copyToPasteboard(AntigravityCLISetupGuide.loginCommand)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button("터미널에서 로그인") {
                        try? setupGuide.openTerminal(command: setupGuide.terminalLoginCommand)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
        }
        .padding(.vertical, 12)
    }

    private func copyToPasteboard(_ value: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(value, forType: .string)
    }

    private var statusSystemImage: String {
        switch preview.status(now: now) {
        case .available: "checkmark.circle.fill"
        case .waiting: "hourglass"
        case .stale: "clock.badge.exclamationmark"
        case .error: "exclamationmark.triangle.fill"
        }
    }

    private var statusColor: Color {
        switch preview.status(now: now) {
        case .available: .green
        case .waiting: .secondary
        case .stale: .orange
        case .error: .orange
        }
    }
}
