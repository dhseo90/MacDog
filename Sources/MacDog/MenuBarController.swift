import AppKit
import CodexUsageCore
import MacDogPrivilegedHelperSupport
import SwiftUI

@MainActor
final class MenuBarController: NSObject, NSPopoverDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private let menuBarIconRenderer = MenuBarIconRenderer()
    private let menuBarGlanceView = MenuBarGlanceView()
    private let cacheStore = CodexUsageCacheStore(fileURL: CodexUsageCacheStore.defaultFileURL())
    private let claudeUsageCacheStore = ClaudeUsageCacheStore()
    private let grokUsageCacheStore = GrokUsageCacheStore()
    private let antigravityUsageCacheStore = AntigravityUsageCacheStore()
    private let fiveHourHistoryStore = CodexUsageFiveHourHistoryStore(
        fileURL: CodexUsageFiveHourHistoryStore.defaultFileURL()
    )
    private let weeklyHistoryStore = CodexUsageWeeklyHistoryStore(fileURL: CodexUsageWeeklyHistoryStore.defaultFileURL())
    private let resetWindowHistoryStore = CodexUsageResetWindowHistoryStore(
        fileURL: CodexUsageResetWindowHistoryStore.defaultFileURL()
    )
    private let privilegedHelperInstallStateReader = PrivilegedHelperInstallStateReader(
        fileChecker: FileManagerPrivilegedHelperFileChecker()
    )
    private let privilegedHelperInstaller = PrivilegedHelperInstaller()
    private let userComponentInstaller = UserComponentInstaller()
    private let installerCleanupController = InstallerCleanupController()
    private let sleepPreventionController = SleepPreventionController()
    private let usageNotificationDispatcher = UsageNotificationDispatcher()
    private let grokUsageNotificationDispatcher = GrokUsageNotificationDispatcher()
    private let claudeUsageNotificationDispatcher = ClaudeUsageNotificationDispatcher()
    private let antigravityUsageNotificationDispatcher = AntigravityUsageNotificationDispatcher()
    private var sleepPreventionTriggerStatus = SleepPreventionTriggerStatus.disabled
    private var preferences = RunnerPreferences()
    private var animationTimer: Timer?
    private var refreshTimer: Timer?
    private var popoverMetricsTimer: Timer?
    private var usageCacheRefreshTask: Task<Void, Never>?
    private var usageCacheRefreshGeneration = 0
    private var grokUsageCacheRefreshTask: Task<Void, Never>?
    private var grokUsageCacheRefreshGeneration = 0
    private var antigravityUsageCacheRefreshTask: Task<Void, Never>?
    private var antigravityUsageCacheRefreshGeneration = 0
    private var usageNotificationTask: Task<Void, Never>?
    private var lastUsageCacheRefreshAttempt: Date?
    private var lastGrokUsageCacheRefreshAttempt: Date?
    private var lastAntigravityUsageCacheRefreshAttempt: Date?
    private var localEventMonitor: Any?
    private var globalEventMonitor: Any?
    private var floatingPetController: FloatingPetController?
    private var frameIndex = 0
    private var state = UsageMonitorState.empty
    private var systemMetricsHistory = SystemMetricsHistory.empty

    func start() {
        configureStatusItem()
        configurePopover()
        refreshUsage(allowLiveRefresh: false)
        startRefreshTimer()
        restartAnimationTimer()
        syncDesktopPetVisibility()
        scheduleInstalledAppSetup()
    }

    private func configureStatusItem() {
        statusItem.autosaveName = "com.dhseo.macdog.status-item"
        statusItem.isVisible = true

        guard let button = statusItem.button else { return }
        button.imagePosition = .imageOnly
        button.imageScaling = .scaleProportionallyDown
        button.imageHugsTitle = true
        button.target = self
        button.action = #selector(statusItemActivated)
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        button.toolTip = "MacDog"
        installMenuBarGlanceView(in: button)
        applyMenuBarWeeklyRemainingLabel()
    }

    private func configurePopover() {
        popover.behavior = .transient
        popover.delegate = self
        popover.contentSize = NSSize(width: 370, height: 408)
        popover.contentViewController = makePopoverController()
    }

    private func startRefreshTimer() {
        refreshTimer?.invalidate()
        refreshTimer = Timer.scheduledTimer(withTimeInterval: CodexUsageCacheRefreshPolicy.cacheReadInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refreshUsage(allowLiveRefresh: false)
            }
        }
        refreshTimer?.tolerance = CodexUsageCacheRefreshPolicy.cacheReadTolerance
    }

    private func startPopoverMetricsTimerIfNeeded() {
        guard popoverMetricsTimer == nil else { return }
        popoverMetricsTimer?.invalidate()
        popoverMetricsTimer = Timer.scheduledTimer(withTimeInterval: PopoverMetricsRefreshPolicy.localMetricsInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refreshPopoverMetricsIfNeeded()
            }
        }
        popoverMetricsTimer?.tolerance = PopoverMetricsRefreshPolicy.localMetricsTolerance
    }

    private func stopPopoverMetricsTimer() {
        popoverMetricsTimer?.invalidate()
        popoverMetricsTimer = nil
    }

    private func updatePopoverMetricsTimer() {
        let selectedModuleRaw = UserDefaults.standard.string(forKey: RunnerPreferences.popoverModuleKey)
        if PopoverMetricsRefreshPolicy.shouldRunTimer(
            isPopoverShown: popover.isShown,
            selectedModuleRaw: selectedModuleRaw
        ) {
            startPopoverMetricsTimerIfNeeded()
        } else {
            stopPopoverMetricsTimer()
        }
    }

    private func refreshPopoverMetricsIfNeeded() {
        guard popover.isShown, shouldRefreshLocalMetricsForSelectedPopoverModule else { return }

        preferences = RunnerPreferences()

        if MacDogDemoData.isEnabled {
            applyState(MacDogDemoData.state(preferences: preferences))
            return
        }

        let systemMetrics = captureSystemMetrics()
        syncSleepPrevention(systemMetrics: systemMetrics)
        applyState(state.withSystemMetrics(
            systemMetrics,
            systemMetricsHistory: systemMetricsHistory,
            sleepPreventionStatus: sleepPreventionController.status,
            sleepPreventionTriggerStatus: sleepPreventionTriggerStatus,
            privilegedHelperInstallSnapshot: privilegedHelperInstallSnapshot()
        ))
    }

    private var shouldRefreshLocalMetricsForSelectedPopoverModule: Bool {
        let rawValue = UserDefaults.standard.string(forKey: RunnerPreferences.popoverModuleKey) ?? MacDogPopoverModule.codex.rawValue
        return PopoverMetricsRefreshPolicy.shouldRefreshLocalMetrics(forRawValue: rawValue)
    }

    private func restartAnimationTimer() {
        animationTimer?.invalidate()
        animationTimer = nil

        guard !state.animationPaused else {
            renderCurrentFrame()
            return
        }

        animationTimer = Timer.scheduledTimer(withTimeInterval: state.phase.frameInterval(reducedMotion: state.reducedMotion), repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.advanceFrame()
            }
        }
    }

    private func advanceFrame() {
        frameIndex = (frameIndex + 1) % MenuBarIconRenderer.frameCount
        renderCurrentFrame()
    }

    private func renderCurrentFrame() {
        applyMenuBarWeeklyRemainingLabel()
    }

    private func installMenuBarGlanceView(in button: NSStatusBarButton) {
        guard menuBarGlanceView.superview !== button else { return }
        menuBarGlanceView.autoresizingMask = [.width, .height]
        button.addSubview(menuBarGlanceView)
    }

    private func applyMenuBarWeeklyRemainingLabel() {
        guard let button = statusItem.button else { return }
        let image = menuBarIconRenderer.image(
            frame: frameIndex,
            phase: state.phase,
            reducedMotion: state.reducedMotion
        )
        let label = MenuBarWeeklyRemainingLabel.make(
            state: state,
            visible: preferences.usageMenuBarWeeklyRemainingVisible,
            showsPercentSign: preferences.usageMenuBarWeeklyRemainingPercentSignVisible,
            now: state.runnerEvaluationDate
        )
        button.image = nil
        button.attributedTitle = NSAttributedString()
        button.title = ""
        menuBarGlanceView.update(percentText: label.text, image: image)
        let length = menuBarGlanceView.intrinsicContentSize.width
        statusItem.length = length
        menuBarGlanceView.frame = NSRect(
            origin: .zero,
            size: NSSize(width: length, height: max(button.bounds.height, 22))
        )
    }

    private func refreshUsage(allowLiveRefresh: Bool) {
        let previousPhase = state.phase
        let previousPreferences = preferences
        RunnerPreferences.expireSleepPreventionIfNeeded()
        preferences = RunnerPreferences()
        cancelProviderBoundWorkIfNeeded(from: previousPreferences, to: preferences)
        synchronizeInstalledUsageCacheAgentIfNeeded(
            from: previousPreferences,
            to: preferences
        )

        if MacDogDemoData.isEnabled {
            applyState(MacDogDemoData.state(preferences: preferences))
            if previousPhase != state.phase || previousPreferences != preferences {
                restartAnimationTimer()
            }
            updatePopoverMetricsTimer()
            syncDesktopPetVisibility()
            return
        }

        let systemMetrics = systemMetricsSnapshotForUsageRefresh()
        syncSleepPrevention(systemMetrics: systemMetrics)
        let loadedState = loadCachedState(systemMetrics: systemMetrics)
        if CodexUsageCacheRefreshPolicy.shouldRunLiveRefresh(
            for: preferences.usageProviderMode,
            selection: preferences.usageProviderSelection
        ), allowLiveRefresh || loadedState.report == nil {
            requestUsageCacheRefresh(force: allowLiveRefresh)
        }
        if GrokUsageCacheRefreshPolicy.shouldRunLiveRefresh(
            for: preferences.usageProviderMode,
            selection: preferences.usageProviderSelection
        ), allowLiveRefresh || loadedState.grokUsage.cacheSnapshot == nil {
            requestGrokUsageCacheRefresh(force: allowLiveRefresh)
        }
        if AntigravityUsageCacheRefreshPolicy.shouldRunLiveRefresh(
            for: preferences.usageProviderMode,
            selection: preferences.usageProviderSelection
        ), allowLiveRefresh || loadedState.antigravityUsage.cacheSnapshot == nil {
            requestAntigravityUsageCacheRefresh(force: allowLiveRefresh)
        }
        applyState(
            loadedState.withRefreshing(
                usageCacheRefreshTask != nil
                    || grokUsageCacheRefreshTask != nil
                    || antigravityUsageCacheRefreshTask != nil
            )
        )
        scheduleUsageNotificationsIfNeeded(for: loadedState)

        if previousPhase != state.phase || previousPreferences != preferences {
            restartAnimationTimer()
        }

        updatePopoverMetricsTimer()
        syncDesktopPetVisibility()
    }

    private func requestGrokUsageCacheRefresh(force: Bool) {
        guard grokUsageCacheRefreshTask == nil else { return }
        guard shouldAttemptGrokUsageCacheRefresh(force: force) else { return }
        guard let grokUsageURL = UsageCacheRefreshBundleLocator.bundledGrokUsageURL() else { return }

        lastGrokUsageCacheRefreshAttempt = Date()
        let command = UsageCacheRefreshCommand.grokWriteCache(
            grokUsageURL: grokUsageURL,
            requestTimeout: GrokUsageCacheRefreshPolicy.requestTimeout
        )
        grokUsageCacheRefreshGeneration &+= 1
        let generation = grokUsageCacheRefreshGeneration
        grokUsageCacheRefreshTask = Task { [weak self] in
            await UsageCacheRefreshRunner.run(
                command: command,
                processTimeout: GrokUsageCacheRefreshPolicy.processTimeout
            )
            await MainActor.run {
                guard let self, self.grokUsageCacheRefreshGeneration == generation else { return }
                self.grokUsageCacheRefreshTask = nil
                self.refreshUsage(allowLiveRefresh: false)
            }
        }
    }

    private func requestAntigravityUsageCacheRefresh(force: Bool) {
        guard antigravityUsageCacheRefreshTask == nil else { return }
        guard shouldAttemptAntigravityUsageCacheRefresh(force: force) else { return }
        guard let antigravityUsageURL = UsageCacheRefreshBundleLocator.bundledAntigravityUsageURL() else { return }

        lastAntigravityUsageCacheRefreshAttempt = Date()
        let command = UsageCacheRefreshCommand.antigravityWriteCache(
            antigravityUsageURL: antigravityUsageURL,
            requestTimeout: AntigravityUsageCacheRefreshPolicy.requestTimeout
        )
        antigravityUsageCacheRefreshGeneration &+= 1
        let generation = antigravityUsageCacheRefreshGeneration
        antigravityUsageCacheRefreshTask = Task { [weak self] in
            await UsageCacheRefreshRunner.run(
                command: command,
                processTimeout: AntigravityUsageCacheRefreshPolicy.processTimeout
            )
            await MainActor.run {
                guard let self, self.antigravityUsageCacheRefreshGeneration == generation else { return }
                self.antigravityUsageCacheRefreshTask = nil
                self.refreshUsage(allowLiveRefresh: false)
            }
        }
    }

    private func requestUsageCacheRefresh(force: Bool) {
        guard usageCacheRefreshTask == nil else { return }
        guard shouldAttemptUsageCacheRefresh(force: force) else { return }
        guard let codexUsageURL = UsageCacheRefreshBundleLocator.bundledCodexUsageURL() else { return }

        lastUsageCacheRefreshAttempt = Date()
        let command = UsageCacheRefreshCommand(
            codexUsageURL: codexUsageURL,
            widgetBundled: UsageCacheRefreshBundleLocator.isWidgetBundled(relativeTo: codexUsageURL)
        )
        usageCacheRefreshGeneration &+= 1
        let generation = usageCacheRefreshGeneration
        usageCacheRefreshTask = Task { [weak self] in
            await UsageCacheRefreshRunner.run(command: command)
            await MainActor.run {
                guard let self, self.usageCacheRefreshGeneration == generation else { return }
                self.usageCacheRefreshTask = nil
                self.refreshUsage(allowLiveRefresh: false)
            }
        }
    }

    private func cancelProviderBoundWorkIfNeeded(
        from previous: RunnerPreferences,
        to current: RunnerPreferences
    ) {
        let diff = UsageProviderWorkDiff.make(from: previous, to: current)
        if diff.cancelNotifications {
            usageNotificationTask?.cancel()
            usageNotificationTask = nil
        }
        if diff.cancelCodexRefresh {
            cancelCodexUsageCacheRefresh()
        }
        if diff.cancelGrokRefresh {
            cancelGrokUsageCacheRefresh()
        }
        if diff.cancelAntigravityRefresh {
            cancelAntigravityUsageCacheRefresh()
        }
    }

    private func cancelCodexUsageCacheRefresh() {
        usageCacheRefreshGeneration &+= 1
        usageCacheRefreshTask?.cancel()
        usageCacheRefreshTask = nil
    }

    private func cancelGrokUsageCacheRefresh() {
        grokUsageCacheRefreshGeneration &+= 1
        grokUsageCacheRefreshTask?.cancel()
        grokUsageCacheRefreshTask = nil
    }

    private func cancelAntigravityUsageCacheRefresh() {
        antigravityUsageCacheRefreshGeneration &+= 1
        antigravityUsageCacheRefreshTask?.cancel()
        antigravityUsageCacheRefreshTask = nil
    }

    private func shouldAttemptUsageCacheRefresh(now: Date = Date(), force: Bool) -> Bool {
        UsageCacheRefreshThrottle.shouldAttempt(
            lastAttempt: lastUsageCacheRefreshAttempt,
            now: now,
            force: force
        )
    }

    private func shouldAttemptGrokUsageCacheRefresh(now: Date = Date(), force: Bool) -> Bool {
        UsageCacheRefreshThrottle.shouldAttempt(
            lastAttempt: lastGrokUsageCacheRefreshAttempt,
            now: now,
            force: force
        )
    }

    private func shouldAttemptAntigravityUsageCacheRefresh(now: Date = Date(), force: Bool) -> Bool {
        UsageCacheRefreshThrottle.shouldAttempt(
            lastAttempt: lastAntigravityUsageCacheRefreshAttempt,
            now: now,
            force: force,
            minimumRetryInterval: AntigravityUsageCacheRefreshPolicy.minimumRetryInterval
        )
    }

    private func applyState(_ newState: UsageMonitorState) {
        state = newState
        updatePopoverController()
        statusItem.button?.toolTip = [
            state.toolTip,
            state.nextResetGlance()
        ]
        .compactMap(\.self)
        .joined(separator: "\n")
        renderCurrentFrame()
    }

    private func scheduleUsageNotificationsIfNeeded(for loadedState: UsageMonitorState) {
        let settings = UsageNotificationDeliverySettings(preferences: preferences)
        usageNotificationTask?.cancel()
        usageNotificationTask = Task { @MainActor [weak self, loadedState, settings] in
            guard let self, !Task.isCancelled else { return }
            switch UsageNotificationRoute(mode: loadedState.usageProviderMode) {
            case .codex:
                _ = await usageNotificationDispatcher.dispatch(for: loadedState, settings: settings)
            case .grok:
                _ = await grokUsageNotificationDispatcher.dispatch(
                    for: loadedState.grokUsage,
                    enabled: settings.usageNotificationsEnabled,
                    resetSoonEnabled: settings.resetSoonNotificationsEnabled
                )
            case .claude:
                _ = await claudeUsageNotificationDispatcher.dispatch(
                    for: loadedState.claudeUsagePreview,
                    enabled: settings.usageNotificationsEnabled,
                    resetSoonEnabled: settings.resetSoonNotificationsEnabled
                )
            case .antigravity:
                _ = await antigravityUsageNotificationDispatcher.dispatch(
                    for: loadedState.antigravityUsage,
                    enabled: settings.usageNotificationsEnabled,
                    resetSoonEnabled: settings.resetSoonNotificationsEnabled
                )
            }
        }
    }

    private func scheduleInstalledAppSetup() {
        guard UserComponentInstaller.shouldManage() else { return }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            self?.finishInstalledAppSetup()
        }
    }

    private func finishInstalledAppSetup() {
        preferences = RunnerPreferences()
        do {
            try userComponentInstaller.installOrRepair(
                loginLaunchEnabled: preferences.loginLaunchEnabled,
                usageProviderMode: preferences.usageProviderMode,
                usageProviderSelection: preferences.usageProviderSelection
            )
        } catch {
            showPrivilegedHelperAlert(
                title: "설치 마무리 일부 실패",
                message: error.localizedDescription,
                style: .warning
            )
        }

        showInstallerCleanupPromptIfNeeded()
        showFirstRunHelperPromptIfNeeded()
    }

    private func synchronizeInstalledUsageCacheAgentIfNeeded(
        from previous: RunnerPreferences,
        to current: RunnerPreferences
    ) {
        let diff = UsageProviderWorkDiff.make(from: previous, to: current)
        guard diff.synchronizeCacheAgents, UserComponentInstaller.shouldManage() else { return }
        do {
            try userComponentInstaller.synchronizeUsageCacheAgent(
                for: current.usageProviderSelection,
                mode: current.usageProviderMode
            )
        } catch {
            showPrivilegedHelperAlert(
                title: "사용량 source 전환 일부 실패",
                message: error.localizedDescription,
                style: .warning
            )
        }
    }

    private func showInstallerCleanupPromptIfNeeded() {
        let defaults = UserDefaults.standard
        let promptPlan = installerCleanupController.cleanupPromptPlan()

        guard !promptPlan.isEmpty else {
            InstallerCleanupController.clearPromptDismissal(defaults: defaults)
            return
        }
        guard InstallerCleanupController.shouldShowPrompt(for: promptPlan, defaults: defaults) else { return }

        let alert = NSAlert()
        alert.messageText = "설치 파일 정리"
        alert.informativeText = """
        MacDog 설치가 끝났습니다.

        \(promptPlan.summary)를 정리할까요?
        다운로드/바탕화면에 남은 MacDog 설치 파일도 함께 정리할 수 있습니다.
        """
        alert.alertStyle = .informational
        alert.addButton(withTitle: "정리")
        alert.addButton(withTitle: "나중에")

        guard alert.runModal() == .alertFirstButtonReturn else {
            InstallerCleanupController.recordPromptDismissed(for: promptPlan, defaults: defaults)
            return
        }

        let cleanupPlan = installerCleanupController.cleanupPlan()
        do {
            try installerCleanupController.cleanup(cleanupPlan)
            InstallerCleanupController.clearPromptDismissal(defaults: defaults)
        } catch {
            showPrivilegedHelperAlert(
                title: "설치 파일 정리 실패",
                message: error.localizedDescription,
                style: .warning
            )
        }
    }

    private func showFirstRunHelperPromptIfNeeded() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: UserComponentInstaller.firstRunHelperPromptDismissedKey) else { return }
        guard privilegedHelperInstallSnapshot().status != .installed else {
            defaults.set(true, forKey: UserComponentInstaller.firstRunHelperPromptDismissedKey)
            return
        }

        let alert = NSAlert()
        alert.messageText = "MacDog 설치 마무리"
        alert.informativeText = """
        기본 설치는 완료되었습니다.

        덮개 닫힘 보호를 사용하려면 권한 도우미가 필요합니다. 잠금 화면 암호 요구 해제는 macOS 잠금 화면 설정에 따라 별도 확인이 필요할 수 있습니다. 계속하면 macOS 관리자 승인창이 이어서 열리고, 아래 시스템 위치에 MacDog 전용 도우미가 설치됩니다.

        /Library/PrivilegedHelperTools/com.dhseo.macdog.helper
        /Library/LaunchDaemons/com.dhseo.macdog.helper.plist

        나중에 설정 탭에서도 설치하거나 제거할 수 있습니다.
        """
        alert.alertStyle = .informational
        alert.addButton(withTitle: "권한 도우미 설치")
        alert.addButton(withTitle: "나중에")

        defaults.set(true, forKey: UserComponentInstaller.firstRunHelperPromptDismissedKey)
        if alert.runModal() == .alertFirstButtonReturn {
            runPrivilegedHelperOperation(.install, requiresConfirmation: false)
        }
    }

    private func loadCachedState(errorMessage: String? = nil, systemMetrics: SystemMetricsSnapshot = .unavailable) -> UsageMonitorState {
        let claudeUsagePreview = loadClaudeUsagePreview()
        let grokUsage = loadGrokUsage()
        let antigravityUsage = loadAntigravityUsage()
        guard SelectedUsageSourcePolicy.shouldEvaluateCodexCache(
            for: preferences.usageProviderMode,
            selection: preferences.usageProviderSelection
        ) else {
            return UsageMonitorState(
                report: nil,
                cacheSnapshot: nil,
                errorMessage: preferences.usageProviderMode == .grok && grokUsage.cacheSnapshot == nil
                    ? "Grok 사용량 cache가 아직 없습니다."
                    : errorMessage,
                displayBasis: preferences.displayBasis,
                reducedMotion: preferences.reducedMotion,
                animationPaused: preferences.animationPaused,
                systemMetrics: systemMetrics,
                systemMetricsHistory: systemMetricsHistory,
                sleepPreventionStatus: sleepPreventionController.status,
                sleepPreventionTriggerStatus: sleepPreventionTriggerStatus,
                privilegedHelperInstallSnapshot: privilegedHelperInstallSnapshot(),
                claudeUsagePreview: claudeUsagePreview,
                grokUsage: grokUsage,
                antigravityUsage: antigravityUsage,
                usageProviderMode: preferences.usageProviderMode,
                usageProviderSelection: preferences.usageProviderSelection
            )
        }

        let fiveHourUsageHistory = (try? fiveHourHistoryStore.read()) ?? .empty
        let weeklyUsageHistory = (try? weeklyHistoryStore.read()) ?? .empty
        let resetWindowHistory = (try? resetWindowHistoryStore.read()) ?? .empty

        if let snapshot = try? cacheStore.read() {
            if let report = snapshot.report {
                if let validationError = Self.validationError(for: report) {
                    return UsageMonitorState(
                        report: nil,
                        cacheSnapshot: snapshot,
                        fiveHourUsageHistory: fiveHourUsageHistory,
                        weeklyUsageHistory: weeklyUsageHistory,
                        resetWindowHistory: resetWindowHistory,
                        errorMessage: errorMessage ?? snapshot.error?.message ?? validationError.localizedDescription,
                        displayBasis: preferences.displayBasis,
                        reducedMotion: preferences.reducedMotion,
                        animationPaused: preferences.animationPaused,
                        systemMetrics: systemMetrics,
                        systemMetricsHistory: systemMetricsHistory,
                        sleepPreventionStatus: sleepPreventionController.status,
                        sleepPreventionTriggerStatus: sleepPreventionTriggerStatus,
                        privilegedHelperInstallSnapshot: privilegedHelperInstallSnapshot(),
                        claudeUsagePreview: claudeUsagePreview,
                        grokUsage: grokUsage,
                        antigravityUsage: antigravityUsage,
                        usageProviderMode: preferences.usageProviderMode,
                        usageProviderSelection: preferences.usageProviderSelection
                    )
                }
                return UsageMonitorState(
                    report: report,
                    cacheSnapshot: snapshot,
                    fiveHourUsageHistory: fiveHourUsageHistory,
                    weeklyUsageHistory: weeklyUsageHistory,
                    resetWindowHistory: resetWindowHistory,
                    errorMessage: errorMessage ?? snapshot.error?.message,
                    displayBasis: preferences.displayBasis,
                    reducedMotion: preferences.reducedMotion,
                    animationPaused: preferences.animationPaused,
                    systemMetrics: systemMetrics,
                    systemMetricsHistory: systemMetricsHistory,
                    sleepPreventionStatus: sleepPreventionController.status,
                    sleepPreventionTriggerStatus: sleepPreventionTriggerStatus,
                    privilegedHelperInstallSnapshot: privilegedHelperInstallSnapshot(),
                    claudeUsagePreview: claudeUsagePreview,
                    grokUsage: grokUsage,
                    antigravityUsage: antigravityUsage,
                    usageProviderMode: preferences.usageProviderMode,
                    usageProviderSelection: preferences.usageProviderSelection
                )
            }

            return UsageMonitorState(
                report: nil,
                cacheSnapshot: snapshot,
                fiveHourUsageHistory: fiveHourUsageHistory,
                weeklyUsageHistory: weeklyUsageHistory,
                resetWindowHistory: resetWindowHistory,
                errorMessage: errorMessage ?? snapshot.error?.message ?? "사용량 캐시가 아직 없습니다.",
                displayBasis: preferences.displayBasis,
                reducedMotion: preferences.reducedMotion,
                animationPaused: preferences.animationPaused,
                systemMetrics: systemMetrics,
                systemMetricsHistory: systemMetricsHistory,
                sleepPreventionStatus: sleepPreventionController.status,
                sleepPreventionTriggerStatus: sleepPreventionTriggerStatus,
                privilegedHelperInstallSnapshot: privilegedHelperInstallSnapshot(),
                claudeUsagePreview: claudeUsagePreview,
                grokUsage: grokUsage,
                antigravityUsage: antigravityUsage,
                usageProviderMode: preferences.usageProviderMode,
                usageProviderSelection: preferences.usageProviderSelection
            )
        }

        return UsageMonitorState(
            report: nil,
            cacheSnapshot: nil,
            fiveHourUsageHistory: fiveHourUsageHistory,
            weeklyUsageHistory: weeklyUsageHistory,
            resetWindowHistory: resetWindowHistory,
            errorMessage: "사용량 캐시가 아직 없습니다.",
            displayBasis: preferences.displayBasis,
            reducedMotion: preferences.reducedMotion,
            animationPaused: preferences.animationPaused,
            systemMetrics: systemMetrics,
            systemMetricsHistory: systemMetricsHistory,
            sleepPreventionStatus: sleepPreventionController.status,
            sleepPreventionTriggerStatus: sleepPreventionTriggerStatus,
            privilegedHelperInstallSnapshot: privilegedHelperInstallSnapshot(),
            claudeUsagePreview: claudeUsagePreview,
            grokUsage: grokUsage,
            usageProviderMode: preferences.usageProviderMode,
            usageProviderSelection: preferences.usageProviderSelection
        )
    }

    private func loadClaudeUsagePreview() -> ClaudeUsagePreviewState {
        guard SelectedUsageSourcePolicy.shouldLoadClaudePreview(for: preferences.usageProviderSelection) else {
            return .disabled
        }
        do {
            let storedState = try claudeUsageCacheStore.readState()
            return ClaudeUsagePreviewState(
                isEnabled: true,
                cacheSnapshot: storedState.cacheSnapshot,
                history: storedState.history,
                loadIssue: nil
            )
        } catch {
            return ClaudeUsagePreviewState(
                isEnabled: true,
                cacheSnapshot: nil,
                history: .empty,
                loadIssue: "Claude cache를 해석할 수 없습니다. 원문을 덮어쓰지 말고 bridge 상태를 확인하세요."
            )
        }
    }

    private func loadGrokUsage() -> GrokUsagePreviewState {
        guard SelectedUsageSourcePolicy.shouldLoadGrokCache(
            for: preferences.usageProviderMode,
            selection: preferences.usageProviderSelection
        ) else {
            return .disabled
        }
        do {
            let storedState = try grokUsageCacheStore.readState()
            return GrokUsagePreviewState(
                isEnabled: true,
                cacheSnapshot: storedState.cacheSnapshot,
                history: storedState.history,
                loadIssue: nil
            )
        } catch {
            return GrokUsagePreviewState(
                isEnabled: true,
                cacheSnapshot: nil,
                history: .empty,
                loadIssue: "Grok cache를 해석할 수 없습니다."
            )
        }
    }

    private func loadAntigravityUsage() -> AntigravityUsagePreviewState {
        guard SelectedUsageSourcePolicy.shouldLoadAntigravityCache(
            for: preferences.usageProviderMode,
            selection: preferences.usageProviderSelection
        ) else {
            return .disabled
        }
        do {
            let storedState = try antigravityUsageCacheStore.readState()
            return AntigravityUsagePreviewState(
                isEnabled: true,
                cacheSnapshot: storedState.cacheSnapshot,
                history: storedState.history,
                loadIssue: nil
            )
        } catch {
            return AntigravityUsagePreviewState(
                isEnabled: true,
                cacheSnapshot: nil,
                history: .empty,
                loadIssue: "Antigravity cache를 해석할 수 없습니다."
            )
        }
    }

    private nonisolated static func validationError(for report: CodexUsageReport) -> Error? {
        do {
            try report.validateRequiredCodexUsageWindows()
            return nil
        } catch {
            return error
        }
    }

    private func privilegedHelperInstallSnapshot() -> PrivilegedHelperInstallSnapshot {
        privilegedHelperInstallStateReader.snapshot()
    }

    private func systemMetricsSnapshotForUsageRefresh() -> SystemMetricsSnapshot {
        guard shouldCaptureBackgroundSystemMetrics else {
            return state.systemMetrics
        }
        return captureSystemMetrics()
    }

    private var shouldCaptureBackgroundSystemMetrics: Bool {
        if popover.isShown, shouldRefreshLocalMetricsForSelectedPopoverModule {
            return true
        }
        if preferences.desktopPetEnabled {
            return true
        }
        return preferences.requiresSystemMetricsForSleepPreventionTrigger
    }

    private func captureSystemMetrics() -> SystemMetricsSnapshot {
        let snapshot = SystemMetricsSnapshot.capture()
        systemMetricsHistory = systemMetricsHistory.appending(snapshot)
        return snapshot
    }

    private func makePopoverController() -> NSViewController {
        NSHostingController(rootView: makePopoverView())
    }

    private func updatePopoverController() {
        if let hostingController = popover.contentViewController as? NSHostingController<UsagePopoverView> {
            hostingController.rootView = makePopoverView()
        } else {
            popover.contentViewController = makePopoverController()
        }
    }

    private func makePopoverView() -> UsagePopoverView {
        UsagePopoverView(
            state: state,
            onPreferencesChanged: {
                Task { @MainActor in
                    self.refreshUsage(allowLiveRefresh: false)
                }
            },
            onAction: { action in
                Task { @MainActor in
                    self.perform(action)
                }
            }
        )
    }

    private func perform(_ action: PetAction) {
        switch action {
        case .showUsageDetails:
            showUsagePopover()
        case .refreshNow:
            refreshUsage(allowLiveRefresh: true)
        case .setDisplayBasis(let basis):
            RunnerPreferences.setDisplayBasis(basis)
            refreshUsage(allowLiveRefresh: false)
        case .setReducedMotion(let isEnabled):
            RunnerPreferences.setReducedMotion(isEnabled)
            refreshUsage(allowLiveRefresh: false)
        case .setAnimationPaused(let isPaused):
            RunnerPreferences.setAnimationPaused(isPaused)
            refreshUsage(allowLiveRefresh: false)
        case .setSleepPreventionMode(let mode):
            RunnerPreferences.setSleepPreventionMode(mode)
            refreshUsage(allowLiveRefresh: false)
        case .setSleepPreventionEnabled(let isEnabled):
            RunnerPreferences.setSleepPreventionEnabled(isEnabled)
            refreshUsage(allowLiveRefresh: false)
        case .setSleepPreventionSessionPreset(let preset):
            RunnerPreferences.setSleepPreventionSessionPreset(preset)
            refreshUsage(allowLiveRefresh: false)
        case .setSleepPreventionPowerAdapterTrigger(let isEnabled):
            RunnerPreferences.setSleepPreventionPowerAdapterTrigger(isEnabled)
            refreshUsage(allowLiveRefresh: false)
        case .setSleepPreventionCodexAppTrigger(let isEnabled):
            RunnerPreferences.setSleepPreventionCodexAppTrigger(isEnabled)
            refreshUsage(allowLiveRefresh: false)
        case .setSleepPreventionChargingBelowThresholdTrigger(let isEnabled):
            RunnerPreferences.setSleepPreventionChargingBelowThresholdTrigger(isEnabled)
            refreshUsage(allowLiveRefresh: false)
        case .setSleepPreventionCPUThresholdTrigger(let isEnabled):
            RunnerPreferences.setSleepPreventionCPUThresholdTrigger(isEnabled)
            refreshUsage(allowLiveRefresh: false)
        case .setSleepPreventionMemoryThresholdTrigger(let isEnabled):
            RunnerPreferences.setSleepPreventionMemoryThresholdTrigger(isEnabled)
            refreshUsage(allowLiveRefresh: false)
        case .setSleepPreventionNetworkActivityTrigger(let isEnabled):
            RunnerPreferences.setSleepPreventionNetworkActivityTrigger(isEnabled)
            refreshUsage(allowLiveRefresh: false)
        case .setSleepPreventionExternalVolumeTrigger(let isEnabled):
            RunnerPreferences.setSleepPreventionExternalVolumeTrigger(isEnabled)
            refreshUsage(allowLiveRefresh: false)
        case .setSleepPreventionPreventDisplaySleep(let isEnabled):
            RunnerPreferences.setSleepPreventionPreventDisplaySleep(isEnabled)
            refreshUsage(allowLiveRefresh: false)
        case .setSleepPreventionPreventClosedLidSleep(let isEnabled):
            RunnerPreferences.setSleepPreventionPreventClosedLidSleep(isEnabled)
            refreshUsage(allowLiveRefresh: false)
        case .setSleepPreventionDisableScreenLock(let isEnabled):
            RunnerPreferences.setSleepPreventionDisableScreenLock(isEnabled)
            refreshUsage(allowLiveRefresh: false)
        case .installPrivilegedHelper:
            runPrivilegedHelperOperation(.install)
        case .uninstallPrivilegedHelper:
            runPrivilegedHelperOperation(.uninstall)
        case .openBatterySettings:
            _ = SystemSettingsDestination.openBatterySettings()
        case .openLockScreenSettings:
            _ = SystemSettingsDestination.openLockScreenSettings()
        case .showDesktopPet:
            RunnerPreferences.setDesktopPetEnabled(true)
            refreshUsage(allowLiveRefresh: false)
        case .returnToMenuBar:
            RunnerPreferences.setDesktopPetEnabled(false)
            refreshUsage(allowLiveRefresh: false)
        case .quit:
            NSApp.terminate(nil)
        }
    }

    private enum PrivilegedHelperOperation: Sendable {
        case install
        case uninstall

        var successTitle: String {
            switch self {
            case .install:
                "권한 도우미 설치 완료"
            case .uninstall:
                "권한 도우미 제거 완료"
            }
        }

        var successMessage: String {
            switch self {
            case .install:
                "덮개 닫힘 보호는 권한 도우미가 대신 처리합니다. 잠금 화면 암호 요구는 macOS 설정에 따라 추가 확인이 필요할 수 있습니다."
            case .uninstall:
                "덮개 닫힘 보호를 다시 사용하려면 관리자 승인이 필요할 수 있습니다."
            }
        }

        var approvalTitle: String {
            switch self {
            case .install:
                "권한 도우미 설치 확인"
            case .uninstall:
                "권한 도우미 제거 확인"
            }
        }

        var approvalMessage: String {
            switch self {
            case .install:
                """
                MacDog가 덮개 닫힘 보호를 위해 권한 도우미를 설치합니다. 잠금 화면 암호 요구 해제는 macOS 잠금 화면 설정에 따라 별도 확인이 필요할 수 있습니다.

                변경할 시스템 위치:
                /Library/PrivilegedHelperTools/com.dhseo.macdog.helper
                /Library/LaunchDaemons/com.dhseo.macdog.helper.plist

                설치 후에는 잠들지 않기 보호 설정을 바꿀 때 관리자 암호를 반복 입력하지 않아도 됩니다.
                """
            case .uninstall:
                """
                MacDog가 설치된 권한 도우미를 제거합니다.

                제거할 시스템 위치:
                /Library/PrivilegedHelperTools/com.dhseo.macdog.helper
                /Library/LaunchDaemons/com.dhseo.macdog.helper.plist

                제거 후에는 덮개 닫힘 보호를 다시 사용할 때 관리자 승인이 필요할 수 있습니다.
                """
            }
        }
    }

    private func runPrivilegedHelperOperation(_ operation: PrivilegedHelperOperation, requiresConfirmation: Bool = true) {
        guard !requiresConfirmation || showPrivilegedHelperApprovalAlert(for: operation) else { return }

        Task { [weak self] in
            guard let self else { return }
            let installer = privilegedHelperInstaller
            do {
                try await Task.detached(priority: .userInitiated) {
                    switch operation {
                    case .install:
                        try installer.install()
                    case .uninstall:
                        try installer.uninstall()
                    }
                }.value

                refreshUsage(allowLiveRefresh: false)
                showPrivilegedHelperAlert(
                    title: operation.successTitle,
                    message: operation.successMessage,
                    style: .informational
                )
            } catch {
                refreshUsage(allowLiveRefresh: false)
                showPrivilegedHelperAlert(
                    title: "권한 도우미 작업 실패",
                    message: error.localizedDescription,
                    style: .warning
                )
            }
        }
    }

    private func showPrivilegedHelperApprovalAlert(for operation: PrivilegedHelperOperation) -> Bool {
        let alert = NSAlert()
        alert.messageText = operation.approvalTitle
        alert.informativeText = operation.approvalMessage
        alert.alertStyle = .informational
        alert.addButton(withTitle: "계속")
        alert.addButton(withTitle: "취소")
        return alert.runModal() == .alertFirstButtonReturn
    }

    private func showPrivilegedHelperAlert(title: String, message: String, style: NSAlert.Style) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = style
        alert.addButton(withTitle: "확인")
        alert.runModal()
    }

    @objc
    private func statusItemActivated() {
        guard let button = statusItem.button else { return }

        if NSApp.currentEvent?.type == .rightMouseUp {
            showPetMenu(relativeTo: button, surface: .menuBar)
            return
        }

        if popover.isShown {
            popover.performClose(nil)
            return
        }

        perform(.showUsageDetails)
    }

    private func showPetMenu(relativeTo button: NSView, surface: PetSurface) {
        preferences = RunnerPreferences()
        let menu = makePetMenu(surface: surface)
        menu.popUp(positioning: nil, at: NSPoint(x: button.bounds.midX, y: button.bounds.minY), in: button)
    }

    private func makePetMenu(surface: PetSurface) -> NSMenu {
        let model = PetMenuModel(
            preferences: preferences,
            surface: surface,
            nextResetGlance: state.nextResetGlance()
        )
        let menu = NSMenu(title: model.title)
        for entry in model.entries {
            switch entry {
            case .command(let command):
                menu.addItem(menuItem(for: command))
            case .submenu(let submenu):
                menu.addItem(submenuItem(for: submenu))
            case .separator:
                menu.addItem(.separator())
            }
        }
        return menu
    }

    private func submenuItem(for submenuModel: PetMenuSubmenu) -> NSMenuItem {
        let parent = NSMenuItem(title: submenuModel.title, action: nil, keyEquivalent: "")
        let submenu = NSMenu(title: submenuModel.title)
        for command in submenuModel.commands {
            submenu.addItem(menuItem(for: command))
        }
        parent.submenu = submenu
        parent.isEnabled = submenuModel.isEnabled
        return parent
    }

    private func menuItem(for command: PetMenuCommand) -> NSMenuItem {
        let item = NSMenuItem(title: command.title, action: #selector(menuPerformAction(_:)), keyEquivalent: "")
        item.target = self
        item.state = command.isSelected ? .on : .off
        item.isEnabled = command.isEnabled
        item.representedObject = PetMenuActionBox(command.action)
        return item
    }

    @objc
    private func menuPerformAction(_ sender: NSMenuItem) {
        guard let box = sender.representedObject as? PetMenuActionBox else { return }
        perform(box.action)
    }

    private func syncDesktopPetVisibility() {
        if preferences.desktopPetEnabled {
            let controller = desktopPetController()
            controller.update(state: state)
            controller.show()
        } else {
            floatingPetController?.hide()
        }
    }

    private func syncSleepPrevention(systemMetrics: SystemMetricsSnapshot) {
        sleepPreventionTriggerStatus = SleepPreventionTriggerStatus.capture(
            preferences: preferences,
            systemMetrics: systemMetrics
        )
        let isEnabled = preferences.sleepPreventionEnabled || sleepPreventionTriggerStatus.isMatched
        sleepPreventionController.setEnabled(
            isEnabled,
            endsAt: preferences.sleepPreventionEnabled ? preferences.sleepPreventionEndsAt : nil,
            policy: preferences.sleepPreventionPolicy
        )
    }

    private func desktopPetController() -> FloatingPetController {
        if let floatingPetController {
            return floatingPetController
        }

        let controller = FloatingPetController(
            actionHandler: { [weak self] action in
                Task { @MainActor in
                    self?.perform(action)
                }
            },
            menuProvider: { [weak self] surface in
                guard let self else { return NSMenu() }
                self.preferences = RunnerPreferences()
                return self.makePetMenu(surface: surface)
            },
            usagePresenter: { [weak self] sourceView in
                Task { @MainActor in
                    self?.showUsagePopover(relativeTo: sourceView, placement: .desktopPet)
                }
            }
        )
        floatingPetController = controller
        return controller
    }

    func showUsagePopover() {
        guard let button = statusItem.button else { return }
        NSApp.activate(ignoringOtherApps: true)

        if popover.isShown {
            refreshUsage(allowLiveRefresh: false)
            return
        }

        showUsagePopover(relativeTo: button, placement: .menuBar)
    }

    private func showUsagePopover(relativeTo sourceView: NSView, placement: UsagePopoverPlacement) {
        NSApp.activate(ignoringOtherApps: true)
        refreshUsage(allowLiveRefresh: false)
        if !popover.isShown {
            installOutsideClickMonitors()
            popover.show(
                relativeTo: popoverAnchorRect(in: sourceView, placement: placement),
                of: sourceView,
                preferredEdge: preferredEdge(for: sourceView, placement: placement)
            )
        }
        updatePopoverMetricsTimer()
        positionPopoverWindow(relativeTo: sourceView, placement: placement)
        refreshPopoverMetricsIfNeeded()
    }

    nonisolated func popoverDidClose(_ notification: Notification) {
        Task { @MainActor in
            self.stopPopoverMetricsTimer()
            self.removeOutsideClickMonitors()
        }
    }

    private func popoverAnchorRect(in sourceView: NSView, placement: UsagePopoverPlacement) -> NSRect {
        UsagePopoverPlacementResolver.anchorRect(sourceBounds: sourceView.bounds, placement: placement)
    }

    private func installOutsideClickMonitors() {
        removeOutsideClickMonitors()

        localEventMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] event in
            Task { @MainActor in
                self?.closePopoverIfNeeded(for: event)
            }
            return event
        }

        globalEventMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] event in
            Task { @MainActor in
                self?.closePopoverIfNeeded(for: event)
            }
        }
    }

    private func removeOutsideClickMonitors() {
        if let localEventMonitor {
            NSEvent.removeMonitor(localEventMonitor)
            self.localEventMonitor = nil
        }

        if let globalEventMonitor {
            NSEvent.removeMonitor(globalEventMonitor)
            self.globalEventMonitor = nil
        }
    }

    private func closePopoverIfNeeded(for event: NSEvent) {
        guard popover.isShown else { return }

        let point = screenPoint(for: event)
        guard !isPointInPopover(point), !isPointInStatusItem(point) else { return }
        popover.performClose(nil)
    }

    private func screenPoint(for event: NSEvent) -> NSPoint {
        guard let window = event.window else {
            return NSEvent.mouseLocation
        }

        return window.convertToScreen(NSRect(origin: event.locationInWindow, size: .zero)).origin
    }

    private func isPointInPopover(_ point: NSPoint) -> Bool {
        guard let window = popover.contentViewController?.view.window else { return false }
        return window.frame.insetBy(dx: -4, dy: -4).contains(point)
    }

    private func isPointInStatusItem(_ point: NSPoint) -> Bool {
        guard let button = statusItem.button, let window = button.window else { return false }
        let frame = window.convertToScreen(button.convert(button.bounds, to: nil))
        return frame.insetBy(dx: -4, dy: -4).contains(point)
    }

    private func preferredEdge(for sourceView: NSView, placement: UsagePopoverPlacement) -> NSRectEdge {
        guard placement == .desktopPet,
              let sourceWindow = sourceView.window
        else {
            return placement.defaultPreferredEdge
        }

        let sourceFrame = sourceWindow.convertToScreen(sourceView.convert(sourceView.bounds, to: nil))
        let screenFrame = (sourceWindow.screen ?? NSScreen.main)?.visibleFrame ?? sourceFrame
        return UsagePopoverPlacementResolver.preferredEdge(
            sourceFrame: sourceFrame,
            screenFrame: screenFrame,
            placement: placement
        )
    }

    private func positionPopoverWindow(relativeTo sourceView: NSView, placement: UsagePopoverPlacement) {
        guard
            let popoverWindow = popover.contentViewController?.view.window,
            let sourceWindow = sourceView.window,
            let screen = sourceWindow.screen ?? NSScreen.main
        else { return }

        let sourceFrame = sourceWindow.convertToScreen(sourceView.convert(sourceView.bounds, to: nil))
        let screenFrame = screen.visibleFrame
        let frame = UsagePopoverPlacementResolver.resolvedWindowFrame(
            currentPopoverFrame: popoverWindow.frame,
            sourceFrame: sourceFrame,
            screenFrame: screenFrame,
            placement: placement
        )
        popoverWindow.setFrame(frame, display: true)
    }
}

private final class PetMenuActionBox: NSObject {
    let action: PetAction

    init(_ action: PetAction) {
        self.action = action
    }
}
