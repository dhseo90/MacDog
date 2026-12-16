import Foundation
import AppKit

struct RunnerPreferences: Equatable {
    static let displayBasisKey = "displayBasis"
    static let popoverModuleKey = "macDogPopoverModule"
    static let reducedMotionKey = "reducedMotion"
    static let animationPausedKey = "animationPaused"
    static let desktopPetEnabledKey = "desktopPetEnabled"
    static let loginLaunchEnabledKey = "loginLaunchEnabled"
    static let sleepPreventionControlModeKey = "sleepPreventionControlMode"
    static let sleepPreventionEnabledKey = "sleepPreventionEnabled"
    static let sleepPreventionSessionPresetKey = "sleepPreventionSessionPreset"
    static let sleepPreventionEndsAtKey = "sleepPreventionEndsAt"
    static let sleepPreventionPowerAdapterTriggerKey = "sleepPreventionPowerAdapterTrigger"
    static let sleepPreventionCodexAppTriggerKey = "sleepPreventionCodexAppTrigger"
    static let sleepPreventionChargingBelowThresholdTriggerKey = "sleepPreventionChargingBelowThresholdTrigger"
    static let sleepPreventionCPUThresholdTriggerKey = "sleepPreventionCPUThresholdTrigger"
    static let sleepPreventionMemoryThresholdTriggerKey = "sleepPreventionMemoryThresholdTrigger"
    static let sleepPreventionNetworkActivityTriggerKey = "sleepPreventionNetworkActivityTrigger"
    static let sleepPreventionExternalVolumeTriggerKey = "sleepPreventionExternalVolumeTrigger"
    static let sleepPreventionBatteryThresholdPercentKey = "sleepPreventionBatteryThresholdPercent"
    static let sleepPreventionCPUThresholdPercentKey = "sleepPreventionCPUThresholdPercent"
    static let sleepPreventionMemoryThresholdPercentKey = "sleepPreventionMemoryThresholdPercent"
    static let sleepPreventionNetworkThresholdKBPerSecondKey = "sleepPreventionNetworkThresholdKBPerSecond"
    static let sleepPreventionAppMatchTextKey = "sleepPreventionAppMatchText"
    static let sleepPreventionPreventDisplaySleepKey = "sleepPreventionPreventDisplaySleep"
    static let sleepPreventionPreventClosedLidSleepKey = "sleepPreventionPreventClosedLidSleep"
    static let sleepPreventionDisableScreenLockKey = "sleepPreventionDisableScreenLock"
    static let chargeLimitTargetPercentKey = "chargeLimitTargetPercent"
    static let usageNotificationsEnabledKey = "usageNotificationsEnabled"
    static let usageResetSoonNotificationsEnabledKey = "usageResetSoonNotificationsEnabled"
    static let usageProviderModeKey = "usageProviderMode"
    static let usageEnabledProviderMaskKey = "usageEnabledProviderMask"
    static let usageDetailGraphVisibleKey = "usageDetailGraphVisible"
    static let usageMenuBarWeeklyRemainingVisibleKey = "usageMenuBarWeeklyRemainingVisible"
    static let usageMenuBarWeeklyRemainingPercentSignVisibleKey = "usageMenuBarWeeklyRemainingPercentSignVisible"
    static let usageGraphDateBaselineKey = "usageGraphDateBaseline"
    static let claudeUsageProviderReenabledKey = "claudeUsageProviderReenabled"
    private static let legacyUsageProviderKeys = [
        "claudeUsagePreviewEnabled",
        "usagePreviewProvider",
        "claudeRunnerPreviewEnabled",
        "claudeUsageNotificationsEnabled"
    ]
    static let desktopPetOriginXKey = "desktopPetOriginX"
    static let desktopPetOriginYKey = "desktopPetOriginY"
    static let defaultDisplayBasis = UsageDisplayBasis.weekly
    static let defaultSleepPreventionControlMode = SleepPreventionControlMode.off
    static let defaultSleepPreventionSessionPreset = SleepPreventionSessionPreset.indefinite
    static let defaultChargeLimitTargetPercent = 80
    static let minimumChargeLimitTargetPercent = 80
    static let maximumChargeLimitTargetPercent = 100
    static let chargeLimitTargetStepPercent = 5
    static let defaultSleepPreventionBatteryThresholdPercent = 30
    static let defaultSleepPreventionCPUThresholdPercent = 20
    static let defaultSleepPreventionMemoryThresholdPercent = 20
    static let defaultSleepPreventionNetworkThresholdKBPerSecond = 100
    static let defaultSleepPreventionAppMatchText = "codex"

    static func defaultSleepPreventionAppMatchText(for mode: UsageProviderMode) -> String {
        switch mode {
        case .codex:
            "codex"
        case .grok:
            "grok"
        case .claude:
            "claude"
        case .antigravity:
            "antigravity"
        }
    }
    static let defaultSleepPreventionPreventDisplaySleep = true
    static let defaultSleepPreventionPreventClosedLidSleep = true
    static let defaultSleepPreventionDisableScreenLock = true
    static let defaultLoginLaunchEnabled = true
    static let defaultUsageNotificationsEnabled = false
    static let defaultUsageResetSoonNotificationsEnabled = true
    static let defaultUsageProviderMode = UsageProviderMode.codex
    static let defaultUsageDetailGraphVisible = true
    static let defaultUsageMenuBarWeeklyRemainingVisible = true
    static let defaultUsageMenuBarWeeklyRemainingPercentSignVisible = true
    static let defaultUsageGraphDateBaseline = UsageGraphDateBaseline.defaultBaseline
    static let minimumSleepPreventionBatteryThresholdPercent = 10
    static let maximumSleepPreventionBatteryThresholdPercent = 95
    static let minimumSleepPreventionCPUThresholdPercent = 10
    static let maximumSleepPreventionCPUThresholdPercent = 100
    static let minimumSleepPreventionMemoryThresholdPercent = 10
    static let maximumSleepPreventionMemoryThresholdPercent = 100
    static let minimumSleepPreventionNetworkThresholdKBPerSecond = 10
    static let maximumSleepPreventionNetworkThresholdKBPerSecond = 1_024

    static func registerDefaults(defaults: UserDefaults = .standard) {
        migrateUsageProviderMode(defaults: defaults)
        defaults.register(defaults: [
            displayBasisKey: defaultDisplayBasis.rawValue,
            reducedMotionKey: false,
            animationPausedKey: false,
            desktopPetEnabledKey: false,
            loginLaunchEnabledKey: defaultLoginLaunchEnabled,
            sleepPreventionControlModeKey: defaultSleepPreventionControlMode.rawValue,
            sleepPreventionEnabledKey: false,
            sleepPreventionSessionPresetKey: defaultSleepPreventionSessionPreset.rawValue,
            sleepPreventionPowerAdapterTriggerKey: false,
            sleepPreventionCodexAppTriggerKey: false,
            sleepPreventionChargingBelowThresholdTriggerKey: false,
            sleepPreventionCPUThresholdTriggerKey: false,
            sleepPreventionMemoryThresholdTriggerKey: false,
            sleepPreventionNetworkActivityTriggerKey: false,
            sleepPreventionExternalVolumeTriggerKey: false,
            sleepPreventionBatteryThresholdPercentKey: defaultSleepPreventionBatteryThresholdPercent,
            sleepPreventionCPUThresholdPercentKey: defaultSleepPreventionCPUThresholdPercent,
            sleepPreventionMemoryThresholdPercentKey: defaultSleepPreventionMemoryThresholdPercent,
            sleepPreventionNetworkThresholdKBPerSecondKey: defaultSleepPreventionNetworkThresholdKBPerSecond,
            sleepPreventionAppMatchTextKey: defaultSleepPreventionAppMatchText,
            sleepPreventionPreventDisplaySleepKey: defaultSleepPreventionPreventDisplaySleep,
            sleepPreventionPreventClosedLidSleepKey: defaultSleepPreventionPreventClosedLidSleep,
            sleepPreventionDisableScreenLockKey: defaultSleepPreventionDisableScreenLock,
            chargeLimitTargetPercentKey: defaultChargeLimitTargetPercent,
            usageNotificationsEnabledKey: defaultUsageNotificationsEnabled,
            usageResetSoonNotificationsEnabledKey: defaultUsageResetSoonNotificationsEnabled,
            usageProviderModeKey: defaultUsageProviderMode.rawValue,
            usageMenuBarWeeklyRemainingVisibleKey: defaultUsageMenuBarWeeklyRemainingVisible,
            usageMenuBarWeeklyRemainingPercentSignVisibleKey: defaultUsageMenuBarWeeklyRemainingPercentSignVisible,
            usageGraphDateBaselineKey: defaultUsageGraphDateBaseline.rawValue
        ])
    }

    static func migrateUsageProviderMode(defaults: UserDefaults = .standard) {
        let storedMode = defaults.string(forKey: usageProviderModeKey)
            .flatMap(UsageProviderMode.init(rawValue:))
        let resetVisibleSelectionToDefault: Bool
        if storedMode == nil {
            defaults.set(defaultUsageProviderMode.rawValue, forKey: usageProviderModeKey)
            resetVisibleSelectionToDefault = true
        } else if storedMode == .claude {
            let raw = optionalInteger(for: usageEnabledProviderMaskKey, defaults: defaults) ?? 0
            if !UsageProviderMask(rawValue: raw).contains(.claude) {
                defaults.set(defaultUsageProviderMode.rawValue, forKey: usageProviderModeKey)
            }
            resetVisibleSelectionToDefault = false
        } else {
            resetVisibleSelectionToDefault = false
        }
        for key in legacyUsageProviderKeys {
            defaults.removeObject(forKey: key)
        }
        persistNormalizedUsageProviderSelection(
            defaults: defaults,
            resetVisibleSelectionToDefault: resetVisibleSelectionToDefault
        )
    }

    let displayBasis: UsageDisplayBasis
    let reducedMotion: Bool
    let animationPaused: Bool
    let desktopPetEnabled: Bool
    let loginLaunchEnabled: Bool
    let sleepPreventionControlMode: SleepPreventionControlMode
    let sleepPreventionEnabled: Bool
    let sleepPreventionSessionPreset: SleepPreventionSessionPreset
    let sleepPreventionEndsAt: Date?
    let sleepPreventionPowerAdapterTriggerEnabled: Bool
    let sleepPreventionCodexAppTriggerEnabled: Bool
    let sleepPreventionChargingBelowThresholdTriggerEnabled: Bool
    let sleepPreventionCPUThresholdTriggerEnabled: Bool
    let sleepPreventionMemoryThresholdTriggerEnabled: Bool
    let sleepPreventionNetworkActivityTriggerEnabled: Bool
    let sleepPreventionExternalVolumeTriggerEnabled: Bool
    let sleepPreventionBatteryThresholdPercent: Int
    let sleepPreventionCPUThresholdPercent: Int
    let sleepPreventionMemoryThresholdPercent: Int
    let sleepPreventionNetworkThresholdKBPerSecond: Int
    let sleepPreventionAppMatchText: String
    let sleepPreventionPreventDisplaySleep: Bool
    let sleepPreventionPreventClosedLidSleep: Bool
    let sleepPreventionDisableScreenLock: Bool
    let chargeLimitTargetPercent: Int
    let usageNotificationsEnabled: Bool
    let usageResetSoonNotificationsEnabled: Bool
    let usageProviderMode: UsageProviderMode
    let usageProviderSelection: UsageProviderSelection
    let usageMenuBarWeeklyRemainingVisible: Bool
    let usageMenuBarWeeklyRemainingPercentSignVisible: Bool
    let usageGraphDateBaseline: UsageGraphDateBaseline

    var sleepPreventionMode: SleepPreventionMode {
        switch sleepPreventionControlMode {
        case .off:
            return .off
        case .time:
            return sleepPreventionSessionPreset.durationMinutes == nil ? .always : .timed
        case .condition:
            if sleepPreventionPowerAdapterTriggerEnabled {
                return .charging
            }
            if sleepPreventionCodexAppTriggerEnabled {
                return .application
            }
            return .condition
        }
    }

    var sleepPreventionPolicy: SleepPreventionPolicy {
        SleepPreventionPolicy(
            preventDisplaySleep: sleepPreventionPreventDisplaySleep,
            preventClosedLidSleep: sleepPreventionPreventClosedLidSleep,
            disableScreenLock: sleepPreventionDisableScreenLock
        )
    }

    var hasAutomaticSleepPreventionTrigger: Bool {
        sleepPreventionPowerAdapterTriggerEnabled ||
            sleepPreventionCodexAppTriggerEnabled ||
            sleepPreventionChargingBelowThresholdTriggerEnabled ||
            sleepPreventionCPUThresholdTriggerEnabled ||
            sleepPreventionMemoryThresholdTriggerEnabled ||
            sleepPreventionNetworkActivityTriggerEnabled ||
            sleepPreventionExternalVolumeTriggerEnabled
    }

    var requiresSystemMetricsForSleepPreventionTrigger: Bool {
        sleepPreventionPowerAdapterTriggerEnabled ||
            sleepPreventionChargingBelowThresholdTriggerEnabled ||
            sleepPreventionCPUThresholdTriggerEnabled ||
            sleepPreventionMemoryThresholdTriggerEnabled ||
            sleepPreventionNetworkActivityTriggerEnabled
    }

    init(defaults: UserDefaults = .standard) {
        self.displayBasis = UsageDisplayBasis(rawValue: defaults.string(forKey: Self.displayBasisKey) ?? "") ?? Self.defaultDisplayBasis
        self.reducedMotion = defaults.bool(forKey: Self.reducedMotionKey)
        self.animationPaused = defaults.bool(forKey: Self.animationPausedKey)
        self.desktopPetEnabled = defaults.bool(forKey: Self.desktopPetEnabledKey)
        self.loginLaunchEnabled = Self.loginLaunchEnabled(defaults: defaults)
        self.sleepPreventionEnabled = defaults.bool(forKey: Self.sleepPreventionEnabledKey)
        self.sleepPreventionSessionPreset = SleepPreventionSessionPreset(rawValue: defaults.string(forKey: Self.sleepPreventionSessionPresetKey) ?? "") ?? Self.defaultSleepPreventionSessionPreset
        if defaults.object(forKey: Self.sleepPreventionEndsAtKey) != nil {
            self.sleepPreventionEndsAt = Date(timeIntervalSince1970: defaults.double(forKey: Self.sleepPreventionEndsAtKey))
        } else {
            self.sleepPreventionEndsAt = nil
        }
        self.sleepPreventionPowerAdapterTriggerEnabled = defaults.bool(forKey: Self.sleepPreventionPowerAdapterTriggerKey)
        self.sleepPreventionCodexAppTriggerEnabled = defaults.bool(forKey: Self.sleepPreventionCodexAppTriggerKey)
        self.sleepPreventionChargingBelowThresholdTriggerEnabled = defaults.bool(forKey: Self.sleepPreventionChargingBelowThresholdTriggerKey)
        self.sleepPreventionCPUThresholdTriggerEnabled = defaults.bool(forKey: Self.sleepPreventionCPUThresholdTriggerKey)
        self.sleepPreventionMemoryThresholdTriggerEnabled = defaults.bool(forKey: Self.sleepPreventionMemoryThresholdTriggerKey)
        self.sleepPreventionNetworkActivityTriggerEnabled = defaults.bool(forKey: Self.sleepPreventionNetworkActivityTriggerKey)
        self.sleepPreventionExternalVolumeTriggerEnabled = defaults.bool(forKey: Self.sleepPreventionExternalVolumeTriggerKey)
        self.sleepPreventionBatteryThresholdPercent = Self.sleepPreventionBatteryThresholdPercent(defaults: defaults)
        self.sleepPreventionCPUThresholdPercent = Self.sleepPreventionCPUThresholdPercent(defaults: defaults)
        self.sleepPreventionMemoryThresholdPercent = Self.sleepPreventionMemoryThresholdPercent(defaults: defaults)
        self.sleepPreventionNetworkThresholdKBPerSecond = Self.sleepPreventionNetworkThresholdKBPerSecond(defaults: defaults)
        self.sleepPreventionAppMatchText = Self.sleepPreventionAppMatchText(defaults: defaults)
        self.sleepPreventionPreventDisplaySleep = Self.sleepPreventionPreventDisplaySleep(defaults: defaults)
        self.sleepPreventionPreventClosedLidSleep = Self.sleepPreventionPreventClosedLidSleep(defaults: defaults)
        self.sleepPreventionDisableScreenLock = Self.sleepPreventionDisableScreenLock(defaults: defaults)
        self.chargeLimitTargetPercent = Self.chargeLimitTargetPercent(defaults: defaults)
        self.usageNotificationsEnabled = Self.usageNotificationsEnabled(defaults: defaults)
        self.usageResetSoonNotificationsEnabled = Self.usageResetSoonNotificationsEnabled(defaults: defaults)
        self.usageProviderMode = Self.usageProviderMode(defaults: defaults)
        self.usageProviderSelection = Self.usageProviderSelection(defaults: defaults)
        self.usageMenuBarWeeklyRemainingVisible = Self.usageMenuBarWeeklyRemainingVisible(defaults: defaults)
        self.usageMenuBarWeeklyRemainingPercentSignVisible = Self.usageMenuBarWeeklyRemainingPercentSignVisible(defaults: defaults)
        self.usageGraphDateBaseline = UsageGraphDateBaseline.preferred(defaults: defaults)

        let storedMode = SleepPreventionControlMode(rawValue: defaults.string(forKey: Self.sleepPreventionControlModeKey) ?? "")
            ?? Self.defaultSleepPreventionControlMode
        if sleepPreventionEnabled {
            self.sleepPreventionControlMode = .time
        } else if Self.hasAutomaticSleepPreventionTrigger(defaults: defaults) {
            self.sleepPreventionControlMode = .condition
        } else {
            self.sleepPreventionControlMode = storedMode == .condition ? .condition : .off
        }
    }

    static func setDisplayBasis(_ basis: UsageDisplayBasis, defaults: UserDefaults = .standard) {
        defaults.set(basis.rawValue, forKey: displayBasisKey)
    }

    static func setReducedMotion(_ isEnabled: Bool, defaults: UserDefaults = .standard) {
        defaults.set(isEnabled, forKey: reducedMotionKey)
    }

    static func setAnimationPaused(_ isPaused: Bool, defaults: UserDefaults = .standard) {
        defaults.set(isPaused, forKey: animationPausedKey)
    }

    static func chargeLimitTargetPercent(defaults: UserDefaults = .standard) -> Int {
        guard defaults.object(forKey: chargeLimitTargetPercentKey) != nil else {
            return defaultChargeLimitTargetPercent
        }
        return normalizedChargeLimitTargetPercent(defaults.integer(forKey: chargeLimitTargetPercentKey))
    }

    static func setChargeLimitTargetPercent(_ percent: Int, defaults: UserDefaults = .standard) {
        defaults.set(normalizedChargeLimitTargetPercent(percent), forKey: chargeLimitTargetPercentKey)
    }

    static func normalizedChargeLimitTargetPercent(_ percent: Int) -> Int {
        let clamped = min(max(percent, minimumChargeLimitTargetPercent), maximumChargeLimitTargetPercent)
        let offset = clamped - minimumChargeLimitTargetPercent
        let roundedSteps = Int((Double(offset) / Double(chargeLimitTargetStepPercent)).rounded())
        return minimumChargeLimitTargetPercent + roundedSteps * chargeLimitTargetStepPercent
    }

    static func sleepPreventionBatteryThresholdPercent(defaults: UserDefaults = .standard) -> Int {
        guard defaults.object(forKey: sleepPreventionBatteryThresholdPercentKey) != nil else {
            return defaultSleepPreventionBatteryThresholdPercent
        }
        return normalizedSleepPreventionBatteryThresholdPercent(defaults.integer(forKey: sleepPreventionBatteryThresholdPercentKey))
    }

    static func setSleepPreventionBatteryThresholdPercent(_ percent: Int, defaults: UserDefaults = .standard) {
        defaults.set(
            normalizedSleepPreventionBatteryThresholdPercent(percent),
            forKey: sleepPreventionBatteryThresholdPercentKey
        )
    }

    static func normalizedSleepPreventionBatteryThresholdPercent(_ percent: Int) -> Int {
        min(max(percent, minimumSleepPreventionBatteryThresholdPercent), maximumSleepPreventionBatteryThresholdPercent)
    }

    static func sleepPreventionCPUThresholdPercent(defaults: UserDefaults = .standard) -> Int {
        guard defaults.object(forKey: sleepPreventionCPUThresholdPercentKey) != nil else {
            return defaultSleepPreventionCPUThresholdPercent
        }
        return normalizedSleepPreventionCPUThresholdPercent(defaults.integer(forKey: sleepPreventionCPUThresholdPercentKey))
    }

    static func setSleepPreventionCPUThresholdPercent(_ percent: Int, defaults: UserDefaults = .standard) {
        defaults.set(
            normalizedSleepPreventionCPUThresholdPercent(percent),
            forKey: sleepPreventionCPUThresholdPercentKey
        )
    }

    static func normalizedSleepPreventionCPUThresholdPercent(_ percent: Int) -> Int {
        min(max(percent, minimumSleepPreventionCPUThresholdPercent), maximumSleepPreventionCPUThresholdPercent)
    }

    static func sleepPreventionMemoryThresholdPercent(defaults: UserDefaults = .standard) -> Int {
        guard defaults.object(forKey: sleepPreventionMemoryThresholdPercentKey) != nil else {
            return defaultSleepPreventionMemoryThresholdPercent
        }
        return normalizedSleepPreventionMemoryThresholdPercent(defaults.integer(forKey: sleepPreventionMemoryThresholdPercentKey))
    }

    static func setSleepPreventionMemoryThresholdPercent(_ percent: Int, defaults: UserDefaults = .standard) {
        defaults.set(
            normalizedSleepPreventionMemoryThresholdPercent(percent),
            forKey: sleepPreventionMemoryThresholdPercentKey
        )
    }

    static func normalizedSleepPreventionMemoryThresholdPercent(_ percent: Int) -> Int {
        min(
            max(percent, minimumSleepPreventionMemoryThresholdPercent),
            maximumSleepPreventionMemoryThresholdPercent
        )
    }

    static func sleepPreventionNetworkThresholdKBPerSecond(defaults: UserDefaults = .standard) -> Int {
        guard defaults.object(forKey: sleepPreventionNetworkThresholdKBPerSecondKey) != nil else {
            return defaultSleepPreventionNetworkThresholdKBPerSecond
        }
        return normalizedSleepPreventionNetworkThresholdKBPerSecond(
            defaults.integer(forKey: sleepPreventionNetworkThresholdKBPerSecondKey)
        )
    }

    static func setSleepPreventionNetworkThresholdKBPerSecond(_ kbPerSecond: Int, defaults: UserDefaults = .standard) {
        defaults.set(
            normalizedSleepPreventionNetworkThresholdKBPerSecond(kbPerSecond),
            forKey: sleepPreventionNetworkThresholdKBPerSecondKey
        )
    }

    static func normalizedSleepPreventionNetworkThresholdKBPerSecond(_ kbPerSecond: Int) -> Int {
        min(
            max(kbPerSecond, minimumSleepPreventionNetworkThresholdKBPerSecond),
            maximumSleepPreventionNetworkThresholdKBPerSecond
        )
    }

    static func sleepPreventionAppMatchText(defaults: UserDefaults = .standard) -> String {
        let rawValue = defaults.string(forKey: sleepPreventionAppMatchTextKey) ?? defaultSleepPreventionAppMatchText
        return normalizedSleepPreventionAppMatchText(rawValue)
    }

    static func setSleepPreventionAppMatchText(_ text: String, defaults: UserDefaults = .standard) {
        defaults.set(text.trimmingCharacters(in: .whitespacesAndNewlines), forKey: sleepPreventionAppMatchTextKey)
    }

    static func normalizedSleepPreventionAppMatchText(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? defaultSleepPreventionAppMatchText : trimmed
    }

    static func sleepPreventionPreventDisplaySleep(defaults: UserDefaults = .standard) -> Bool {
        guard defaults.object(forKey: sleepPreventionPreventDisplaySleepKey) != nil else {
            return defaultSleepPreventionPreventDisplaySleep
        }
        return defaults.bool(forKey: sleepPreventionPreventDisplaySleepKey)
    }

    static func setSleepPreventionPreventDisplaySleep(_ isEnabled: Bool, defaults: UserDefaults = .standard) {
        defaults.set(isEnabled, forKey: sleepPreventionPreventDisplaySleepKey)
    }

    static func sleepPreventionPreventClosedLidSleep(defaults: UserDefaults = .standard) -> Bool {
        guard defaults.object(forKey: sleepPreventionPreventClosedLidSleepKey) != nil else {
            return defaultSleepPreventionPreventClosedLidSleep
        }
        return defaults.bool(forKey: sleepPreventionPreventClosedLidSleepKey)
    }

    static func setSleepPreventionPreventClosedLidSleep(_ isEnabled: Bool, defaults: UserDefaults = .standard) {
        defaults.set(isEnabled, forKey: sleepPreventionPreventClosedLidSleepKey)
    }

    static func sleepPreventionDisableScreenLock(defaults: UserDefaults = .standard) -> Bool {
        guard defaults.object(forKey: sleepPreventionDisableScreenLockKey) != nil else {
            return defaultSleepPreventionDisableScreenLock
        }
        return defaults.bool(forKey: sleepPreventionDisableScreenLockKey)
    }

    static func setSleepPreventionDisableScreenLock(_ isEnabled: Bool, defaults: UserDefaults = .standard) {
        defaults.set(isEnabled, forKey: sleepPreventionDisableScreenLockKey)
    }

    static func setDesktopPetEnabled(_ isEnabled: Bool, defaults: UserDefaults = .standard) {
        defaults.set(isEnabled, forKey: desktopPetEnabledKey)
    }

    static func loginLaunchEnabled(defaults: UserDefaults = .standard) -> Bool {
        guard defaults.object(forKey: loginLaunchEnabledKey) != nil else {
            return defaultLoginLaunchEnabled
        }
        return defaults.bool(forKey: loginLaunchEnabledKey)
    }

    static func setLoginLaunchEnabled(_ isEnabled: Bool, defaults: UserDefaults = .standard) {
        defaults.set(isEnabled, forKey: loginLaunchEnabledKey)
    }

    static func usageMenuBarWeeklyRemainingVisible(defaults: UserDefaults = .standard) -> Bool {
        guard defaults.object(forKey: usageMenuBarWeeklyRemainingVisibleKey) != nil else {
            return defaultUsageMenuBarWeeklyRemainingVisible
        }
        return defaults.bool(forKey: usageMenuBarWeeklyRemainingVisibleKey)
    }

    static func setUsageMenuBarWeeklyRemainingVisible(_ isVisible: Bool, defaults: UserDefaults = .standard) {
        defaults.set(isVisible, forKey: usageMenuBarWeeklyRemainingVisibleKey)
    }

    static func usageMenuBarWeeklyRemainingPercentSignVisible(defaults: UserDefaults = .standard) -> Bool {
        guard defaults.object(forKey: usageMenuBarWeeklyRemainingPercentSignVisibleKey) != nil else {
            return defaultUsageMenuBarWeeklyRemainingPercentSignVisible
        }
        return defaults.bool(forKey: usageMenuBarWeeklyRemainingPercentSignVisibleKey)
    }

    static func setUsageMenuBarWeeklyRemainingPercentSignVisible(_ isVisible: Bool, defaults: UserDefaults = .standard) {
        defaults.set(isVisible, forKey: usageMenuBarWeeklyRemainingPercentSignVisibleKey)
    }

    static func usageNotificationsEnabled(defaults: UserDefaults = .standard) -> Bool {
        guard defaults.object(forKey: usageNotificationsEnabledKey) != nil else {
            return defaultUsageNotificationsEnabled
        }
        return defaults.bool(forKey: usageNotificationsEnabledKey)
    }

    static func setUsageNotificationsEnabled(_ isEnabled: Bool, defaults: UserDefaults = .standard) {
        defaults.set(isEnabled, forKey: usageNotificationsEnabledKey)
    }

    static func usageResetSoonNotificationsEnabled(defaults: UserDefaults = .standard) -> Bool {
        guard defaults.object(forKey: usageResetSoonNotificationsEnabledKey) != nil else {
            return defaultUsageResetSoonNotificationsEnabled
        }
        return defaults.bool(forKey: usageResetSoonNotificationsEnabledKey)
    }

    static func setUsageResetSoonNotificationsEnabled(_ isEnabled: Bool, defaults: UserDefaults = .standard) {
        defaults.set(isEnabled, forKey: usageResetSoonNotificationsEnabledKey)
    }

    static func usageProviderMode(defaults: UserDefaults = .standard) -> UsageProviderMode {
        let storedMode = UsageProviderMode(rawValue: defaults.string(forKey: usageProviderModeKey) ?? "") ??
            defaultUsageProviderMode
        if storedMode == .claude {
            let raw = optionalInteger(for: usageEnabledProviderMaskKey, defaults: defaults) ?? 0
            if UsageProviderMask(rawValue: raw).contains(.claude) {
                return .claude
            }
            return defaultUsageProviderMode
        }
        return storedMode
    }

    static func usageProviderSelection(defaults: UserDefaults = .standard) -> UsageProviderSelection {
        UsageProviderSelection.normalized(
            enabledRaw: optionalInteger(for: usageEnabledProviderMaskKey, defaults: defaults),
            main: storedVisibleUsageProviderMode(defaults: defaults),
            detailGraphVisible: optionalBool(for: usageDetailGraphVisibleKey, defaults: defaults)
        )
    }

    static func setUsageProviderMode(_ mode: UsageProviderMode, defaults: UserDefaults = .standard) {
        if mode == .claude {
            defaults.set(mode.rawValue, forKey: usageProviderModeKey)
            return
        }
        let graphVisible = optionalBool(for: usageDetailGraphVisibleKey, defaults: defaults)
            ?? defaultUsageDetailGraphVisible
        setUsageProviderSelection(
            UsageProviderSelection.normalized(
                enabledRaw: UsageProviderSelection.mask(for: mode).rawValue,
                main: mode,
                detailGraphVisible: graphVisible
            ),
            defaults: defaults
        )
    }

    static func setUsageProviderSelection(
        _ selection: UsageProviderSelection,
        defaults: UserDefaults = .standard
    ) {
        let normalized = UsageProviderSelection.normalized(
            enabledRaw: selection.enabled.rawValue,
            main: selection.main,
            detailGraphVisible: selection.detailGraphVisible
        )
        defaults.set(normalized.enabled.rawValue, forKey: usageEnabledProviderMaskKey)
        defaults.set(normalized.detailGraphVisible, forKey: usageDetailGraphVisibleKey)
        defaults.set(normalized.main.rawValue, forKey: usageProviderModeKey)
    }

    private static func persistNormalizedUsageProviderSelection(
        defaults: UserDefaults,
        resetVisibleSelectionToDefault: Bool = false
    ) {
        let resolvedMode = usageProviderMode(defaults: defaults)
        let selection = UsageProviderSelection.normalized(
            enabledRaw: resetVisibleSelectionToDefault
                ? nil
                : optionalInteger(for: usageEnabledProviderMaskKey, defaults: defaults),
            main: resetVisibleSelectionToDefault ? nil : resolvedMode,
            detailGraphVisible: optionalBool(for: usageDetailGraphVisibleKey, defaults: defaults)
        )
        defaults.set(selection.enabled.rawValue, forKey: usageEnabledProviderMaskKey)
        defaults.set(selection.detailGraphVisible, forKey: usageDetailGraphVisibleKey)
        defaults.set(selection.main.rawValue, forKey: usageProviderModeKey)
    }

    private static func storedVisibleUsageProviderMode(defaults: UserDefaults) -> UsageProviderMode? {
        usageProviderMode(defaults: defaults)
    }

    private static func optionalInteger(for key: String, defaults: UserDefaults) -> Int? {
        guard defaults.object(forKey: key) != nil else { return nil }
        return defaults.integer(forKey: key)
    }

    private static func optionalBool(for key: String, defaults: UserDefaults) -> Bool? {
        guard defaults.object(forKey: key) != nil else { return nil }
        return defaults.bool(forKey: key)
    }

    static func setUsageGraphDateBaseline(
        _ baseline: UsageGraphDateBaseline,
        defaults: UserDefaults = .standard
    ) {
        defaults.set(baseline.rawValue, forKey: usageGraphDateBaselineKey)
    }

    static func isClaudeUsageProviderReenabled(defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: claudeUsageProviderReenabledKey)
    }

    static func setClaudeUsageProviderReenabled(_ isEnabled: Bool, defaults: UserDefaults = .standard) {
        defaults.set(isEnabled, forKey: claudeUsageProviderReenabledKey)
    }

    static func setSleepPreventionEnabled(_ isEnabled: Bool, defaults: UserDefaults = .standard) {
        defaults.set(isEnabled ? SleepPreventionControlMode.time.rawValue : SleepPreventionControlMode.off.rawValue, forKey: sleepPreventionControlModeKey)
        defaults.set(isEnabled, forKey: sleepPreventionEnabledKey)
        if isEnabled {
            refreshSleepPreventionEndDate(defaults: defaults)
        } else {
            defaults.removeObject(forKey: sleepPreventionEndsAtKey)
            clearAutomaticSleepPreventionTriggers(defaults: defaults)
        }
    }

    static func setSleepPreventionControlMode(
        _ mode: SleepPreventionControlMode,
        defaults: UserDefaults = .standard
    ) {
        defaults.set(mode.rawValue, forKey: sleepPreventionControlModeKey)

        switch mode {
        case .off:
            defaults.set(false, forKey: sleepPreventionEnabledKey)
            defaults.removeObject(forKey: sleepPreventionEndsAtKey)
            clearAutomaticSleepPreventionTriggers(defaults: defaults)
        case .time:
            clearAutomaticSleepPreventionTriggers(defaults: defaults)
            defaults.set(true, forKey: sleepPreventionEnabledKey)
            refreshSleepPreventionEndDate(defaults: defaults)
        case .condition:
            defaults.set(false, forKey: sleepPreventionEnabledKey)
            defaults.removeObject(forKey: sleepPreventionEndsAtKey)
        }
    }

    static func setSleepPreventionMode(_ mode: SleepPreventionMode, defaults: UserDefaults = .standard) {
        switch mode {
        case .off:
            setSleepPreventionControlMode(.off, defaults: defaults)
        case .always:
            defaults.set(SleepPreventionSessionPreset.indefinite.rawValue, forKey: sleepPreventionSessionPresetKey)
            setSleepPreventionControlMode(.time, defaults: defaults)
        case .charging:
            clearAutomaticSleepPreventionTriggers(defaults: defaults)
            setSleepPreventionControlMode(.condition, defaults: defaults)
            setSleepPreventionPowerAdapterTrigger(true, defaults: defaults)
        case .timed:
            let currentPreset = SleepPreventionSessionPreset(rawValue: defaults.string(forKey: sleepPreventionSessionPresetKey) ?? "") ?? defaultSleepPreventionSessionPreset
            if currentPreset.durationMinutes == nil {
                defaults.set(SleepPreventionSessionPreset.oneHour.rawValue, forKey: sleepPreventionSessionPresetKey)
            }
            setSleepPreventionControlMode(.time, defaults: defaults)
        case .application:
            clearAutomaticSleepPreventionTriggers(defaults: defaults)
            setSleepPreventionControlMode(.condition, defaults: defaults)
            setSleepPreventionCodexAppTrigger(true, defaults: defaults)
        case .condition:
            setSleepPreventionControlMode(.condition, defaults: defaults)
        }
    }

    static func setSleepPreventionSessionPreset(
        _ preset: SleepPreventionSessionPreset,
        defaults: UserDefaults = .standard
    ) {
        defaults.set(preset.rawValue, forKey: sleepPreventionSessionPresetKey)
        if defaults.bool(forKey: sleepPreventionEnabledKey) {
            refreshSleepPreventionEndDate(defaults: defaults)
        }
    }

    static func expireSleepPreventionIfNeeded(now: Date = Date(), defaults: UserDefaults = .standard) {
        guard defaults.bool(forKey: sleepPreventionEnabledKey),
              defaults.object(forKey: sleepPreventionEndsAtKey) != nil else {
            return
        }

        let endsAt = Date(timeIntervalSince1970: defaults.double(forKey: sleepPreventionEndsAtKey))
        if now >= endsAt {
            setSleepPreventionEnabled(false, defaults: defaults)
        }
    }

    static func setSleepPreventionPowerAdapterTrigger(_ isEnabled: Bool, defaults: UserDefaults = .standard) {
        setConditionControlMode(defaults: defaults)
        defaults.set(isEnabled, forKey: sleepPreventionPowerAdapterTriggerKey)
    }

    static func setSleepPreventionCodexAppTrigger(_ isEnabled: Bool, defaults: UserDefaults = .standard) {
        setConditionControlMode(defaults: defaults)
        if isEnabled {
            defaults.set(
                defaultSleepPreventionAppMatchText(for: usageProviderMode(defaults: defaults)),
                forKey: sleepPreventionAppMatchTextKey
            )
        }
        defaults.set(isEnabled, forKey: sleepPreventionCodexAppTriggerKey)
    }

    static func setSleepPreventionChargingBelowThresholdTrigger(_ isEnabled: Bool, defaults: UserDefaults = .standard) {
        setConditionControlMode(defaults: defaults)
        defaults.set(isEnabled, forKey: sleepPreventionChargingBelowThresholdTriggerKey)
    }

    static func setSleepPreventionCPUThresholdTrigger(_ isEnabled: Bool, defaults: UserDefaults = .standard) {
        setConditionControlMode(defaults: defaults)
        defaults.set(isEnabled, forKey: sleepPreventionCPUThresholdTriggerKey)
    }

    static func setSleepPreventionMemoryThresholdTrigger(_ isEnabled: Bool, defaults: UserDefaults = .standard) {
        setConditionControlMode(defaults: defaults)
        defaults.set(isEnabled, forKey: sleepPreventionMemoryThresholdTriggerKey)
    }

    static func setSleepPreventionNetworkActivityTrigger(_ isEnabled: Bool, defaults: UserDefaults = .standard) {
        setConditionControlMode(defaults: defaults)
        defaults.set(defaultSleepPreventionNetworkThresholdKBPerSecond, forKey: sleepPreventionNetworkThresholdKBPerSecondKey)
        defaults.set(isEnabled, forKey: sleepPreventionNetworkActivityTriggerKey)
    }

    static func setSleepPreventionExternalVolumeTrigger(_ isEnabled: Bool, defaults: UserDefaults = .standard) {
        setConditionControlMode(defaults: defaults)
        defaults.set(isEnabled, forKey: sleepPreventionExternalVolumeTriggerKey)
    }

    private static func setConditionControlMode(defaults: UserDefaults) {
        defaults.set(SleepPreventionControlMode.condition.rawValue, forKey: sleepPreventionControlModeKey)
        defaults.set(false, forKey: sleepPreventionEnabledKey)
        defaults.removeObject(forKey: sleepPreventionEndsAtKey)
    }

    private static func clearAutomaticSleepPreventionTriggers(defaults: UserDefaults) {
        defaults.set(false, forKey: sleepPreventionPowerAdapterTriggerKey)
        defaults.set(false, forKey: sleepPreventionCodexAppTriggerKey)
        defaults.set(false, forKey: sleepPreventionChargingBelowThresholdTriggerKey)
        defaults.set(false, forKey: sleepPreventionCPUThresholdTriggerKey)
        defaults.set(false, forKey: sleepPreventionMemoryThresholdTriggerKey)
        defaults.set(false, forKey: sleepPreventionNetworkActivityTriggerKey)
        defaults.set(false, forKey: sleepPreventionExternalVolumeTriggerKey)
    }

    private static func hasAutomaticSleepPreventionTrigger(defaults: UserDefaults) -> Bool {
        defaults.bool(forKey: sleepPreventionPowerAdapterTriggerKey)
            || defaults.bool(forKey: sleepPreventionCodexAppTriggerKey)
            || defaults.bool(forKey: sleepPreventionChargingBelowThresholdTriggerKey)
            || defaults.bool(forKey: sleepPreventionCPUThresholdTriggerKey)
            || defaults.bool(forKey: sleepPreventionMemoryThresholdTriggerKey)
            || defaults.bool(forKey: sleepPreventionNetworkActivityTriggerKey)
            || defaults.bool(forKey: sleepPreventionExternalVolumeTriggerKey)
    }

    private static func refreshSleepPreventionEndDate(defaults: UserDefaults) {
        let preset = SleepPreventionSessionPreset(rawValue: defaults.string(forKey: sleepPreventionSessionPresetKey) ?? "") ?? defaultSleepPreventionSessionPreset

        guard let minutes = preset.durationMinutes else {
            defaults.removeObject(forKey: sleepPreventionEndsAtKey)
            return
        }

        defaults.set(Date().addingTimeInterval(TimeInterval(minutes * 60)).timeIntervalSince1970, forKey: sleepPreventionEndsAtKey)
    }

    static func desktopPetOrigin(defaults: UserDefaults = .standard) -> NSPoint? {
        guard defaults.object(forKey: desktopPetOriginXKey) != nil,
              defaults.object(forKey: desktopPetOriginYKey) != nil else {
            return nil
        }

        return NSPoint(
            x: defaults.double(forKey: desktopPetOriginXKey),
            y: defaults.double(forKey: desktopPetOriginYKey)
        )
    }

    static func setDesktopPetOrigin(_ origin: NSPoint, defaults: UserDefaults = .standard) {
        defaults.set(origin.x, forKey: desktopPetOriginXKey)
        defaults.set(origin.y, forKey: desktopPetOriginYKey)
    }
}

enum UsageDisplayBasis: String, CaseIterable, Identifiable {
    case max
    case fiveHour
    case weekly

    var id: String { rawValue }

    var label: String {
        switch self {
        case .max:
            "최대"
        case .fiveHour:
            "5시간"
        case .weekly:
            "주간"
        }
    }
}

enum SleepPreventionSessionPreset: String, CaseIterable, Identifiable {
    case indefinite
    case thirtyMinutes
    case oneHour
    case twoHours

    static let timedCases: [SleepPreventionSessionPreset] = [.thirtyMinutes, .oneHour, .twoHours]

    var id: String { rawValue }

    var durationMinutes: Int? {
        switch self {
        case .indefinite:
            nil
        case .thirtyMinutes:
            30
        case .oneHour:
            60
        case .twoHours:
            120
        }
    }

    var label: String {
        switch self {
        case .indefinite:
            "계속"
        case .thirtyMinutes:
            "30분"
        case .oneHour:
            "1시간"
        case .twoHours:
            "2시간"
        }
    }
}

enum SleepPreventionControlMode: String, CaseIterable, Identifiable {
    case off
    case time
    case condition

    var id: String { rawValue }

    var label: String {
        switch self {
        case .off:
            "끔"
        case .time:
            "시간 제어"
        case .condition:
            "상태 기준"
        }
    }
}

enum SleepPreventionMode: String, CaseIterable, Identifiable {
    case off
    case always
    case charging
    case timed
    case application
    case condition

    var id: String { rawValue }

    var label: String {
        switch self {
        case .off:
            "끔"
        case .always:
            "항상 금지"
        case .charging:
            "충전 중 금지"
        case .timed:
            "시간 기준 금지"
        case .application:
            "Codex 앱 실행 중"
        case .condition:
            "상태 기준 제어"
        }
    }

    func label(for usageProviderMode: UsageProviderMode) -> String {
        switch self {
        case .application:
            usageProviderMode.runningAppModeLabel
        case .off, .always, .charging, .timed, .condition:
            label
        }
    }
}
