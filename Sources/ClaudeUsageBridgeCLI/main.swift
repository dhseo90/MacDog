import CodexUsageCore
import Darwin
import Foundation

private func writeStatusLine(_ text: String) {
    FileHandle.standardOutput.write(Data((text + "\n").utf8))
}

private func readBoundedStatusLineInput() throws -> Data {
    var input = Data()
    let maximum = ClaudeUsageCacheStore.maximumStatusLineBytes
    while input.count <= maximum {
        let remaining = maximum + 1 - input.count
        guard let chunk = try FileHandle.standardInput.read(
            upToCount: min(64 * 1_024, remaining)
        ), !chunk.isEmpty else {
            break
        }
        input.append(chunk)
    }
    return input
}

private func cacheStore(arguments: [String]) -> ClaudeUsageCacheStore? {
    guard !arguments.isEmpty else { return ClaudeUsageCacheStore() }
    guard arguments.count == 2, arguments[0] == "--test-cache-directory" else { return nil }

    let requestedDirectory = URL(fileURLWithPath: arguments[1], isDirectory: true)
        .standardizedFileURL
        .resolvingSymlinksInPath()
    let allowedRoots = [
        FileManager.default.temporaryDirectory.standardizedFileURL.resolvingSymlinksInPath(),
        URL(fileURLWithPath: "/private/tmp", isDirectory: true)
            .standardizedFileURL
            .resolvingSymlinksInPath()
    ]
    let requestedPath = requestedDirectory.path.hasSuffix("/")
        ? requestedDirectory.path
        : requestedDirectory.path + "/"
    guard allowedRoots.contains(where: { root in
        let rootPath = root.path.hasSuffix("/") ? root.path : root.path + "/"
        return requestedPath.hasPrefix(rootPath) && requestedPath != rootPath
    }) else {
        return nil
    }

    return ClaudeUsageCacheStore(
        fileURL: requestedDirectory.appendingPathComponent("claude-usage.json"),
        historyFileURL: requestedDirectory.appendingPathComponent("claude-usage-history.json")
    )
}

let arguments = Array(CommandLine.arguments.dropFirst())
if arguments.starts(with: ["status", "--write-cache"]) {
    let options = Array(arguments.dropFirst(2))
    guard let store = cacheStore(arguments: options) else { exit(2) }
    let testDirectory = options.isEmpty ? nil : store.fileURL.deletingLastPathComponent()
    do {
        exit(try ClaudeUsageCommand.refresh(store: store, testDirectory: testDirectory) ? EXIT_SUCCESS : EXIT_FAILURE)
    } catch {
        exit(EXIT_FAILURE)
    }
}

guard let store = cacheStore(arguments: arguments) else {
    writeStatusLine("Claude · 설정 오류")
    exit(EXIT_SUCCESS)
}

if isatty(STDIN_FILENO) == 1 {
    writeStatusLine("Claude Code의 statusLine 전용입니다. MacDog 설정에서 ‘Claude Code 연결’의 연결 명령을 복사해 실행하세요.")
    exit(EXIT_SUCCESS)
}

let input: Data
do {
    input = try readBoundedStatusLineInput()
} catch {
    writeStatusLine("Claude · 입력 오류")
    exit(EXIT_SUCCESS)
}

guard !input.isEmpty else {
    writeStatusLine("Claude · 입력 대기")
    exit(EXIT_SUCCESS)
}

do {
    let result = try store.ingest(statusLineData: input)
    switch result {
    case .stored(let snapshot):
        let values: [String] = [
            snapshot.fiveHour?.usedPercent.map { "5시간 \(Int($0.rounded()))%" },
            snapshot.sevenDay?.usedPercent.map { "7일 \(Int($0.rounded()))%" }
        ].compactMap(\.self)
        writeStatusLine(values.isEmpty ? "Claude · 사용량 대기" : "Claude · " + values.joined(separator: " · "))
    case .failed:
        writeStatusLine("Claude · 입력 오류")
    }
} catch {
    writeStatusLine("Claude · 저장 오류")
}
