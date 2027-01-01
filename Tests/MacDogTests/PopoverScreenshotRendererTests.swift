import AppKit
import CodexUsageCore
import SwiftUI
import XCTest
@testable import MacDog

@MainActor
final class PopoverScreenshotRendererTests: XCTestCase {
    func testUsagePopoverFirstFrameFillsScreenshotCanvas() {
        let now = MacDogDemoData.readmeScreenshotTimestamp
        let view = UsagePopoverView(
            state: MacDogDemoData.state(
                selection: UsageProviderSelection(
                    enabled: .codex,
                    main: .codex,
                    detailGraphVisible: true
                ),
                now: now
            ),
            notificationAuthorizationClient: StaticUsageNotificationAuthorizationClient(status: .notDetermined),
            now: Date(timeIntervalSince1970: TimeInterval(now))
        )

        let image = render(view: view, size: NSSize(width: 370, height: 408), scale: 2)

        XCTAssertGreaterThan(
            screenshotColorDistance(in: image, from: CGPoint(x: 0.02, y: 0.02), to: CGPoint(x: 0.89, y: 0.12)),
            0.12
        )
        XCTAssertGreaterThan(
            screenshotColorDistance(in: image, from: CGPoint(x: 0.02, y: 0.02), to: CGPoint(x: 0.10, y: 0.30)),
            0.12
        )
    }

    func testReadmePopoverScreenshotKeepsMarginOnEverySide() {
        let now = MacDogDemoData.readmeScreenshotTimestamp
        let defaults = UserDefaults.standard
        let previousModule = defaults.object(forKey: RunnerPreferences.popoverModuleKey)
        defer {
            if let previousModule {
                defaults.set(previousModule, forKey: RunnerPreferences.popoverModuleKey)
            } else {
                defaults.removeObject(forKey: RunnerPreferences.popoverModuleKey)
            }
        }
        defaults.set(MacDogPopoverModule.codex.rawValue, forKey: RunnerPreferences.popoverModuleKey)
        let view = UsagePopoverView(
            state: MacDogDemoData.state(
                selection: UsageProviderSelection(
                    enabled: [.codex, .grok],
                    main: .codex,
                    detailGraphVisible: true
                ),
                now: now
            ),
            notificationAuthorizationClient: StaticUsageNotificationAuthorizationClient(status: .notDetermined),
            now: Date(timeIntervalSince1970: TimeInterval(now))
        )
        let canvas = Self.readmePopoverCanvasSize
        let margin = Self.readmePopoverMargin
        let hostingView = readmeHostingView(view)
        _ = snapshot(hostingView: hostingView, size: canvas, scale: 2)
        hostingView.needsLayout = true
        hostingView.layoutSubtreeIfNeeded()
        hostingView.displayIfNeeded()

        let image = snapshot(hostingView: hostingView, size: canvas, scale: 2)
        XCTAssertEqual(image.size.width, canvas.width, accuracy: 0.5)
        XCTAssertEqual(image.size.height, canvas.height, accuracy: 0.5)

        func unitPoint(x: CGFloat, y: CGFloat) -> CGPoint {
            CGPoint(x: x / canvas.width, y: y / canvas.height)
        }
        let left = unitPoint(x: 2, y: canvas.height / 2)
        let right = unitPoint(x: canvas.width - 3, y: canvas.height / 2)
        let top = unitPoint(x: canvas.width / 2, y: 2)
        let bottom = unitPoint(x: canvas.width / 2, y: canvas.height - 3)
        XCTAssertLessThan(screenshotColorDistance(in: image, from: left, to: right), 0.04)
        XCTAssertLessThan(screenshotColorDistance(in: image, from: top, to: bottom), 0.04)
        XCTAssertLessThan(screenshotColorDistance(in: image, from: left, to: top), 0.04)
        XCTAssertGreaterThan(
            screenshotColorDistance(
                in: image,
                from: left,
                to: unitPoint(x: canvas.width * 0.85, y: canvas.height * 0.20)
            ),
            0.2
        )

        let names = ["codex-reset-credits", "codex-remaining-credits", "codex-data-status"]
        let probes = allDescendants(of: hostingView).filter { view in
            names.contains(view.identifier?.rawValue ?? "")
        }
        XCTAssertEqual(Set(probes.compactMap { $0.identifier?.rawValue }), Set(names))
        for probe in probes {
            let frame = probe.convert(probe.bounds, to: hostingView)
            XCTAssertGreaterThanOrEqual(frame.minX, margin - 0.5, probe.identifier?.rawValue ?? "")
            XCTAssertGreaterThanOrEqual(frame.minY, margin - 0.5, probe.identifier?.rawValue ?? "")
            XCTAssertLessThanOrEqual(frame.maxX, canvas.width - margin + 0.5, probe.identifier?.rawValue ?? "")
            XCTAssertLessThanOrEqual(frame.maxY, canvas.height - margin + 0.5, probe.identifier?.rawValue ?? "")
            XCTAssertGreaterThan(frame.width, 20, probe.identifier?.rawValue ?? "")
            XCTAssertGreaterThan(frame.height, 8, probe.identifier?.rawValue ?? "")
        }
    }

    func testUsagePopoverRendersSingleCodexMainDualGrokMainDualAndGraphHiddenStates() throws {
        let now = MacDogDemoData.readmeScreenshotTimestamp
        let cases: [(String, UsageProviderSelection, Int)] = [
            (
                "single-codex",
                UsageProviderSelection(enabled: .codex, main: .codex, detailGraphVisible: true),
                2
            ),
            (
                "codex-main-dual",
                UsageProviderSelection(enabled: [.codex, .grok], main: .codex, detailGraphVisible: true),
                3
            ),
            (
                "grok-main-dual",
                UsageProviderSelection(enabled: [.codex, .grok], main: .grok, detailGraphVisible: true),
                2
            ),
            (
                "graph-hidden",
                UsageProviderSelection(enabled: [.codex, .grok], main: .codex, detailGraphVisible: false),
                3
            )
        ]

        for (name, selection, gaugeCount) in cases {
            let state = MacDogDemoData.state(selection: selection, now: now)
            let gauges = CombinedUsageGauges.make(
                state: state,
                now: Date(timeIntervalSince1970: TimeInterval(now))
            )
            XCTAssertEqual(gauges.items.count, gaugeCount, name)
            XCTAssertEqual(
                UsageTabSectionVisibility.make(mode: state.usageProviderMode, selection: selection)
                    .showsMainWeeklyGraph,
                selection.detailGraphVisible,
                name
            )

            let image = renderUsagePopover(state)
            if name == "codex-main-dual",
               ProcessInfo.processInfo.environment["MACDOG_WRITE_FIVEHOUR_PREVIEW"] == "1" {
                try write(
                    image: image,
                    to: URL(fileURLWithPath: "/tmp/macdog-fivehour-preview.png")
                )
            }
            XCTAssertGreaterThan(image.tiffRepresentation?.count ?? 0, 100, name)
            XCTAssertGreaterThan(
                screenshotColorDistance(
                    in: image,
                    from: CGPoint(x: 0.02, y: 0.02),
                    to: CGPoint(x: 0.89, y: 0.12)
                ),
                0.12,
                name
            )
        }
    }

    func testSettingsPanelRendersVisibleProviderCheckboxesWithoutSubTabs() {
        let view = SettingsPanel(
            privilegedHelperInstallSnapshot: .missing,
            onAction: { _ in },
            onPreferencesChanged: {},
            notificationAuthorizationClient: StaticUsageNotificationAuthorizationClient(status: .notDetermined)
        )
        let image = render(view: view, size: NSSize(width: 292, height: 360), scale: 2)
        XCTAssertGreaterThan(image.tiffRepresentation?.count ?? 0, 100)
    }

    func testClaudeMainWithCodexAndAntigravityRendersConnectionAndReadyStates() throws {
        let timestamp = MacDogDemoData.readmeScreenshotTimestamp
        let now = Date(timeIntervalSince1970: TimeInterval(timestamp))
        let selection = UsageProviderSelection.exclusive(for: .claude).enabling(.codex).enabling(.antigravity)
        let demo = MacDogDemoData.state(selection: selection, now: timestamp)
        let waiting = ClaudeUsagePreviewState(isEnabled: true, cacheSnapshot: nil, history: .empty, loadIssue: nil)
        let gemini = AntigravityUsagePreviewState(
            isEnabled: true,
            cacheSnapshot: AntigravityUsageCacheSnapshot(
                fetchedAt: timestamp, lastUsageObservedAt: timestamp, staleAfterSeconds: 600,
                weekly: try XCTUnwrap(AntigravityUsageWindow(remainingFraction: 0.82, resetsAt: timestamp + 120_000)),
                fiveHour: try XCTUnwrap(AntigravityUsageWindow(remainingFraction: 0.67, resetsAt: timestamp + 900)),
                issue: nil
            ),
            history: .empty, loadIssue: nil
        )
        for preview in [waiting, Self.claudePreview(now: now)] {
            let state = UsageMonitorState(
                report: demo.report, cacheSnapshot: nil, errorMessage: nil,
                claudeUsagePreview: preview, antigravityUsage: gemini,
                usageProviderMode: .claude, usageProviderSelection: selection
            )
            let gauges = CombinedUsageGauges.make(state: state, now: now)
            XCTAssertEqual(gauges.groups.map(\.provider), [.claude, .codex, .antigravity])
            XCTAssertEqual(gauges.items.count, preview.showsStatusLineBridge ? 4 : 5)
            let view = UsagePopoverView(state: state, now: now)
            let image = render(view: view, size: MacDogPopoverLayout.outerSize, scale: 2)
            XCTAssertGreaterThan(image.tiffRepresentation?.count ?? 0, 100)
        }
    }

    func testClaudeUsageWaitingPartialReadyStaleAndErrorStatesRender() throws {
        let now = Date(timeIntervalSince1970: 1_900_000_000)
        let previews = [
            ClaudeUsagePreviewState(
                isEnabled: true,
                cacheSnapshot: nil,
                history: .empty,
                loadIssue: nil
            ),
            Self.claudePreview(now: now, includeSevenDay: false),
            Self.claudePreview(now: now),
            Self.claudePreview(now: now, observedAtOffset: -1_000, staleAfterSeconds: 60),
            Self.claudePreview(now: now, issueCode: "status_line_decode_failed")
        ]

        for preview in previews {
            let view = ClaudeUsagePreviewPanel(preview: preview, now: now)
                .frame(width: 254, alignment: .topLeading)
            let image = render(view: view, size: NSSize(width: 254, height: 310), scale: 2)
            XCTAssertGreaterThan(image.tiffRepresentation?.count ?? 0, 100)
        }

        let source = try String(contentsOfFile: "Sources/MacDog/Popover/ClaudeUsagePreviewPanel.swift")
        XCTAssertTrue(source.contains("Claude 사용량"))
        XCTAssertTrue(source.contains("% 사용 · "))
        XCTAssertTrue(source.contains("% 남음"))
        XCTAssertTrue(source.contains("Claude 연결 필요"))
        XCTAssertTrue(source.contains("연결 명령 복사"))
        XCTAssertTrue(source.contains("connectionGuide.standaloneCommand"))
        XCTAssertFalse(source.contains("PREVIEW"))
        XCTAssertFalse(source.contains("Claude Preview"))
        XCTAssertFalse(source.contains("CodexResetCreditsBlock"))
    }

    func testClaudeHistoryCurrentPastCompareGraphsExportProviderLabeledPNG() throws {
        let now = Date(timeIntervalSince1970: 1_900_000_000)
        let preview = Self.claudePreview(now: now)
        let currentReset = try XCTUnwrap(preview.usage?.sevenDay?.resetsAt)
        let pastReset = currentReset - ClaudeUsageWindowKind.sevenDay.windowDurationMins * 60

        for mode in ClaudeUsageHistoryGraphMode.allCases {
            let data = CodexUsageGraphImageExporter.pngData(
                for: ClaudeUsageGraphSnapshotView(
                    kind: .sevenDay,
                    mode: mode,
                    currentResetsAt: currentReset,
                    pastResetsAt: pastReset,
                    history: preview.history
                ),
                size: CGSize(width: 520, height: 180),
                scale: 2
            )
            XCTAssertEqual(data?.prefix(8), Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]))
        }

        let source = try String(contentsOfFile: "Sources/MacDog/Popover/ClaudeUsagePreviewPanel.swift")
        XCTAssertTrue(source.contains("macdog-claude-usage-"))
        XCTAssertTrue(source.contains("Claude ·"))
    }

    func testCodexResetCreditsBlockBuildsCompactLayout() {
        let resetCredits = RateLimitResetCreditsSummary(
            availableCount: 3,
            credits: [
                RateLimitResetCredit(
                    id: "credit_1",
                    status: "available",
                    resetType: "manual",
                    expiresAt: "2027-01-16T09:30:00Z"
                ),
                RateLimitResetCredit(
                    id: "credit_2",
                    status: "available",
                    resetType: "manual",
                    expiresAt: "2027-01-17T11:00:00Z"
                ),
                RateLimitResetCredit(
                    id: "credit_3",
                    status: "available",
                    resetType: "manual",
                    expiresAt: "2027-01-18T12:30:00Z"
                )
            ]
        )

        XCTAssertEqual(CodexResetCreditTextFormatter.countText(for: resetCredits), "3장")
        XCTAssertEqual(
            CodexResetCreditTextFormatter.firstExpiryText(for: resetCredits, timeZone: TimeZone(secondsFromGMT: 9 * 60 * 60)!),
            "먼저 1/16 18:30까지"
        )
        XCTAssertEqual(
            CodexResetCreditTextFormatter.expirySummary(for: resetCredits, timeZone: TimeZone(secondsFromGMT: 9 * 60 * 60)!),
            "먼저 1/16 18:30까지 · 1/17 20:00까지 · 1/18 21:30까지"
        )
        XCTAssertEqual(
            CodexResetCreditTextFormatter.expiryText(
                for: RateLimitResetCredit(
                    id: "live_credit",
                    status: "available",
                    resetType: "manual",
                    expiresAt: "2026-07-18T00:34:01.707337Z"
                ),
                timeZone: TimeZone(secondsFromGMT: 9 * 60 * 60)!
            ),
            "7/18 09:34까지"
        )

        let view = CodexResetCreditsBlock(resetCredits: resetCredits)

        let contentWidth = MacDogPopoverLayout.contentSurfaceSize.width -
            (MacDogPopoverLayout.contentPadding * 2)
        let hostingView = NSHostingView(rootView: view.frame(width: contentWidth))
        hostingView.frame = NSRect(x: 0, y: 0, width: contentWidth, height: 96)
        hostingView.layoutSubtreeIfNeeded()

        XCTAssertLessThanOrEqual(hostingView.fittingSize.height, 96)
    }

    func testCodexResetCreditsBlockKeepsFiveCreditsCompactAndSortedByExpiry() {
        let resetCredits = Self.resetCredits(count: 5, shuffled: true)

        XCTAssertEqual(CodexResetCreditTextFormatter.countText(for: resetCredits), "5장")
        XCTAssertEqual(
            CodexResetCreditTextFormatter.expirySummary(for: resetCredits, timeZone: TimeZone(secondsFromGMT: 9 * 60 * 60)!),
            "먼저 7/18 09:34까지 · 7/27 08:47까지 · 8/1 04:07까지 · 8/5 12:20까지 · 8/9 21:10까지"
        )

        let view = CodexResetCreditsBlock(resetCredits: resetCredits)

        let contentWidth = MacDogPopoverLayout.contentSurfaceSize.width -
            (MacDogPopoverLayout.contentPadding * 2)
        let hostingView = NSHostingView(rootView: view.frame(width: contentWidth))
        hostingView.frame = NSRect(x: 0, y: 0, width: contentWidth, height: 96)
        hostingView.layoutSubtreeIfNeeded()

        XCTAssertLessThanOrEqual(hostingView.fittingSize.height, 96)
    }

    func testCodexResetCreditFormatterUsesActionableCopyWhenExpiryDetailsAreUnavailable() {
        let resetCredits = RateLimitResetCreditsSummary(availableCount: 2)

        XCTAssertEqual(CodexResetCreditTextFormatter.countText(for: resetCredits), "2장")
        XCTAssertEqual(
            CodexResetCreditTextFormatter.expirySummary(for: resetCredits),
            "만료일 갱신 필요"
        )
    }

    func testCodexPageShowsRemainingCreditUnderResetCreditsOnlyWhenPresent() {
        XCTAssertNil(CodexRemainingCreditTextFormatter.displayText(for: nil))
        XCTAssertNil(
            CodexRemainingCreditTextFormatter.displayText(
                for: CreditsSnapshot(hasCredits: false, unlimited: false, balance: "12")
            )
        )
        XCTAssertNil(
            CodexRemainingCreditTextFormatter.displayText(
                for: CreditsSnapshot(hasCredits: false, unlimited: true, balance: nil)
            )
        )
        XCTAssertNil(
            CodexRemainingCreditTextFormatter.displayText(
                for: CreditsSnapshot(hasCredits: true, unlimited: false, balance: nil)
            )
        )
        XCTAssertNil(
            CodexRemainingCreditTextFormatter.displayText(
                for: CreditsSnapshot(hasCredits: true, unlimited: false, balance: "  \n")
            )
        )
        XCTAssertEqual(
            CodexRemainingCreditTextFormatter.displayText(
                for: CreditsSnapshot(hasCredits: true, unlimited: true, balance: "12")
            ),
            "무제한"
        )
        XCTAssertEqual(
            CodexRemainingCreditTextFormatter.displayText(
                for: CreditsSnapshot(hasCredits: true, unlimited: false, balance: "12.00")
            ),
            "12"
        )
        XCTAssertEqual(
            CodexRemainingCreditTextFormatter.displayText(
                for: CreditsSnapshot(hasCredits: true, unlimited: false, balance: "146.0874125000")
            ),
            "146"
        )
        XCTAssertEqual(
            CodexRemainingCreditTextFormatter.displayText(
                for: CreditsSnapshot(hasCredits: true, unlimited: false, balance: "12.9")
            ),
            "12"
        )
        XCTAssertEqual(
            CodexRemainingCreditTextFormatter.displayText(
                for: CreditsSnapshot(hasCredits: true, unlimited: false, balance: "0.9")
            ),
            "0"
        )
        XCTAssertEqual(
            CodexRemainingCreditTextFormatter.displayText(
                for: CreditsSnapshot(hasCredits: true, unlimited: false, balance: "0")
            ),
            "0"
        )
        XCTAssertEqual(
            CodexRemainingCreditTextFormatter.displayText(
                for: CreditsSnapshot(hasCredits: true, unlimited: false, balance: " promo ")
            ),
            "promo"
        )

        let resetHeight = hostedHeight(
            of: CodexResetCreditsBlock(resetCredits: Self.resetCredits(count: 3, shuffled: false))
        )
        let creditHeight = hostedHeight(of: CodexRemainingCreditsBlock(text: "12"))
        XCTAssertEqual(resetHeight, creditHeight, accuracy: 4)
        XCTAssertLessThanOrEqual(resetHeight, 96)

        let absentPanel = codexPanelHeight(credits: nil)
        let flaggedOffPanel = codexPanelHeight(
            credits: CreditsSnapshot(hasCredits: false, unlimited: false, balance: "12")
        )
        let presentPanel = codexPanelHeight(
            credits: CreditsSnapshot(hasCredits: true, unlimited: false, balance: "12")
        )
        XCTAssertEqual(absentPanel, flaggedOffPanel, accuracy: 0.5)
        XCTAssertGreaterThan(presentPanel, absentPanel)
        XCTAssertLessThanOrEqual(presentPanel, MacDogPopoverLayout.nonScrollableContentHeight)
        XCTAssertFalse(CodexResetCreditTextFormatter.showsRow(nil))
        XCTAssertFalse(CodexResetCreditTextFormatter.showsRow(RateLimitResetCreditsSummary(availableCount: 0)))
        XCTAssertTrue(CodexResetCreditTextFormatter.showsRow(RateLimitResetCreditsSummary(availableCount: 1)))
    }

    func testCodexTabFitsOnOnePageWithoutScrollingWhenCreditsArePresent() {
        let now = MacDogDemoData.readmeScreenshotTimestamp
        let dual = UsageProviderSelection(
            enabled: [.codex, .grok],
            main: .codex,
            detailGraphVisible: true
        )
        let codexOnly = UsageProviderSelection(
            enabled: .codex,
            main: .codex,
            detailGraphVisible: true
        )
        let dualState = MacDogDemoData.state(selection: dual, now: now)
        let cases: [(String, UsageMonitorState)] = [
            ("dual-both-five-hour", dualState),
            ("codex-only-both-five-hour", MacDogDemoData.state(selection: codexOnly, now: now)),
            ("dual-both-weekly-only", adjustedCodexState(from: dualState, weeklyOnly: true)),
            (
                "dual-reset-only-five-hour",
                adjustedCodexState(from: dualState, credits: .value(nil))
            ),
            (
                "dual-reset-only-weekly-only",
                adjustedCodexState(from: dualState, weeklyOnly: true, credits: .value(nil))
            ),
            (
                "dual-credit-only-five-hour",
                adjustedCodexState(
                    from: dualState,
                    resetCredits: .value(RateLimitResetCreditsSummary(availableCount: 0))
                )
            ),
            (
                "dual-credit-only-weekly-only",
                adjustedCodexState(
                    from: dualState,
                    weeklyOnly: true,
                    resetCredits: .value(RateLimitResetCreditsSummary(availableCount: 0))
                )
            ),
            (
                "dual-neither-five-hour",
                adjustedCodexState(
                    from: dualState,
                    resetCredits: .value(nil),
                    credits: .value(nil)
                )
            ),
            (
                "dual-neither-weekly-only",
                adjustedCodexState(
                    from: dualState,
                    weeklyOnly: true,
                    resetCredits: .value(nil),
                    credits: .value(nil)
                )
            )
        ]

        for (label, state) in cases {
            let metrics = codexScrollMetrics(state: state, now: now)
            let bottomGap = metrics.visibleHeight - metrics.contentHeight
            XCTAssertLessThanOrEqual(
                metrics.contentHeight,
                metrics.visibleHeight + 0.5,
                "\(label) slack \(bottomGap); \(metrics.debug)"
            )
            XCTAssertGreaterThanOrEqual(
                metrics.contentHeight,
                metrics.visibleHeight - 4,
                "\(label) bottom gap \(bottomGap); \(metrics.debug)"
            )
            if label.hasSuffix("both-five-hour") {
                let layout = codexColumnFrames(state: state, now: now)
                XCTAssertGreaterThan(
                    layout.resetMinY,
                    label.hasPrefix("codex-only") ? 150 : 112,
                    "\(label) graph should take the spare height; \(layout.debug)"
                )
                XCTAssertEqual(
                    layout.resetToCredit,
                    CodexUsagePanelLayout.detailCardSpacing,
                    accuracy: 1,
                    layout.debug
                )
                XCTAssertEqual(
                    layout.creditToStatus,
                    CodexUsagePanelLayout.detailStatusSpacing,
                    accuracy: 1,
                    layout.debug
                )
                XCTAssertLessThan(layout.resetToCredit, layout.creditToStatus, layout.debug)
                XCTAssertLessThanOrEqual(layout.statusBottomGap, 6, layout.debug)
            }
        }
    }

    func testGrokWeeklyGraphStaysAtTheFixedPlotHeight() {
        let now = MacDogDemoData.readmeScreenshotTimestamp
        let state = MacDogDemoData.state(
            selection: UsageProviderSelection(
                enabled: [.codex, .grok],
                main: .grok,
                detailGraphVisible: true
            ),
            now: now
        )
        let metrics = codexScrollMetrics(state: state, now: now)
        XCTAssertLessThan(
            metrics.contentHeight,
            metrics.visibleHeight - 4,
            "Grok plot should stay fixed instead of filling the column; \(metrics.debug)"
        )
    }

    func testCodexUsagePanelKeepsPrimarySectionsVisibleWithoutDisclosure() throws {
        let state = UsageMonitorState(
            report: Self.codexReportWithThreeResetCreditExpiries(),
            cacheSnapshot: nil,
            weeklyUsageHistory: .empty,
            resetWindowHistory: .empty,
            errorMessage: nil,
            systemMetrics: .unavailable
        )
        let view = CodexUsagePanel(state: state)

        let contentWidth = MacDogPopoverLayout.contentSurfaceSize.width -
            (MacDogPopoverLayout.contentPadding * 2)
        let contentHeight = MacDogPopoverLayout.nonScrollableContentHeight
        let hostingView = NSHostingView(rootView: view.frame(width: contentWidth))
        hostingView.frame = NSRect(x: 0, y: 0, width: contentWidth, height: contentHeight)
        hostingView.layoutSubtreeIfNeeded()

        XCTAssertLessThanOrEqual(hostingView.fittingSize.height, contentHeight)

        let source = try String(contentsOfFile: "Sources/MacDog/Popover/CodexUsagePanel.swift")
        XCTAssertFalse(
            source.contains("CodexUsageSummaryInline("),
            "Codex tab should not show the compact risk and basis summary beside 현재 사용량"
        )
        XCTAssertTrue(
            source.contains("spacing: 12"),
            "Codex tab should separate graph, reset credits, and data status as major sections"
        )
        XCTAssertFalse(source.contains("CodexWeeklyPacemakerBlock("))
    }

    func testCodexUsagePanelKeepsWeeklyContentVisibleWhenFiveHourIsUnavailable() throws {
        let report = Self.weeklyOnlyCodexReport()
        let snapshot = CodexUsageCacheSnapshot(
            cachedAt: report.generatedAt,
            staleAfterSeconds: 120,
            report: report,
            error: nil
        )
        let state = UsageMonitorState(
            report: report,
            cacheSnapshot: snapshot,
            weeklyUsageHistory: .empty,
            resetWindowHistory: .empty,
            errorMessage: nil,
            displayBasis: .fiveHour,
            systemMetrics: .unavailable,
            runnerEvaluationDate: Date(timeIntervalSince1970: TimeInterval(report.generatedAt))
        )
        let view = CodexUsagePanel(state: state)
        let contentWidth = MacDogPopoverLayout.contentSurfaceSize.width -
            (MacDogPopoverLayout.contentPadding * 2)
        let contentHeight = MacDogPopoverLayout.nonScrollableContentHeight
        let hostingView = NSHostingView(rootView: view.frame(width: contentWidth))
        hostingView.frame = NSRect(x: 0, y: 0, width: contentWidth, height: contentHeight)
        hostingView.layoutSubtreeIfNeeded()

        XCTAssertNotNil(state.codexPanelSummary())
        XCTAssertEqual(state.selectedWindowStatus?.label, "주간")
        XCTAssertLessThanOrEqual(hostingView.fittingSize.height, contentHeight)

        let rowSource = try String(
            contentsOfFile: "Sources/MacDog/Popover/WeeklyRemainingHistoryViews.swift"
        )
        let stateSource = try String(contentsOfFile: "Sources/MacDog/UsageMonitorState.swift")
        XCTAssertTrue(rowSource.contains("현재 제공되지 않음"))
        XCTAssertTrue(rowSource.contains("if window != nil"))
        XCTAssertTrue(stateSource.contains("guard codexLimit?.fiveHour != nil"))
        XCTAssertFalse(state.codexDataStatus.title.contains("오류"))
    }

    func testPlanTransitionUIIsRemovedAndPacemakerRemains() throws {
        let panelSource = try String(contentsOfFile: "Sources/MacDog/Popover/CodexUsagePanel.swift")
        let settingsSource = try String(contentsOfFile: "Sources/MacDog/Popover/SettingsPanel.swift")
        let graphSource = try String(
            contentsOfFile: "Sources/MacDog/Popover/WeeklyRemainingHistoryViews.swift"
        )
        XCTAssertFalse(panelSource.contains("CodexWeeklyPacemakerBlock("))
        XCTAssertFalse(panelSource.contains("CodexPlanTransition"))
        XCTAssertFalse(settingsSource.contains("플랜 전환"))
        XCTAssertFalse(graphSource.contains("epochBoundary"))
        XCTAssertFalse(graphSource.contains("P90"))
    }

    func testSelectedProviderUIUsesOnlySettingsModePicker() throws {
        let settingsSource = try String(contentsOfFile: "Sources/MacDog/Popover/SettingsPanel.swift")
        let popoverSource = try String(contentsOfFile: "Sources/MacDog/UsagePopoverView.swift")
        let claudePanelSource = try String(contentsOfFile: "Sources/MacDog/Popover/ClaudeUsagePreviewPanel.swift")
        let controllerSource = try String(contentsOfFile: "Sources/MacDog/MenuBarController.swift")
        let labelSource = try String(contentsOfFile: "Sources/MacDog/MenuBarWeeklyRemainingLabel.swift")
        let grokPanelSource = try String(contentsOfFile: "Sources/MacDog/Popover/GrokUsagePanel.swift")

        XCTAssertFalse(settingsSource.contains("Picker(\"사용량 mode\""))
        XCTAssertTrue(settingsSource.contains("UsageProviderMode.visibleCases"))
        XCTAssertTrue(settingsSource.contains("활성 provider"))
        XCTAssertTrue(settingsSource.contains("Picker(\"메인 provider\""))
        XCTAssertTrue(settingsSource.contains("상세 그래프 표시"))
        XCTAssertTrue(settingsSource.contains("현재 잔여 사용량"))
        XCTAssertTrue(settingsSource.contains("% 표기"))
        XCTAssertTrue(settingsSource.contains("settingsToggle(\"% 표기\""))
        XCTAssertTrue(settingsSource.contains("isOnlyEnabled"))
        XCTAssertTrue(settingsSource.contains("Picker(\"날짜 기준\""))
        XCTAssertTrue(settingsSource.contains("UsageGraphDateBaseline.allCases"))
        let dateBaselineSource = try String(contentsOfFile: "Sources/MacDog/UsageGraphDateBaseline.swift")
        let petMenuSource = try String(contentsOfFile: "Sources/MacDog/PetMenuModel.swift")
        let sleepPanelSource = try String(contentsOfFile: "Sources/MacDog/Popover/SleepPreventionPanel.swift")
        XCTAssertTrue(dateBaselineSource.contains("return \"자정\""))
        XCTAssertTrue(petMenuSource.contains("usageProviderMode.petTitle"))
        XCTAssertFalse(petMenuSource.contains("코덱스 펫"))
        XCTAssertTrue(sleepPanelSource.contains("runningTriggerTitle"))
        XCTAssertTrue(settingsSource.contains("UsageProviderMode.visibleCases"))
        XCTAssertFalse(settingsSource.contains("UsageProviderMode.allCases"))
        XCTAssertFalse(settingsSource.contains("Claude Usage Preview"))
        XCTAssertFalse(settingsSource.contains("Claude Preview 사용"))
        XCTAssertFalse(settingsSource.contains("러너 반영"))
        XCTAssertFalse(settingsSource.contains("Claude 알림"))
        XCTAssertFalse(popoverSource.contains("Picker(\"사용량 provider\""))
        XCTAssertTrue(popoverSource.contains("state.runtimeProviderMode == .claude"))
        XCTAssertTrue(popoverSource.contains("statusTitle(now: now)"))
        XCTAssertTrue(popoverSource.contains("ClaudeUsagePanel("))
        XCTAssertFalse(popoverSource.contains("ClaudeUsagePreviewPanel("))
        XCTAssertFalse(claudePanelSource.contains("live 구독 검수 미수행"))
        XCTAssertTrue(controllerSource.contains("switch UsageNotificationRoute(mode: loadedState.usageProviderMode)"))
        XCTAssertTrue(controllerSource.contains("usageProviderSelection: preferences.usageProviderSelection"))
        XCTAssertTrue(controllerSource.contains("NSStatusItem.variableLength"))
        XCTAssertTrue(controllerSource.contains("MenuBarWeeklyRemainingLabel.make("))
        XCTAssertTrue(controllerSource.contains("menuBarGlanceView.update("))
        XCTAssertTrue(controllerSource.contains("statusItem.length = length"))
        XCTAssertFalse(controllerSource.contains("button.title = text"))
        XCTAssertTrue(labelSource.contains("trailingGap"))
        XCTAssertTrue(labelSource.contains("fontSize"))
        XCTAssertTrue(labelSource.contains("outerInset"))
        XCTAssertTrue(labelSource.contains("func placement("))
        XCTAssertTrue(popoverSource.contains("GrokUsagePanel("))
        XCTAssertTrue(popoverSource.contains("preview: state.grokUsage"))
        XCTAssertTrue(popoverSource.contains("showsWeeklyGraph:"))
        XCTAssertTrue(popoverSource.contains("CombinedUsageGaugesView("))
        XCTAssertTrue(popoverSource.contains("pinsCombinedUsageGauges"))
        XCTAssertTrue(popoverSource.contains("selectedModule == .codex"))
        XCTAssertTrue(popoverSource.contains("fixedSize(horizontal: false, vertical: true)"))
        XCTAssertTrue(popoverSource.contains(".strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)"))
        XCTAssertTrue(popoverSource.contains(".clipShape(RoundedRectangle(cornerRadius: MacDogPopoverLayout.shellCornerRadius))"))
        XCTAssertFalse(popoverSource.contains(".stroke(Color.primary.opacity(0.12), lineWidth: 1)"))
        let gaugesSource = try String(contentsOfFile: "Sources/MacDog/CombinedUsageGauges.swift")
        XCTAssertTrue(gaugesSource.contains("protocol UsageGaugeQuerying"))
        XCTAssertTrue(gaugesSource.contains("UsageGaugeQueryCatalog"))
        XCTAssertTrue(gaugesSource.contains("gauges.groups"))
        XCTAssertFalse(gaugesSource.contains("RemainingUsageBar("))
        XCTAssertTrue(gaugesSource.contains("compactRow("))
        XCTAssertTrue(gaugesSource.contains("providerCard("))
        XCTAssertTrue(gaugesSource.contains("resetDateLabel("))
        XCTAssertTrue(gaugesSource.contains("providerAccent("))
        XCTAssertTrue(gaugesSource.contains("item.provider.label"))
        XCTAssertTrue(gaugesSource.contains("enum CombinedUsageGaugeCopy"))
        XCTAssertTrue(gaugesSource.contains("enum CombinedUsageGaugeMetrics"))
        XCTAssertTrue(gaugesSource.contains("usedText(usedPercent:"))
        XCTAssertTrue(gaugesSource.contains("remainingText(remainingPercent:"))
        XCTAssertTrue(gaugesSource.contains("rowDigitFont"))
        XCTAssertTrue(gaugesSource.contains("remainingColor"))
        XCTAssertTrue(gaugesSource.contains("Text(group.provider.label)"))
        XCTAssertTrue(gaugesSource.contains("percentWidth"))
        XCTAssertFalse(gaugesSource.contains("showsProviderLabel"))
        XCTAssertFalse(gaugesSource.contains("minimumScaleFactor"))
        XCTAssertFalse(gaugesSource.contains("Gemini"))
        let codexPanelSourceForOrder = try String(contentsOfFile: "Sources/MacDog/Popover/CodexUsagePanel.swift")
        let graphRange = try XCTUnwrap(codexPanelSourceForOrder.range(of: "WeeklyRemainingHistoryBlock("))
        let afterGraph = graphRange.upperBound..<codexPanelSourceForOrder.endIndex
        let creditsRange = try XCTUnwrap(
            codexPanelSourceForOrder.range(of: "CodexResetCreditsBlock(", range: afterGraph)
        )
        let afterCredits = creditsRange.upperBound..<codexPanelSourceForOrder.endIndex
        XCTAssertNotNil(
            codexPanelSourceForOrder.range(of: "detailStatusSpacing", range: afterCredits)
        )
        XCTAssertFalse(codexPanelSourceForOrder.contains("Text(\"현재 사용량\")"))
        XCTAssertFalse(codexPanelSourceForOrder.contains("CodexWeeklyPacemakerBlock("))
        XCTAssertTrue(
            codexPanelSourceForOrder.contains("fiveHourIsAvailable: state.codexLimit?.fiveHour != nil")
        )
        let graphSource = try String(contentsOfFile: "Sources/MacDog/Popover/WeeklyRemainingHistoryViews.swift")
        let creditsSource = try String(contentsOfFile: "Sources/MacDog/Popover/CodexResetCreditsViews.swift")
        XCTAssertTrue(graphSource.contains(".strokeBorder(Color.primary.opacity(0.16), lineWidth: 1)"))
        XCTAssertTrue(creditsSource.contains(".strokeBorder(Color.primary.opacity(0.16), lineWidth: 1)"))
        XCTAssertTrue(gaugesSource.contains(".strokeBorder(accent.opacity(group.isAuxiliary ? 0.20 : 0.34), lineWidth: 1)"))
        let codexPanelSource = try String(contentsOfFile: "Sources/MacDog/Popover/CodexUsagePanel.swift")
        XCTAssertTrue(codexPanelSource.contains("showsMainWeeklyGraph"))
        XCTAssertTrue(codexPanelSource.contains("CodexResetCreditsBlock("))
        XCTAssertFalse(popoverSource.contains("Picker(\"사용량 provider\""))
        XCTAssertFalse(popoverSource.contains(".pickerStyle(.segmented)"))
        XCTAssertFalse(grokPanelSource.contains("5시간"))
        XCTAssertTrue(grokPanelSource.contains("주간"))
        XCTAssertTrue(grokPanelSource.contains("WeeklyRemainingHistoryBlock("))
        XCTAssertFalse(grokPanelSource.contains("Text(\"Grok 사용량\")"))
        XCTAssertFalse(grokPanelSource.contains("GrokUsageGraphSnapshotView"))
        XCTAssertTrue(grokPanelSource.contains("grok login"))
        XCTAssertTrue(grokPanelSource.contains("터미널에서 로그인"))
        XCTAssertTrue(grokPanelSource.contains("로그인 명령 복사"))
        XCTAssertFalse(grokPanelSource.contains("초기화권"))
        XCTAssertFalse(grokPanelSource.contains("reset credit"))
        XCTAssertTrue(controllerSource.contains("grokUsageNotificationDispatcher.dispatch"))
        XCTAssertTrue(controllerSource.contains("UsageProviderWorkDiff.make"))
        XCTAssertFalse(controllerSource.contains("cancelProviderBoundWork(for:"))
    }

    func testCodexUsagePanelKeepsSixResetCreditsVisibleWithoutDisclosure() throws {
        let state = UsageMonitorState(
            report: Self.codexReportWithResetCredits(Self.resetCredits(count: 6, shuffled: true)),
            cacheSnapshot: nil,
            weeklyUsageHistory: .empty,
            resetWindowHistory: .empty,
            errorMessage: nil,
            systemMetrics: .unavailable
        )
        let view = CodexUsagePanel(state: state)

        let contentWidth = MacDogPopoverLayout.contentSurfaceSize.width -
            (MacDogPopoverLayout.contentPadding * 2)
        let contentHeight = MacDogPopoverLayout.nonScrollableContentHeight
        let hostingView = NSHostingView(rootView: view.frame(width: contentWidth))
        hostingView.frame = NSRect(x: 0, y: 0, width: contentWidth, height: contentHeight)
        hostingView.layoutSubtreeIfNeeded()

        XCTAssertLessThanOrEqual(hostingView.fittingSize.height, contentHeight)
    }

    func testWeeklyHistoryBlockExposesModePickerAndWiresGraphActions() throws {
        let report = Self.codexReportWithThreeResetCreditExpiries()
        let weeklyWindow = try XCTUnwrap(report.limits["codex"]?.secondary)
        let currentReset = try XCTUnwrap(weeklyWindow.resetsAt)
        let pastReset = currentReset - 604_800
        let history = CodexUsageResetWindowHistory(records: [
            CodexUsageResetWindowHistoryRecord(
                generatedAt: pastReset - 60,
                limitId: "codex",
                windowDurationMins: 10_080,
                resetsAt: pastReset,
                dailyEndSamples: [
                    CodexUsageResetWindowDailySample(
                        dayIndex: 7,
                        recordedAt: pastReset - 60,
                        usedPercent: 72,
                        remainingPercent: 28
                    )
                ],
                finalUsedPercent: 72,
                finalRemainingPercent: 28,
                sampleCount: 1,
                source: .backfill
            )
        ])
        let view = WeeklyRemainingHistoryBlock(
            history: .empty,
            resetWindowHistory: history,
            weeklyWindow: weeklyWindow,
            currentReport: report,
            currentTimestamp: report.generatedAt
        )

        let hostingView = NSHostingView(rootView: view.frame(width: 292))
        hostingView.frame = NSRect(x: 0, y: 0, width: 292, height: 140)
        hostingView.layoutSubtreeIfNeeded()

        let descendants = allDescendants(of: hostingView)
        XCTAssertFalse(
            descendants.contains { $0 is NSSegmentedControl },
            "history mode tabs should avoid the default segmented control chrome"
        )
        XCTAssertEqual(modeTabButtons(in: hostingView).map(\.title), ["현재", "지난", "비교"])
        let source = try String(contentsOfFile: "Sources/MacDog/Popover/WeeklyRemainingHistoryViews.swift")
        XCTAssertTrue(source.contains("graphActionButtons(mode: mode"))
    }

    func testWeeklyHistoryCurrentModeUsesCompactModeControlWithoutWindowPicker() throws {
        let view = try weeklyHistoryBlock(initialMode: .current)
        let hostingView = NSHostingView(rootView: view.frame(width: 292))
        hostingView.frame = NSRect(x: 0, y: 0, width: 292, height: 140)
        hostingView.layoutSubtreeIfNeeded()

        let descendants = allDescendants(of: hostingView)
        let modeTabs = modeTabButtons(in: hostingView)

        XCTAssertEqual(modeTabs.map(\.title), ["현재", "지난", "비교"])
        XCTAssertLessThanOrEqual(modeTabFrame(for: modeTabs, in: hostingView).width, 86)
        XCTAssertFalse(
            descendants.contains { $0 is NSPopUpButton },
            "current mode should not show the past-window dropdown"
        )
    }

    func testWeeklyHistoryPastModeKeepsCompactModeControlAndShowsWindowPicker() throws {
        let view = try weeklyHistoryBlock(initialMode: .past)
        let hostingView = NSHostingView(rootView: view.frame(width: 292))
        hostingView.frame = NSRect(x: 0, y: 0, width: 292, height: 140)
        hostingView.layoutSubtreeIfNeeded()

        let descendants = allDescendants(of: hostingView)
        let modeTabs = modeTabButtons(in: hostingView)
        let windowPicker = try XCTUnwrap(descendants.compactMap { $0 as? NSPopUpButton }.first)
        let modeTabFrame = modeTabFrame(for: modeTabs, in: hostingView)
        let windowPickerFrame = windowPicker.convert(windowPicker.bounds, to: hostingView)

        XCTAssertEqual(modeTabs.map(\.title), ["현재", "지난", "비교"])
        XCTAssertLessThanOrEqual(modeTabFrame.width, 86)
        XCTAssertGreaterThanOrEqual(windowPickerFrame.minX - modeTabFrame.maxX, 24)
        XCTAssertEqual(windowPickerFrame.maxX, hostingView.bounds.maxX - 8, accuracy: 1)
    }

    func testWeeklyHistoryWindowPickerUsesActualEndDatesForInterruptedWindows() throws {
        let calendar = Calendar.current
        let olderStart = Int(try XCTUnwrap(calendar.date(from: DateComponents(
            year: 2026,
            month: 7,
            day: 7,
            hour: 9
        ))).timeIntervalSince1970.rounded())
        let newerStart = olderStart + 3 * 60 * 60
        let currentStart = olderStart + 23 * 60 * 60
        let durationSeconds = 10_080 * 60
        let records = [olderStart, newerStart].map { start in
            CodexUsageResetWindowHistoryRecord(
                generatedAt: start + 60,
                limitId: "codex",
                windowDurationMins: 10_080,
                resetsAt: start + durationSeconds,
                dailyEndSamples: [],
                finalUsedPercent: 1,
                finalRemainingPercent: 99,
                sampleCount: 1,
                source: .backfill
            )
        }
        let weeklyWindow = UsageWindowReport(
            kind: .weekly,
            usedPercent: 1,
            remainingPercent: 99,
            windowDurationMins: 10_080,
            resetsAt: currentStart + durationSeconds
        )
        let view = WeeklyRemainingHistoryBlock(
            history: .empty,
            resetWindowHistory: CodexUsageResetWindowHistory(records: records),
            weeklyWindow: weeklyWindow,
            currentReport: nil,
            currentTimestamp: currentStart + 60,
            initialMode: .past
        )
        let hostingView = NSHostingView(rootView: view.frame(width: 292))
        hostingView.frame = NSRect(x: 0, y: 0, width: 292, height: 140)
        hostingView.layoutSubtreeIfNeeded()

        let picker = try XCTUnwrap(
            allDescendants(of: hostingView).compactMap { $0 as? NSPopUpButton }.first
        )
        let itemTitles = (0..<picker.numberOfItems).map { picker.itemTitle(at: $0) }

        XCTAssertEqual(itemTitles, ["7/7-7/8", "7/7-7/7"])
        XCTAssertEqual(Set(itemTitles).count, itemTitles.count)
    }

    func testWeeklyHistoryModeSwitchingDoesNotCrashAndCurrentHidesWindowPicker() throws {
        let view = try weeklyHistoryBlock(initialMode: .current)
        let hostingView = NSHostingView(rootView: view.frame(width: 292))
        hostingView.frame = NSRect(x: 0, y: 0, width: 292, height: 140)
        hostingView.layoutSubtreeIfNeeded()

        var descendants = allDescendants(of: hostingView)
        var modeTabs = modeTabButtons(in: hostingView)
        XCTAssertEqual(modeTabs.map(\.title), ["현재", "지난", "비교"])

        modeTabs[1].performClick(nil)
        hostingView.layoutSubtreeIfNeeded()
        descendants = allDescendants(of: hostingView)
        XCTAssertTrue(descendants.contains { $0 is NSPopUpButton })

        modeTabs = modeTabButtons(in: hostingView)
        modeTabs[2].performClick(nil)
        hostingView.layoutSubtreeIfNeeded()
        descendants = allDescendants(of: hostingView)
        XCTAssertTrue(descendants.contains { $0 is NSPopUpButton })

        modeTabs = modeTabButtons(in: hostingView)
        modeTabs[0].performClick(nil)
        hostingView.layoutSubtreeIfNeeded()
        descendants = allDescendants(of: hostingView)
        XCTAssertFalse(descendants.contains { $0 is NSPopUpButton })
    }

    func testWeeklyHistoryModeTabsDoNotExpandIntoBlankVerticalSpace() throws {
        let view = try weeklyHistoryBlock(initialMode: .current)
        let hostingView = NSHostingView(rootView: view.frame(width: 292))
        hostingView.frame = NSRect(x: 0, y: 0, width: 292, height: 140)
        hostingView.layoutSubtreeIfNeeded()

        let modeTabs = modeTabButtons(in: hostingView)
        XCTAssertEqual(modeTabs.map(\.title), ["현재", "지난", "비교"])

        let stack = try XCTUnwrap(modeTabs.first?.superview as? NSStackView)
        XCTAssertEqual(stack.frame.height, 16, accuracy: 0.5)
    }

    func testWeeklyHistoryModeSwitchingKeepsFiveWindowPickerSelectionValid() throws {
        let view = try weeklyHistoryBlock(initialMode: .current, pastWindowCount: 5)
        let hostingView = NSHostingView(rootView: view.frame(width: 292))
        hostingView.frame = NSRect(x: 0, y: 0, width: 292, height: 140)
        hostingView.layoutSubtreeIfNeeded()

        for selectedTitle in ["지난", "비교", "현재", "지난", "비교"] {
            let modeButton = try XCTUnwrap(
                modeTabButtons(in: hostingView).first { $0.title == selectedTitle }
            )
            modeButton.performClick(nil)
            hostingView.layoutSubtreeIfNeeded()

            let windowPickers = allDescendants(of: hostingView).compactMap { $0 as? NSPopUpButton }
            if selectedTitle == "현재" {
                XCTAssertTrue(windowPickers.isEmpty)
            } else {
                let picker = try XCTUnwrap(windowPickers.first)
                XCTAssertEqual(picker.numberOfItems, 5)
                XCTAssertTrue((0..<picker.numberOfItems).contains(picker.indexOfSelectedItem))
            }
        }
    }

    func testRenderReadmeScreenshotsWhenRequested() throws {
        guard ProcessInfo.processInfo.environment["MACDOG_RENDER_README_SCREENSHOTS"] == "1" else {
            throw XCTSkip("README screenshot rendering is opt-in.")
        }

        let outputRoot = ProcessInfo.processInfo.environment["MACDOG_RENDER_README_SCREENSHOTS_OUTPUT_DIR"]
            .map { URL(fileURLWithPath: $0, isDirectory: true) }
            ?? URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
                .appendingPathComponent("Assets", isDirectory: true)
                .appendingPathComponent("Generated", isDirectory: true)
                .appendingPathComponent("Docs", isDirectory: true)
        let outputDirectory = outputRoot.appendingPathComponent("PopoverTabs", isDirectory: true)
        try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)

        let defaults = UserDefaults.standard
        let keysToRestore = [
            RunnerPreferences.popoverModuleKey,
            RunnerPreferences.sleepPreventionControlModeKey,
            RunnerPreferences.sleepPreventionEnabledKey,
            RunnerPreferences.sleepPreventionSessionPresetKey,
            RunnerPreferences.sleepPreventionEndsAtKey,
            RunnerPreferences.sleepPreventionPowerAdapterTriggerKey,
            RunnerPreferences.sleepPreventionCodexAppTriggerKey,
            RunnerPreferences.sleepPreventionChargingBelowThresholdTriggerKey,
            RunnerPreferences.sleepPreventionCPUThresholdTriggerKey,
            RunnerPreferences.sleepPreventionMemoryThresholdTriggerKey,
            RunnerPreferences.sleepPreventionNetworkActivityTriggerKey,
            RunnerPreferences.sleepPreventionExternalVolumeTriggerKey,
            RunnerPreferences.sleepPreventionBatteryThresholdPercentKey,
            RunnerPreferences.sleepPreventionCPUThresholdPercentKey,
            RunnerPreferences.sleepPreventionMemoryThresholdPercentKey,
            RunnerPreferences.sleepPreventionNetworkThresholdKBPerSecondKey,
            RunnerPreferences.sleepPreventionAppMatchTextKey,
            RunnerPreferences.sleepPreventionPreventDisplaySleepKey,
            RunnerPreferences.sleepPreventionPreventClosedLidSleepKey,
            RunnerPreferences.sleepPreventionDisableScreenLockKey,
            RunnerPreferences.chargeLimitTargetPercentKey,
            RunnerPreferences.loginLaunchEnabledKey,
            RunnerPreferences.usageNotificationsEnabledKey,
            RunnerPreferences.usageResetSoonNotificationsEnabledKey,
            RunnerPreferences.usageProviderModeKey,
            RunnerPreferences.usageEnabledProviderMaskKey,
            RunnerPreferences.usageDetailGraphVisibleKey,
            RunnerPreferences.usageGraphDateBaselineKey,
            RunnerPreferences.usageMenuBarWeeklyRemainingVisibleKey,
            RunnerPreferences.usageMenuBarWeeklyRemainingPercentSignVisibleKey
        ]
        var previousValues: [String: Any] = [:]
        for key in keysToRestore {
            previousValues[key] = defaults.object(forKey: key)
        }

        defer {
            for key in keysToRestore {
                if let value = previousValues[key] {
                    defaults.set(value, forKey: key)
                } else {
                    defaults.removeObject(forKey: key)
                }
            }
        }

        let requestedModules = Set(
            ProcessInfo.processInfo.environment["MACDOG_RENDER_README_SCREENSHOTS_MODULES"]?
                .split(separator: ",")
                .map { String($0) } ?? []
        )
        let screenshotNow = Date(timeIntervalSince1970: TimeInterval(MacDogDemoData.readmeScreenshotTimestamp))
        for module in MacDogPopoverModule.allCases where
            requestedModules.isEmpty || requestedModules.contains(module.rawValue) {
            configureDefaults(for: module, defaults: defaults)
            let preferences = RunnerPreferences(defaults: defaults)
            let state = MacDogDemoData.state(
                preferences: preferences,
                now: MacDogDemoData.readmeScreenshotTimestamp
            )
            let view = UsagePopoverView(
                state: state,
                notificationAuthorizationClient: StaticUsageNotificationAuthorizationClient(status: .notDetermined),
                now: screenshotNow
            )
            let image = renderReadmePopover(view)
            try write(image: image, to: outputDirectory.appendingPathComponent("macdog-popover-\(module.rawValue).png"))
        }

        if requestedModules.isEmpty || requestedModules.contains("grok") {
            configureDefaults(for: .codex, defaults: defaults)
            RunnerPreferences.setUsageProviderSelection(
                UsageProviderSelection(
                    enabled: [.codex, .grok],
                    main: .grok,
                    detailGraphVisible: true
                ),
                defaults: defaults
            )
            let preferences = RunnerPreferences(defaults: defaults)
            let state = MacDogDemoData.state(
                preferences: preferences,
                now: MacDogDemoData.readmeScreenshotTimestamp
            )
            let view = UsagePopoverView(
                state: state,
                notificationAuthorizationClient: StaticUsageNotificationAuthorizationClient(status: .notDetermined),
                now: screenshotNow
            )
            let image = renderReadmePopover(view)
            try write(image: image, to: outputDirectory.appendingPathComponent("macdog-popover-grok.png"))
        }

        let petSource = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Sources", isDirectory: true)
            .appendingPathComponent("MacDog", isDirectory: true)
            .appendingPathComponent("Resources", isDirectory: true)
            .appendingPathComponent("DesktopPet", isDirectory: true)
            .appendingPathComponent("pup-idle-front-0.png")
        let petDestination = outputRoot.appendingPathComponent("macdog-desktop-pet-front.png")
        if FileManager.default.fileExists(atPath: petDestination.path) {
            try FileManager.default.removeItem(at: petDestination)
        }
        try FileManager.default.copyItem(at: petSource, to: petDestination)
    }

    func testRenderLiveCodexPopoverScreenshotWhenRequested() throws {
        guard ProcessInfo.processInfo.environment["MACDOG_RENDER_LIVE_CODEX_POPOVER"] == "1" else {
            throw XCTSkip("Live Codex popover rendering is opt-in.")
        }

        let outputDirectory = ProcessInfo.processInfo.environment["MACDOG_RENDER_LIVE_CODEX_POPOVER_OUTPUT_DIR"]
            .map { URL(fileURLWithPath: $0, isDirectory: true) }
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
                .appendingPathComponent("macdog-live-popover", isDirectory: true)
        try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)

        let cacheSnapshot = try CodexUsageCacheStore().read()
        let weeklyHistory = try ProcessInfo.processInfo.environment["MACDOG_LIVE_WEEKLY_HISTORY_PATH"]
            .map {
                try JSONDecoder().decode(
                    CodexUsageWeeklyHistory.self,
                    from: Data(contentsOf: URL(fileURLWithPath: $0))
                )
            } ?? ((try? CodexUsageWeeklyHistoryStore().read()) ?? .empty)
        let resetWindowHistory = try ProcessInfo.processInfo.environment["MACDOG_LIVE_RESET_HISTORY_PATH"]
            .map {
                try JSONDecoder().decode(
                    CodexUsageResetWindowHistory.self,
                    from: Data(contentsOf: URL(fileURLWithPath: $0))
                )
            } ?? ((try? CodexUsageResetWindowHistoryStore().read()) ?? .empty)
        guard let report = cacheSnapshot.report else {
            XCTFail("Live cache snapshot has no usage report.")
            return
        }

        let defaults = UserDefaults.standard
        let previousModule = defaults.object(forKey: RunnerPreferences.popoverModuleKey)
        defer {
            if let previousModule {
                defaults.set(previousModule, forKey: RunnerPreferences.popoverModuleKey)
            } else {
                defaults.removeObject(forKey: RunnerPreferences.popoverModuleKey)
            }
        }
        defaults.set(MacDogPopoverModule.codex.rawValue, forKey: RunnerPreferences.popoverModuleKey)

        let state = UsageMonitorState(
            report: report,
            cacheSnapshot: cacheSnapshot,
            weeklyUsageHistory: weeklyHistory,
            resetWindowHistory: resetWindowHistory,
            errorMessage: cacheSnapshot.error?.message,
            systemMetrics: .unavailable
        )
        let view = UsagePopoverView(
            state: state,
            notificationAuthorizationClient: StaticUsageNotificationAuthorizationClient(status: .notDetermined)
        )
        let image = render(view: view, size: NSSize(width: 370, height: 408), scale: 2)
        try write(image: image, to: outputDirectory.appendingPathComponent("macdog-popover-live-codex.png"))

        if let comparisonModel = CodexUsageHistoryComparisonModel(state: state) {
            let labels = comparisonModel.pastWindows.map {
                CodexUsageHistoryTimelineLabel.windowLabel(
                    for: $0,
                    endingAt: comparisonModel.displayEndAt(for: $0)
                )
            }
            XCTAssertEqual(Set(labels).count, labels.count)
            print("Live Codex history windows: \(labels.joined(separator: ", "))")

            let historyView = WeeklyRemainingHistoryBlock(
                history: weeklyHistory,
                resetWindowHistory: resetWindowHistory,
                weeklyWindow: report.limits["codex"]?.secondary,
                currentReport: report,
                currentTimestamp: cacheSnapshot.cachedAt,
                initialMode: .past
            )
            let historyImage = render(view: historyView, size: NSSize(width: 292, height: 140), scale: 2)
            try write(
                image: historyImage,
                to: outputDirectory.appendingPathComponent("macdog-live-codex-history-past.png")
            )
        }
    }

    func testRenderReadmeCodexComparisonScreenshotWhenRequested() throws {
        guard ProcessInfo.processInfo.environment["MACDOG_RENDER_README_CODEX_COMPARISON"] == "1" else {
            throw XCTSkip("README Codex comparison rendering is opt-in.")
        }

        let outputDirectory = ProcessInfo.processInfo.environment["MACDOG_RENDER_README_CODEX_COMPARISON_OUTPUT_DIR"]
            .map { URL(fileURLWithPath: $0, isDirectory: true) }
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
                .appendingPathComponent("macdog-readme-codex-comparison", isDirectory: true)
        try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)

        let defaults = UserDefaults.standard
        let previousModule = defaults.object(forKey: RunnerPreferences.popoverModuleKey)
        defer {
            if let previousModule {
                defaults.set(previousModule, forKey: RunnerPreferences.popoverModuleKey)
            } else {
                defaults.removeObject(forKey: RunnerPreferences.popoverModuleKey)
            }
        }
        defaults.set(MacDogPopoverModule.codex.rawValue, forKey: RunnerPreferences.popoverModuleKey)

        let preferences = RunnerPreferences(defaults: defaults)
        let state = MacDogDemoData.state(
            preferences: preferences,
            now: MacDogDemoData.readmeScreenshotTimestamp
        )
        let view = UsagePopoverView(
            state: state,
            notificationAuthorizationClient: StaticUsageNotificationAuthorizationClient(status: .notDetermined)
        )
        let hostingView = NSHostingView(rootView: view.background(Color(nsColor: .windowBackgroundColor)))
        hostingView.appearance = NSAppearance(named: .darkAqua)
        hostingView.frame = NSRect(origin: .zero, size: NSSize(width: 370, height: 408))
        hostingView.setFrameSize(NSSize(width: 370, height: 408))
        hostingView.layoutSubtreeIfNeeded()

        let comparisonButton = try XCTUnwrap(
            allDescendants(of: hostingView)
                .compactMap { $0 as? NSButton }
                .first { $0.title == "비교" }
        )
        comparisonButton.performClick(nil)
        hostingView.layoutSubtreeIfNeeded()

        let image = snapshot(hostingView: hostingView, size: NSSize(width: 370, height: 408), scale: 2)
        try write(image: image, to: outputDirectory.appendingPathComponent("macdog-popover-codex-comparison.png"))
    }

    private func configureDefaults(for module: MacDogPopoverModule, defaults: UserDefaults) {
        RunnerPreferences.setSleepPreventionControlMode(.off, defaults: defaults)
        RunnerPreferences.setUsageProviderSelection(
            UsageProviderSelection(
                enabled: [.codex, .grok],
                main: .codex,
                detailGraphVisible: true
            ),
            defaults: defaults
        )
        RunnerPreferences.setUsageGraphDateBaseline(.calendarMidnight, defaults: defaults)
        defaults.set(module.rawValue, forKey: RunnerPreferences.popoverModuleKey)

        if module == .sleep {
            RunnerPreferences.setSleepPreventionControlMode(.condition, defaults: defaults)
            RunnerPreferences.setSleepPreventionPowerAdapterTrigger(true, defaults: defaults)
            RunnerPreferences.setSleepPreventionCodexAppTrigger(true, defaults: defaults)
            RunnerPreferences.setSleepPreventionChargingBelowThresholdTrigger(true, defaults: defaults)
            RunnerPreferences.setSleepPreventionMemoryThresholdTrigger(true, defaults: defaults)
            RunnerPreferences.setSleepPreventionNetworkActivityTrigger(true, defaults: defaults)
            RunnerPreferences.setSleepPreventionBatteryThresholdPercent(
                RunnerPreferences.defaultSleepPreventionBatteryThresholdPercent,
                defaults: defaults
            )
            RunnerPreferences.setSleepPreventionCPUThresholdPercent(
                RunnerPreferences.defaultSleepPreventionCPUThresholdPercent,
                defaults: defaults
            )
            RunnerPreferences.setSleepPreventionMemoryThresholdPercent(
                RunnerPreferences.defaultSleepPreventionMemoryThresholdPercent,
                defaults: defaults
            )
            RunnerPreferences.setSleepPreventionNetworkThresholdKBPerSecond(256, defaults: defaults)
            RunnerPreferences.setSleepPreventionAppMatchText("Codex", defaults: defaults)
        }

        if module == .settings {
            RunnerPreferences.setDesktopPetEnabled(true, defaults: defaults)
            RunnerPreferences.setReducedMotion(false, defaults: defaults)
            RunnerPreferences.setAnimationPaused(false, defaults: defaults)
            RunnerPreferences.setLoginLaunchEnabled(true, defaults: defaults)
            RunnerPreferences.setUsageNotificationsEnabled(false, defaults: defaults)
            RunnerPreferences.setUsageResetSoonNotificationsEnabled(true, defaults: defaults)
            RunnerPreferences.setUsageMenuBarWeeklyRemainingVisible(true, defaults: defaults)
        }

        if module == .battery {
            RunnerPreferences.setChargeLimitTargetPercent(90, defaults: defaults)
        }
    }

    private static func codexReportWithThreeResetCreditExpiries() -> CodexUsageReport {
        codexReportWithResetCredits(resetCredits(count: 3, shuffled: false))
    }

    private static func claudePreview(
        now: Date,
        observedAtOffset: Int = 0,
        staleAfterSeconds: Int = 900,
        includeSevenDay: Bool = true,
        issueCode: String? = nil
    ) -> ClaudeUsagePreviewState {
        let nowTimestamp = Int(now.timeIntervalSince1970)
        let observedAt = nowTimestamp + observedAtOffset
        let fiveHourReset = nowTimestamp + 10_000
        let sevenDayReset = nowTimestamp + 500_000
        let usage = ClaudeStatusLineSnapshot(
            observedAt: observedAt,
            fiveHour: try! ClaudeUsageWindowSnapshot(usedPercent: 44, resetsAt: fiveHourReset),
            sevenDay: includeSevenDay
                ? try! ClaudeUsageWindowSnapshot(usedPercent: 67, resetsAt: sevenDayReset)
                : nil
        )
        let pastReset = sevenDayReset - ClaudeUsageWindowKind.sevenDay.windowDurationMins * 60
        let history = ClaudeUsageHistory(samples: [
            ClaudeUsageHistorySample(
                kind: .fiveHour,
                recordedAt: observedAt,
                usedPercent: 44,
                resetsAt: fiveHourReset
            )!,
            ClaudeUsageHistorySample(
                kind: .sevenDay,
                recordedAt: observedAt - 20_000,
                usedPercent: 55,
                resetsAt: sevenDayReset
            )!,
            ClaudeUsageHistorySample(
                kind: .sevenDay,
                recordedAt: observedAt,
                usedPercent: 67,
                resetsAt: sevenDayReset
            )!,
            ClaudeUsageHistorySample(
                kind: .sevenDay,
                recordedAt: pastReset - 40_000,
                usedPercent: 72,
                resetsAt: pastReset
            )!
        ])
        return ClaudeUsagePreviewState(
            isEnabled: true,
            cacheSnapshot: ClaudeUsageCacheSnapshot(
                lastEventAt: observedAt,
                lastUsageObservedAt: observedAt,
                staleAfterSeconds: staleAfterSeconds,
                usage: usage,
                issue: issueCode.map { ClaudeUsageCacheIssue(code: $0, recordedAt: observedAt) }
            ),
            history: history,
            loadIssue: nil
        )
    }

    private func weeklyHistoryBlock(
        initialMode: CodexUsageHistoryGraphMode,
        pastWindowCount: Int = 1
    ) throws -> WeeklyRemainingHistoryBlock {
        let report = Self.codexReportWithThreeResetCreditExpiries()
        let weeklyWindow = try XCTUnwrap(report.limits["codex"]?.secondary)
        let currentReset = try XCTUnwrap(weeklyWindow.resetsAt)
        let records = (1...pastWindowCount).map { offset in
            let pastReset = currentReset - offset * 604_800
            return CodexUsageResetWindowHistoryRecord(
                generatedAt: pastReset - 60,
                limitId: "codex",
                windowDurationMins: 10_080,
                resetsAt: pastReset,
                dailyEndSamples: [
                    CodexUsageResetWindowDailySample(
                        dayIndex: 7,
                        recordedAt: pastReset - 60,
                        usedPercent: 72,
                        remainingPercent: 28
                    )
                ],
                finalUsedPercent: 72,
                finalRemainingPercent: 28,
                sampleCount: 1,
                source: .backfill
            )
        }
        let history = CodexUsageResetWindowHistory(records: records)
        return WeeklyRemainingHistoryBlock(
            history: .empty,
            resetWindowHistory: history,
            weeklyWindow: weeklyWindow,
            currentReport: report,
            currentTimestamp: report.generatedAt,
            initialMode: initialMode
        )
    }

    private static func codexReportWithResetCredits(
        _ resetCredits: RateLimitResetCreditsSummary,
        credits: CreditsSnapshot? = nil
    ) -> CodexUsageReport {
        CodexUsageReport(
            generatedAt: 1_800_000_000,
            source: "test",
            planType: "pro",
            credits: credits,
            resetCredits: resetCredits,
            rateLimitReachedType: nil,
            limits: [
                "codex": UsageLimitReport(
                    limitId: "codex",
                    limitName: "Codex",
                    primary: UsageWindowReport(
                        kind: .fiveHour,
                        usedPercent: 6,
                        remainingPercent: 94,
                        windowDurationMins: 300,
                        resetsAt: 1_800_015_600
                    ),
                    secondary: UsageWindowReport(
                        kind: .weekly,
                        usedPercent: 67,
                        remainingPercent: 33,
                        windowDurationMins: 10_080,
                        resetsAt: 1_800_056_400
                    ),
                    credits: credits,
                    planType: "pro",
                    rateLimitReachedType: nil
                )
            ]
        )
    }

    private enum RowValue<Value> {
        case keep
        case value(Value?)
    }

    private func adjustedCodexState(
        from state: UsageMonitorState,
        weeklyOnly: Bool = false,
        resetCredits: RowValue<RateLimitResetCreditsSummary> = .keep,
        credits: RowValue<CreditsSnapshot> = .keep
    ) -> UsageMonitorState {
        guard let report = state.report, let limit = report.codexLimit else { return state }
        let resolvedResetCredits: RateLimitResetCreditsSummary? = switch resetCredits {
        case .keep:
            report.resetCredits
        case .value(let resetCredits):
            resetCredits
        }
        let resolvedCredits: CreditsSnapshot? = switch credits {
        case .keep:
            limit.credits
        case .value(let credits):
            credits
        }
        let weeklyLimit = UsageLimitReport(
            limitId: limit.limitId,
            limitName: limit.limitName,
            primary: weeklyOnly ? nil : limit.primary,
            secondary: weeklyOnly ? limit.weekly : limit.secondary,
            credits: resolvedCredits,
            planType: limit.planType,
            rateLimitReachedType: limit.rateLimitReachedType
        )
        var limits = report.limits
        limits["codex"] = weeklyLimit
        let weeklyReport = CodexUsageReport(
            generatedAt: report.generatedAt,
            source: report.source,
            planType: report.planType,
            credits: resolvedCredits,
            resetCredits: resolvedResetCredits,
            rateLimitReachedType: report.rateLimitReachedType,
            limits: limits
        )
        return UsageMonitorState(
            report: weeklyReport,
            cacheSnapshot: state.cacheSnapshot,
            fiveHourUsageHistory: state.fiveHourUsageHistory,
            weeklyUsageHistory: state.weeklyUsageHistory,
            resetWindowHistory: state.resetWindowHistory,
            errorMessage: state.errorMessage,
            displayBasis: state.displayBasis,
            reducedMotion: state.reducedMotion,
            animationPaused: state.animationPaused,
            systemMetrics: state.systemMetrics,
            systemMetricsHistory: state.systemMetricsHistory,
            sleepPreventionStatus: state.sleepPreventionStatus,
            sleepPreventionTriggerStatus: state.sleepPreventionTriggerStatus,
            privilegedHelperInstallSnapshot: state.privilegedHelperInstallSnapshot,
            claudeUsagePreview: state.claudeUsagePreview,
            grokUsage: state.grokUsage,
            usageProviderMode: state.usageProviderMode,
            usageProviderSelection: state.usageProviderSelection,
            runnerEvaluationDate: state.runnerEvaluationDate
        )
    }

    private struct CodexScrollMetrics {
        let contentHeight: CGFloat
        let visibleHeight: CGFloat
        let debug: String
    }

    private struct CodexColumnFrames {
        let plotHeight: CGFloat
        let graphMaxY: CGFloat
        let resetMinY: CGFloat
        let resetMaxY: CGFloat
        let creditMinY: CGFloat
        let creditMaxY: CGFloat
        let statusMinY: CGFloat
        let creditToStatus: CGFloat
        let resetToCredit: CGFloat
        let statusBottomGap: CGFloat
        let debug: String
    }

    private func codexScrollMetrics(state: UsageMonitorState, now: Int) -> CodexScrollMetrics {
        let view = UsagePopoverView(
            state: state,
            notificationAuthorizationClient: StaticUsageNotificationAuthorizationClient(status: .notDetermined),
            now: Date(timeIntervalSince1970: TimeInterval(now))
        )
        let size = MacDogPopoverLayout.outerSize
        let hostingView = NSHostingView(rootView: view)
        hostingView.appearance = NSAppearance(named: .darkAqua)
        hostingView.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.contentView = hostingView
        hostingView.layoutSubtreeIfNeeded()
        window.layoutIfNeeded()

        let scrollViews = allDescendants(of: hostingView).compactMap { $0 as? NSScrollView }
        guard let scrollView = scrollViews.max(by: { $0.bounds.height < $1.bounds.height }) else {
            return CodexScrollMetrics(contentHeight: 0, visibleHeight: 0, debug: "no NSScrollView")
        }
        let document = scrollView.documentView
        let contentHeight = max(document?.frame.height ?? 0, document?.fittingSize.height ?? 0)
        let visibleHeight = scrollView.contentView.bounds.height
        let debug = "scrolls=\(scrollViews.count) content=\(contentHeight) visible=\(visibleHeight) document=\(document?.frame ?? .zero)"
        return CodexScrollMetrics(contentHeight: contentHeight, visibleHeight: visibleHeight, debug: debug)
    }

    private func codexColumnFrames(state: UsageMonitorState, now: Int) -> CodexColumnFrames {
        let metricsView = UsagePopoverView(
            state: state,
            notificationAuthorizationClient: StaticUsageNotificationAuthorizationClient(status: .notDetermined),
            now: Date(timeIntervalSince1970: TimeInterval(now))
        )
        let size = MacDogPopoverLayout.outerSize
        let hostingView = NSHostingView(rootView: metricsView)
        hostingView.appearance = NSAppearance(named: .darkAqua)
        hostingView.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.contentView = hostingView
        hostingView.layoutSubtreeIfNeeded()
        window.layoutIfNeeded()

        let scrollViews = allDescendants(of: hostingView).compactMap { $0 as? NSScrollView }
        let document = scrollViews.max(by: { $0.bounds.height < $1.bounds.height })?.documentView
        let root = document ?? hostingView
        func frame(_ identifier: String) -> NSRect {
            let matches = allDescendants(of: root).filter { $0.identifier?.rawValue == identifier }
            let match = matches.max { $0.bounds.height < $1.bounds.height }
            return match?.convert(match?.bounds ?? .zero, to: root) ?? .null
        }
        let plot = frame("weekly-graph-plot")
        let graph = plot
        let reset = frame("codex-reset-credits")
        let credit = frame("codex-remaining-credits")
        let status = frame("codex-data-status")
        let documentHeight = root.bounds.height
        let debug = "plot=\(plot) reset=\(reset) credit=\(credit) status=\(status) document=\(documentHeight)"
        return CodexColumnFrames(
            plotHeight: plot.height,
            graphMaxY: graph.maxY,
            resetMinY: reset.minY,
            resetMaxY: reset.maxY,
            creditMinY: credit.minY,
            creditMaxY: credit.maxY,
            statusMinY: status.minY,
            creditToStatus: status.minY - credit.maxY,
            resetToCredit: credit.minY - reset.maxY,
            statusBottomGap: documentHeight - status.maxY,
            debug: debug
        )
    }

    private func codexPanelHeight(credits: CreditsSnapshot?) -> CGFloat {
        let state = UsageMonitorState(
            report: Self.codexReportWithResetCredits(
                Self.resetCredits(count: 3, shuffled: false),
                credits: credits
            ),
            cacheSnapshot: nil,
            weeklyUsageHistory: .empty,
            resetWindowHistory: .empty,
            errorMessage: nil,
            systemMetrics: .unavailable
        )
        return hostedHeight(of: CodexUsagePanel(state: state))
    }

    private func hostedHeight<V: View>(of view: V) -> CGFloat {
        let contentWidth = MacDogPopoverLayout.contentSurfaceSize.width -
            (MacDogPopoverLayout.contentPadding * 2)
        let hostingView = NSHostingView(rootView: view.frame(width: contentWidth))
        hostingView.frame = NSRect(
            x: 0,
            y: 0,
            width: contentWidth,
            height: MacDogPopoverLayout.nonScrollableContentHeight
        )
        hostingView.layoutSubtreeIfNeeded()
        return hostingView.fittingSize.height
    }

    private static func weeklyOnlyCodexReport() -> CodexUsageReport {
        CodexUsageReport(
            generatedAt: 1_800_000_000,
            source: "test",
            planType: "pro",
            credits: nil,
            rateLimitReachedType: nil,
            limits: [
                "codex": UsageLimitReport(
                    limitId: "codex",
                    limitName: "Codex",
                    primary: UsageWindowReport(
                        kind: .weekly,
                        usedPercent: 67,
                        remainingPercent: 33,
                        windowDurationMins: 10_080,
                        resetsAt: 1_800_056_400
                    ),
                    secondary: nil,
                    credits: nil,
                    planType: "pro",
                    rateLimitReachedType: nil
                )
            ]
        )
    }

    private static func resetCredits(count: Int, shuffled: Bool) -> RateLimitResetCreditsSummary {
        let expiries = [
            "2026-07-18T00:34:01.707337Z",
            "2026-07-26T23:47:07.735255Z",
            "2026-07-31T19:07:22.221365Z",
            "2026-08-05T03:20:00Z",
            "2026-08-09T12:10:00Z",
            "2026-08-12T14:45:00Z"
        ]
        var credits = Array(expiries.prefix(count)).enumerated().map { index, expiry in
            RateLimitResetCredit(
                id: "credit_\(index + 1)",
                status: "available",
                resetType: "manual",
                expiresAt: expiry
            )
        }

        if shuffled {
            credits = Array(credits.reversed())
        }

        return RateLimitResetCreditsSummary(
            availableCount: count,
            credits: credits
        )
    }

    private static let readmePopoverSize = NSSize(width: 370, height: 408)
    /// Keeps the rounded popover shell inside the bitmap so the border is not clipped.
    private static let readmePopoverMargin: CGFloat = 12
    private static var readmePopoverCanvasSize: NSSize {
        NSSize(
            width: readmePopoverSize.width + (readmePopoverMargin * 2),
            height: readmePopoverSize.height + (readmePopoverMargin * 2)
        )
    }

    private func renderReadmePopover<V: View>(_ view: V) -> NSImage {
        let hostingView = readmeHostingView(view)
        let canvas = Self.readmePopoverCanvasSize
        _ = snapshot(hostingView: hostingView, size: canvas, scale: 2)
        hostingView.needsLayout = true
        hostingView.layoutSubtreeIfNeeded()
        hostingView.displayIfNeeded()
        return snapshot(hostingView: hostingView, size: canvas, scale: 2)
    }

    private func readmeHostingView<V: View>(_ view: V) -> NSHostingView<AnyView> {
        let canvas = Self.readmePopoverCanvasSize
        let root = AnyView(
            view
                .padding(Self.readmePopoverMargin)
                .frame(width: canvas.width, height: canvas.height)
                .background(Color(nsColor: .windowBackgroundColor))
        )
        let hostingView = NSHostingView(rootView: root)
        hostingView.appearance = NSAppearance(named: .darkAqua)
        hostingView.frame = NSRect(origin: .zero, size: canvas)
        hostingView.setFrameSize(canvas)
        hostingView.layoutSubtreeIfNeeded()
        return hostingView
    }

    private func renderUsagePopover(_ state: UsageMonitorState) -> NSImage {
        let view = UsagePopoverView(
            state: state,
            notificationAuthorizationClient: StaticUsageNotificationAuthorizationClient(status: .notDetermined)
        )
        return render(view: view, size: NSSize(width: 370, height: 408), scale: 2)
    }

    private func render<V: View>(view: V, size: NSSize, scale: CGFloat) -> NSImage {
        let hostingView = NSHostingView(rootView: view.background(Color(nsColor: .windowBackgroundColor)))
        hostingView.appearance = NSAppearance(named: .darkAqua)
        hostingView.frame = NSRect(origin: .zero, size: size)
        hostingView.setFrameSize(size)
        hostingView.layoutSubtreeIfNeeded()
        _ = snapshot(hostingView: hostingView, size: size, scale: scale)
        hostingView.needsLayout = true
        hostingView.layoutSubtreeIfNeeded()
        hostingView.displayIfNeeded()

        return snapshot(hostingView: hostingView, size: size, scale: scale)
    }

    private func screenshotColorDistance(
        in image: NSImage,
        from firstPoint: CGPoint,
        to secondPoint: CGPoint
    ) -> Double {
        guard
            let tiff = image.tiffRepresentation,
            let bitmap = NSBitmapImageRep(data: tiff)
        else {
            return 0
        }
        guard
            let first = bitmap.colorAt(
                x: Int(Double(bitmap.pixelsWide - 1) * firstPoint.x),
                y: Int(Double(bitmap.pixelsHigh - 1) * firstPoint.y)
            )?.usingColorSpace(.deviceRGB),
            let second = bitmap.colorAt(
                x: Int(Double(bitmap.pixelsWide - 1) * secondPoint.x),
                y: Int(Double(bitmap.pixelsHigh - 1) * secondPoint.y)
            )?.usingColorSpace(.deviceRGB)
        else {
            return 0
        }
        let red = first.redComponent - second.redComponent
        let green = first.greenComponent - second.greenComponent
        let blue = first.blueComponent - second.blueComponent
        return sqrt((red * red) + (green * green) + (blue * blue))
    }

    private func snapshot(hostingView: NSView, size: NSSize, scale: CGFloat) -> NSImage {
        let pixelWidth = Int(size.width * scale)
        let pixelHeight = Int(size.height * scale)
        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixelWidth,
            pixelsHigh: pixelHeight,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            fatalError("Failed to allocate screenshot bitmap")
        }
        bitmap.size = size

        hostingView.cacheDisplay(in: hostingView.bounds, to: bitmap)

        let image = NSImage(size: size)
        image.addRepresentation(bitmap)
        return image
    }

    private func write(image: NSImage, to url: URL) throws {
        guard
            let tiff = image.tiffRepresentation,
            let bitmap = NSBitmapImageRep(data: tiff),
            let png = bitmap.representation(using: .png, properties: [:])
        else {
            XCTFail("Failed to encode screenshot at \(url.path)")
            return
        }

        try png.write(to: url)
    }

    private func allDescendants(of view: NSView) -> [NSView] {
        view.subviews + view.subviews.flatMap(allDescendants)
    }

    private func modeTabButtons(in view: NSView) -> [NSButton] {
        let modeTitles = Set(["현재", "지난", "비교"])
        return allDescendants(of: view)
            .compactMap { $0 as? NSButton }
            .filter { modeTitles.contains($0.title) }
            .sorted { first, second in
                first.convert(first.bounds, to: view).minX < second.convert(second.bounds, to: view).minX
            }
    }

    private func modeTabFrame(for buttons: [NSButton], in view: NSView) -> NSRect {
        buttons
            .map { $0.convert($0.bounds, to: view) }
            .reduce(.null) { $0.union($1) }
    }
}
