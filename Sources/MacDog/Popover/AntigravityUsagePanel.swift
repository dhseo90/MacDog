import AppKit
import CodexUsageCore
import SwiftUI

struct AntigravityUsagePanel: View {
    let preview: AntigravityUsagePreviewState
    let now: Date
    let showsWeeklyGraph: Bool
    private let setupGuide = AntigravityCLISetupGuide()
    private static let antigravityAccent = Color(red: 0.14, green: 0.62, blue: 0.56)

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
        VStack(alignment: .leading, spacing: 10) {
            statusHeader
            if let weekly = preview.cacheSnapshot?.displayedWeekly(now: now) {
                let additionalGroups = preview.cacheSnapshot?.displayedAdditionalGroups(now: now) ?? []
                if !additionalGroups.isEmpty {
                    additionalGroupsSection(additionalGroups)
                }
                if showsWeeklyGraph, let resetsAt = weekly.resetsAt, resetsAt > 0 {
                    WeeklyRemainingHistoryBlock(
                        history: mergedHistory(currentWeekly: weekly, resetsAt: resetsAt),
                        resetWindowHistory: .empty,
                        weeklyWindow: weekly.windowReport(kind: .weekly),
                        currentReport: nil,
                        currentTimestamp: preview.cacheSnapshot?.lastUsageObservedAt
                            ?? Int(now.timeIntervalSince1970),
                        graphHeight: CodexUsagePanelLayout.weeklyGraphHeight(
                            fiveHourIsAvailable: preview.cacheSnapshot?.displayedFiveHour(now: now) != nil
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

    private func additionalGroupsSection(_ groups: [AntigravityUsageGroupSnapshot]) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                Image(systemName: "arrow.turn.down.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Self.antigravityAccent)
                Text("Antigravity 내 별도 풀")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Self.antigravityAccent)
                Spacer(minLength: 0)
                Text("Antigravity 귀속")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(.secondary)
            }

            ForEach(groups, id: \.name) { group in
                VStack(alignment: .leading, spacing: 2) {
                    Text(group.name)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    partnerWindowRow(title: "주간", window: group.weekly)
                    if let fiveHour = group.fiveHour {
                        partnerWindowRow(title: "5시간", window: fiveHour)
                    }
                }
                .padding(.vertical, 4)
                .padding(.horizontal, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Self.antigravityAccent.opacity(0.06))
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 6)
                        .strokeBorder(Self.antigravityAccent.opacity(0.22), style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
                }
            }
        }
        .accessibilityIdentifier("antigravity-additional-groups")
    }

    private func partnerWindowRow(title: String, window: AntigravityUsageWindow) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 1.5)
                .fill(Self.antigravityAccent.opacity(0.7))
                .frame(width: 3, height: 11)
            Text(title)
                .font(.caption2.weight(.semibold))
                .frame(width: CombinedUsageGaugeMetrics.windowTitleWidth, alignment: .leading)
            HStack(spacing: 6) {
                HStack(spacing: 2) {
                    Text("\(UsageMonitorState.percent(window.usedPercent))%")
                        .font(.caption2.monospacedDigit())
                        .frame(width: CombinedUsageGaugeMetrics.percentWidth, alignment: .trailing)
                        .lineLimit(1)
                    Text("사용")
                        .font(.caption2)
                        .lineLimit(1)
                        .fixedSize()
                }
                .foregroundStyle(.secondary)
                HStack(spacing: 2) {
                    Text("\(UsageMonitorState.percent(window.remainingPercent))%")
                        .font(.caption2.monospacedDigit())
                        .frame(width: CombinedUsageGaugeMetrics.percentWidth, alignment: .trailing)
                        .lineLimit(1)
                    Text("남음")
                        .font(.caption2)
                        .lineLimit(1)
                        .fixedSize()
                }
                .foregroundStyle(Color.green)
            }
            .fixedSize(horizontal: true, vertical: false)
            Spacer(minLength: 2)
            Text(UsageWindowStatus.resetDateLabel(resetsAt: window.resetsAt, now: now))
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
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
