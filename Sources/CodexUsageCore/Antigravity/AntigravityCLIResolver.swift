import Foundation

public enum AntigravityCLIResolverError: LocalizedError, Equatable, Sendable {
    case binaryNotFound(checked: [String])

    public var errorDescription: String? {
        switch self {
        case .binaryNotFound(let checked):
            let checkedText = checked.isEmpty ? "none" : checked.joined(separator: ", ")
            return "Antigravity CLI (agy) binary was not found. Checked: \(checkedText)"
        }
    }
}

/// Resolves the user-installed `agy` CLI binary without bundling it inside MacDog.
public struct AntigravityCLIResolver {
    public static func defaultCandidates(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> [String] {
        [
            homeDirectory
                .appendingPathComponent(".local", isDirectory: true)
                .appendingPathComponent("bin", isDirectory: true)
                .appendingPathComponent("agy")
                .path,
            "/opt/homebrew/bin/agy",
            "/usr/local/bin/agy"
        ]
    }

    private let environment: [String: String]
    private let fileManager: FileManager
    private let candidates: [String]

    public init(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        fileManager: FileManager = .default,
        candidates: [String]? = nil,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) {
        self.environment = environment
        self.fileManager = fileManager
        self.candidates = candidates ?? Self.defaultCandidates(homeDirectory: homeDirectory)
    }

    public func configuredExecutable() -> URL? {
        guard let override = environment["AGY_CLI_PATH"],
              !override.isEmpty,
              isRunnableFile(at: override) else {
            return nil
        }
        return URL(fileURLWithPath: override)
    }

    public func resolve() throws -> URL {
        if let configured = configuredExecutable() {
            return configured
        }

        var checked: [String] = []
        var seen = Set<String>()
        for path in searchCandidates() {
            guard seen.insert(path).inserted else { continue }
            checked.append(path)
            if isRunnableFile(at: path) {
                return URL(fileURLWithPath: path)
            }
        }

        throw AntigravityCLIResolverError.binaryNotFound(checked: checked)
    }

    private func searchCandidates() -> [String] {
        var paths = candidates
        if let rawPath = environment["PATH"], !rawPath.isEmpty {
            for entry in rawPath.split(separator: ":") where !entry.isEmpty {
                let candidate = URL(fileURLWithPath: String(entry), isDirectory: true)
                    .appendingPathComponent("agy")
                    .path
                paths.append(candidate)
            }
        }
        return paths
    }

    private func isRunnableFile(at path: String) -> Bool {
        var isDirectory = ObjCBool(false)
        guard fileManager.fileExists(atPath: path, isDirectory: &isDirectory), !isDirectory.boolValue else {
            return false
        }
        return fileManager.isExecutableFile(atPath: path)
    }
}
