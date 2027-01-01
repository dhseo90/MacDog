import CodexUsageCore
import Foundation
import SwiftUI

struct UsageProviderGaugeItem: Equatable, Identifiable {
    enum Kind: String, Equatable {
        case fiveHour
        case weekly
    }

    enum Value: Equatable {
        case ready(usedPercent: Double, remainingPercent: Double, resetsAt: Int?)
        case unavailable(String)
    }

    let provider: UsageProviderMode
    let kind: Kind
    let title: String
    let value: Value
    let isAuxiliary: Bool

    var id: String { "\(provider.rawValue)-\(kind.rawValue)-\(isAuxiliary)" }
}

struct UsageProviderSubGroup: Equatable, Identifiable {
    let name: String
    let items: [UsageProviderGaugeItem]

    var id: String { name }
}

struct CombinedUsageGaugeGroup: Equatable, Identifiable {
    let provider: UsageProviderMode
    let isAuxiliary: Bool
    let items: [UsageProviderGaugeItem]
    let subGroups: [UsageProviderSubGroup]

    init(
        provider: UsageProviderMode,
        isAuxiliary: Bool,
        items: [UsageProviderGaugeItem],
        subGroups: [UsageProviderSubGroup] = []
    ) {
        self.provider = provider
        self.isAuxiliary = isAuxiliary
        self.items = items
        self.subGroups = subGroups
    }

    var id: String { "\(provider.rawValue)-\(isAuxiliary)" }
}

protocol UsageGaugeQuerying {
    var provider: UsageProviderMode { get }
    func windows(from state: UsageMonitorState, now: Date, isAuxiliary: Bool) -> [UsageProviderGaugeItem]
    func subGroups(from state: UsageMonitorState, now: Date, isAuxiliary: Bool) -> [UsageProviderSubGroup]
}

extension UsageGaugeQuerying {
    func subGroups(from _: UsageMonitorState, now _: Date, isAuxiliary _: Bool) -> [UsageProviderSubGroup] {
        []
    }
}

enum UsageGaugeQueryCatalog {
    static var visibleQueries: [any UsageGaugeQuerying] {
        [
            CodexUsageGaugeQuery(),
            GrokUsageGaugeQuery(),
            ClaudeUsageGaugeQuery(),
            AntigravityUsageGaugeQuery()
        ]
    }

    static func displayOrder(
        main: UsageProviderMode,
        selection: UsageProviderSelection
    ) -> [any UsageGaugeQuerying] {
        let enabledQueries = visibleQueries.filter { query in
            selection.includes(query.provider)
        }
        guard let mainQuery = enabledQueries.first(where: { $0.provider == main }) else {
            return enabledQueries
        }
        return [mainQuery] + enabledQueries.filter { $0.provider != main }
    }
}

struct CodexUsageGaugeQuery: UsageGaugeQuerying {
    let provider = UsageProviderMode.codex

    func windows(from state: UsageMonitorState, now _: Date, isAuxiliary: Bool) -> [UsageProviderGaugeItem] {
        var items = [Self.weekly(state: state, isAuxiliary: isAuxiliary)]
        if !isAuxiliary, let fiveHour = Self.readyValue(from: state.codexLimit?.fiveHour) {
            items.append(
                UsageProviderGaugeItem(
                    provider: .codex,
                    kind: .fiveHour,
                    title: "5시간",
                    value: fiveHour,
                    isAuxiliary: false
                )
            )
        }
        return items
    }

    private static func weekly(state: UsageMonitorState, isAuxiliary: Bool) -> UsageProviderGaugeItem {
        UsageProviderGaugeItem(
            provider: .codex,
            kind: .weekly,
            title: "주간",
            value: readyValue(from: state.codexLimit?.weekly) ?? .unavailable("주간 확인 불가"),
            isAuxiliary: isAuxiliary
        )
    }

    fileprivate static func readyValue(from window: UsageWindowReport?) -> UsageProviderGaugeItem.Value? {
        guard let window else { return nil }
        return .ready(
            usedPercent: window.usedPercent,
            remainingPercent: window.remainingPercent,
            resetsAt: window.resetsAt
        )
    }
}

struct GrokUsageGaugeQuery: UsageGaugeQuerying {
    let provider = UsageProviderMode.grok

    func windows(from state: UsageMonitorState, now: Date, isAuxiliary: Bool) -> [UsageProviderGaugeItem] {
        [weekly(state: state, now: now, isAuxiliary: isAuxiliary)]
    }

    private func weekly(
        state: UsageMonitorState,
        now: Date,
        isAuxiliary: Bool
    ) -> UsageProviderGaugeItem {
        let preview = state.grokUsage
        let value: UsageProviderGaugeItem.Value
        if let weekly = preview.cacheSnapshot?.displayedWeekly(now: now) {
            value = .ready(
                usedPercent: weekly.usedPercent,
                remainingPercent: weekly.remainingPercent,
                resetsAt: weekly.resetsAt
            )
        } else {
            value = .unavailable(Self.unavailableText(preview, now: now))
        }
        return UsageProviderGaugeItem(
            provider: .grok,
            kind: .weekly,
            title: "주간",
            value: value,
            isAuxiliary: isAuxiliary
        )
    }

    private static func unavailableText(_ preview: GrokUsagePreviewState, now: Date) -> String {
        if let text = preview.weeklyCardUnavailableText() {
            return text
        }
        switch preview.status(now: now) {
        case .stale:
            return "오래된 cache · 갱신 대기"
        case .error:
            return "cache 확인 필요"
        case .waiting, .available:
            return "주간 cache 없음"
        }
    }
}

struct ClaudeUsageGaugeQuery: UsageGaugeQuerying {
    let provider = UsageProviderMode.claude

    func windows(from state: UsageMonitorState, now: Date, isAuxiliary: Bool) -> [UsageProviderGaugeItem] {
        let preview = state.claudeUsagePreview
        var items = [weekly(preview: preview, now: now, isAuxiliary: isAuxiliary)]
        if !isAuxiliary, let fiveHour = Self.readyValue(preview.currentWindow(.fiveHour, now: now)) {
            items.append(
                UsageProviderGaugeItem(
                    provider: .claude,
                    kind: .fiveHour,
                    title: "5시간",
                    value: fiveHour,
                    isAuxiliary: false
                )
            )
        }
        return items
    }

    private func weekly(
        preview: ClaudeUsagePreviewState,
        now: Date,
        isAuxiliary: Bool
    ) -> UsageProviderGaugeItem {
        let value = Self.readyValue(preview.currentWindow(.sevenDay, now: now))
            ?? .unavailable(Self.unavailableText(preview, now: now))
        return UsageProviderGaugeItem(
            provider: .claude,
            kind: .weekly,
            title: "주간",
            value: value,
            isAuxiliary: isAuxiliary
        )
    }

    private static func readyValue(_ window: ClaudeUsageWindowSnapshot?) -> UsageProviderGaugeItem.Value? {
        guard let usedPercent = window?.usedPercent else { return nil }
        return .ready(
            usedPercent: usedPercent,
            remainingPercent: 100 - usedPercent,
            resetsAt: window?.resetsAt
        )
    }

    private static func unavailableText(_ preview: ClaudeUsagePreviewState, now: Date) -> String {
        if preview.loadIssue != nil || preview.status(now: now) == .error {
            return preview.statusTitle(now: now)
        }
        if preview.usage == nil {
            return preview.statusTitle(now: now)
        }
        if preview.status(now: now) == .stale {
            return "오래된 event"
        }
        return "주간 미제공"
    }
}

struct AntigravityUsageGaugeQuery: UsageGaugeQuerying {
    let provider = UsageProviderMode.antigravity

    func windows(from state: UsageMonitorState, now: Date, isAuxiliary: Bool) -> [UsageProviderGaugeItem] {
        let preview = state.antigravityUsage
        var items = [weekly(preview: preview, now: now, isAuxiliary: isAuxiliary)]
        if let fiveHour = preview.cacheSnapshot?.displayedFiveHour(now: now) {
            items.append(
                UsageProviderGaugeItem(
                    provider: .antigravity,
                    kind: .fiveHour,
                    title: "5시간",
                    value: .ready(
                        usedPercent: fiveHour.usedPercent,
                        remainingPercent: fiveHour.remainingPercent,
                        resetsAt: fiveHour.resetsAt
                    ),
                    isAuxiliary: isAuxiliary
                )
            )
        }
        return items
    }

    func subGroups(from state: UsageMonitorState, now: Date, isAuxiliary: Bool) -> [UsageProviderSubGroup] {
        guard !isAuxiliary,
              let groups = state.antigravityUsage.cacheSnapshot?.displayedAdditionalGroups(now: now),
              !groups.isEmpty
        else {
            return []
        }
        return groups.map { group in
            var items = [
                UsageProviderGaugeItem(
                    provider: .antigravity,
                    kind: .weekly,
                    title: "주간",
                    value: .ready(
                        usedPercent: group.weekly.usedPercent,
                        remainingPercent: group.weekly.remainingPercent,
                        resetsAt: group.weekly.resetsAt
                    ),
                    isAuxiliary: false
                )
            ]
            if let fiveHour = group.fiveHour {
                items.append(
                    UsageProviderGaugeItem(
                        provider: .antigravity,
                        kind: .fiveHour,
                        title: "5시간",
                        value: .ready(
                            usedPercent: fiveHour.usedPercent,
                            remainingPercent: fiveHour.remainingPercent,
                            resetsAt: fiveHour.resetsAt
                        ),
                        isAuxiliary: false
                    )
                )
            }
            return UsageProviderSubGroup(name: group.name, items: items)
        }
    }

    private func weekly(
        preview: AntigravityUsagePreviewState,
        now: Date,
        isAuxiliary: Bool
    ) -> UsageProviderGaugeItem {
        let value: UsageProviderGaugeItem.Value
        if let weekly = preview.cacheSnapshot?.displayedWeekly(now: now) {
            value = .ready(
                usedPercent: weekly.usedPercent,
                remainingPercent: weekly.remainingPercent,
                resetsAt: weekly.resetsAt
            )
        } else {
            value = .unavailable(Self.unavailableText(preview, now: now))
        }
        return UsageProviderGaugeItem(
            provider: .antigravity,
            kind: .weekly,
            title: "주간",
            value: value,
            isAuxiliary: isAuxiliary
        )
    }

    private static func unavailableText(_ preview: AntigravityUsagePreviewState, now: Date) -> String {
        if let text = preview.weeklyCardUnavailableText() {
            return text
        }
        switch preview.status(now: now) {
        case .stale:
            return "오래된 cache · 갱신 대기"
        case .error:
            return "cache 확인 필요"
        case .waiting, .available:
            return "주간 cache 없음"
        }
    }
}

struct UsageTabSectionVisibility: Equatable {
    let showsCombinedGauges: Bool
    let showsPaceAndCredits: Bool
    let showsMainWeeklyGraph: Bool
    let showsDataStatus: Bool

    static func make(
        mode: UsageProviderMode,
        selection: UsageProviderSelection
    ) -> UsageTabSectionVisibility {
        return UsageTabSectionVisibility(
            showsCombinedGauges: true,
            showsPaceAndCredits: true,
            showsMainWeeklyGraph: selection.detailGraphVisible,
            showsDataStatus: true
        )
    }
}

enum CombinedUsageGaugeMetrics {
    static let windowTitleWidth: CGFloat = 34
    static let percentWidth: CGFloat = 30
}

enum CombinedUsageGaugeCopy {
    static func usedText(usedPercent: Double) -> String {
        "\(UsageMonitorState.percent(usedPercent))% 사용"
    }

    static func remainingText(remainingPercent: Double) -> String {
        "\(UsageMonitorState.percent(remainingPercent))% 남음"
    }

    static func usageText(_ value: UsageProviderGaugeItem.Value) -> String {
        switch value {
        case let .ready(usedPercent, remainingPercent, _):
            "\(usedText(usedPercent: usedPercent)) \(remainingText(remainingPercent: remainingPercent))"
        case let .unavailable(detail):
            detail
        }
    }

    static func resetText(
        _ value: UsageProviderGaugeItem.Value,
        now: Date,
        showsUnusedWhenZeroWithoutReset: Bool = false
    ) -> String {
        switch value {
        case let .ready(usedPercent, _, resetsAt):
            if showsUnusedWhenZeroWithoutReset,
               resetsAt == nil,
               usedPercent <= 0 {
                return "미사용"
            }
            return UsageWindowStatus.resetDateLabel(resetsAt: resetsAt, now: now)
        case .unavailable:
            return ""
        }
    }
}

struct CombinedUsageGauges: Equatable {
    let groups: [CombinedUsageGaugeGroup]

    var items: [UsageProviderGaugeItem] {
        groups.flatMap(\.items)
    }

    static func make(state: UsageMonitorState, now: Date = Date()) -> CombinedUsageGauges {
        let main = state.runtimeProviderMode
        let groups = UsageGaugeQueryCatalog.displayOrder(
            main: main,
            selection: state.usageProviderSelection
        ).compactMap { query -> CombinedUsageGaugeGroup? in
            let isAuxiliary = query.provider != main
            let items = query.windows(from: state, now: now, isAuxiliary: isAuxiliary)
            guard !items.isEmpty else { return nil }
            return CombinedUsageGaugeGroup(
                provider: query.provider,
                isAuxiliary: isAuxiliary,
                items: items,
                subGroups: query.subGroups(from: state, now: now, isAuxiliary: isAuxiliary)
            )
        }
        return CombinedUsageGauges(groups: groups)
    }
}

struct CombinedUsageGaugesView: View {
    let gauges: CombinedUsageGauges
    let now: Date

    init(gauges: CombinedUsageGauges, now: Date = Date()) {
        self.gauges = gauges
        self.now = now
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(gauges.groups) { group in
                providerCard(group)
            }
        }
        .accessibilityIdentifier("combined-usage-gauges")
    }

    private func providerCard(_ group: CombinedUsageGaugeGroup) -> some View {
        let accent = providerAccent(group.provider)
        return VStack(alignment: .leading, spacing: 2) {
            Text(group.provider.label)
                .font(Self.rowFont.weight(.semibold))
                .foregroundStyle(group.isAuxiliary ? .secondary : accent)
            ForEach(group.items) { item in
                compactRow(item, accent: accent)
            }
            if !group.subGroups.isEmpty {
                Rectangle()
                    .fill(accent.opacity(0.22))
                    .frame(height: 0.5)
                    .padding(.vertical, 2)
                ForEach(group.subGroups) { subGroup in
                    subGroupSection(subGroup, accent: accent)
                }
            }
        }
        .padding(.vertical, 5)
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(accent.opacity(group.isAuxiliary ? 0.06 : 0.11))
        )
        .overlay {
            RoundedRectangle(cornerRadius: 6)
                .strokeBorder(accent.opacity(group.isAuxiliary ? 0.20 : 0.34), lineWidth: 1)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(group.provider.label)
    }

    private func compactRow(
        _ item: UsageProviderGaugeItem,
        accent: Color
    ) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 1.5)
                .fill(accent)
                .frame(width: 3, height: 11)
            Text(item.title)
                .font(Self.rowFont.weight(.semibold))
                .frame(width: CombinedUsageGaugeMetrics.windowTitleWidth, alignment: .leading)
            usageValue(item.value)
            Spacer(minLength: 2)
            Text(resetText(item.value))
                .font(Self.rowFont)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .accessibilityLabel("\(item.provider.label) \(item.title)")
        .accessibilityValue("\(CombinedUsageGaugeCopy.usageText(item.value)) \(resetText(item.value))")
    }

    @ViewBuilder
    private func usageValue(_ value: UsageProviderGaugeItem.Value) -> some View {
        switch value {
        case let .ready(usedPercent, remainingPercent, _):
            HStack(spacing: 6) {
                percentPair(value: usedPercent, label: "사용", color: .secondary)
                percentPair(value: remainingPercent, label: "남음", color: Self.remainingColor)
            }
            .fixedSize(horizontal: true, vertical: false)
        case let .unavailable(detail):
            Text(detail)
                .font(Self.rowFont)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    private func percentPair(value: Double, label: String, color: Color) -> some View {
        HStack(spacing: 2) {
            Text("\(UsageMonitorState.percent(value))%")
                .font(Self.rowDigitFont)
                .frame(width: CombinedUsageGaugeMetrics.percentWidth, alignment: .trailing)
                .lineLimit(1)
            Text(label)
                .font(Self.rowFont)
                .lineLimit(1)
                .fixedSize()
        }
        .foregroundStyle(color)
        .fixedSize(horizontal: true, vertical: false)
    }

    private func providerAccent(_ provider: UsageProviderMode) -> Color {
        switch provider {
        case .codex:
            Color(red: 0.20, green: 0.48, blue: 0.86)
        case .grok:
            Color(red: 0.86, green: 0.45, blue: 0.16)
        case .claude:
            Color(red: 0.45, green: 0.32, blue: 0.72)
        case .antigravity:
            Color(red: 0.14, green: 0.62, blue: 0.56)
        }
    }

    private func subGroupSection(
        _ subGroup: UsageProviderSubGroup,
        accent: Color
    ) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                Image(systemName: "arrow.turn.down.right")
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(accent.opacity(0.85))
                Text(subGroup.name)
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 2)
                Text("내부 풀")
                    .font(.system(size: 8.5, weight: .medium))
                    .foregroundStyle(accent.opacity(0.85))
            }
            ForEach(subGroup.items) { item in
                compactSubGroupRow(item, accent: accent)
            }
        }
        .accessibilityIdentifier("antigravity-additional-groups")
    }

    private func compactSubGroupRow(
        _ item: UsageProviderGaugeItem,
        accent: Color
    ) -> some View {
        let reset = CombinedUsageGaugeCopy.resetText(
            item.value,
            now: now,
            showsUnusedWhenZeroWithoutReset: true
        )
        return HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 1)
                .fill(accent.opacity(0.55))
                .frame(width: 2, height: 9)
                .padding(.leading, 4)
            Text(item.title)
                .font(Self.subRowFont.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(width: CombinedUsageGaugeMetrics.windowTitleWidth - 4, alignment: .leading)
            subUsageValue(item.value)
            Spacer(minLength: 2)
            Text(reset)
                .font(Self.subRowFont)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .accessibilityLabel("\(item.provider.label) \(item.title)")
        .accessibilityValue("\(CombinedUsageGaugeCopy.usageText(item.value)) \(reset)")
    }

    @ViewBuilder
    private func subUsageValue(_ value: UsageProviderGaugeItem.Value) -> some View {
        switch value {
        case let .ready(usedPercent, remainingPercent, _):
            HStack(spacing: 5) {
                subPercentPair(value: usedPercent, label: "사용", color: .secondary)
                subPercentPair(value: remainingPercent, label: "남음", color: Self.remainingColor)
            }
            .fixedSize(horizontal: true, vertical: false)
        case let .unavailable(detail):
            Text(detail)
                .font(Self.subRowFont)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    private func subPercentPair(value: Double, label: String, color: Color) -> some View {
        HStack(spacing: 2) {
            Text("\(UsageMonitorState.percent(value))%")
                .font(Self.subRowDigitFont)
                .frame(width: CombinedUsageGaugeMetrics.percentWidth - 2, alignment: .trailing)
                .lineLimit(1)
            Text(label)
                .font(Self.subRowFont)
                .lineLimit(1)
                .fixedSize()
        }
        .foregroundStyle(color)
        .fixedSize(horizontal: true, vertical: false)
    }

    private static let rowFont = Font.caption2
    private static let rowDigitFont = Font.caption2.monospacedDigit()
    private static let subRowFont = Font.system(size: 9.5)
    private static let subRowDigitFont = Font.system(size: 9.5).monospacedDigit()
    private static let remainingColor = Color.green

    private func resetText(_ value: UsageProviderGaugeItem.Value) -> String {
        CombinedUsageGaugeCopy.resetText(value, now: now)
    }
}
