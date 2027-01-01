import Foundation

struct UsageProviderWorkDiff: Equatable, Sendable {
    var cancelNotifications: Bool
    var cancelCodexRefresh: Bool
    var cancelGrokRefresh: Bool
    var cancelAntigravityRefresh: Bool
    var synchronizeCacheAgents: Bool

    static let none = UsageProviderWorkDiff(
        cancelNotifications: false,
        cancelCodexRefresh: false,
        cancelGrokRefresh: false,
        cancelAntigravityRefresh: false,
        synchronizeCacheAgents: false
    )

    static func make(
        from previous: RunnerPreferences,
        to current: RunnerPreferences
    ) -> UsageProviderWorkDiff {
        make(
            previousMode: previous.usageProviderMode,
            previousSelection: previous.usageProviderSelection,
            currentMode: current.usageProviderMode,
            currentSelection: current.usageProviderSelection
        )
    }

    static func make(
        previousMode: UsageProviderMode,
        previousSelection: UsageProviderSelection,
        currentMode: UsageProviderMode,
        currentSelection: UsageProviderSelection
    ) -> UsageProviderWorkDiff {
        let wasHidden = previousSelection.isLegacyClaudeMode(previousMode)
        let isHidden = currentSelection.isLegacyClaudeMode(currentMode)
        let modeChanged = previousMode != currentMode

        if wasHidden || isHidden {
            guard wasHidden != isHidden else { return .none }
            return UsageProviderWorkDiff(
                cancelNotifications: true,
                cancelCodexRefresh: true,
                cancelGrokRefresh: true,
                cancelAntigravityRefresh: true,
                synchronizeCacheAgents: true
            )
        }

        let previousRuntime = previousSelection.main
        let currentRuntime = currentSelection.main
        let agentsChanged = previousSelection.cacheAgentProviders != currentSelection.cacheAgentProviders
        return UsageProviderWorkDiff(
            cancelNotifications: previousRuntime != currentRuntime || modeChanged,
            cancelCodexRefresh: previousSelection.includesCodex && !currentSelection.includesCodex,
            cancelGrokRefresh: previousSelection.includesGrok && !currentSelection.includesGrok,
            cancelAntigravityRefresh: previousSelection.includesAntigravity && !currentSelection.includesAntigravity,
            synchronizeCacheAgents: agentsChanged
        )
    }
}
