import CodexUsageCore
import Foundation

struct AntigravityUsagePreviewState: Equatable {
    static let disabled = AntigravityUsagePreviewState(
        isEnabled: false,
        cacheSnapshot: nil,
        history: .empty,
        loadIssue: nil
    )

    let isEnabled: Bool
    let cacheSnapshot: AntigravityUsageCacheSnapshot?
    let history: CodexUsageWeeklyHistory
    let loadIssue: String?

    func status(now: Date = Date()) -> AntigravityUsageCacheStatus {
        guard isEnabled else { return .waiting }
        if loadIssue != nil { return .error }
        return cacheSnapshot?.status(now: now) ?? .waiting
    }

    func runnerUsedPercent(now: Date = Date()) -> Double? {
        guard isEnabled else { return nil }
        return cacheSnapshot?.freshMaxUsedPercent(now: now)
    }

    var issueCode: String? { cacheSnapshot?.issue?.code }

    var showsInstallActions: Bool {
        emptyStateKind == .cliNotFound
    }

    var showsLoginActions: Bool {
        switch emptyStateKind {
        case .loginRequired, .waiting:
            return true
        case .cliNotFound, .lookupFailed, .weeklyWindowMissing, .cacheLoadFailed:
            return false
        }
    }

    func statusTitle(now: Date = Date()) -> String {
        if !isEnabled { return "연결 대기" }
        if loadIssue != nil { return "cache 확인 필요" }
        switch emptyStateKind {
        case .cliNotFound:
            return "agy CLI 설치 필요"
        case .loginRequired:
            return "로그인 필요"
        case .lookupFailed:
            return "조회 오류"
        case .weeklyWindowMissing:
            return cacheSnapshot?.weekly == nil ? "주간 window 없음" : "주간 갱신 실패"
        case .waiting, .cacheLoadFailed:
            break
        }
        switch cacheSnapshot?.status(now: now) ?? .waiting {
        case .waiting: return "연결 대기"
        case .available: return "데이터 정상"
        case .stale: return "오래된 cache"
        case .error: return "조회 오류"
        }
    }

    func weeklyCardUnavailableText() -> String? {
        switch emptyStateKind {
        case .cliNotFound:
            return "agy 설치 필요"
        case .loginRequired:
            return "로그인 필요"
        case .lookupFailed:
            return "조회 오류"
        case .weeklyWindowMissing:
            return "주간 window 없음"
        case .cacheLoadFailed, .waiting:
            return nil
        }
    }

    func emptyStateTitle() -> String {
        switch emptyStateKind {
        case .cacheLoadFailed:
            return "Antigravity cache 확인 필요"
        case .cliNotFound:
            return "Antigravity CLI (agy) 설치 필요"
        case .loginRequired:
            return "Antigravity 로그인 필요"
        case .lookupFailed:
            return "Antigravity 조회 오류"
        case .weeklyWindowMissing:
            return "Antigravity 주간 window 없음"
        case .waiting:
            return "Antigravity 사용량 대기"
        }
    }

    func emptyStateDetail() -> String {
        switch emptyStateKind {
        case .cacheLoadFailed:
            return loadIssue ?? "Antigravity cache를 읽지 못했습니다."
        case .cliNotFound:
            return "Antigravity 사용량 조회에는 agy CLI가 필요합니다. 터미널에서 공식 설치 스크립트를 실행한 뒤 agy로 로그인하세요."
        case .loginRequired:
            return "터미널에서 agy를 실행해 Google 계정으로 로그인하면 주간/5시간 잔여량이 표시됩니다. 메뉴바는 인증 파일을 직접 읽지 않습니다."
        case .lookupFailed:
            return "agy usage --json 조회에 실패했거나 시간이 초과되었습니다. 잠시 후 자동으로 다시 시도합니다."
        case .weeklyWindowMissing:
            return "주간 사용량 window를 읽지 못했습니다. 다른 provider cache로 대체하지 않습니다."
        case .waiting:
            return "첫 사용량 sample을 기다리는 중입니다. agy 로그인이 아직 안 되어 있다면 터미널에서 agy를 실행하세요."
        }
    }

    private var emptyStateKind: AntigravityEmptyStateKind {
        guard isEnabled else { return .waiting }
        if loadIssue != nil { return .cacheLoadFailed }
        switch issueCode {
        case "cli-not-found":
            return .cliNotFound
        case "auth-required":
            return .loginRequired
        case "timeout", "command-failed", "decode-failed", "payload-too-large", "invalid-remaining-fraction", "usage-unavailable":
            return .lookupFailed
        case "weekly-window-missing":
            return .weeklyWindowMissing
        default:
            break
        }
        return .waiting
    }
}

private enum AntigravityEmptyStateKind: Equatable {
    case cliNotFound
    case loginRequired
    case lookupFailed
    case weeklyWindowMissing
    case cacheLoadFailed
    case waiting
}

struct AntigravityCLISetupGuide: Equatable {
    static let installCommand = "curl -fsSL https://antigravity.google/cli/install.sh | bash"
    static let loginCommand = "agy"

    var terminalInstallCommand: String { Self.installCommand }

    var terminalLoginCommand: String {
        #"export PATH="$HOME/.local/bin:$PATH"; agy"#
    }

    func appleScriptSource(for command: String) -> String {
        let escaped = command
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return """
        tell application "Terminal"
            activate
            do script "\(escaped)"
        end tell
        """
    }

    func openTerminal(
        command: String,
        runner: (URL, [String]) throws -> Void = { executable, arguments in
            let process = Process()
            process.executableURL = executable
            process.arguments = arguments
            try process.run()
        }
    ) throws {
        try runner(
            URL(fileURLWithPath: "/usr/bin/osascript"),
            ["-e", appleScriptSource(for: command)]
        )
    }
}
