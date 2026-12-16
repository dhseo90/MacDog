import Foundation
import XCTest
@testable import CodexUsageCore

final class AntigravityCLIResolverTests: XCTestCase {
    private var root: URL!
    private let fileManager = FileManager.default

    override func setUpWithError() throws {
        root = fileManager.temporaryDirectory
            .appendingPathComponent("antigravity-cli-resolver-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let root {
            try? fileManager.removeItem(at: root)
        }
    }

    func testDefaultCandidatesIncludeLocalBinAndHomebrew() {
        let home = URL(fileURLWithPath: "/Users/example", isDirectory: true)
        XCTAssertEqual(
            AntigravityCLIResolver.defaultCandidates(homeDirectory: home),
            [
                "/Users/example/.local/bin/agy",
                "/opt/homebrew/bin/agy",
                "/usr/local/bin/agy"
            ]
        )
    }

    func testRunnableOverrideIsUsedFirst() throws {
        let override = root.appendingPathComponent("custom/agy")
        let candidate = root.appendingPathComponent("default/agy")
        try writeExecutable(at: override)
        try writeExecutable(at: candidate)

        let resolved = try AntigravityCLIResolver(
            environment: ["AGY_CLI_PATH": override.path],
            candidates: [candidate.path]
        ).resolve()

        XCTAssertEqual(realPath(resolved), realPath(override))
    }

    func testNonExecutableOverrideFallsThroughToCandidatesAndPath() throws {
        let blocked = root.appendingPathComponent("blocked/agy")
        try writeExecutable(at: blocked)
        try fileManager.setAttributes([.posixPermissions: 0o644], ofItemAtPath: blocked.path)

        let pathBin = root.appendingPathComponent("path-bin")
        let pathAgy = pathBin.appendingPathComponent("agy")
        try writeExecutable(at: pathAgy)

        let resolved = try AntigravityCLIResolver(
            environment: [
                "AGY_CLI_PATH": blocked.path,
                "PATH": pathBin.path
            ],
            candidates: [root.appendingPathComponent("missing/agy").path]
        ).resolve()

        XCTAssertEqual(realPath(resolved), realPath(pathAgy))
    }

    func testMissingBinaryThrowsCheckedPaths() {
        let missing = root.appendingPathComponent("missing/agy").path
        XCTAssertThrowsError(
            try AntigravityCLIResolver(
                environment: [:],
                candidates: [missing]
            ).resolve()
        ) { error in
            XCTAssertEqual(error as? AntigravityCLIResolverError, .binaryNotFound(checked: [missing]))
        }
    }

    private func writeExecutable(at url: URL) throws {
        try fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("#!/bin/sh\nexit 0\n".utf8).write(to: url)
        try fileManager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
    }

    private func realPath(_ url: URL) -> String {
        url.standardizedFileURL.resolvingSymlinksInPath().path
    }
}
