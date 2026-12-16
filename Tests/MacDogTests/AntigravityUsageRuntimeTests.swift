import CodexUsageCore
import Foundation
import XCTest
@testable import MacDog

final class AntigravityUsageRuntimeTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_900_000_000)

    func testRunnerPhaseMenuBarLabelAndNotificationsUseFreshAntigravityWindows() throws {
        let fetchedAt = Int(now.timeIntervalSince1970) - 60
        let weekly = try XCTUnwrap(AntigravityUsageWindow(remainingFraction: 0.40, resetsAt: fetchedAt + 604_800))
        let fiveHour = try XCTUnwrap(AntigravityUsageWindow(remainingFraction: 0.04, resetsAt: fetchedAt + 1_200))
        let preview = AntigravityUsagePreviewState(
            isEnabled: true,
            cacheSnapshot: AntigravityUsageCacheSnapshot(
                fetchedAt: fetchedAt,
                lastUsageObservedAt: fetchedAt,
                staleAfterSeconds: 600,
                groupName: "Gemini Models",
                weekly: weekly,
                fiveHour: fiveHour,
                issue: nil
            ),
            history: .empty,
            loadIssue: nil
        )
        let state = UsageMonitorState(
            report: nil,
            cacheSnapshot: nil,
            errorMessage: nil,
            antigravityUsage: preview,
            usageProviderMode: .antigravity,
            usageProviderSelection: UsageProviderSelection(
                enabled: .antigravity,
                main: .antigravity,
                detailGraphVisible: true
            ),
            runnerEvaluationDate: now
        )

        XCTAssertEqual(state.phase, .sprint)
        XCTAssertEqual(
            MenuBarWeeklyRemainingLabel.make(state: state, visible: true, showsPercentSign: true, now: now).text,
            "40%"
        )
        XCTAssertTrue(state.toolTip.contains("96% 5시간"))
        XCTAssertTrue(state.toolTip.contains("60% 주간"))
        XCTAssertTrue(state.nextResetGlance(now: now)?.contains("5시간") == true)

        let candidates = AntigravityUsageNotificationPolicy().candidates(for: preview, now: now)
        XCTAssertTrue(candidates.contains(where: { $0.window == .fiveHour && $0.event == .approachingLimit }))
        XCTAssertTrue(candidates.contains(where: { $0.window == .fiveHour && $0.event == .resetSoon }))
        XCTAssertFalse(candidates.contains(where: { $0.window == .weekly }))
    }

    func testInstallAndLoginGuidanceMatchIssueCodes() {
        let fetchedAt = Int(now.timeIntervalSince1970)
        let missingCLI = AntigravityUsagePreviewState(
            isEnabled: true,
            cacheSnapshot: AntigravityUsageCacheSnapshot(
                fetchedAt: fetchedAt,
                lastUsageObservedAt: nil,
                staleAfterSeconds: 600,
                weekly: nil,
                issue: AntigravityUsageCacheIssue(code: "cli-not-found", recordedAt: fetchedAt)
            ),
            history: .empty,
            loadIssue: nil
        )
        XCTAssertTrue(missingCLI.showsInstallActions)
        XCTAssertFalse(missingCLI.showsLoginActions)
        XCTAssertEqual(missingCLI.weeklyCardUnavailableText(), "agy 설치 필요")

        let authRequired = AntigravityUsagePreviewState(
            isEnabled: true,
            cacheSnapshot: AntigravityUsageCacheSnapshot(
                fetchedAt: fetchedAt,
                lastUsageObservedAt: nil,
                staleAfterSeconds: 600,
                weekly: nil,
                issue: AntigravityUsageCacheIssue(code: "auth-required", recordedAt: fetchedAt)
            ),
            history: .empty,
            loadIssue: nil
        )
        XCTAssertFalse(authRequired.showsInstallActions)
        XCTAssertTrue(authRequired.showsLoginActions)
        XCTAssertEqual(authRequired.weeklyCardUnavailableText(), "로그인 필요")
        XCTAssertTrue(AntigravityCLISetupGuide.installCommand.contains("https://antigravity.google/cli/install.sh"))
        XCTAssertEqual(AntigravityCLISetupGuide.loginCommand, "agy")
    }

    func testPartnerPoolStaysScopedToAntigravityAndDoesNotCreateSeparateProviderGauge() throws {
        let fetchedAt = Int(now.timeIntervalSince1970) - 30
        let geminiWeekly = try XCTUnwrap(AntigravityUsageWindow(remainingFraction: 0.90, resetsAt: fetchedAt + 604_800))
        let partnerWeekly = try XCTUnwrap(AntigravityUsageWindow(remainingFraction: 0.05, resetsAt: nil))
        let preview = AntigravityUsagePreviewState(
            isEnabled: true,
            cacheSnapshot: AntigravityUsageCacheSnapshot(
                fetchedAt: fetchedAt,
                lastUsageObservedAt: fetchedAt,
                staleAfterSeconds: 600,
                groupName: "Gemini Models",
                weekly: geminiWeekly,
                fiveHour: nil,
                additionalGroups: [
                    AntigravityUsageGroupSnapshot(
                        name: "Claude and GPT models",
                        weekly: partnerWeekly,
                        fiveHour: nil
                    )
                ],
                issue: nil
            ),
            history: .empty,
            loadIssue: nil
        )
        let state = UsageMonitorState(
            report: nil,
            cacheSnapshot: nil,
            errorMessage: nil,
            antigravityUsage: preview,
            usageProviderMode: .antigravity,
            usageProviderSelection: UsageProviderSelection(
                enabled: .antigravity,
                main: .antigravity,
                detailGraphVisible: true
            ),
            runnerEvaluationDate: now
        )

        let gauges = CombinedUsageGauges.make(state: state, now: now)
        XCTAssertEqual(gauges.groups.map(\.provider), [.antigravity])
        XCTAssertEqual(gauges.groups[0].subGroups.map(\.name), ["Claude and GPT models"])
        XCTAssertEqual(gauges.groups[0].subGroups[0].items.map(\.kind), [.weekly])
        XCTAssertEqual(state.phase, .calm)
        XCTAssertEqual(
            MenuBarWeeklyRemainingLabel.make(state: state, visible: true, showsPercentSign: true, now: now).text,
            "90%"
        )
        XCTAssertEqual(preview.cacheSnapshot?.displayedAdditionalGroups(now: now).first?.name, "Claude and GPT models")
        XCTAssertEqual(
            CombinedUsageGaugeCopy.resetText(
                .ready(usedPercent: 0, remainingPercent: 100, resetsAt: nil),
                now: now,
                showsUnusedWhenZeroWithoutReset: true
            ),
            "미사용"
        )
        XCTAssertEqual(
            CombinedUsageGaugeCopy.resetText(
                .ready(usedPercent: 15, remainingPercent: 85, resetsAt: nil),
                now: now,
                showsUnusedWhenZeroWithoutReset: true
            ),
            "리셋 미정"
        )
    }
}
